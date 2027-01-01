import AppKit
import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject private var dataStore: LocalDataStore
    @EnvironmentObject private var viewModel: ActivityViewModel
    @StateObject private var dataSource = MenuBarDataSource()
    @State private var now: Date = Date()

    private var todayEvents: [ActivityEvent] {
        let startOfDay = Calendar.current.startOfDay(for: now)
        return dataSource.events.filter { Calendar.current.isDate($0.startTime, inSameDayAs: startOfDay) }
    }

    private var topApps: [(String, TimeInterval)] {
        let grouped = Dictionary(grouping: todayEvents.filter { !$0.isIdle }) { $0.appDisplayName }
        return grouped.map { name, events in
            (name, events.reduce(0) { $0 + $1.duration })
        }
        .sorted { $0.1 > $1.1 }
        .prefix(3)
        .map { $0 }
    }

    private var topCategories: [(String, TimeInterval)] {
        let grouped = Dictionary(grouping: todayEvents.filter { !$0.isIdle }) { event in
            dataStore.categoryName(for: event.categoryId)
        }
        return grouped.map { name, events in
            (name, events.reduce(0) { $0 + $1.duration })
        }
        .sorted { $0.1 > $1.1 }
        .prefix(3)
        .map { $0 }
    }

    private var totalTracked: TimeInterval {
        todayEvents.filter { !$0.isIdle }.reduce(0) { $0 + $1.duration }
    }

    @State private var showFocusPicker = false
    @State private var selectedFocusCategory: UUID?
    @State private var timerProjectId: UUID?
    @State private var timerDescription = ""
    @State private var customFocusDuration: String = "30"
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header Stats
            HStack {
                VStack(alignment: .leading) {
                    Text("Today")
                        .font(.headline)
                    Text(Formatting.formatDuration(totalTracked))
                        .font(.title2)
                        .fontWeight(.bold)
                }
                Spacer()
                
                // Focus State
                if let session = dataStore.activeFocusSession() {
                    VStack(alignment: .trailing) {
                        Text("Focus Mode")
                            .font(.caption)
                            .foregroundColor(AppTheme.Colors.secondary)
                        Text(dataStore.categoryName(for: session.categoryId))
                            .font(.headline)
                        Button("Stop") {
                            let name = dataStore.categoryName(for: session.categoryId)
                            dataStore.endActiveFocusSession()
                            ToastCenter.shared.info("Focus session ended: \(name)")
                        }
                        .controlSize(.small)
                        .accessibilityLabel("Stop focus session")
                    }
                } else {
                    Button(action: { showFocusPicker.toggle() }) {
                        Label("Start Focus", systemImage: "target")
                    }
                    .controlSize(.small)
                    .popover(isPresented: $showFocusPicker) {
                        focusPicker
                    }
                }
            }
            
            Divider()
            
            // Current App
            if let current = dataSource.currentApp {
                HStack {
                    if let icon = dataSource.currentAppIcon {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 16, height: 16)
                    } else {
                        Image(systemName: "app")
                            .resizable()
                            .frame(width: 16, height: 16)
                    }
                    
                    Text(current)
                        .fontWeight(.medium)
                        .lineLimit(1)
                    
                    Spacer()
                    if let start = dataSource.currentAppStart {
                        Text(Formatting.formatDuration(now.timeIntervalSince(start)))
                            .font(.callout)
                            .monospacedDigit()
                    }
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 8)
                .background(AppTheme.Colors.subtleSurface)
                .cornerRadius(6)
            }

            // Manual Timer Section
            if !dataStore.activeTimers.isEmpty {
                Divider()
                ForEach(dataStore.activeTimers) { timer in
                    HStack {
                        Image(systemName: "timer")
                            .foregroundColor(.accentColor)
                        VStack(alignment: .leading) {
                            Text(timer.description ?? dataStore.projectName(for: timer.projectId))
                                .font(.caption)
                                .fontWeight(.medium)
                                .lineLimit(1)
                            Text(Formatting.formatDuration(timer.elapsed))
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Button("Stop") {
                            let label = timer.description ?? dataStore.projectName(for: timer.projectId)
                            ManualTimerService.shared.stopTimer(id: timer.id, dataStore: dataStore)
                            ToastCenter.shared.info("Stopped: \(label)")
                        }
                        .controlSize(.mini)
                        .accessibilityLabel("Stop timer \(timer.description ?? dataStore.projectName(for: timer.projectId))")
                    }
                }
            }

            // Quick timer start — stacked vertically so the 320→380 width isn't fighting
            // two text fields for space on systems with larger accessibility text.
            VStack(alignment: .leading, spacing: 6) {
                Picker("Project", selection: $timerProjectId) {
                    Text("Select project").tag(UUID?.none)
                    ForEach(dataStore.projects.filter { !$0.archived }) { p in
                        Text(p.name).tag(Optional(p.id))
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity)

                HStack(spacing: 6) {
                    TextField("What are you working on?", text: $timerDescription)
                        .textFieldStyle(.roundedBorder)

                    Button(action: { startQuickTimer() }) {
                        Label("Start", systemImage: "play.fill")
                            .labelStyle(.iconOnly)
                    }
                    .controlSize(.small)
                    .disabled(timerProjectId == nil && timerDescription.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityLabel("Start timer")
                }
            }

            // Favorites quick launch
            if !dataStore.favorites.isEmpty {
                Divider()
                Text("Quick Start")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                ForEach(dataStore.favorites.prefix(3)) { fav in
                    Button(action: {
                        _ = ManualTimerService.shared.startTimer(
                            dataStore: dataStore,
                            projectId: fav.projectId,
                            activityId: fav.activityId,
                            description: fav.description,
                            isBillable: fav.isBillable
                        )
                        let label = fav.description ?? dataStore.projectName(for: fav.projectId)
                        ToastCenter.shared.success("Timer started: \(label)")
                    }) {
                        HStack {
                            Image(systemName: "star.fill")
                                .font(.caption2)
                                .foregroundColor(.yellow)
                            Text(fav.description ?? dataStore.projectName(for: fav.projectId))
                                .font(.caption)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Start timer: \(fav.description ?? dataStore.projectName(for: fav.projectId))")
                }
            }

            Divider()

            if let error = dataSource.lastError {
                Text(error)
                    .font(.footnote)
                    .foregroundColor(AppTheme.Colors.statusWarning)
            }

            Text("Top Apps")
                .font(.subheadline)
                .foregroundColor(.secondary)
            
            VStack(spacing: 4) {
                ForEach(Array(topApps.enumerated()), id: \.offset) { _, item in
                    HStack {
                        Text(item.0)
                            .lineLimit(1)
                        Spacer()
                        Text(Formatting.formatDuration(item.1))
                            .foregroundColor(.secondary)
                    }
                }
            }
            
            Divider()
            
            HStack {
                Button("Refresh") {
                    dataSource.refresh(dataStore: dataStore)
                    viewModel.refresh()
                }
                .keyboardShortcut("r", modifiers: .command)
                
                Spacer()
                
                Button("Open Judge Chronos") {
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
        }
        .padding(12)
        .frame(width: 380)
        .onAppear {
            dataSource.refresh(dataStore: dataStore)
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { time in
            now = time
           // Only refresh full stats every minute or so, but update UI timer every second
           if Int(time.timeIntervalSince1970) % 60 == 0 {
               dataSource.refresh(dataStore: dataStore)
           }
        }
    }
    
    private var focusPicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Start Focus Session")
                .font(.headline)

            Picker("Category", selection: $selectedFocusCategory) {
                Text("Select category…").tag(UUID?.none)
                ForEach(dataStore.categories) { category in
                    Text(category.name).tag(category.id as UUID?)
                }
            }
            .labelsHidden()

            Text("Duration")
                .font(.caption2)
                .foregroundColor(.secondary)

            HStack(spacing: 6) {
                Button("25m") { startFocus(25) }
                Button("45m") { startFocus(45) }
                Button("60m") { startFocus(60) }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            HStack(spacing: 6) {
                TextField("Custom", text: $customFocusDuration)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 70)
                    .accessibilityLabel("Custom focus duration in minutes")
                Text("min")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Button("Start") { startCustomFocus() }
                    .disabled(customFocusMinutes == nil)
            }
        }
        .padding()
        .frame(width: 260)
    }

    private var customFocusMinutes: Int? {
        let trimmed = customFocusDuration.trimmingCharacters(in: .whitespaces)
        guard let minutes = Int(trimmed), minutes > 0, minutes <= 480 else { return nil }
        return minutes
    }

    private func startFocus(_ minutes: Int) {
        guard let savedId = selectedFocusCategory ?? dataStore.categories.first?.id else {
            ToastCenter.shared.warning("Create a category first to start a focus session.")
            return
        }
        dataStore.startFocusSession(durationMinutes: minutes, categoryId: savedId)
        showFocusPicker = false
        ToastCenter.shared.success("Focus session started (\(minutes) min)")
    }

    private func startCustomFocus() {
        guard let minutes = customFocusMinutes else { return }
        startFocus(minutes)
    }

    private func startQuickTimer() {
        _ = ManualTimerService.shared.startTimer(
            dataStore: dataStore,
            projectId: timerProjectId,
            description: timerDescription.isEmpty ? nil : timerDescription
        )
        let label = timerDescription.isEmpty
            ? dataStore.projectName(for: timerProjectId)
            : timerDescription
        timerDescription = ""
        ToastCenter.shared.success("Timer started: \(label)")
    }
}

#Preview {
    let store = LocalDataStore()
    MenuBarView()
        .environmentObject(store)
        .environmentObject(ActivityViewModel(dataStore: store))
}

@MainActor
final class MenuBarDataSource: ObservableObject {
    @Published var events: [ActivityEvent] = []
    @Published var currentApp: String?
    @Published var currentAppStart: Date?
    @Published var currentAppIcon: NSImage?
    @Published var lastError: String?
    
    private var workspaceObserver: NSObjectProtocol?

    init() {
        setupObserver()
        checkCurrentApp()
    }
    
    deinit {
        if let observer = workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }
    
    private func setupObserver() {
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.checkCurrentApp()
            }
        }
    }
    
    private func checkCurrentApp() {
        if let app = NSWorkspace.shared.frontmostApplication {
            if app.localizedName != currentApp {
                currentApp = app.localizedName
                currentAppStart = Date()
                currentAppIcon = app.icon
            }
        }
    }

    func refresh(dataStore: LocalDataStore) {
        checkCurrentApp()
        Task {
            guard dataStore.preferences.hasConsentedToActivityRecording else {
                await MainActor.run {
                    events = []
                    lastError = "Activity recording is disabled until you grant consent in Settings."
                }
                return
            }
            guard !dataStore.preferences.privateModeEnabled else {
                await MainActor.run {
                    events = []
                    lastError = "Private mode is enabled. Activity tracking is paused."
                }
                return
            }
            do {
                try await dataStore.performIncrementalImport()
                let startOfDay = Calendar.current.startOfDay(for: Date())
                let endOfDay = Calendar.current.date(byAdding: .day, value: 1, to: startOfDay) ?? startOfDay.addingTimeInterval(86_400)
                var raw = dataStore.events(from: startOfDay, to: endOfDay)
                if CalendarService.shared.hasAccess {
                    let calendarEvents = try CalendarService.shared.fetchEvents(
                        from: startOfDay,
                        to: endOfDay
                    )
                    let meetingsCategoryId = dataStore.addCategoryIfNeeded(name: "Meetings", color: AppTheme.Colors.secondary)
                    let meetingEvents = calendarEvents.map { event in
                        let title = event.title?.trimmingCharacters(in: .whitespacesAndNewlines)
                        let name = title?.isEmpty == false ? "Meeting — \(title!)" : "Meeting"
                        return ActivityEvent(
                            id: UUID(),
                            eventKey: ActivityEventKey.make(appName: name, startTime: event.startDate, endTime: event.endDate),
                            appName: name,
                            startTime: event.startDate,
                            endTime: event.endDate,
                            duration: event.endDate.timeIntervalSince(event.startDate),
                            categoryId: meetingsCategoryId,
                            isIdle: false,
                            source: .calendar
                        )
                    }
                    raw.append(contentsOf: meetingEvents)
                }
                let filtered = raw.filter { !dataStore.isExcluded(appName: $0.appName) }
                let categorized = dataStore.applyCategories(to: filtered)
                await MainActor.run {
                    events = categorized
                    if categorized.isEmpty, dataStore.rawEvents.isEmpty, dataStore.sessions.isEmpty {
                        lastError = dataStore.activityCapabilities.requiresFullDiskAccess
                            ? "No sessions imported yet. Press Refresh after granting Full Disk Access."
                            : "No sessions yet. Keep using your Mac and refresh."
                    } else {
                        lastError = nil
                    }
                }
            } catch KnowledgeCReaderError.databaseNotFound(let searchedPaths) {
                _ = searchedPaths
                await MainActor.run {
                    events = []
                    lastError = dataStore.activityCapabilities.requiresFullDiskAccess
                        ? "Setup required: grant Full Disk Access, relaunch Judge Chronos, then refresh."
                        : "Activity source unavailable."
                }
            } catch KnowledgeCReaderError.permissionDenied(let path) {
                _ = path
                await MainActor.run {
                    events = []
                    lastError = dataStore.activityCapabilities.requiresFullDiskAccess
                        ? "Full Disk Access required. Enable access in Privacy & Security, relaunch, then refresh."
                        : "Permission denied for activity source."
                }
            } catch {
                await MainActor.run {
                    events = []
                    lastError = "Unable to load activity data."
                }
            }
        }
    }
}
