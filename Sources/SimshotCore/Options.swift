import Foundation

/// All options accepted by `simshot shoot`, as parsed from CLI arguments.
public struct ShootOptions {
    public var project: String?
    public var workspace: String?
    public var scheme: String?
    public var appPath: URL?
    public var bundleID = ""
    public var devices: [String] = []
    public var languages: [String] = []
    public var localeOverrides: [String: String] = [:]
    public var scenes: [String] = []
    public var shots: [Shot] = []
    public var outputDir = "appstore"
    public var derivedData = FileManager.default
        .homeDirectoryForCurrentUser
        .appendingPathComponent(".simshot/DerivedData")
        .path
    public var timeout: TimeInterval = 300
    public var wait = 6
    public var resize = false
    public var uiTesting = true
    public var cleanInstall = true
    public var shutdownAfter = true
    public var verbose = false
    public var statusBarTime = "9:41"
    public var statusBarBattery = 100

    public init() {}
}

/// Options for `simshot verify`.
public struct VerifyOptions {
    public var root = "appstore"
    public var devices: [String] = []
    public var languages: [String] = []
    public var json = false

    public init() {}
}

/// Options for `simshot init`.
public struct InitOptions {
    public var yes = false
    public var output = "simshot.yml"

    public init() {}
}

/// Command-line argument parsing for `simshot shoot`.
public enum ArgParser {
    /// Parse raw CLI arguments into a validated `ShootOptions`.
    ///
    /// Throws `SimshotError.usage` for unknown flags, missing values, or
    /// missing required options.
    public static func parseShoot(_ args: [String]) throws -> ShootOptions {
        var options = ShootOptions()
        var index = 0

        func takeValue(for flag: String, inline: String?, _ index: inout Int) throws -> String {
            let rawValue: String
            if let inline {
                rawValue = inline
            } else {
                guard index + 1 < args.count else {
                    throw SimshotError.usage("Missing value for \(flag)")
                }
                guard !ArgParser.isFlagToken(args[index + 1]) else {
                    throw SimshotError.usage("Missing value for \(flag)")
                }
                index += 1
                rawValue = args[index]
            }
            // Trim surrounding whitespace so `--project " MyApp.xcodeproj "` and
            // whitespace-only values are handled consistently (the latter are
            // rejected by `validate` as empty).
            return rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        while index < args.count {
            let raw = args[index]
            guard raw.hasPrefix("--") || raw.hasPrefix("-"), !raw.isEmpty else {
                throw SimshotError.usage("Unexpected positional argument '\(raw)'")
            }
            var flag = raw
            var inline: String?
            if let equals = raw.firstIndex(of: "=") {
                flag = String(raw[raw.startIndex..<equals])
                inline = String(raw[raw.index(after: equals)...])
            }

            switch flag {
            case "--project":
                options.project = try takeValue(for: flag, inline: inline, &index)
            case "--workspace":
                options.workspace = try takeValue(for: flag, inline: inline, &index)
            case "--scheme":
                options.scheme = try takeValue(for: flag, inline: inline, &index)
            case "--app-path":
                let appPathValue = try takeValue(for: flag, inline: inline, &index)
                guard !appPathValue.isEmpty else {
                    throw SimshotError.usage("--app-path must not be empty.")
                }
                let appPathURL = URL(fileURLWithPath: appPathValue)
                var isDirectory: ObjCBool = false
                guard FileManager.default.fileExists(atPath: appPathURL.path, isDirectory: &isDirectory),
                    isDirectory.boolValue
                else {
                    throw SimshotError.usage(
                        "--app-path must point to an existing .app bundle (got '\(appPathValue)').")
                }
                guard appPathURL.pathExtension.lowercased() == "app" else {
                    throw SimshotError.usage(
                        "--app-path must point to an .app bundle (got '\(appPathValue)').")
                }
                let infoPlist = appPathURL.appendingPathComponent("Info.plist")
                var infoIsDirectory: ObjCBool = false
                guard FileManager.default.fileExists(atPath: infoPlist.path, isDirectory: &infoIsDirectory),
                    !infoIsDirectory.boolValue
                else {
                    throw SimshotError.usage(
                        "--app-path must point to an .app bundle with an Info.plist (got '\(appPathValue)').")
                }
                options.appPath = appPathURL
            case "--bundle-id":
                options.bundleID = try takeValue(for: flag, inline: inline, &index)
            case "--devices":
                options.devices = csv(try takeValue(for: flag, inline: inline, &index))
            case "--langs":
                options.languages = csv(try takeValue(for: flag, inline: inline, &index))
            case "--locales":
                options.localeOverrides = try parseLocales(try takeValue(for: flag, inline: inline, &index))
            case "--scenes":
                options.scenes = csv(try takeValue(for: flag, inline: inline, &index))
            case "--shots":
                options.shots = try loadShots(try takeValue(for: flag, inline: inline, &index))
            case "--output":
                options.outputDir = try takeValue(for: flag, inline: inline, &index)
            case "--derived-data":
                options.derivedData = try takeValue(for: flag, inline: inline, &index)
            case "--timeout":
                guard let value = TimeInterval(try takeValue(for: flag, inline: inline, &index)) else {
                    throw SimshotError.usage("--timeout must be a number of seconds")
                }
                options.timeout = value
            case "--wait":
                guard let value = Int(try takeValue(for: flag, inline: inline, &index)) else {
                    throw SimshotError.usage("--wait must be an integer number of seconds")
                }
                options.wait = value
            case "--status-bar-time":
                options.statusBarTime = try takeValue(for: flag, inline: inline, &index)
            case "--status-bar-battery":
                guard let value = Int(try takeValue(for: flag, inline: inline, &index)) else {
                    throw SimshotError.usage("--status-bar-battery must be an integer")
                }
                options.statusBarBattery = value
            case "--resize":
                options.resize = true
            case "--no-ui-testing":
                options.uiTesting = false
            case "--no-clean":
                options.cleanInstall = false
            case "--keep-running":
                options.shutdownAfter = false
            case "--verbose", "-v":
                options.verbose = true
            default:
                throw SimshotError.usage("Unknown option '\(raw)'. Run `simshot shoot --help`.")
            }
            index += 1
        }

        try validate(&options)
        return options
    }

    /// Parse raw CLI arguments into a validated `VerifyOptions`.
    ///
    /// Throws `SimshotError.usage` for unknown flags, missing values, or empty
    /// values. String values are trimmed, consistent with `parseShoot`.
    public static func parseVerify(_ args: [String]) throws -> VerifyOptions {
        var options = VerifyOptions()
        var index = 0

        func takeValue(for flag: String, inline: String?, _ index: inout Int) throws -> String {
            let rawValue: String
            if let inline {
                rawValue = inline
            } else {
                guard index + 1 < args.count else {
                    throw SimshotError.usage("Missing value for \(flag)")
                }
                guard !ArgParser.isFlagToken(args[index + 1]) else {
                    throw SimshotError.usage("Missing value for \(flag)")
                }
                index += 1
                rawValue = args[index]
            }
            return rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var rootSet = false
        while index < args.count {
            let raw = args[index]
            if raw.hasPrefix("--") || raw.hasPrefix("-") {
                var flag = raw
                var inline: String?
                if let equals = raw.firstIndex(of: "=") {
                    flag = String(raw[raw.startIndex..<equals])
                    inline = String(raw[raw.index(after: equals)...])
                }
                switch flag {
                case "--devices":
                    options.devices = csv(try takeValue(for: flag, inline: inline, &index))
                case "--langs":
                    options.languages = csv(try takeValue(for: flag, inline: inline, &index))
                case "--json":
                    options.json = true
                default:
                    throw SimshotError.usage("Unknown option '\(raw)'. Run `simshot verify --help`.")
                }
            } else {
                guard !rootSet else {
                    throw SimshotError.usage("Unexpected positional argument '\(raw)'")
                }
                rootSet = true
                options.root = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            index += 1
        }

        // Trimmed above; reject empties / path-like entries for device & lang
        // tokens, consistent with `parseShoot`.
        guard !options.root.isEmpty else {
            throw SimshotError.usage("Output directory must not be empty.")
        }
        guard !options.root.containsControlCharacter else {
            throw SimshotError.usage("Output directory must not contain control characters.")
        }
        for device in options.devices {
            let isPath =
                device.contains("/") || device.contains("\\") || device == "." || device == ".."
                || device.containsControlCharacter
            guard !isPath else {
                throw SimshotError.usage("--devices entries must be single names, not paths (got '\(device)').")
            }
        }
        for language in options.languages {
            let isPath =
                language.contains("/") || language.contains("\\") || language == "." || language == ".."
                || language.containsControlCharacter
            guard !isPath else {
                throw SimshotError.usage(
                    "--langs entries must be single language codes, not paths (got '\(language)').")
            }
        }
        // Same device/language repeated would otherwise be walked twice, so the
        // report lists the folder twice and counts its files twice.
        options.devices = dedupe(options.devices)
        options.languages = dedupe(options.languages)
        return options
    }

    /// Drop repeated tokens (case-insensitively) while keeping first-seen order.
    static func dedupe(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0.lowercased()).inserted }
    }

    /// Parse raw CLI arguments into a validated `InitOptions`.
    ///
    /// Throws `SimshotError.usage` for unknown flags, missing values, or empty
    /// values. String values are trimmed, consistent with `parseShoot`.
    public static func parseInit(_ args: [String]) throws -> InitOptions {
        var options = InitOptions()
        var index = 0

        func takeValue(for flag: String, inline: String?, _ index: inout Int) throws -> String {
            let rawValue: String
            if let inline {
                rawValue = inline
            } else {
                guard index + 1 < args.count else {
                    throw SimshotError.usage("Missing value for \(flag)")
                }
                guard !ArgParser.isFlagToken(args[index + 1]) else {
                    throw SimshotError.usage("Missing value for \(flag)")
                }
                index += 1
                rawValue = args[index]
            }
            return rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        while index < args.count {
            let raw = args[index]
            var flag = raw
            var inline: String?
            if let equals = raw.firstIndex(of: "=") {
                flag = String(raw[raw.startIndex..<equals])
                inline = String(raw[raw.index(after: equals)...])
            }
            switch flag {
            case "--yes", "-y":
                options.yes = true
            case "--output":
                options.output = try takeValue(for: flag, inline: inline, &index)
            case "--help", "-h":
                throw SimshotError.usage("help")
            default:
                if raw.hasPrefix("--") || raw.hasPrefix("-") {
                    throw SimshotError.usage("Unknown option '\(raw)'. Run `simshot init --help`.")
                } else {
                    throw SimshotError.usage("Unexpected positional argument '\(raw)'")
                }
            }
            index += 1
        }

        guard !options.output.isEmpty else {
            throw SimshotError.usage("--output must not be empty.")
        }
        guard !options.output.containsControlCharacter else {
            throw SimshotError.usage("--output must not contain control characters.")
        }
        return options
    }

    /// Fill defaults and reject incomplete or nonsensical option sets.
    static func validate(_ options: inout ShootOptions) throws {
        // Range checks happen here, at parse time, not downstream. A `--timeout 0`
        // otherwise parses fine and ProcessRunner kills xcodebuild instantly with
        // a misleading "timed out" error; a bad battery value only fails after a
        // full build and simulator boot, where simctl rejects it.
        // Empty/contradictory inputs are rejected here too, so a mis-typed flag
        // fails before any build or simulator is touched.
        if let project = options.project, project.isEmpty {
            throw SimshotError.usage("--project must not be empty.")
        }
        if let project = options.project, project.containsControlCharacter {
            throw SimshotError.usage("--project must not contain control characters.")
        }
        if let workspace = options.workspace, workspace.isEmpty {
            throw SimshotError.usage("--workspace must not be empty.")
        }
        if let workspace = options.workspace, workspace.containsControlCharacter {
            throw SimshotError.usage("--workspace must not contain control characters.")
        }
        if options.project != nil && options.workspace != nil {
            throw SimshotError.usage("--project and --workspace are mutually exclusive.")
        }
        guard !options.outputDir.isEmpty else {
            throw SimshotError.usage("--output must not be empty.")
        }
        guard !options.outputDir.containsControlCharacter else {
            throw SimshotError.usage("--output must not contain control characters.")
        }
        guard !options.derivedData.isEmpty else {
            throw SimshotError.usage("--derived-data must not be empty.")
        }
        guard !options.derivedData.containsControlCharacter else {
            throw SimshotError.usage("--derived-data must not contain control characters.")
        }
        guard !options.statusBarTime.isEmpty else {
            throw SimshotError.usage("--status-bar-time must not be empty.")
        }
        guard !options.statusBarTime.containsControlCharacter else {
            throw SimshotError.usage("--status-bar-time must not contain control characters.")
        }
        guard options.timeout.isFinite && options.timeout > 0 else {
            throw SimshotError.usage(
                "--timeout must be a finite positive number of seconds (got \(options.timeout)).")
        }
        guard options.wait >= 0 else {
            throw SimshotError.usage("--wait must not be negative (got \(options.wait)).")
        }
        guard (0...100).contains(options.statusBarBattery) else {
            throw SimshotError.usage(
                "--status-bar-battery must be between 0 and 100 (got \(options.statusBarBattery)).")
        }
        if options.appPath == nil {
            guard options.project != nil || options.workspace != nil else {
                throw SimshotError.usage("Either --project/--workspace or --app-path is required.")
            }
            guard let scheme = options.scheme, !scheme.isEmpty else {
                throw SimshotError.usage("--scheme is required.")
            }
            guard !scheme.containsControlCharacter else {
                throw SimshotError.usage("--scheme must not contain control characters.")
            }
        }
        if options.bundleID.isEmpty {
            if let appPath = options.appPath,
                let detected = XcodeBuild.bundleIdentifier(at: appPath)
            {
                options.bundleID = detected
            } else {
                throw SimshotError.usage(
                    "--bundle-id is required (or pass --app-path pointing at an .app with a readable Info.plist).")
            }
        }
        guard !options.bundleID.containsControlCharacter else {
            throw SimshotError.usage("--bundle-id must not contain control characters.")
        }
        guard !options.devices.isEmpty else {
            throw SimshotError.usage("--devices is required (e.g. iphone-17-pro-max,ipad-pro-13).")
        }
        if options.languages.isEmpty {
            options.languages = ["en"]
        }
        if options.shots.isEmpty {
            guard !options.scenes.isEmpty else {
                throw SimshotError.usage("Provide --shots <config.json> or --scenes home,trace,...")
            }
            for scene in options.scenes {
                guard
                    !scene.contains("/") && !scene.contains("\\") && scene != "." && scene != ".."
                        && !scene.containsControlCharacter
                else {
                    throw SimshotError.usage("--scenes entries must be single names, not paths (got '\(scene)').")
                }
            }
            options.shots = options.scenes.map {
                Shot(name: "\($0).png", scene: $0, wait: options.wait, uiTesting: options.uiTesting)
            }
        }

        // Two shots with the same name write the same output file: the second
        // capture silently overwrites the first and `verify` sees fewer
        // screenshots than the config lists. macOS volumes are case-insensitive
        // by default, so compare folded names.
        var seenShotNames: [String: String] = [:]
        for shot in options.shots {
            let key = shot.name.lowercased()
            if let first = seenShotNames[key] {
                throw SimshotError.usage(
                    "Duplicate shot name: '\(shot.name)' and '\(first)' would write the same file. "
                        + "Give each shot a unique name.")
            }
            seenShotNames[key] = shot.name
        }

        // Languages and device tokens become path components (device tokens are
        // also used as directory names), so reject anything that could escape the
        // output tree or collapse to "."/"..".
        var seenLanguages = Set<String>()
        for language in options.languages {
            let languageIsPath =
                language.contains("/") || language.contains("\\") || language == "." || language == ".."
                || language.containsControlCharacter
            guard !languageIsPath else {
                throw SimshotError.usage(
                    "--langs entries must be single language codes, not paths (got '\(language)').")
            }
            guard seenLanguages.insert(language.lowercased()).inserted else {
                throw SimshotError.usage("Duplicate --langs entry '\(language)'.")
            }
        }
        for device in options.devices {
            let deviceIsPath =
                device.contains("/") || device.contains("\\") || device == "." || device == ".."
                || device.containsControlCharacter
            guard !deviceIsPath else {
                throw SimshotError.usage(
                    "--devices entries must be single names or UDIDs, not paths (got '\(device)').")
            }
        }
    }

    /// Split a comma-separated value into trimmed, non-empty tokens.
    public static func csv(_ value: String) -> [String] {
        value.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// Returns `true` when `token` looks like a CLI flag rather than a value.
    ///
    /// Used by `takeValue` to detect a value position that was actually
    /// occupied by another flag (e.g. `--project --scheme ...`), which means
    /// the user omitted the value. A leading dash followed by a digit (such as
    /// `-5`) is treated as a (possibly negative) value so that range checks
    /// can produce their own, more specific error message.
    static func isFlagToken(_ token: String) -> Bool {
        if token.hasPrefix("--") {
            return true
        }
        guard token.count >= 2, token.hasPrefix("-") else {
            return false
        }
        let second = token[token.index(after: token.startIndex)]
        return second.isLetter
    }

    /// Parse `lang=locale,lang=locale` overrides.
    static func parseLocales(_ value: String) throws -> [String: String] {
        var result: [String: String] = [:]
        for pair in csv(value) {
            let parts = pair.split(separator: "=", omittingEmptySubsequences: false)
            guard parts.count == 2 else {
                throw SimshotError.usage("Invalid --locales entry '\(pair)' (expected lang=locale)")
            }
            let key = String(parts[0]).trimmingCharacters(in: .whitespacesAndNewlines)
            let val = String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !val.isEmpty else {
                throw SimshotError.usage("Invalid --locales entry '\(pair)' (expected lang=locale)")
            }
            // Language codes and locales become launch arguments and (for the
            // key) path components, so reject control characters and any path
            // traversal token, consistent with the other CLI tokens.
            let keyIsUnsafe =
                key.containsControlCharacter
                || key.contains("/") || key.contains("\\") || key == "." || key == ".."
            guard !keyIsUnsafe else {
                throw SimshotError.usage(
                    "Invalid --locales entry '\(pair)': language code must be a single name, "
                        + "not a path or control characters")
            }
            guard !val.containsControlCharacter else {
                throw SimshotError.usage(
                    "Invalid --locales entry '\(pair)': locale must not contain control characters")
            }
            result[key] = val
        }
        return result
    }

    /// Load and decode a shots config file (array or `{ "shots": [...] }`).
    static func loadShots(_ path: String) throws -> [Shot] {
        let url = URL(fileURLWithPath: path)
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw SimshotError.notFound("Cannot read shots config: \(path)")
        }
        let decoder = JSONDecoder()
        // Pick the form from the top-level JSON shape instead of guessing, so a
        // failure inside a `{ "shots": [...] }` file names the path the user
        // actually wrote (`shots[1].scene`, not `[1].scene`).
        let isObject = (try? JSONSerialization.jsonObject(with: data)) is [String: Any]
        do {
            if isObject {
                return try decoder.decode(ShotsFile.self, from: data).shots
            }
            return try decoder.decode([Shot].self, from: data)
        } catch let error as DecodingError {
            throw SimshotError.invalid("Invalid shots config \(path): \(describe(error))")
        } catch {
            throw SimshotError.invalid("Invalid shots config \(path): \(error.localizedDescription)")
        }
    }

    /// Explain a `DecodingError` in one line, naming the JSON path of the
    /// offending value: "shots[1] is missing required key 'scene'".
    static func describe(_ error: DecodingError) -> String {
        // Render a coding path as `shots[1].wait`, dropping the `shots` key so
        // the array form and the `{ "shots": [...] }` form read the same.
        func render(_ codingPath: [CodingKey]) -> String {
            var path = ""
            for key in codingPath where key.stringValue != "shots" {
                if let index = key.intValue {
                    path += "[\(index)]"
                } else {
                    path += path.isEmpty ? key.stringValue : ".\(key.stringValue)"
                }
            }
            if path.isEmpty { return "shots" }
            return path.hasPrefix("[") ? "shots\(path)" : "shots.\(path)"
        }

        switch error {
        case .keyNotFound(_, let context) where context.codingPath.isEmpty:
            return "missing the required top-level \"shots\" array"
        case .keyNotFound(let key, let context):
            return "\(render(context.codingPath)) is missing required key '\(key.stringValue)'"
        case .typeMismatch(_, let context):
            return "\(render(context.codingPath)) has the wrong type (\(context.debugDescription))"
        case .valueNotFound(_, let context):
            return "\(render(context.codingPath)) must not be null (\(context.debugDescription))"
        case .dataCorrupted(let context):
            let path = render(context.codingPath)
            return path.isEmpty ? context.debugDescription : "\(path): \(context.debugDescription)"
        @unknown default:
            return error.localizedDescription
        }
    }
}
