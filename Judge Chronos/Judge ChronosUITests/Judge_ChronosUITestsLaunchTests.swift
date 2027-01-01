//
//  Judge_ChronosUITestsLaunchTests.swift
//  Judge ChronosUITests
//
//  Created by Berker Ceylan on 17.07.2025.
//

import XCTest

final class Judge_ChronosUITestsLaunchTests: XCTestCase {

    override class var runsForEachTargetApplicationUIConfiguration: Bool {
        true
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLaunch() throws {
        if ProcessInfo.processInfo.environment["JUDGE_CHRONOS_RUN_UI_TESTS"] != "1" {
            throw XCTSkip("Set JUDGE_CHRONOS_RUN_UI_TESTS=1 in a UI-capable environment to run macOS UI automation.")
        }
        let app = XCUIApplication()
        // Isolated storage: never launch against the user's real data.
        app.launchArguments = ["--ui-testing"]
        app.launch()

        // Insert steps here to perform after app launch but before taking a screenshot,
        // such as logging into a test account or navigating somewhere in the app

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Launch Screen"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
