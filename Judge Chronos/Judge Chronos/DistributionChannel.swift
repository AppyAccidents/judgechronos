import Foundation

enum DistributionChannel: String {
    case direct
    case macAppStore = "mas"

    static var current: DistributionChannel {
        if let value = Bundle.main.object(forInfoDictionaryKey: "JCDistributionChannel") as? String,
           let channel = DistributionChannel(rawValue: value.lowercased()) {
            return channel
        }
        if let bundleId = Bundle.main.bundleIdentifier?.lowercased(),
           bundleId.contains("mas") {
            return .macAppStore
        }
        return .direct
    }

    var supportsKnowledgeCImport: Bool {
        self == .direct
    }

    var requiresFullDiskAccess: Bool {
        self == .direct
    }
}

struct ActivityCapabilities: Equatable {
    let supportsHistoricalImport: Bool
    let requiresFullDiskAccess: Bool
    let supportsBrowserTracking: Bool
    let supportsCallDetection: Bool
    let supportsWindowTitles: Bool

    var automaticTrackingDescription: String {
        if requiresFullDiskAccess {
            return "Historical macOS activity import with optional window titles, browser extensions, and meeting context."
        }
        return "Sandbox-safe foreground app, window title, browser extension, and meeting context tracking."
    }
}
