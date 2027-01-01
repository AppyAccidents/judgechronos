import Foundation

@MainActor
final class CaptureLifecycleCoordinator: ObservableObject {
    static let shared = CaptureLifecycleCoordinator()

    private let accessibilityReader = AccessibilityReader.shared
    private let idleMonitor = IdleMonitor.shared
    private let browserHost = BrowserExtensionHost.shared
    private let callPromptManager = CallPromptManager.shared

    private init() {}

    func apply(dataStore: LocalDataStore) {
        if dataStore.isRealtimeCaptureEnabled, accessibilityReader.isTrusted {
            accessibilityReader.startPolling(dataStore: dataStore)
            idleMonitor.startMonitoring(dataStore: dataStore)
        } else {
            accessibilityReader.stopPolling()
            idleMonitor.stopMonitoring()
        }

        if dataStore.isRealtimeCaptureEnabled, dataStore.preferences.browserTrackingEnabled {
            browserHost.startListening(dataStore: dataStore)
        } else {
            browserHost.stopListening()
        }

        if dataStore.isRealtimeCaptureEnabled, dataStore.preferences.postCallPromptEnabled {
            CallDetector.shared.startMonitoring()
        } else {
            CallDetector.shared.stopMonitoring()
            callPromptManager.dismiss()
        }
    }

    func accessibilityTrustChanged(dataStore: LocalDataStore) {
        apply(dataStore: dataStore)
    }
}
