import Foundation

/// A simulator device discovered via `simctl list`, with name/UDID and the
/// iOS runtime version it belongs to.
public struct Simulator: Equatable {
    /// A UUID-formatted UDID token, e.g. `FEDCBA98-7654-3210-...`.
    static let udidPattern = #"^[0-9A-Fa-f]{8}-[0-9A-Fa-f-]{27}$"#

    public let name: String
    public let udid: String
    let runtimeComponents: [Int]

    public init(name: String, udid: String, runtimeComponents: [Int]) {
        self.name = name
        self.udid = udid
        self.runtimeComponents = runtimeComponents
    }

    /// A filesystem-safe slug derived from the device name, e.g.
    /// "iPhone 17 Pro Max" -> "iphone-17-pro-max".
    public var slug: String {
        // A slug is used as a single path component for the output directory, so
        // it must never contain a path separator or collapse to `.`/`..`. Treat
        // separators (and backslashes, which some tooling emits in device names)
        // as word boundaries, and fall back to the UDID when nothing safe
        // remains, so a simulator whose name is odd can never write outside the
        // intended output tree or into the current/parent directory.
        let allowed = name.lowercased()
            .replacingOccurrences(of: "(", with: "")
            .replacingOccurrences(of: ")", with: "")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "\"", with: "")
            .split(whereSeparator: {
                $0 == " " || $0 == "-" || $0 == "." || $0 == "," || $0 == "/" || $0 == "\\"
                    || $0.isWhitespace
                    || ($0.unicodeScalars.first.map { $0.value < 0x20 } ?? false)
            })
            .joined(separator: "-")
        // Defense in depth: even after splitting, never let a separator or a
        // traversal token survive into a path component. Fall back to the UDID
        // (which is already validated as a UUID-shaped token) when anything
        // unsafe remains.
        guard
            !allowed.isEmpty && allowed != "." && allowed != ".."
                && !allowed.contains("/") && !allowed.contains("\\")
                && !allowed.contains("\0")
        else { return udid }
        return allowed
    }

    /// Whether a CLI token is a full UUID-formatted UDID (vs. a device name).
    public static func isUDID(_ token: String) -> Bool {
        token.range(of: udidPattern, options: .regularExpression) != nil
    }

    // MARK: - Listing & resolution

    /// Parse `simctl list devices available -j` into available simulators.
    public static func listAvailable() throws -> [Simulator] {
        let result = try ProcessRunner.run(
            "/usr/bin/xcrun", ["simctl", "list", "devices", "available", "-j"],
            timeout: 30
        )
        guard result.status == 0 else {
            throw SimshotError.commandFailed("`simctl list devices` failed:\n\(result.stderr)")
        }
        guard let data = result.stdout.data(using: .utf8),
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let devices = json["devices"] as? [String: Any]
        else {
            throw SimshotError.invalid("Could not parse `simctl list devices -j` output.")
        }

        var found: [Simulator] = []
        for (runtimeBundleID, entries) in devices {
            guard let list = entries as? [[String: Any]] else { continue }
            for item in list {
                guard let name = item["name"] as? String,
                    let udid = item["udid"] as? String,
                    (item["isAvailable"] as? Bool) ?? true
                else { continue }
                found.append(
                    Simulator(name: name, udid: udid, runtimeComponents: runtimeComponents(of: runtimeBundleID)))
            }
        }
        return found.sorted { $0.name < $1.name }
    }

    /// Resolve a CLI token (device name or UDID) to a concrete simulator.
    ///
    /// Duplicate names across iOS runtimes are de-duplicated in favor of the
    /// newest runtime, so `--devices iphone-17-pro-max` just works.
    public static func resolve(_ token: String) throws -> Simulator {
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let devices = try listAvailable()

        // An empty token must never silently match every device: `String.contains("")`
        // is true for every name, which would otherwise make an empty/whitespace
        // token resolve to an arbitrary simulator instead of failing clearly.
        guard !token.isEmpty else {
            throw SimshotError.notFound("No available simulator matching ''. Run `simshot devices` to list them.")
        }

        // Full UUID -> exact match.
        if isUDID(token) {
            if let device = devices.first(where: { $0.udid.lowercased() == token.lowercased() }) {
                return device
            }
            throw SimshotError.notFound("No available simulator with UDID \(token). Run `simshot devices`.")
        }

        // Name -> substring match, newest runtime wins per distinct name.
        // Normalize hyphens to spaces (and collapse runs of whitespace) in BOTH
        // the token and the device name, so a slug-style token such as
        // "ipad-pro-13-inch" still matches a device whose name contains hyphens
        // ("iPad Pro 13-inch") instead of failing on the space/hyphen mismatch.
        func normalize(_ value: String) -> String {
            value.lowercased()
                .replacingOccurrences(of: "-", with: " ")
                .split(whereSeparator: { $0.isWhitespace })
                .joined(separator: " ")
        }
        let normalized = normalize(token)
        guard !normalized.isEmpty else {
            throw SimshotError.notFound(
                "No available simulator matching '\\(token)'. Run `simshot devices` to list them.")
        }
        var bestByName: [String: Simulator] = [:]
        for device in devices where normalize(device.name).contains(normalized) {
            if let existing = bestByName[device.name] {
                if isNewer(device.runtimeComponents, than: existing.runtimeComponents) {
                    bestByName[device.name] = device
                }
            } else {
                bestByName[device.name] = device
            }
        }
        let matches = Array(bestByName.values)
        if matches.count == 1 {
            return matches[0]
        }
        if matches.isEmpty {
            throw SimshotError.notFound(
                "No available simulator matching '\(token)'. Run `simshot devices` to list them.")
        }
        let names = matches.map { "  \($0.name) (\($0.udid))" }.joined(separator: "\n")
        throw SimshotError.invalid("'\(token)' matched multiple simulators:\n\(names)\nBe more specific.")
    }

    /// Extract numeric version components from a runtime bundle ID,
    /// e.g. "com.apple.CoreSimulator.SimRuntime.iOS-26-4" -> [26, 4].
    static func runtimeComponents(of bundleID: String) -> [Int] {
        guard let marker = bundleID.split(separator: ".").last else { return [] }
        // Runtime identifiers are like "iOS-26-4" or, on newer toolchains,
        // "iOS-27-2-iPhone19-4", where the trailing segments name the device
        // family rather than the OS version. Only the leading numeric segments
        // describe the version, so stop at the first non-numeric segment after
        // them instead of collecting every integer in the identifier.
        return marker.split(separator: "-")
            .drop(while: { Int($0) == nil })
            .prefix(while: { Int($0) != nil })
            .compactMap { Int($0) }
    }

    /// Compare two version component arrays lexicographically.
    /// e.g. [26, 5] is newer than [26, 4].
    static func isNewer(_ lhs: [Int], than rhs: [Int]) -> Bool {
        let maxCount = max(lhs.count, rhs.count)
        for index in 0..<maxCount {
            let left = index < lhs.count ? lhs[index] : 0
            let right = index < rhs.count ? rhs[index] : 0
            if left != right {
                return left > right
            }
        }
        return false
    }

    // MARK: - simctl operations

    /// Boot the simulator (waiting until boot completes).
    public func boot(timeout: TimeInterval = 180) throws {
        Log.info("🚀 Booting \(name) (\(udid))...")
        let result = try ProcessRunner.run(
            "/usr/bin/xcrun", ["simctl", "bootstatus", udid, "-b"],
            timeout: timeout
        )
        guard result.status == 0 else {
            throw SimshotError.commandFailed("simctl bootstatus failed for \(name):\n\(result.stderr)")
        }
    }

    /// Override the status bar so captures show a clean clock/battery.
    public func overrideStatusBar(
        time: String = "9:41",
        batteryLevel: Int = 100,
        wifiBars: Int = 3,
        cellularBars: Int = 3
    ) throws {
        Log.info("📶 Overriding status bar (\(time) / \(batteryLevel)%)...")
        let result = try ProcessRunner.run(
            "/usr/bin/xcrun",
            [
                "simctl", "status_bar", udid, "override",
                "--time", time,
                "--batteryState", "charged",
                "--batteryLevel", String(batteryLevel),
                "--wifiBars", String(wifiBars),
                "--cellularBars", String(cellularBars),
            ],
            timeout: 30
        )
        guard result.status == 0 else {
            throw SimshotError.commandFailed("simctl status_bar override failed for \(name):\n\(result.stderr)")
        }
    }

    /// Restore the default status bar. Failures are ignored.
    public func clearStatusBar() {
        _ = try? ProcessRunner.run(
            "/usr/bin/xcrun", ["simctl", "status_bar", udid, "clear"],
            timeout: 15
        )
    }

    /// Uninstall the app if present. Failures are ignored (fresh installs).
    public func uninstallApp(bundleID: String) {
        let result = try? ProcessRunner.run(
            "/usr/bin/xcrun", ["simctl", "uninstall", udid, bundleID],
            timeout: 60
        )
        if let result, result.status != 0 {
            Log.detail("uninstall (ignored): \(result.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
    }

    /// Install the `.app` bundle, retrying once on transient failure.
    public func installApp(_ appURL: URL) throws {
        Log.info("📲 Installing \(appURL.lastPathComponent)...")
        var lastError = ""
        for attempt in 1...2 {
            let result = try ProcessRunner.run(
                "/usr/bin/xcrun", ["simctl", "install", udid, appURL.path],
                timeout: 120
            )
            if result.status == 0 { return }
            lastError = result.stderr
            Log.warn("⚠️  install attempt \(attempt) failed, retrying...")
            if attempt < 2 {
                Thread.sleep(forTimeInterval: 2.0)
            }
        }
        throw SimshotError.commandFailed("simctl install failed for \(name):\n\(lastError)")
    }

    /// Launch the app with the screenshot scene arguments, retrying on failure.
    public func launch(bundleID: String, arguments: [String], retries: Int = 2, timeout: TimeInterval = 60) throws {
        var lastError = ""
        for attempt in 1...max(1, retries) {
            let result = try ProcessRunner.run(
                "/usr/bin/xcrun", ["simctl", "launch", udid, bundleID] + arguments,
                timeout: timeout
            )
            if result.status == 0 { return }
            lastError = result.stderr
            Log.warn(
                "⚠️  launch attempt \(attempt) failed: \(lastError.trimmingCharacters(in: .whitespacesAndNewlines))")
            if attempt < retries {
                Thread.sleep(forTimeInterval: 2.0)
            }
        }
        throw SimshotError.commandFailed("simctl launch failed for \(bundleID) on \(name):\n\(lastError)")
    }

    /// Terminate the app. Failures are ignored.
    public func terminate(bundleID: String) {
        _ = try? ProcessRunner.run(
            "/usr/bin/xcrun", ["simctl", "terminate", udid, bundleID],
            timeout: 20
        )
    }

    /// Capture a screenshot to `url`, retrying on transient failure.
    public func screenshot(to url: URL, retries: Int = 3, timeout: TimeInterval = 30) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        var lastError = ""
        for attempt in 1...max(1, retries) {
            let result = try ProcessRunner.run(
                "/usr/bin/xcrun", ["simctl", "io", udid, "screenshot", url.path],
                timeout: timeout
            )
            if result.status == 0 { return }
            lastError = result.stderr
            Log.warn(
                "⚠️  screenshot attempt \(attempt) failed: \(lastError.trimmingCharacters(in: .whitespacesAndNewlines))")
            if attempt < max(1, retries) {
                Thread.sleep(forTimeInterval: 1.5)
            }
        }
        throw SimshotError.commandFailed("simctl screenshot failed on \(name):\n\(lastError)")
    }

    /// Shut the simulator down. Failures are ignored.
    public func shutdown() {
        _ = try? ProcessRunner.run(
            "/usr/bin/xcrun", ["simctl", "shutdown", udid],
            timeout: 30
        )
    }
}
