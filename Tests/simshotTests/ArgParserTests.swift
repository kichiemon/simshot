import XCTest

@testable import SimshotCore

final class ArgParserTests: XCTestCase {
    // MARK: - Happy path

    func testParsesAllOptions() throws {
        let options = try ArgParser.parseShoot([
            "--project", "MyApp.xcodeproj",
            "--scheme", "MyApp",
            "--bundle-id", "com.example.myapp",
            "--devices", "iphone-17-pro-max,ipad-pro-13",
            "--langs", "ja,en",
            "--locales", "ja=ja_JP,en=en_US",
            "--scenes", "home,detail",
            "--wait", "8",
            "--timeout", "600",
            "--output", "shots",
            "--derived-data", "/tmp/derived",
            "--status-bar-time", "10:09",
            "--status-bar-battery", "80",
            "--resize",
            "--no-ui-testing",
            "--no-clean",
            "--keep-running",
            "--verbose",
        ])

        XCTAssertEqual(options.project, "MyApp.xcodeproj")
        XCTAssertNil(options.workspace)
        XCTAssertEqual(options.scheme, "MyApp")
        XCTAssertEqual(options.bundleID, "com.example.myapp")
        XCTAssertEqual(options.devices, ["iphone-17-pro-max", "ipad-pro-13"])
        XCTAssertEqual(options.languages, ["ja", "en"])
        XCTAssertEqual(options.localeOverrides, ["ja": "ja_JP", "en": "en_US"])
        XCTAssertEqual(options.scenes, ["home", "detail"])
        XCTAssertEqual(options.wait, 8)
        XCTAssertEqual(options.timeout, 600)
        XCTAssertEqual(options.outputDir, "shots")
        XCTAssertEqual(options.derivedData, "/tmp/derived")
        XCTAssertEqual(options.statusBarTime, "10:09")
        XCTAssertEqual(options.statusBarBattery, 80)
        XCTAssertTrue(options.resize)
        XCTAssertFalse(options.uiTesting)
        XCTAssertFalse(options.cleanInstall)
        XCTAssertFalse(options.shutdownAfter)
        XCTAssertTrue(options.verbose)
        XCTAssertEqual(options.shots.count, 2)
        XCTAssertEqual(options.shots[0].name, "home.png")
        XCTAssertEqual(options.shots[1].scene, "detail")
    }

    func testInlineEqualsSyntax() throws {
        let options = try ArgParser.parseShoot([
            "--project=MyApp.xcodeproj",
            "--scheme=MyApp",
            "--bundle-id=com.example.myapp",
            "--devices=iphone-17-pro-max",
            "--scenes=home",
        ])
        XCTAssertEqual(options.project, "MyApp.xcodeproj")
        XCTAssertEqual(options.bundleID, "com.example.myapp")
        XCTAssertEqual(options.devices, ["iphone-17-pro-max"])
    }

    func testTrimsWhitespaceFromScalarValues() throws {
        let options = try ArgParser.parseShoot([
            "--project", "  MyApp.xcodeproj  ",
            "--scheme", "  MyApp  ",
            "--bundle-id", "  com.example.myapp  ",
            "--devices", "  iphone-17-pro-max  ",
            "--scenes", "  home  ",
            "--output", "  shots  ",
        ])
        XCTAssertEqual(options.project, "MyApp.xcodeproj")
        XCTAssertEqual(options.scheme, "MyApp")
        XCTAssertEqual(options.bundleID, "com.example.myapp")
        XCTAssertEqual(options.devices, ["iphone-17-pro-max"])
        XCTAssertEqual(options.shots.map { $0.name }, ["home.png"])
        XCTAssertEqual(options.outputDir, "shots")
    }

    func testWhitespaceOnlyValueIsRejected() {
        XCTAssertThrowsError(
            try ArgParser.parseShoot([
                "--project", "   ",
                "--scheme", "MyApp",
                "--bundle-id", "com.example.myapp",
                "--devices", "iphone-17-pro-max",
                "--scenes", "home",
            ]))
    }

    func testWorkspaceAlternative() throws {
        let options = try ArgParser.parseShoot([
            "--workspace", "MyApp.xcworkspace",
            "--scheme", "MyApp",
            "--bundle-id", "com.example.myapp",
            "--devices", "ipad-pro-13",
            "--scenes", "home",
        ])
        XCTAssertEqual(options.workspace, "MyApp.xcworkspace")
        XCTAssertNil(options.project)
    }

    func testAppPathSkipsBuildRequirements() throws {
        let app = try makeTempApp(bundleID: "com.example.myapp")
        let options = try ArgParser.parseShoot([
            "--app-path", app.path,
            "--bundle-id", "com.example.myapp",
            "--devices", "iphone-17-pro-max",
            "--scenes", "home",
        ])
        XCTAssertEqual(options.appPath?.path, app.path)
        XCTAssertNil(options.scheme)
    }

    func testDefaultsFilled() throws {
        let options = try ArgParser.parseShoot([
            "--project", "MyApp.xcodeproj",
            "--scheme", "MyApp",
            "--bundle-id", "com.example.myapp",
            "--devices", "iphone-17-pro-max",
            "--scenes", "home,detail",
        ])
        XCTAssertEqual(options.languages, ["en"], "language defaults to en")
        XCTAssertEqual(options.shots.count, 2)
        XCTAssertEqual(options.shots[0].wait, 6)
        XCTAssertTrue(options.shots[0].uiTesting)
        XCTAssertEqual(options.outputDir, "appstore")
        XCTAssertEqual(options.timeout, 300)
        XCTAssertFalse(options.resize)
    }

    func testShotsFileTakesPrecedenceOverScenes() throws {
        let config = try writeTempShots(
            """
            { "shots": [
                { "name": "01_trace.png", "scene": "trace", "strokes": 2, "wait": 9, "uiTesting": false }
            ] }
            """)
        let options = try ArgParser.parseShoot([
            "--project", "MyApp.xcodeproj",
            "--scheme", "MyApp",
            "--bundle-id", "com.example.myapp",
            "--devices", "iphone-17-pro-max",
            "--scenes", "home",
            "--shots", config.path,
        ])
        XCTAssertEqual(options.shots.count, 1)
        XCTAssertEqual(options.shots[0].name, "01_trace.png")
        XCTAssertEqual(options.shots[0].strokes, 2)
        XCTAssertEqual(options.shots[0].wait, 9)
        XCTAssertFalse(options.shots[0].uiTesting)
    }

    func testCSVTrimsAndSkipsEmpty() {
        XCTAssertEqual(
            ArgParser.csv(" iphone-17-pro-max , ,ipad-pro-13 "),
            ["iphone-17-pro-max", "ipad-pro-13"]
        )
        XCTAssertEqual(ArgParser.csv(""), [])
    }

    // MARK: - Error cases

    func testUnknownOption() {
        assertUsage(
            [
                "--project", "MyApp.xcodeproj", "--scheme", "MyApp", "--bundle-id", "c", "--devices", "d",
                "--scenes", "home", "--bogus",
            ], contains: "--bogus")
    }

    func testMissingValueForFlag() {
        assertUsage(["--project", "MyApp.xcodeproj", "--scheme"], contains: "--scheme")
    }

    func testFlagConsumedAsValueIsRejected() {
        assertUsage(
            ["--project", "--scheme", "MyApp", "--bundle-id", "c", "--devices", "d", "--scenes", "home"],
            contains: "Missing value")
    }

    func testUnexpectedPositionalArgument() {
        assertUsage(["MyApp.xcodeproj"], contains: "positional")
    }

    func testMissingProjectWorkspaceAndAppPath() {
        assertUsage(
            ["--scheme", "MyApp", "--bundle-id", "c", "--devices", "d", "--scenes", "home"],
            contains: "--project")
    }

    func testMissingScheme() {
        assertUsage(
            ["--project", "MyApp.xcodeproj", "--bundle-id", "c", "--devices", "d", "--scenes", "home"],
            contains: "--scheme")
    }

    func testMissingBundleID() {
        assertUsage(
            ["--project", "MyApp.xcodeproj", "--scheme", "MyApp", "--devices", "d", "--scenes", "home"],
            contains: "--bundle-id")
    }

    func testMissingDevices() {
        assertUsage(
            ["--project", "MyApp.xcodeproj", "--scheme", "MyApp", "--bundle-id", "c", "--scenes", "home"],
            contains: "--devices")
    }

    func testMissingScenesAndShots() {
        assertUsage(
            ["--project", "MyApp.xcodeproj", "--scheme", "MyApp", "--bundle-id", "c", "--devices", "d"],
            contains: "--shots")
    }

    func testInvalidTimeout() {
        assertUsage(
            [
                "--project", "MyApp.xcodeproj", "--scheme", "MyApp", "--bundle-id", "c", "--devices", "d",
                "--scenes", "home", "--timeout", "abc",
            ],
            contains: "--timeout")
    }

    func testInvalidWait() {
        assertUsage(
            [
                "--project", "MyApp.xcodeproj", "--scheme", "MyApp", "--bundle-id", "c", "--devices", "d",
                "--scenes", "home", "--wait", "fast",
            ],
            contains: "--wait")
    }

    func testNonFiniteTimeoutRejected() {
        for value in ["inf", "infinity", "nan"] {
            assertUsage(
                [
                    "--project", "MyApp.xcodeproj", "--scheme", "MyApp", "--bundle-id", "c", "--devices", "d",
                    "--scenes", "home", "--timeout", value,
                ],
                contains: "finite")
        }
    }
    func testZeroTimeoutRejected() {
        assertUsage(
            [
                "--project", "MyApp.xcodeproj", "--scheme", "MyApp", "--bundle-id", "c", "--devices", "d",
                "--scenes", "home", "--timeout", "0",
            ],
            contains: "positive")
    }

    func testNegativeWaitRejected() {
        assertUsage(
            [
                "--project", "MyApp.xcodeproj", "--scheme", "MyApp", "--bundle-id", "c", "--devices", "d",
                "--scenes", "home", "--wait", "-1",
            ],
            contains: "--wait")
    }

    func testBatteryOutOfRangeRejected() {
        assertUsage(
            [
                "--project", "MyApp.xcodeproj", "--scheme", "MyApp", "--bundle-id", "c", "--devices", "d",
                "--scenes", "home", "--status-bar-battery", "101",
            ],
            contains: "between 0 and 100")
        assertUsage(
            [
                "--project", "MyApp.xcodeproj", "--scheme", "MyApp", "--bundle-id", "c", "--devices", "d",
                "--scenes", "home", "--status-bar-battery", "-5",
            ],
            contains: "between 0 and 100")
    }

    func testProjectAndWorkspaceMutuallyExclusive() {
        assertUsage(
            [
                "--project", "MyApp.xcodeproj", "--workspace", "MyApp.xcworkspace", "--scheme", "MyApp",
                "--bundle-id", "c", "--devices", "d", "--scenes", "home",
            ],
            contains: "mutually exclusive")
    }

    func testEmptyProjectRejected() {
        assertUsage(
            [
                "--project", "", "--scheme", "MyApp", "--bundle-id", "c", "--devices", "d",
                "--scenes", "home",
            ],
            contains: "--project")
    }

    func testEmptyOutputRejected() {
        assertUsage(
            [
                "--project", "MyApp.xcodeproj", "--scheme", "MyApp", "--bundle-id", "c", "--devices", "d",
                "--scenes", "home", "--output", "",
            ],
            contains: "--output")
    }

    func testEmptyAppPathRejected() {
        assertUsage(
            [
                "--app-path", "", "--bundle-id", "c", "--devices", "d", "--scenes", "home",
            ],
            contains: "--app-path")
    }

    func testBoundaryValuesAccepted() throws {
        // The extremes users may legitimately set: fractional timeout, zero
        // wait (instant capture), battery at either end of the scale.
        let options = try ArgParser.parseShoot([
            "--project", "MyApp.xcodeproj", "--scheme", "MyApp", "--bundle-id", "c", "--devices", "d",
            "--scenes", "home", "--timeout", "0.5", "--wait", "0", "--status-bar-battery", "0",
        ])
        XCTAssertEqual(options.timeout, 0.5)
        XCTAssertEqual(options.wait, 0)
        XCTAssertEqual(options.statusBarBattery, 0)
    }

    func testInvalidLocalesEntry() {
        assertUsage(
            [
                "--project", "MyApp.xcodeproj", "--scheme", "MyApp", "--bundle-id", "c", "--devices", "d",
                "--scenes", "home", "--locales", "ja",
            ],
            contains: "--locales")
    }

    func testLocalesRejectsControlCharsInKey() {
        assertUsage(
            [
                "--project", "MyApp.xcodeproj", "--scheme", "MyApp", "--bundle-id", "c", "--devices", "d",
                "--scenes", "home", "--locales", "ja\u{1F}=ja_JP",
            ],
            contains: "--locales")
    }

    func testLocalesRejectsPathLikeKey() {
        assertUsage(
            [
                "--project", "MyApp.xcodeproj", "--scheme", "MyApp", "--bundle-id", "c", "--devices", "d",
                "--scenes", "home", "--locales", "../x=ja_JP",
            ],
            contains: "--locales")
    }

    func testLocalesRejectsControlCharsInValue() {
        assertUsage(
            [
                "--project", "MyApp.xcodeproj", "--scheme", "MyApp", "--bundle-id", "c", "--devices", "d",
                "--scenes", "home", "--locales", "ja=ja\u{0001}_JP",
            ],
            contains: "--locales")
    }

    func testMissingShotsFile() {
        XCTAssertThrowsError(
            try ArgParser.parseShoot([
                "--project", "MyApp.xcodeproj",
                "--scheme", "MyApp",
                "--bundle-id", "com.example.myapp",
                "--devices", "iphone-17-pro-max",
                "--shots", "/nonexistent/shots.json",
            ])
        ) { error in
            guard case SimshotError.notFound(let message) = error else {
                return XCTFail("expected .notFound, got \(error)")
            }
            XCTAssertTrue(message.contains("shots"))
        }
    }

    func testMalformedShotsJSON() throws {
        let config = try writeTempShots("not json at all")
        XCTAssertThrowsError(
            try ArgParser.parseShoot([
                "--project", "MyApp.xcodeproj",
                "--scheme", "MyApp",
                "--bundle-id", "com.example.myapp",
                "--devices", "iphone-17-pro-max",
                "--shots", config.path,
            ])
        ) { error in
            guard case SimshotError.invalid(let message) = error else {
                return XCTFail("expected .invalid, got \(error)")
            }
            XCTAssertTrue(message.contains("shots config"))
        }
    }

    // MARK: - Shots config diagnostics

    func testShotsConfigMissingFieldNamesPathAndKey() throws {
        let config = try writeTempShots(
            """
            { "shots": [
                { "name": "01_home.png", "scene": "home" },
                { "name": "02_detail.png" }
            ] }
            """)
        let message = try invalidShotsMessage(config)
        XCTAssertTrue(message.contains("shots[1]"), message)
        XCTAssertTrue(message.contains("'scene'"), message)
    }

    func testShotsConfigWrongValueTypeNamesPath() throws {
        let config = try writeTempShots(
            """
            { "shots": [ { "name": "01_home.png", "scene": "home", "wait": "six" } ] }
            """)
        let message = try invalidShotsMessage(config)
        XCTAssertTrue(message.contains("shots[0].wait"), message)
    }

    func testShotsArrayFormMissingFieldNamesPath() throws {
        let config = try writeTempShots("[ { \"name\": \"01_home.png\" } ]")
        let message = try invalidShotsMessage(config)
        XCTAssertTrue(message.contains("shots[0]"), message)
        XCTAssertTrue(message.contains("'scene'"), message)
    }

    func testShotsConfigMissingTopLevelShotsArray() throws {
        let config = try writeTempShots("{ \"scenes\": [] }")
        let message = try invalidShotsMessage(config)
        XCTAssertTrue(message.contains("\"shots\""), message)
    }

    func testShotsConfigMessageIncludesFilePath() throws {
        let config = try writeTempShots("{ \"shots\": [ { \"scene\": \"home\" } ] }")
        let message = try invalidShotsMessage(config)
        XCTAssertTrue(message.contains(config.path), message)
    }

    func testShotsArrayFormParses() throws {
        let config = try writeTempShots("[ { \"name\": \"01_home.png\", \"scene\": \"home\", \"wait\": 9 } ]")
        let options = try ArgParser.parseShoot([
            "--project", "MyApp.xcodeproj",
            "--scheme", "MyApp",
            "--bundle-id", "com.example.myapp",
            "--devices", "iphone-17-pro-max",
            "--shots", config.path,
        ])
        XCTAssertEqual(options.shots.count, 1)
        XCTAssertEqual(options.shots[0].name, "01_home.png")
        XCTAssertEqual(options.shots[0].wait, 9)
    }

    func testDuplicateShotNamesRejected() throws {
        let config = try writeTempShots(
            """
            [
              { "name": "01_home.png", "scene": "home" },
              { "name": "02_detail.png", "scene": "detail" },
              { "name": "01_home.png", "scene": "settings" }
            ]
            """)
        assertUsage(
            [
                "--project", "MyApp.xcodeproj", "--scheme", "MyApp", "--bundle-id", "c",
                "--devices", "d", "--shots", config.path,
            ], contains: "Duplicate shot name: '01_home.png'")
    }

    func testDuplicateShotNamesRejectedCaseInsensitively() throws {
        let config = try writeTempShots(
            """
            [
              { "name": "01_Home.png", "scene": "home" },
              { "name": "01_home.png", "scene": "detail" }
            ]
            """)
        assertUsage(
            [
                "--project", "MyApp.xcodeproj", "--scheme", "MyApp", "--bundle-id", "c",
                "--devices", "d", "--shots", config.path,
            ], contains: "Duplicate shot name")
    }

    func testDuplicateScenesRejected() {
        assertUsage(
            [
                "--project", "MyApp.xcodeproj", "--scheme", "MyApp", "--bundle-id", "c",
                "--devices", "d", "--scenes", "home,detail,home",
            ], contains: "Duplicate shot name")
    }

    func testDuplicateLangsRejected() {
        assertUsage(
            [
                "--project", "MyApp.xcodeproj", "--scheme", "MyApp", "--bundle-id", "c",
                "--devices", "d", "--scenes", "home", "--langs", "ja,en,JA",
            ], contains: "Duplicate --langs entry 'JA'")
    }

    private func invalidShotsMessage(_ config: URL, file: StaticString = #filePath, line: UInt = #line) throws
        -> String
    {
        var captured: String?
        XCTAssertThrowsError(
            try ArgParser.parseShoot([
                "--project", "MyApp.xcodeproj",
                "--scheme", "MyApp",
                "--bundle-id", "com.example.myapp",
                "--devices", "iphone-17-pro-max",
                "--shots", config.path,
            ]), file: file, line: line
        ) { error in
            guard case SimshotError.invalid(let message) = error else {
                return XCTFail("expected .invalid, got \(error)", file: file, line: line)
            }
            captured = message
        }
        return try XCTUnwrap(captured, file: file, line: line)
    }

    private func assertUsage(
        _ args: [String],
        contains needle: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertThrowsError(try ArgParser.parseShoot(args), file: file, line: line) { error in
            guard case SimshotError.usage(let message) = error else {
                return XCTFail("expected .usage, got \(error)", file: file, line: line)
            }
            XCTAssertTrue(
                message.contains(needle), "message should mention '\(needle)': \(message)", file: file,
                line: line)
        }
    }

    private func writeTempShots(_ content: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("simshot-args-\(UUID().uuidString).json")
        try content.write(to: url, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    // MARK: - Bundle ID auto-detection from --app-path

    private func makeTempApp(bundleID: String?) throws -> URL {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("simshot-app-\(UUID().uuidString)")
        let app = base.appendingPathComponent("MyApp.app")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        if let bundleID {
            let plist = """
                <?xml version="1.0" encoding="UTF-8"?>
                <plist version="1.0"><dict><key>CFBundleIdentifier</key><string>\(bundleID)</string></dict></plist>
                """
            try plist.write(to: app.appendingPathComponent("Info.plist"), atomically: true, encoding: .utf8)
        }
        addTeardownBlock { try? FileManager.default.removeItem(at: base) }
        return app
    }

    func testAppPathAutoDetectsBundleID() throws {
        let app = try makeTempApp(bundleID: "com.example.detected")
        let options = try ArgParser.parseShoot([
            "--app-path", app.path,
            "--devices", "iphone-17-pro-max",
            "--scenes", "home",
        ])
        XCTAssertEqual(options.bundleID, "com.example.detected")
    }

    func testAppPathWithoutPlistStillRequiresBundleID() {
        let app: URL
        do { app = try makeTempApp(bundleID: nil) } catch {
            XCTFail()
            return
        }
        XCTAssertThrowsError(
            try ArgParser.parseShoot([
                "--app-path", app.path,
                "--devices", "iphone-17-pro-max",
                "--scenes", "home",
            ])
        ) { error in
            guard case SimshotError.usage = error else {
                return XCTFail("expected usage, got \(error)")
            }
        }
    }

    func testAppPathNonexistentIsRejected() {
        XCTAssertThrowsError(
            try ArgParser.parseShoot([
                "--app-path", "/tmp/does-not-exist-\\(UUID().uuidString).app",
                "--bundle-id", "com.example.myapp",
                "--devices", "iphone-17-pro-max",
                "--scenes", "home",
            ])
        ) { error in
            guard case SimshotError.usage = error else {
                return XCTFail("expected usage, got \\(error)")
            }
        }
    }

    func testAppPathNonAppBundleIsRejected() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("simshot-notapp-\\(UUID().uuidString)")
        let dir = base.appendingPathComponent("NotAnApp")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: base) }
        XCTAssertThrowsError(
            try ArgParser.parseShoot([
                "--app-path", dir.path,
                "--bundle-id", "com.example.myapp",
                "--devices", "iphone-17-pro-max",
                "--scenes", "home",
            ])
        ) { error in
            guard case SimshotError.usage = error else {
                return XCTFail("expected usage, got \\(error)")
            }
        }
    }
    func testAppPathMissingInfoPlistIsRejected() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("simshot-noplist-\\(UUID().uuidString)")
        let app = base.appendingPathComponent("MyApp.app")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: base) }
        XCTAssertThrowsError(
            try ArgParser.parseShoot([
                "--app-path", app.path,
                "--bundle-id", "com.example.myapp",
                "--devices", "iphone-17-pro-max",
                "--scenes", "home",
            ])
        ) { error in
            guard case SimshotError.usage = error else {
                return XCTFail("expected usage, got \\(error)")
            }
        }
    }
    func testExplicitBundleIDWinsOverAutoDetection() throws {
        let app = try makeTempApp(bundleID: "com.example.detected")
        let options = try ArgParser.parseShoot([
            "--app-path", app.path,
            "--bundle-id", "com.example.explicit",
            "--devices", "iphone-17-pro-max",
            "--scenes", "home",
        ])
        XCTAssertEqual(options.bundleID, "com.example.explicit")
    }

    // MARK: - parseVerify

    func testParseVerifyDefaults() throws {
        let options = try ArgParser.parseVerify([])
        XCTAssertEqual(options.root, "appstore")
        XCTAssertTrue(options.devices.isEmpty)
        XCTAssertTrue(options.languages.isEmpty)
        XCTAssertFalse(options.json)
    }

    func testParseVerifyPositionalRootAndFlags() throws {
        let options = try ArgParser.parseVerify([
            "/tmp/out", "--devices", "iphone-17-pro-max,ipad-pro-13",
            "--langs", "ja,en", "--json",
        ])
        XCTAssertEqual(options.root, "/tmp/out")
        XCTAssertEqual(options.devices, ["iphone-17-pro-max", "ipad-pro-13"])
        XCTAssertEqual(options.languages, ["ja", "en"])
        XCTAssertTrue(options.json)
    }

    func testParseVerifyTrimsValues() throws {
        let options = try ArgParser.parseVerify([
            "  /tmp/out  ", "--devices", "  a  ,  b  ", "--langs", "  ja  ,  en  ",
        ])
        XCTAssertEqual(options.root, "/tmp/out")
        XCTAssertEqual(options.devices, ["a", "b"])
        XCTAssertEqual(options.languages, ["ja", "en"])
    }

    func testParseVerifyDedupesRepeatedDevicesAndLangs() throws {
        let options = try ArgParser.parseVerify([
            "--devices", "iphone-17-pro-max,iphone-17-pro-max,ipad-pro-13",
            "--langs", "ja,en,JA",
        ])
        XCTAssertEqual(options.devices, ["iphone-17-pro-max", "ipad-pro-13"])
        XCTAssertEqual(options.languages, ["ja", "en"])
    }

    func testParseVerifyInlineEquals() throws {
        let options = try ArgParser.parseVerify(["--devices=iphone-17-pro-max", "--json"])
        XCTAssertEqual(options.devices, ["iphone-17-pro-max"])
        XCTAssertTrue(options.json)
    }

    func testParseVerifyRejectsEmptyRoot() {
        XCTAssertThrowsError(try ArgParser.parseVerify(["   "])) { error in
            guard case SimshotError.usage = error else {
                return XCTFail("expected usage, got \(error)")
            }
        }
    }

    func testParseVerifyRejectsPathLikeDevice() {
        XCTAssertThrowsError(try ArgParser.parseVerify(["--devices", "a/b"])) { error in
            guard case SimshotError.usage = error else {
                return XCTFail("expected usage, got \(error)")
            }
        }
    }

    func testParseVerifyMissingValue() {
        XCTAssertThrowsError(try ArgParser.parseVerify(["--devices"])) { error in
            guard case SimshotError.usage = error else {
                return XCTFail("expected usage, got \(error)")
            }
        }
    }

    func testParseVerifyUnknownFlag() {
        XCTAssertThrowsError(try ArgParser.parseVerify(["--bogus"])) { error in
            guard case SimshotError.usage = error else {
                return XCTFail("expected usage, got \(error)")
            }
        }
    }

    func testParseVerifyRejectsMultiplePositionals() {
        XCTAssertThrowsError(try ArgParser.parseVerify(["first", "second"])) { error in
            guard case SimshotError.usage = error else {
                return XCTFail("expected usage, got \\(error)")
            }
        }
    }

    // MARK: - parseInit

    func testParseInitDefaults() throws {
        let options = try ArgParser.parseInit([])
        XCTAssertFalse(options.yes)
        XCTAssertEqual(options.output, "simshot.yml")
    }

    func testParseInitYesAndOutput() throws {
        let options = try ArgParser.parseInit(["--yes", "--output", "  out.yml  "])
        XCTAssertTrue(options.yes)
        XCTAssertEqual(options.output, "out.yml")
    }

    func testParseInitShortFlags() throws {
        let options = try ArgParser.parseInit(["-y", "--output=out.yml"])
        XCTAssertTrue(options.yes)
        XCTAssertEqual(options.output, "out.yml")
    }

    func testParseInitRejectsEmptyOutput() {
        XCTAssertThrowsError(try ArgParser.parseInit(["--output", "   "])) { error in
            guard case SimshotError.usage = error else {
                return XCTFail("expected usage, got \(error)")
            }
        }
    }

    func testParseInitRejectsUnknownFlag() {
        XCTAssertThrowsError(try ArgParser.parseInit(["--bogus"])) { error in
            guard case SimshotError.usage = error else {
                return XCTFail("expected usage, got \(error)")
            }
        }
    }

    func testParseInitRejectsPositional() {
        XCTAssertThrowsError(try ArgParser.parseInit(["foo"])) { error in
            guard case SimshotError.usage = error else {
                return XCTFail("expected usage, got \(error)")
            }
        }
    }
}
