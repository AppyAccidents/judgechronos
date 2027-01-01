import Foundation

/// Test-only launch behaviour. `resolve` returns nil outside Debug builds, so
/// Release ignores every `--ui-testing-*` argument and test environment value.
///
/// A test launch (UI test, or the app hosting unit tests) always gets a fresh
/// store inside the app's own temporary directory. The caller cannot choose the
/// location, so the launch flags can never reach the user's real data.
struct UITestingConfiguration: Equatable {
    let storeFileURL: URL
    let channelOverride: String?
    let completesOnboarding: Bool
    let forcesOnboarding: Bool
    let enablesRecording: Bool
    let enablesBrowserTracking: Bool
    let selection: String?

    static let current = resolve(
        arguments: ProcessInfo.processInfo.arguments,
        environment: ProcessInfo.processInfo.environment
    )

    static func resolve(
        arguments: [String],
        environment: [String: String],
        temporaryDirectory: URL = FileManager.default.temporaryDirectory
    ) -> UITestingConfiguration? {
        #if DEBUG
        let isUITest = arguments.contains { $0.hasPrefix("--ui-testing") }
        let isHostingTests = environment["XCTestConfigurationFilePath"] != nil
        guard isUITest || isHostingTests else { return nil }
        let storeFileURL = temporaryDirectory
            .appendingPathComponent("judge-chronos-testing-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("local_data.json")
        let selection = arguments.firstIndex(of: "--ui-testing-selection")
            .flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        return UITestingConfiguration(
            storeFileURL: storeFileURL,
            channelOverride: environment["JUDGE_CHRONOS_CHANNEL"],
            completesOnboarding: arguments.contains("--ui-testing-complete-onboarding"),
            forcesOnboarding: arguments.contains("--ui-testing-force-onboarding"),
            enablesRecording: arguments.contains("--ui-testing-enable-recording"),
            enablesBrowserTracking: arguments.contains("--ui-testing-enable-browser-tracking"),
            selection: selection
        )
        #else
        return nil
        #endif
    }
}
