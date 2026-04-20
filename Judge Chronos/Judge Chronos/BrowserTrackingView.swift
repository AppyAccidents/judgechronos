import AppKit
import SwiftUI

enum BrowserExtensionAssets {
    private static let fallbackGuideURL = URL(string: "https://github.com/AppyAccidents/judgechronos/tree/main/extensions")!

    private static var repoCandidates: [URL] {
        [
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true),
            Bundle.main.bundleURL.deletingLastPathComponent(),
            Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent(),
            Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        ]
    }

    static func guideURL() -> URL {
        localURL(relativePath: "extensions/README.md") ?? fallbackGuideURL
    }

    static func chromeURL() -> URL {
        localURL(relativePath: "extensions/chrome") ?? fallbackGuideURL
    }

    static func safariURL() -> URL {
        localURL(relativePath: "extensions/safari") ?? fallbackGuideURL
    }

    private static func localURL(relativePath: String) -> URL? {
        for candidate in repoCandidates {
            let url = candidate.appendingPathComponent(relativePath)
            if FileManager.default.fileExists(atPath: url.path) {
                return url
            }
        }
        return nil
    }
}

struct BrowserTrackingView: View {
    @EnvironmentObject private var dataStore: LocalDataStore
    @StateObject private var browserHost = BrowserExtensionHost.shared
    @State private var showSetupSheet = false

    private var captureBlockedReason: String? {
        if !dataStore.preferences.hasConsentedToActivityRecording {
            return "Browser tracking is paused until activity recording consent is enabled."
        }
        if dataStore.preferences.privateModeEnabled {
            return "Browser tracking is paused while Private Mode is enabled."
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "globe")
                    .font(.title2)
                Text("Browser Tracking")
                    .font(.title2)
                    .accessibilityIdentifier("browser-screen-title")
                Spacer()
                Toggle("Enabled", isOn: Binding(
                    get: { dataStore.preferences.browserTrackingEnabled },
                    set: { newValue in
                        dataStore.updatePreferences { $0.browserTrackingEnabled = newValue }
                    }
                ))
                .toggleStyle(.switch)
                .disabled(captureBlockedReason != nil)
            }

            BrowserStatusCard(blockedReason: captureBlockedReason)
            BrowserBridgeCard(showSetup: $showSetupSheet)

            if browserHost.activeSessions.isEmpty && browserHost.recentSessions.isEmpty {
                EmptyBrowserHistoryCard(showSetup: $showSetupSheet)
            }

            if !browserHost.activeSessions.isEmpty {
                ActiveSessionsSection(sessions: browserHost.activeSessions)
            }

            if !browserHost.recentSessions.isEmpty {
                RecentHistorySection(sessions: browserHost.recentSessions)
            }

            Spacer()
        }
        .padding()
        .accessibilityIdentifier("browser-screen")
        .sheet(isPresented: $showSetupSheet) {
            BrowserSetupSheet()
        }
        .onAppear {
            browserHost.configure(dataStore: dataStore)
        }
    }
}

struct BrowserStatusCard: View {
    @StateObject private var browserHost = BrowserExtensionHost.shared
    let blockedReason: String?

    /// Threshold after which we call the bridge "stale". When the bridge is
    /// listening but no event has arrived in this window, we assume the
    /// extension has disconnected or stopped posting and surface a warning —
    /// otherwise the user just sees "Listening" forever while broken.
    private static let staleThreshold: TimeInterval = 15 * 60

    private var isStale: Bool {
        guard blockedReason == nil, browserHost.isListening else { return false }
        guard let lastMessage = browserHost.lastMessageAt else { return false }
        return Date().timeIntervalSince(lastMessage) > Self.staleThreshold
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(statusText, systemImage: statusIcon)
                .font(.headline)
                .foregroundColor(statusTint)
            Text(statusDetail)
                .font(.subheadline)
                .foregroundColor(.secondary)
            if let blockedReason {
                Text(blockedReason)
                    .font(.caption)
                    .foregroundColor(.orange)
            } else if isStale, let lastMessage = browserHost.lastMessageAt {
                Label("No browser events for \(Self.relativeDescription(from: lastMessage)). The extension may have disconnected — open your browser and visit a site, or re-check the bridge token.", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundColor(.orange)
            } else if let lastMessage = browserHost.lastMessageAt {
                Text("Last browser event: \(lastMessage.formatted(date: .omitted, time: .standard))")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(8)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Browser bridge status: \(statusText)")
    }

    private var statusText: String {
        if let blockedReason { return blockedReason }
        if isStale { return "Bridge idle — check extension" }
        return browserHost.serverStatus
    }

    private var statusDetail: String {
        "Website visits are received over a loopback bridge and stored as normal timeline sessions. Reports, invoices, and rules use the same persisted browser entries as app activity."
    }

    private var statusIcon: String {
        if blockedReason != nil { return "pause.circle" }
        if isStale { return "exclamationmark.triangle.fill" }
        return browserHost.isListening ? "dot.radiowaves.left.and.right" : "bolt.horizontal.circle"
    }

    private var statusTint: Color {
        if blockedReason != nil { return .orange }
        if isStale { return .orange }
        return browserHost.isListening ? .green : .secondary
    }

    private static func relativeDescription(from date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

struct BrowserBridgeCard: View {
    @StateObject private var browserHost = BrowserExtensionHost.shared
    @Binding var showSetup: Bool
    @State private var didCopyToken = false
    @State private var revealToken = false

    /// Masks a token so it doesn't leak in screenshots / screen-shares. Keeps
    /// the first four and last four characters visible for a quick sanity
    /// check ("does it match the extension?") without disclosing the secret.
    private static func mask(_ token: String) -> String {
        guard token.count > 12 else { return String(repeating: "•", count: max(token.count, 8)) }
        let start = token.prefix(4)
        let end = token.suffix(4)
        let middleCount = max(8, token.count - 8)
        return "\(start)\(String(repeating: "•", count: middleCount))\(end)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Bridge Setup", systemImage: "lock.shield")
                    .font(.headline)
                    .accessibilityIdentifier("browser-bridge-setup")
                Spacer()
                Button("Open Setup Guide") {
                    NSWorkspace.shared.open(BrowserExtensionAssets.guideURL())
                }
            }

            Text("Extensions must connect to `127.0.0.1:8765` and include the current bridge token. This keeps browser activity local to your Mac and prevents unrelated pages from posting fake sessions.")
                .font(.subheadline)
                .foregroundColor(.secondary)

            VStack(alignment: .leading, spacing: 6) {
                Text("Current bridge token")
                    .font(.caption)
                    .foregroundColor(.secondary)
                HStack {
                    Group {
                        if revealToken {
                            Text(browserHost.connectionToken)
                                .textSelection(.enabled)
                        } else {
                            Text(Self.mask(browserHost.connectionToken))
                        }
                    }
                    .font(.system(.body, design: .monospaced))
                    .accessibilityLabel("Bridge token, \(revealToken ? "revealed" : "masked")")
                    Spacer()
                    Button(action: { revealToken.toggle() }) {
                        Image(systemName: revealToken ? "eye.slash" : "eye")
                    }
                    .buttonStyle(.plain)
                    .help(revealToken ? "Hide token" : "Reveal token")
                    .accessibilityLabel(revealToken ? "Hide token" : "Reveal token")

                    Button(didCopyToken ? "Copied" : "Copy Token") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(browserHost.connectionToken, forType: .string)
                        didCopyToken = true
                        ToastCenter.shared.success("Bridge token copied to clipboard")
                    }
                }
            }

            HStack {
                Button("Open Chrome Extension Folder") {
                    let url = BrowserExtensionAssets.chromeURL()
                    if url.isFileURL {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    } else {
                        NSWorkspace.shared.open(url)
                    }
                }
                Button("Open Safari Extension Files") {
                    let url = BrowserExtensionAssets.safariURL()
                    if url.isFileURL {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    } else {
                        NSWorkspace.shared.open(url)
                    }
                }
                Spacer()
                Button("Setup Help") {
                    showSetup = true
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(8)
        .accessibilityIdentifier("browser-bridge-card")
        .onChange(of: browserHost.connectionToken) { _, _ in
            didCopyToken = false
        }
    }
}

struct EmptyBrowserHistoryCard: View {
    @Binding var showSetup: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "puzzlepiece.extension")
                    .font(.title3)
                    .foregroundColor(.accentColor)
                Text("No Browser Activity Yet")
                    .font(.headline)
            }

            Text("Load the Chrome extension from the repository or enable the bundled Safari extension in Safari Settings > Extensions. Completed visits will appear here and in the Timeline after the first recorded page session.")
                .font(.subheadline)
                .foregroundColor(.secondary)

            Button("View Setup Steps") {
                showSetup = true
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(8)
    }
}

struct ActiveSessionsSection: View {
    let sessions: [BrowserSession]

    private var activeOnly: [BrowserSession] {
        sessions.filter(\.isActive)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Active Now")
                .font(.headline)

            if activeOnly.isEmpty {
                Text("No active browser sessions")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            } else {
                ForEach(activeOnly) { session in
                    ActiveSessionRow(session: session)
                }
            }
        }
    }
}

struct ActiveSessionRow: View {
    let session: BrowserSession
    @State private var currentTime = Date()
    @State private var timer: Timer?

    private var duration: TimeInterval {
        currentTime.timeIntervalSince(session.startTime)
    }

    var body: some View {
        HStack {
            Image(systemName: browserIcon(for: session.browser))
                .foregroundColor(.accentColor)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(session.domain)
                    .font(.system(size: 13, weight: .medium))
                Text(session.title)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Text(formatDuration(duration))
                .font(.system(size: 13, weight: .medium))
                .monospacedDigit()

            Circle()
                .fill(Color.green)
                .frame(width: 8, height: 8)
        }
        .padding(.vertical, 4)
        .onAppear {
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                currentTime = Date()
            }
        }
        .onDisappear {
            timer?.invalidate()
            timer = nil
        }
    }

    private func browserIcon(for browser: String) -> String {
        switch browser.lowercased() {
        case "safari":
            return "safari"
        default:
            return "globe"
        }
    }

    private func formatDuration(_ duration: TimeInterval) -> String {
        let hours = Int(duration) / 3600
        let minutes = (Int(duration) % 3600) / 60
        let seconds = Int(duration) % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}

struct RecentHistorySection: View {
    let sessions: [BrowserSession]

    private var completedSessions: [BrowserSession] {
        sessions
            .filter { !$0.isActive && $0.endTime != nil }
            .sorted { ($0.endTime ?? Date.distantPast) > ($1.endTime ?? Date.distantPast) }
            .prefix(20)
            .map { $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Recent History")
                .font(.headline)

            ForEach(completedSessions) { session in
                HistoryRow(session: session)
            }
        }
    }
}

struct HistoryRow: View {
    let session: BrowserSession

    var body: some View {
        HStack(alignment: .top) {
            Image(systemName: "globe")
                .foregroundColor(.secondary)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(session.domain)
                    .font(.system(size: 12, weight: .medium))
                Text(session.title)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(2)
                if let endTime = session.endTime {
                    Text("\(formatTime(session.startTime)) - \(formatTime(endTime))")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
            }

            Spacer()

            if let endTime = session.endTime {
                Text(formatDuration(endTime.timeIntervalSince(session.startTime)))
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 2)
        .opacity(0.8)
    }

    private func formatTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    private func formatDuration(_ duration: TimeInterval) -> String {
        let minutes = Int(duration) / 60
        if minutes < 1 {
            return "<1m"
        }
        return "\(minutes)m"
    }
}

struct BrowserSetupSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab = 0

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Text("Set Up Browser Tracking")
                    .font(.title2)
                Spacer()
                Button("Done") { dismiss() }
            }

            Picker("Browser", selection: $selectedTab) {
                Text("Chrome").tag(0)
                Text("Safari").tag(1)
            }
            .pickerStyle(.segmented)

            if selectedTab == 0 {
                ChromeInstructions()
            } else {
                SafariInstructions()
            }

            Spacer()
        }
        .padding()
        .frame(width: 560, height: 440)
    }
}

struct ChromeInstructions: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            InstructionStep(number: 1, text: "Open Judge Chronos > Browser and copy the current bridge token.")
            InstructionStep(number: 2, text: "Open Chrome and go to chrome://extensions/.")
            InstructionStep(number: 3, text: "Enable Developer Mode, click Load unpacked, and select the open-source `extensions/chrome` folder.")
            InstructionStep(number: 4, text: "Open the extension popup, paste the bridge token, and save it.")
            InstructionStep(number: 5, text: "Visit a few pages and confirm they appear in Browser and Timeline.")

            Divider()

            Text("Chrome is shipped as an open-source developer install in this release. It is not bundled with the app or distributed through the Chrome Web Store yet.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }
}

struct SafariInstructions: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            InstructionStep(number: 1, text: "Open Judge Chronos > Browser and copy the current bridge token.")
            InstructionStep(number: 2, text: "Open Safari Settings > Extensions and enable the bundled Judge Chronos Safari extension.")
            InstructionStep(number: 3, text: "Open the Safari extension popup, paste the bridge token, and save it.")
            InstructionStep(number: 4, text: "Visit a few pages and confirm Browser activity is being recorded locally.")

            Divider()

            Text("Both Judge Chronos builds bundle the Safari extension inside the app, so Safari tracking can be enabled without packaging extra files.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }
}

struct InstructionStep: View {
    let number: Int
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 24, height: 24)
                Text("\(number)")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white)
            }

            Text(text)
                .font(.system(size: 13))
                .fixedSize(horizontal: false, vertical: true)

            Spacer()
        }
    }
}

#Preview {
    BrowserTrackingView()
        .environmentObject(LocalDataStore.shared)
        .frame(width: 700, height: 540)
}
