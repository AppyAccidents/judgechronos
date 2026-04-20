import SwiftUI

@main
struct Judge_ChronosApp: App {
    @NSApplicationDelegateAdaptor(AppLifecycleDelegate.self) private var appDelegate
    @StateObject private var dataStore: LocalDataStore
    @StateObject private var viewModel: ActivityViewModel

    init() {
        let store = LocalDataStore.shared
        let arguments = Set(ProcessInfo.processInfo.arguments)
        _ = DonationService.shared
        // In SwiftUI App lifecycle, StateObject init is tricky if trying to inject self.
        // But here we just use the shared instance.
        _dataStore = StateObject(wrappedValue: store)
        _viewModel = StateObject(wrappedValue: ActivityViewModel(dataStore: store))

        if arguments.contains("--ui-testing-complete-onboarding") {
            store.updatePreferences { $0.hasCompletedOnboarding = true }
        }
        if arguments.contains("--ui-testing-enable-recording") {
            store.updatePreferences { prefs in
                prefs.hasConsentedToActivityRecording = true
                prefs.privateModeEnabled = false
            }
        }
        if arguments.contains("--ui-testing-enable-browser-tracking") {
            store.updatePreferences { $0.browserTrackingEnabled = true }
        }

        Task {
            if store.preferences.reviewReminderEnabled {
                await NotificationManager.scheduleDailyReview(time: Self.dateForTime(store.preferences.reviewReminderTime))
            }
            if store.preferences.goalNudgesEnabled {
                await NotificationManager.scheduleGoalNudge(time: Self.dateForTime(store.preferences.workDayEnd))
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(dataStore)
                .environmentObject(viewModel)
                .appThemeRoot()
                .toastOverlay()
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Judge Chronos") {
                    openAboutWindow()
                }
            }
            // Go menu — sidebar navigation shortcuts. Each item is bound to
            // ⌘<digit> so users can jump between screens without the mouse.
            CommandMenu("Go") {
                ForEach(SidebarItem.allCases) { item in
                    if let key = item.shortcutKey, let keyChar = key.first {
                        Button(item.label) {
                            NavigationCenter.shared.request(item.rawValue)
                        }
                        .keyboardShortcut(KeyEquivalent(keyChar), modifiers: .command)
                    }
                }
                Divider()
                Button("Quick Open…") {
                    NavigationCenter.shared.openPalette()
                }
                .keyboardShortcut("k", modifiers: .command)
            }
        }
        MenuBarExtra("Judge Chronos", systemImage: "hourglass") {
            MenuBarView()
                .environmentObject(dataStore)
                .environmentObject(viewModel)
                .appThemeRoot()
        }
    }
    
    private func openAboutWindow() {
        let aboutWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 300),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        aboutWindow.title = "About Judge Chronos"
        aboutWindow.center()
        aboutWindow.contentView = NSHostingView(rootView: AboutView().appThemeRoot())
        aboutWindow.makeKeyAndOrderFront(nil)
    }
}

final class AppLifecycleDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

private extension Judge_ChronosApp {
    static func dateForTime(_ value: String) -> Date {
        let parts = value.split(separator: ":")
        let hour = Int(parts.first ?? "9") ?? 9
        let minute = Int(parts.dropFirst().first ?? "0") ?? 0
        return Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
    }
}
