import XCTest

@testable import SimshotCore

final class ProcessRunnerTests: XCTestCase {
    func testSuccessfulRunCapturesOutput() throws {
        let result = try ProcessRunner.run("/bin/echo", ["hello simshot"], timeout: 10)
        XCTAssertEqual(result.status, 0)
        XCTAssertEqual(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines), "hello simshot")
    }

    func testNonZeroExit() throws {
        let result = try ProcessRunner.run("/bin/sh", ["-c", "echo boom >&2; exit 3"], timeout: 10)
        XCTAssertEqual(result.status, 3)
        XCTAssertTrue(result.stderr.contains("boom"))
    }

    func testTimeoutKillsProcess() {
        XCTAssertThrowsError(
            try ProcessRunner.run("/bin/sleep", ["30"], timeout: 1),
            "expected timeout"
        ) { error in
            guard case SimshotError.timeout = error else {
                return XCTFail("expected .timeout, got \(error)")
            }
        }
    }

    func testNonPositiveTimeoutIsRejected() {
        for timeout in [0.0, -1.0] {
            XCTAssertThrowsError(
                try ProcessRunner.run("/bin/echo", ["hi"], timeout: timeout),
                "expected invalid for timeout \(timeout)"
            ) { error in
                guard case SimshotError.invalid = error else {
                    return XCTFail("expected .invalid, got \(error)")
                }
            }
        }
    }

    func testNonFiniteTimeoutIsRejected() {
        for timeout in [Double.infinity, -Double.infinity, Double.nan] {
            XCTAssertThrowsError(
                try ProcessRunner.run("/bin/echo", ["hi"], timeout: timeout),
                "expected invalid for timeout \(timeout)"
            ) { error in
                guard case SimshotError.invalid = error else {
                    return XCTFail("expected .invalid, got \(error)")
                }
            }
        }
    }
}

final class SimulatorRuntimeTests: XCTestCase {
    func testRuntimeComponents() {
        XCTAssertEqual(
            Simulator.runtimeComponents(of: "com.apple.CoreSimulator.SimRuntime.iOS-26-4"),
            [26, 4]
        )
        XCTAssertEqual(
            Simulator.runtimeComponents(of: "com.apple.CoreSimulator.SimRuntime.iOS-27-2-iPhone19-4"),
            [27, 2]
        )
        XCTAssertEqual(
            Simulator.runtimeComponents(of: "com.apple.CoreSimulator.SimRuntime.watchOS-11-0"),
            [11, 0]
        )
        XCTAssertEqual(Simulator.runtimeComponents(of: "unknown"), [])
    }

    func testSlug() {
        let simulator = Simulator(name: "iPhone 17 Pro Max", udid: "ABCD-EF", runtimeComponents: [26, 4])
        XCTAssertEqual(simulator.slug, "iphone-17-pro-max")
        let pad = Simulator(name: "iPad Pro 13-inch (M5)", udid: "X", runtimeComponents: [26, 4])
        XCTAssertEqual(pad.slug, "ipad-pro-13-inch-m5")
        // Path separators and traversal-shaped names must never survive into a
        // slug, since it becomes an output directory component.
        let tricky = Simulator(name: "Evil/../../name", udid: "UDID-1", runtimeComponents: [26, 4])
        XCTAssertEqual(tricky.slug, "evil-name")
        let dotdot = Simulator(name: "..", udid: "UDID-2", runtimeComponents: [26, 4])
        XCTAssertEqual(dotdot.slug, "UDID-2")
        let slashOnly = Simulator(name: "/", udid: "UDID-3", runtimeComponents: [26, 4])
        XCTAssertEqual(slashOnly.slug, "UDID-3")
    }

    func testSlugCollapsesWhitespaceAndControlChars() {
        let tabby = Simulator(name: "Foo\tBar", udid: "UDID-4", runtimeComponents: [26, 4])
        XCTAssertEqual(tabby.slug, "foo-bar")
        let newline = Simulator(name: "Foo\nBar", udid: "UDID-5", runtimeComponents: [26, 4])
        XCTAssertEqual(newline.slug, "foo-bar")
    }
}
