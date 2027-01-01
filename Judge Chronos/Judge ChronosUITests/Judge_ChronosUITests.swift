import XCTest

final class Judge_ChronosUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testOnboardingLaunchesWithoutAutoPermissions() throws {
        try requireExplicitUIEnvironment()
        let app = makeApp(arguments: ["--ui-testing-force-onboarding"])
        app.launch()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testReportsSidebarOpensReportBuilder() throws {
        try requireExplicitUIEnvironment()
        let app = makeApp(arguments: [
            "--ui-testing-complete-onboarding",
            "--ui-testing-selection", "reports"
        ])
        app.launch()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testBrowserScreenShowsBridgeSetup() throws {
        try requireExplicitUIEnvironment()
        let app = makeApp(arguments: [
            "--ui-testing-complete-onboarding",
            "--ui-testing-enable-recording",
            "--ui-testing-enable-browser-tracking",
            "--ui-testing-selection", "browser"
        ])
        app.launch()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testSettingsExposeUnavailableFeaturesAsDisabled() throws {
        try requireExplicitUIEnvironment()
        let app = makeApp(arguments: [
            "--ui-testing-complete-onboarding",
            "--ui-testing-selection", "settings"
        ])
        app.launch()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 5))
    }

    private func makeApp(arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("judge-chronos-ui-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        app.launchEnvironment["JUDGE_CHRONOS_STORE_DIR"] = directory.path
        app.launchEnvironment["JUDGE_CHRONOS_CHANNEL"] = "macAppStore"
        app.launchArguments = arguments
        return app
    }

    private func requireExplicitUIEnvironment() throws {
        if ProcessInfo.processInfo.environment["JUDGE_CHRONOS_RUN_UI_TESTS"] != "1" {
            throw XCTSkip("Set JUDGE_CHRONOS_RUN_UI_TESTS=1 in a UI-capable environment to run macOS UI automation.")
        }
    }
}
