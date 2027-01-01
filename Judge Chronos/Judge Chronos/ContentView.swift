import AppKit
import Charts
import Foundation
import SwiftUI
import UniformTypeIdentifiers

enum SidebarItem: String, CaseIterable, Identifiable {
    case dashboard
    case timeline
    case browser
    case projects
    case clients
    case calendar
    case favorites
    case rules
    case reports
    case invoices
    case settings

    var id: SidebarItem { self }

    var label: String {
        switch self {
        case .dashboard: return "Dashboard"
        case .timeline: return "Timeline"
        case .browser: return "Browser"
        case .projects: return "Projects"
        case .clients: return "Clients"
        case .calendar: return "Calendar"
        case .favorites: return "Favorites"
        case .rules: return "Rules"
        case .reports: return "Reports"
        case .invoices: return "Invoices"
        case .settings: return "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .dashboard: return "square.grid.2x2"
        case .timeline: return "clock"
        case .browser: return "globe"
        case .projects: return "folder"
        case .clients: return "person.2"
        case .calendar: return "calendar"
        case .favorites: return "star"
        case .rules: return "line.3.horizontal.decrease.circle"
        case .reports: return "chart.bar"
        case .invoices: return "doc.text"
        case .settings: return "gearshape"
        }
    }

    /// Keyboard shortcut key (digit 1–9, 0) for the navigation item. Settings
    /// intentionally has no shortcut — it's not part of daily flow and using ⌘,
    /// (the standard preferences shortcut) would require a larger refactor.
    var shortcutKey: String? {
        switch self {
        case .dashboard:  return "1"
        case .timeline:   return "2"
        case .browser:    return "3"
        case .calendar:   return "4"
        case .projects:   return "5"
        case .clients:    return "6"
        case .favorites:  return "7"
        case .rules:      return "8"
        case .reports:    return "9"
        case .invoices:   return "0"
        case .settings:   return nil
        }
    }

    /// Groups sidebar items into semantically related sections so the 11-item
    /// flat list reads as a navigable hierarchy instead of an undifferentiated wall.
    enum Section: String, CaseIterable, Identifiable {
        case tracking = "Tracking"
        case organize = "Organize"
        case output = "Output"
        case system = "System"

        var id: String { rawValue }

        var items: [SidebarItem] {
            switch self {
            case .tracking: return [.dashboard, .timeline, .browser, .calendar]
            case .organize: return [.projects, .clients, .favorites, .rules]
            case .output:   return [.reports, .invoices]
            case .system:   return [.settings]
            }
        }
    }
}

struct ActivityGroupKey: Hashable {
    let appName: String
    let windowTitle: String?

    var displayName: String {
        if let windowTitle, !windowTitle.isEmpty {
            return "\(appName) — \(windowTitle)"
        }
        return appName
    }
}

struct ContentView: View {
    @State private var selection: SidebarItem? = .timeline
    @EnvironmentObject private var dataStore: LocalDataStore
    @StateObject private var navigationCenter = NavigationCenter.shared
    @StateObject private var accessibilityReader = AccessibilityReader.shared
    @StateObject private var captureCoordinator = CaptureLifecycleCoordinator.shared
    @StateObject private var callPromptManager = CallPromptManager.shared
    @State private var showingOnboardingFlow: Bool = false

    private var uiTestingSelectionOverride: SidebarItem? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "--ui-testing-selection"),
              arguments.indices.contains(index + 1) else {
            return nil
        }
        return SidebarItem(rawValue: arguments[index + 1])
    }

    private var shouldForceOnboardingForUITests: Bool {
        ProcessInfo.processInfo.arguments.contains("--ui-testing-force-onboarding")
    }

    var body: some View {
        NavigationSplitView {
            sidebarContent
                .navigationTitle("Judge Chronos")
        } detail: {
            detailView(for: selection ?? .dashboard)
        }
        .frame(minWidth: 980, minHeight: 640)
        .background(AppTheme.Colors.background.ignoresSafeArea())
        .animation(.default, value: selection)
        .sheet(isPresented: $showingOnboardingFlow) {
            OnboardingFlowView(isPresented: $showingOnboardingFlow)
                .environmentObject(dataStore)
        }
        .sheet(isPresented: Binding(
            get: { callPromptManager.showingPrompt && callPromptManager.currentCall != nil },
            set: { isPresented in
                if !isPresented {
                    callPromptManager.dismiss()
                }
            }
        )) {
            if let call = callPromptManager.currentCall {
                PostCallPrompt(call: call)
                    .environmentObject(dataStore)
            }
        }
        .onAppear {
            selection = uiTestingSelectionOverride ?? .timeline
            if shouldForceOnboardingForUITests || !dataStore.preferences.hasCompletedOnboarding {
                showingOnboardingFlow = true
            }
            accessibilityReader.checkPermissions()
            captureCoordinator.apply(dataStore: dataStore)
            // Start polling Full Disk Access so we can warn the user if they
            // revoke it in System Settings after launch.
            PermissionMonitor.shared.start(
                store: dataStore,
                requiresFullDiskAccess: { [weak dataStore] in
                    dataStore?.activityCapabilities.requiresFullDiskAccess ?? false
                }
            )
        }
        .onChange(of: dataStore.preferences.browserTrackingEnabled) { _, _ in captureCoordinator.apply(dataStore: dataStore) }
        .onChange(of: dataStore.preferences.postCallPromptEnabled) { _, _ in captureCoordinator.apply(dataStore: dataStore) }
        .onChange(of: dataStore.preferences.hasConsentedToActivityRecording) { _, _ in captureCoordinator.apply(dataStore: dataStore) }
        .onChange(of: dataStore.preferences.privateModeEnabled) { _, _ in captureCoordinator.apply(dataStore: dataStore) }
        .onChange(of: accessibilityReader.isTrusted) { _, _ in
            captureCoordinator.accessibilityTrustChanged(dataStore: dataStore)
        }
        // React to ⌘<digit> and ⌘K commands published by NavigationCenter.
        .onChange(of: navigationCenter.navigationTick) { _, _ in
            if let raw = navigationCenter.pendingItemRaw,
               let item = SidebarItem(rawValue: raw) {
                selection = item
            }
        }
        .sheet(isPresented: $navigationCenter.showCommandPalette) {
            CommandPaletteView(
                isPresented: $navigationCenter.showCommandPalette,
                onNavigate: { item in
                    selection = item
                    navigationCenter.showCommandPalette = false
                }
            )
            .environmentObject(dataStore)
        }
    }

    @ViewBuilder
    private var sidebarContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.m) {
                ForEach(SidebarItem.Section.allCases) { section in
                    sidebarSection(section)
                }
                Spacer(minLength: 0)
            }
            .padding(AppTheme.Spacing.s)
        }
    }

    @ViewBuilder
    private func sidebarSection(_ section: SidebarItem.Section) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
            Text(section.rawValue.uppercased())
                .font(.caption2)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)
                .padding(.horizontal, AppTheme.Spacing.m)
                .padding(.top, AppTheme.Spacing.xs)
                .accessibilityAddTraits(.isHeader)

            ForEach(section.items) { item in
                sidebarButton(item)
            }
        }
    }

    @ViewBuilder
    private func sidebarButton(_ item: SidebarItem) -> some View {
        let shortcutKey = item.shortcutKey
        Button(action: { selection = item }) {
            HStack {
                Label(item.label, systemImage: item.systemImage)
                Spacer()
                if let shortcutKey {
                    Text("\u{2318}\(shortcutKey)")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
            .padding(.horizontal, AppTheme.Spacing.m)
            .background(selection == item ? Color.accentColor.opacity(AppTheme.Opacity.subtle) : Color.clear)
            .cornerRadius(AppTheme.Radius.s + 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.label)
        .accessibilityAddTraits(selection == item ? [.isButton, .isSelected] : .isButton)
        .help(shortcutKey.map { "\(item.label) (\u{2318}\($0))" } ?? item.label)
    }

    @ViewBuilder
    private func detailView(for item: SidebarItem) -> some View {
        switch item {
        case .dashboard:
            ProductivityDashboard()
        case .timeline:
            TimelineView()
        case .browser:
            BrowserTrackingView()
        case .projects:
            ProjectHierarchyView()
        case .clients:
            ClientManagementView()
        case .calendar:
            CalendarView()
        case .favorites:
            FavoritesView()
        case .rules:
            RulesView()
        case .reports:
            ReportBuilderView()
        case .invoices:
            InvoiceManagementView()
        case .settings:
            SettingsView()
        }
    }
}

struct TimelineView: View {
    @EnvironmentObject private var viewModel: ActivityViewModel
    @EnvironmentObject private var dataStore: LocalDataStore
    @StateObject private var accessibilityReader = AccessibilityReader.shared
    @State private var searchText: String = ""
    @State private var showingDailyReview: Bool = false
    @State private var showingFocusSession: Bool = false

    // Multi-select state. Stored as event keys (stable IDs) so the selection
    // survives a list refresh. `selectionMode == false` hides the checkboxes
    // to keep the default view uncluttered.
    @State private var selectionMode: Bool = false
    @State private var selectedEventKeys: Set<String> = []
    @State private var bulkCategoryId: UUID?

    // UndoManager from the environment so ⌘Z reverts the most recent bulk
    // category reassignment. We capture prior state before mutating so the
    // undo closure can restore it exactly.
    @Environment(\.undoManager) private var undoManager

    private var filteredEvents: [ActivityEvent] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return viewModel.events }
        let query = trimmed.lowercased()
        return viewModel.events.filter { event in
            let categoryName = dataStore.categoryName(for: event.categoryId).lowercased()
            let app = event.appName.lowercased()
            let title = event.windowTitle?.lowercased() ?? ""
            return app.contains(query) || categoryName.contains(query) || title.contains(query)
        }
    }

    private var groupedByDay: [(Date, [ActivityEvent])] {
        let grouped = Dictionary(grouping: filteredEvents) { event in
            Calendar.current.startOfDay(for: event.startTime)
        }
        return grouped.map { (key: $0.key, value: $0.value.sorted { $0.startTime < $1.startTime }) }
            .sorted { $0.0 < $1.0 }
    }

    private func groupedByTask(_ events: [ActivityEvent]) -> [(ActivityGroupKey, [ActivityEvent])] {
        let grouped = Dictionary(grouping: events) { event in
            ActivityGroupKey(appName: event.appDisplayName, windowTitle: event.windowTitle)
        }
        return grouped.map { (key: $0.key, value: $0.value) }
            .sorted { lhs, rhs in
                let lhsStart = lhs.value.first?.startTime ?? .distantPast
                let rhsStart = rhs.value.first?.startTime ?? .distantPast
                return lhsStart < rhsStart
            }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            StatusHeaderView()

            if !dataStore.preferences.hasConsentedToActivityRecording {
                RecordingConsentBanner()
            }

            if dataStore.preferences.privateModeEnabled {
                PrivateModeBannerView()
            }

            if !dataStore.activityCapabilities.requiresFullDiskAccess && dataStore.preferences.hasConsentedToActivityRecording {
                HStack {
                    Image(systemName: "shield")
                    Text(dataStore.activityCapabilities.automaticTrackingDescription)
                    Spacer()
                }
                .font(.subheadline)
                .foregroundColor(.secondary)
                .padding(10)
                .background(AppTheme.Colors.subtleSurface)
                .cornerRadius(8)
            }

            if viewModel.showingOnboarding && dataStore.activityCapabilities.requiresFullDiskAccess {
                OnboardingCardView()
            }

            if !accessibilityReader.isTrusted {
                AccessibilityPermissionBanner()
                    .environmentObject(accessibilityReader)
            }

            searchBar
            dateRangePicker

            if !viewModel.events.isEmpty && !viewModel.rangeEnabled {
                VisualTimelineView()
                    .frame(height: 120)
                    .environmentObject(dataStore)
                    .environmentObject(viewModel)
                    .padding(.bottom, 8)
            }

            if case .unavailable(let message) = viewModel.aiAvailability {
                Text("Apple Intelligence unavailable: \(message)")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }

            timelineList

            if selectionMode && !selectedEventKeys.isEmpty {
                bulkActionBar
            }
        }
        .padding()
        .toolbar {
            ToolbarItemGroup {
                if viewModel.isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Loading activity")
                }
                Button("Refresh") {
                    viewModel.refresh()
                }
                .disabled(viewModel.isLoading)
                Button("Daily Review") {
                    showingDailyReview = true
                }
                .disabled(viewModel.events.isEmpty || viewModel.rangeEnabled)
                Button("Focus Session") {
                    showingFocusSession = true
                }
                if viewModel.isSuggestingCategories {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("AI suggesting categories")
                }
                Button("AI Suggest") {
                    viewModel.suggestCategoriesFromRecent()
                    ToastCenter.shared.info("Requesting AI category suggestions…")
                }
                .disabled(!isAIAvailable || viewModel.isSuggestingCategories)
                Button(selectionMode ? "Done" : "Select") {
                    selectionMode.toggle()
                    if !selectionMode { selectedEventKeys.removeAll() }
                }
                .disabled(viewModel.events.isEmpty)
                .help("Multi-select events to reassign their category in bulk")
            }
        }
        .navigationTitle("Timeline")
        .onAppear {
            viewModel.refresh()
        }
        .onChange(of: dataStore.assignments) { _, _ in
            viewModel.reapplyCategories()
        }
        .onChange(of: dataStore.rules) { _, _ in
            viewModel.reapplyCategories()
        }
        .onChange(of: dataStore.focusSessions) { _, _ in
            viewModel.reapplyCategories()
        }
        .sheet(isPresented: $showingDailyReview) {
            DailyReviewView(isPresented: $showingDailyReview, events: viewModel.events)
                .environmentObject(dataStore)
                .environmentObject(viewModel)
        }
        .sheet(isPresented: $showingFocusSession) {
            FocusSessionView(isPresented: $showingFocusSession)
                .environmentObject(dataStore)
        }
    }

    private var searchBar: some View {
        HStack {
            TextField("Search app, category, keyword", text: $searchText)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 360)
            if !searchText.isEmpty {
                Button("Clear") {
                    searchText = ""
                }
            }
            Spacer()
        }
    }

    private var dateRangePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Range", selection: $viewModel.rangeEnabled) {
                Text("Single day").tag(false)
                Text("Date range").tag(true)
            }
            .pickerStyle(.segmented)
            .frame(width: 240)
            .onChange(of: viewModel.rangeEnabled) { _, _ in
                viewModel.refresh()
            }

            if viewModel.rangeEnabled {
                HStack(spacing: 12) {
                    DatePicker("Start", selection: $viewModel.rangeStartDate, displayedComponents: .date)
                    DatePicker("End", selection: $viewModel.rangeEndDate, displayedComponents: .date)
                }
                .onChange(of: viewModel.rangeStartDate) { _, _ in viewModel.refresh() }
                .onChange(of: viewModel.rangeEndDate) { _, _ in viewModel.refresh() }
            } else {
                DatePicker("Date", selection: $viewModel.selectedDate, displayedComponents: .date)
                    .onChange(of: viewModel.selectedDate) { _, _ in
                        viewModel.refresh()
                    }
            }
        }
    }

    private var isAIAvailable: Bool {
        if case .available = viewModel.aiAvailability {
            return true
        }
        return false
    }

    @ViewBuilder
    private var timelineList: some View {
        if viewModel.isLoading {
            ProgressView("Loading activity...")
                .padding(.top, 12)
        } else if let error = viewModel.errorMessage {
            Text(error)
                .foregroundColor(AppTheme.Colors.statusError)
                .padding(.top, 8)
        } else if viewModel.events.isEmpty {
            EmptyStateView()
                .padding(.top, 8)
        } else {
            List {
                ForEach(groupedByDay, id: \.0) { day, eventsForDay in
                    Section(header: dayHeader(for: day)) {
                        ForEach(groupedByTask(eventsForDay), id: \.0) { groupKey, events in
                            VStack(alignment: .leading, spacing: 6) {
                                sectionHeader(for: groupKey, events: events)
                                ForEach(events) { event in
                                    TimelineRow(
                                        event: event,
                                        selectionMode: selectionMode,
                                        isSelected: selectedEventKeys.contains(event.eventKey),
                                        onToggleSelection: { toggleSelection(event) }
                                    )
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
        }
    }

    /// Floating action bar shown when the user has at least one event selected
    /// while in select mode. Lets them reassign the category for all selected
    /// events in one click, with toast confirmation.
    private var bulkActionBar: some View {
        HStack(spacing: 12) {
            Text("\(selectedEventKeys.count) selected")
                .fontWeight(.medium)

            Picker("Category", selection: $bulkCategoryId) {
                Text("Auto").tag(UUID?.none)
                ForEach(dataStore.categories) { category in
                    Text(category.name).tag(Optional(category.id))
                }
            }
            .labelsHidden()
            .frame(width: 220)

            Button("Apply") { applyBulkCategory() }
                .buttonStyle(.borderedProminent)
                .disabled(selectedEventKeys.isEmpty)

            Button("Clear") {
                selectedEventKeys.removeAll()
            }
            .disabled(selectedEventKeys.isEmpty)

            Spacer()

            Button("Done") {
                selectionMode = false
                selectedEventKeys.removeAll()
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(NSColor.controlBackgroundColor))
                .shadow(color: .black.opacity(0.25), radius: 6, x: 0, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(AppTheme.Colors.accent.opacity(0.4), lineWidth: 1)
        )
    }

    private func toggleSelection(_ event: ActivityEvent) {
        if selectedEventKeys.contains(event.eventKey) {
            selectedEventKeys.remove(event.eventKey)
        } else {
            selectedEventKeys.insert(event.eventKey)
        }
    }

    private func applyBulkCategory() {
        let selected = selectedEventKeys
        guard !selected.isEmpty else { return }

        // Snapshot of prior assignments (nil means "no assignment — fell back
        // to rules/focus/auto"). We restore exactly this map on undo so the
        // operation is perfectly reversible even when mixed categories were
        // previously set.
        let priorAssignments: [String: UUID?] = selected.reduce(into: [:]) { acc, key in
            acc[key] = dataStore.assignments[key]
        }
        let targetId = bulkCategoryId
        let dataStoreRef = dataStore

        for key in selected {
            dataStoreRef.assignCategory(eventKey: key, categoryId: targetId)
        }

        let name = targetId.map { dataStoreRef.categoryName(for: $0) } ?? "Auto"
        ToastCenter.shared.success("Reassigned \(selected.count) event\(selected.count == 1 ? "" : "s") to \(name) (\u{2318}Z to undo)")
        selectedEventKeys.removeAll()

        undoManager?.registerUndo(withTarget: dataStoreRef) { store in
            for (key, prior) in priorAssignments {
                store.assignCategory(eventKey: key, categoryId: prior)
            }
            ToastCenter.shared.info("Bulk reassignment undone")
        }
        undoManager?.setActionName("Bulk Category Assignment")
    }

    private func sectionHeader(for groupKey: ActivityGroupKey, events: [ActivityEvent]) -> some View {
        let total = events.reduce(0) { $0 + $1.duration }
        return HStack {
            Text(groupKey.displayName)
                .font(.headline)
            Spacer()
            Text(Formatting.formatDuration(total))
                .foregroundColor(.secondary)
        }
    }

    private func dayHeader(for date: Date) -> some View {
        Text(date.formatted(date: .abbreviated, time: .omitted))
            .font(.headline)
    }

    private func formattedDateForFilename() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        if viewModel.rangeEnabled {
            let normalized = viewModel.normalizedRange()
            let start = formatter.string(from: normalized.start)
            let end = formatter.string(from: normalized.end)
            return "\(start)_to_\(end)"
        }
        return formatter.string(from: viewModel.selectedDate)
    }
}

struct StatusHeaderView: View {
    @EnvironmentObject private var viewModel: ActivityViewModel
    @EnvironmentObject private var dataStore: LocalDataStore

    var body: some View {
        HStack(spacing: 12) {
            Label(statusText, systemImage: statusIcon)
                .font(.subheadline)
                .foregroundColor(statusColor)
            if let session = dataStore.activeFocusSession() {
                Text("Focus: \(dataStore.categoryName(for: session.categoryId)) until \(Formatting.formatTime(session.endTime))")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            if let lastRefresh = viewModel.lastRefresh {
                Text("Last refresh: \(Formatting.formatTime(lastRefresh))")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            Spacer()
        }
        .padding(.vertical, 6)
    }

    private var statusText: String {
        if !dataStore.preferences.hasConsentedToActivityRecording {
            return "Activity recording disabled"
        }
        if dataStore.preferences.privateModeEnabled {
            return "Private mode enabled"
        }
        if viewModel.showingOnboarding && dataStore.activityCapabilities.requiresFullDiskAccess {
            return "Needs Full Disk Access"
        }
        if viewModel.errorMessage != nil {
            return "Error loading activity"
        }
        return "Ready"
    }

    private var statusIcon: String {
        if !dataStore.preferences.hasConsentedToActivityRecording {
            return "hand.raised"
        }
        if dataStore.preferences.privateModeEnabled {
            return "eye.slash"
        }
        if viewModel.showingOnboarding && dataStore.activityCapabilities.requiresFullDiskAccess {
            return "exclamationmark.triangle"
        }
        if viewModel.errorMessage != nil {
            return "exclamationmark.triangle"
        }
        return "checkmark.seal"
    }

    private var statusColor: Color {
        if !dataStore.preferences.hasConsentedToActivityRecording { return AppTheme.Colors.statusWarning }
        if dataStore.preferences.privateModeEnabled { return AppTheme.Colors.statusWarning }
        if viewModel.showingOnboarding && dataStore.activityCapabilities.requiresFullDiskAccess { return AppTheme.Colors.statusWarning }
        if viewModel.errorMessage != nil { return AppTheme.Colors.statusError }
        return AppTheme.Colors.statusReady
    }
}

struct RecordingConsentBanner: View {
    var body: some View {
        HStack {
            Image(systemName: "hand.raised")
            Text("Judge Chronos records activity locally only after you enable activity recording.")
            Spacer()
        }
        .font(.subheadline)
        .foregroundColor(.secondary)
        .padding(10)
        .background(AppTheme.Colors.warning.opacity(0.12))
        .cornerRadius(8)
    }
}

struct PrivateModeBannerView: View {
    var body: some View {
        HStack {
            Image(systemName: "eye.slash")
            Text("Private mode is on. Activity tracking and reports are paused.")
            Spacer()
        }
        .font(.subheadline)
        .foregroundColor(.secondary)
        .padding(10)
        .background(AppTheme.Colors.warning.opacity(0.12))
        .cornerRadius(8)
    }
}

struct OnboardingCardView: View {
    var body: some View {
        GroupBox("Grant Full Disk Access") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Judge Chronos needs Full Disk Access to read your activity data.")
                Text("If the toggle is disabled, unlock System Settings and move the app to /Applications.")
                    .foregroundColor(.secondary)
                HStack(spacing: 12) {
                    Button("Grant Full Disk Access") {
                        openFullDiskAccessSettings()
                    }
                    Button("Reveal App in Finder") {
                        revealAppInFinder()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    private func revealAppInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

}

struct AccessibilityPermissionBanner: View {
    @EnvironmentObject var reader: AccessibilityReader
    
    var body: some View {
        GroupBox("Enable Window Title Tracking") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Judge Chronos needs Accessibility permissions to track window titles.")
                Text("This allows us to distinguish between 'Chrome - Facebook' and 'Chrome - Work Docs'.")
                    .foregroundColor(.secondary)
                
                HStack {
                    Button("Grant Permission") {
                        reader.promptForPermissions()
                    }
                    Button("Check Again") {
                        reader.checkPermissions()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct OnboardingFlowView: View {
    @EnvironmentObject private var dataStore: LocalDataStore
    @Binding var isPresented: Bool
    @State private var step: Int = 0
    @State private var workStart: Date = Date()
    @State private var workEnd: Date = Date()
    @State private var enableActivityRecording: Bool = false
    @State private var enablePrivateMode: Bool = false
    @State private var enableBrowserTracking: Bool = true
    @State private var enablePostCallPrompts: Bool = true
    @State private var exclusionPattern: String = ""
    @State private var selectedCategories: Set<String> = []
    @State private var didLoad: Bool = false

    private let suggestedCategories = [
        "Deep Work",
        "Meetings",
        "Communication",
        "Research",
        "Admin",
        "Social",
        "Break"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Welcome to Judge Chronos")
                .font(.title2)
                .accessibilityIdentifier("onboarding-title")
            Text("Let’s set up your day so tracking feels effortless.")
                .foregroundColor(.secondary)

            TabView(selection: $step) {
                permissionsStep
                    .tag(0)
                workHoursStep
                    .tag(1)
                privacyStep
                    .tag(2)
                categoriesStep
                    .tag(3)
            }
            .tabViewStyle(.automatic)

            HStack {
                Button("Back") {
                    step = max(0, step - 1)
                }
                .disabled(step == 0)

                Spacer()

                if step < 3 {
                    Button("Next") {
                        step = min(3, step + 1)
                    }
                } else {
                    Button("Finish") {
                        completeOnboarding()
                        isPresented = false
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(24)
        .frame(width: 560, height: 520)
        .accessibilityIdentifier("onboarding-sheet")
        .onAppear {
            if !didLoad {
                loadDefaults()
                didLoad = true
            }
        }
    }

    /// Permissions step — placed first because without Full Disk Access the app
    /// cannot read the system activity database, and the rest of the setup is
    /// meaningless without that. Accessibility and Calendar are optional and
    /// framed as such, not as surprises users discover later.
    private var permissionsStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("1. Grant permissions")
                .font(.headline)
            Text("Judge Chronos works entirely on your Mac — nothing leaves your device.")
                .foregroundColor(.secondary)

            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "lock.shield.fill")
                            .foregroundColor(.accentColor)
                        Text("Full Disk Access")
                            .fontWeight(.semibold)
                        Spacer()
                        Text("Required")
                            .font(.caption)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.red.opacity(0.2))
                            .cornerRadius(4)
                    }
                    Text("Needed to read the macOS activity database that powers tracking.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Button("Open System Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .controlSize(.small)
                }
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "accessibility")
                            .foregroundColor(.accentColor)
                        Text("Accessibility")
                            .fontWeight(.semibold)
                        Spacer()
                        Text("Optional")
                            .font(.caption)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.15))
                            .cornerRadius(4)
                    }
                    Text("Lets us distinguish window titles — e.g. \u{201C}Chrome — Docs\u{201D} from \u{201C}Chrome — YouTube\u{201D}. You can grant this later from Settings.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Button("Grant Accessibility") {
                        AccessibilityReader.shared.promptForPermissions()
                    }
                    .controlSize(.small)
                }
            }

            Text("You can always revisit permissions from the sidebar later.")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }

    private var workHoursStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("2. Work hours")
                .font(.headline)
            Text("Set your typical working hours.")
                .foregroundColor(.secondary)

            HStack(spacing: 16) {
                DatePicker("Start", selection: $workStart, displayedComponents: .hourAndMinute)
                DatePicker("End", selection: $workEnd, displayedComponents: .hourAndMinute)
            }
        }
        .padding(.top, 8)
    }

    private var privacyStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("3. Privacy")
                .font(.headline)
                .accessibilityIdentifier("onboarding-privacy-step")
            Text("Control what is tracked and when.")
                .foregroundColor(.secondary)

            Toggle("Enable activity recording on this Mac", isOn: $enableActivityRecording)
            Text("Judge Chronos keeps activity data on-device and only records apps, window titles, browser visits, and call prompts after you turn this on.")
                .font(.footnote)
                .foregroundColor(.secondary)

            Toggle("Enable Private Mode (pause tracking)", isOn: $enablePrivateMode)
                .disabled(!enableActivityRecording)
            Toggle("Track browser activity with extensions", isOn: $enableBrowserTracking)
                .disabled(!enableActivityRecording)
            Toggle("Show post-call logging prompts", isOn: $enablePostCallPrompts)
                .disabled(!enableActivityRecording)

            HStack {
                TextField("Exclude apps containing…", text: $exclusionPattern)
                Button("Add") {
                    dataStore.addExclusion(pattern: exclusionPattern)
                    exclusionPattern = ""
                }
                .disabled(exclusionPattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if !dataStore.exclusions.isEmpty {
                Text("Current exclusions: \(dataStore.exclusions.map { $0.pattern }.joined(separator: ", "))")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.top, 8)
        .accessibilityIdentifier("onboarding-privacy-pane")
    }

    private var categoriesStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("4. Starter categories")
                .font(.headline)
            Text("Pick a few categories to get going. You can add, rename, or remove any of these later.")
                .foregroundColor(.secondary)

            ForEach(suggestedCategories, id: \.self) { name in
                Toggle(name, isOn: Binding(
                    get: { selectedCategories.contains(name) },
                    set: { isSelected in
                        if isSelected {
                            selectedCategories.insert(name)
                        } else {
                            selectedCategories.remove(name)
                        }
                    }
                ))
            }
        }
        .padding(.top, 8)
    }

    private func loadDefaults() {
        let prefs = dataStore.preferences
        workStart = dateForTime(prefs.workDayStart)
        workEnd = dateForTime(prefs.workDayEnd)
        enableActivityRecording = prefs.hasConsentedToActivityRecording
        enablePrivateMode = prefs.privateModeEnabled
        enableBrowserTracking = prefs.browserTrackingEnabled
        enablePostCallPrompts = prefs.postCallPromptEnabled
        // Starter categories are suggested, not auto-selected. Users who skip this
        // step can always add categories later from Settings; pre-checking them
        // made the onboarding feel pushier than needed.
        selectedCategories = []
    }

    private func completeOnboarding() {
        let formatter = timeFormatter()
        let startString = formatter.string(from: workStart)
        let endString = formatter.string(from: workEnd)
        dataStore.updatePreferences { prefs in
            prefs.workDayStart = startString
            prefs.workDayEnd = endString
            prefs.hasConsentedToActivityRecording = enableActivityRecording
            prefs.privateModeEnabled = enablePrivateMode
            prefs.browserTrackingEnabled = enableBrowserTracking
            prefs.postCallPromptEnabled = enablePostCallPrompts
            prefs.hasCompletedOnboarding = true
        }
        for name in selectedCategories {
            _ = dataStore.addCategoryIfNeeded(name: name, color: AppTheme.Colors.primary)
        }
    }

    private func dateForTime(_ value: String) -> Date {
        let parts = value.split(separator: ":")
        let hour = Int(parts.first ?? "9") ?? 9
        let minute = Int(parts.dropFirst().first ?? "0") ?? 0
        return Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
    }

    private var calendarStatusText: String {
        if !CalendarService.shared.hasAccess {
            return "Calendar meeting correlation is not granted"
        }
        if !dataStore.preferences.calendarIntegrationEnabled {
            return "Calendar meeting correlation is turned off"
        }
        return "Calendar meeting correlation is active"
    }

    private func timeFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }

}

struct TimelineRow: View {
    @EnvironmentObject private var viewModel: ActivityViewModel
    @EnvironmentObject private var dataStore: LocalDataStore

    let event: ActivityEvent
    var selectionMode: Bool = false
    var isSelected: Bool = false
    var onToggleSelection: (() -> Void)? = nil

    private var session: Session? {
        dataStore.sessions.first(where: { $0.id == event.id })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if selectionMode {
                    Button(action: { onToggleSelection?() }) {
                        Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                            .foregroundColor(isSelected ? .accentColor : .secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isSelected ? "Selected, tap to deselect" : "Not selected, tap to select")
                }
                Text("Start: \(Formatting.formatTime(event.startTime))")
                Spacer()
                Text("Duration: \(Formatting.formatDuration(event.duration))")
                    .foregroundColor(.secondary)
            }

            if let windowTitle = event.windowTitle {
                Text("Window: \(windowTitle)")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }

            HStack(spacing: 12) {
                if event.isIdle {
                    Text("Idle")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                } else {
                    Picker("Category", selection: assignmentBinding(for: event)) {
                        Text("Auto").tag(UUID?.none)
                        ForEach(dataStore.categories) { category in
                            Text(category.name).tag(Optional(category.id))
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 220)

                    let ruleCategory = dataStore.ruleCategoryForApp(event.appName)
                    if dataStore.assignmentForEvent(event) == nil {
                        if let match = dataStore.ruleMatches.first(where: { $0.sessionId == event.id }),
                           let rule = dataStore.rules.first(where: { $0.id == match.ruleId }) {
                            Text("Matched: \(rule.name)")
                                .font(.footnote)
                                .foregroundColor(AppTheme.Colors.primary)
                                .help("Applied via '\(rule.name)' because it matched \(match.appliedChanges)")
                        } else if let ruleCategory = ruleCategory {
                            Text("Auto: \(dataStore.categoryName(for: ruleCategory))")
                                .font(.footnote)
                                .foregroundColor(.secondary)
                        }
                    }

                    if let session, !session.overlappingMeetingIds.isEmpty {
                        Text("Meeting context")
                            .font(.footnote)
                            .foregroundColor(AppTheme.Colors.secondary)
                    }
                    if let session {
                        let inferredProjectName = session.projectId == nil ? dataStore.projectName(for: session.inferredProjectId) : nil
                        let inferredActivityName = session.projectId == nil ? dataStore.inferredActivityName(for: session) : nil
                        if inferredProjectName != nil || inferredActivityName != nil {
                            Text(inferenceSummary(projectName: inferredProjectName, activityName: inferredActivityName))
                                .font(.footnote)
                                .foregroundColor(AppTheme.Colors.primary)
                                .help(dataStore.inferenceReasons(for: session).map(\.summary).joined(separator: "\n"))
                        }
                    }
                    if let session {
                        Text("Confidence \(Int(session.inferenceConfidence * 100))%")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }

                aiSuggestionView
                Spacer()
            }
        }
        .padding(.vertical, 4)
    }

    private func inferenceSummary(projectName: String?, activityName: String?) -> String {
        let project = projectName?.isEmpty == false ? projectName : nil
        let activity = activityName?.isEmpty == false ? activityName : nil
        switch (project, activity) {
        case let (project?, activity?):
            return "Auto: \(project) • \(activity)"
        case let (project?, nil):
            return "Auto project: \(project)"
        case let (nil, activity?):
            return "Auto activity: \(activity)"
        case (nil, nil):
            return "Auto"
        }
    }

    private var aiSuggestionView: some View {
        Group {
            if event.isIdle {
                EmptyView()
            } else if let suggestion = viewModel.suggestions[event.eventKey] {
                HStack(spacing: 8) {
                    Text("AI: \(suggestion.category)")
                        .font(.footnote)
                    Button("Apply") {
                        viewModel.applySuggestion(for: event)
                    }
                    Button("Dismiss") {
                        viewModel.dismissSuggestion(for: event)
                    }
                }
                if let rationale = suggestion.rationale, !rationale.isEmpty {
                    Text(rationale)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            } else if viewModel.isSuggestingEvents.contains(event.eventKey) {
                ProgressView()
                    .controlSize(.small)
            } else if let error = viewModel.suggestionErrors[event.eventKey] {
                Text(error)
                    .font(.footnote)
                    .foregroundColor(.secondary)
            } else {
                Button("Suggest") {
                    viewModel.suggestCategory(for: event)
                }
                .disabled(!isAIAvailable)
            }
        }
    }

    private var isAIAvailable: Bool {
        if case .available = viewModel.aiAvailability {
            return true
        }
        return false
    }

    private func assignmentBinding(for event: ActivityEvent) -> Binding<UUID?> {
        Binding(
            get: { dataStore.assignmentForEvent(event) },
            set: { newValue in
                viewModel.updateCategory(for: event, categoryId: newValue)
            }
        )
    }
}

struct EmptyStateView: View {
    @EnvironmentObject private var dataStore: LocalDataStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("No activity found for this day.")
                .font(.headline)
            Text(dataStore.activityCapabilities.requiresFullDiskAccess
                 ? "If you just granted Full Disk Access, press Refresh. Otherwise, your Mac may not have recorded app usage yet."
                 : "Keep using your apps and press Refresh to capture timeline activity.")
                .foregroundColor(.secondary)
        }
    }
}

struct DailyReviewView: View {
    @EnvironmentObject private var dataStore: LocalDataStore
    @EnvironmentObject private var viewModel: ActivityViewModel
    @State private var showOnlyUncategorized: Bool = true
    @Binding var isPresented: Bool

    let events: [ActivityEvent]

    private var reviewEvents: [ActivityEvent] {
        events.filter { event in
            guard !event.isIdle else { return false }
            if showOnlyUncategorized {
                return event.categoryId == nil
            }
            return true
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
             // New AI Summary Section
            GroupBox {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Daily Summary")
                        .font(.headline)
                    if events.isEmpty {
                        Text("No activity yet.")
                            .foregroundColor(.secondary)
                    } else {
                        Text(SummaryService.shared.generateDailyRecap(events: events, dataStore: dataStore))
                            .font(.system(size: 13, weight: .regular, design: .monospaced))
                            .textSelection(.enabled)
                            .lineLimit(6)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 4)
            .padding(.top, 4)

            HStack {
                Text("Daily Review")
                    .font(.title2)
                Spacer()
                Button("Done") {
                    isPresented = false
                }
            }

            Toggle("Show only uncategorized", isOn: $showOnlyUncategorized)

            if reviewEvents.isEmpty {
                Text("All caught up for this day.")
                    .foregroundColor(.secondary)
            } else {
                List(reviewEvents) { event in
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(event.appDisplayName)
                            Text("\(Formatting.formatTime(event.startTime)) • \(Formatting.formatDuration(event.duration))")
                                .font(.footnote)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Picker("Category", selection: assignmentBinding(for: event)) {
                            Text("Uncategorized").tag(UUID?.none)
                            ForEach(dataStore.categories) { category in
                                Text(category.name).tag(Optional(category.id))
                            }
                        }
                        .pickerStyle(.menu)
                        .frame(width: 220)
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 560, height: 420)
    }

    private func assignmentBinding(for event: ActivityEvent) -> Binding<UUID?> {
        Binding(
            get: { dataStore.assignmentForEvent(event) },
            set: { newValue in
                viewModel.updateCategory(for: event, categoryId: newValue)
            }
        )
    }
}

struct FocusSessionView: View {
    @EnvironmentObject private var dataStore: LocalDataStore
    @Binding var isPresented: Bool
    @State private var selectedCategoryId: UUID? = nil
    @State private var duration: Int = 25

    private let durations = [25, 50, 90]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Focus Session")
                    .font(.title2)
                Spacer()
                Button("Close") {
                    isPresented = false
                }
            }

            if let session = dataStore.activeFocusSession() {
                Text("Active session: \(dataStore.categoryName(for: session.categoryId))")
                Text("Ends at \(Formatting.formatTime(session.endTime))")
                    .foregroundColor(.secondary)
                Button("End Session Now") {
                    dataStore.endActiveFocusSession()
                }
            } else {
                Picker("Category", selection: $selectedCategoryId) {
                    Text("Select category").tag(UUID?.none)
                    ForEach(dataStore.categories) { category in
                        Text(category.name).tag(Optional(category.id))
                    }
                }

                Picker("Duration", selection: $duration) {
                    ForEach(durations, id: \.self) { minutes in
                        Text("\(minutes) minutes").tag(minutes)
                    }
                }
                .pickerStyle(.segmented)

                Button("Start Focus Session") {
                    guard let categoryId = selectedCategoryId else { return }
                    dataStore.startFocusSession(durationMinutes: duration, categoryId: categoryId)
                    isPresented = false
                }
                .disabled(selectedCategoryId == nil)
            }
        }
        .padding(20)
        .frame(width: 420, height: 280)
    }
}

struct CategoriesView: View {
    @EnvironmentObject private var dataStore: LocalDataStore
    @EnvironmentObject private var viewModel: ActivityViewModel
    @State private var newCategoryName: String = ""
    @State private var newCategoryColor: Color = AppTheme.Colors.primary

    var body: some View {
        List {
            Section("Add Category") {
                TextField("Category name", text: $newCategoryName)
                ColorPicker("Color", selection: $newCategoryColor)
                Button("Add") {
                    guard !newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                    dataStore.addCategory(name: newCategoryName, color: newCategoryColor)
                    newCategoryName = ""
                    newCategoryColor = AppTheme.Colors.primary
                }
            }

            Section("Categories") {
                if dataStore.categories.isEmpty {
                    Text("No categories yet.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(dataStore.categories) { category in
                        CategoryRow(category: category)
                    }
                    .onDelete { indexSet in
                        for index in indexSet {
                            let category = dataStore.categories[index]
                            dataStore.deleteCategory(category)
                        }
                    }
                }
            }

            Section("AI Suggestions") {
                if case .unavailable(let message) = viewModel.aiAvailability {
                    Text("Apple Intelligence unavailable: \(message)")
                        .foregroundColor(.secondary)
                }
                if viewModel.isSuggestingCategories {
                    ProgressView("Thinking...")
                } else if viewModel.categorySuggestions.isEmpty {
                    Text("No suggestions yet.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(viewModel.categorySuggestions, id: \.self) { suggestion in
                        HStack {
                            Text(suggestion)
                            Spacer()
                            Button("Add") {
                                viewModel.applyCategorySuggestion(suggestion)
                            }
                        }
                    }
                }
                Button("Suggest Categories from Recent Activity") {
                    viewModel.suggestCategoriesFromRecent()
                }
                .disabled(!isAIAvailable)
            }
        }
        .padding()
        .toolbar {
            ToolbarItemGroup {
                Button("Suggest Categories") {
                    viewModel.suggestCategoriesFromRecent()
                }
                .disabled(!isAIAvailable)
            }
        }
        .navigationTitle("Categories")
    }

    private var isAIAvailable: Bool {
        if case .available = viewModel.aiAvailability {
            return true
        }
        return false
    }
}

struct CategoryRow: View {
    @EnvironmentObject private var dataStore: LocalDataStore
    @State private var name: String
    @State private var color: Color

    let category: Category

    init(category: Category) {
        self.category = category
        _name = State(initialValue: category.name)
        _color = State(initialValue: Color(hex: category.colorHex) ?? AppTheme.Colors.primary)
    }

    var body: some View {
        HStack {
            TextField("Name", text: $name)
            ColorPicker("Color", selection: $color)
                .frame(width: 180)
            Button("Save") {
                dataStore.updateCategory(category, name: name, color: color)
            }
        }
    }
}

struct RulesView: View {
    @EnvironmentObject private var dataStore: LocalDataStore
    @State private var name: String = ""
    @State private var pattern: String = ""
    @State private var selectedCategoryId: UUID? = nil
    @State private var priority: Int = 10
    @State private var markAsPrivate: Bool = false

    var body: some View {
        List {
            Section("Add Rule") {
                TextField("Rule Name (e.g., Coding Time)", text: $name)
                TextField("App name contains", text: $pattern)
                Picker("Category", selection: $selectedCategoryId) {
                    Text("Select category").tag(UUID?.none)
                    ForEach(dataStore.categories) { category in
                        Text(category.name).tag(Optional(category.id))
                    }
                }
                Stepper("Priority: \(priority)", value: $priority, in: 1...100)
                Toggle("Mark as Private", isOn: $markAsPrivate)
                
                Button("Add Rule") {
                    guard !name.isEmpty, !pattern.isEmpty else { return }
                    dataStore.addRule(
                        name: name,
                        appNamePattern: pattern,
                        categoryId: selectedCategoryId,
                        priority: priority,
                        markAsPrivate: markAsPrivate
                    )
                    name = ""
                    pattern = ""
                    priority = 10
                    markAsPrivate = false
                }
            }

            Section("Existing Rules") {
                if dataStore.rules.isEmpty {
                    Text("No rules yet.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(dataStore.rules.sorted { $0.priority > $1.priority }) { rule in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(rule.name)
                                    .font(.headline)
                                if rule.markAsPrivate {
                                    Image(systemName: "eye.slash")
                                        .foregroundColor(AppTheme.Colors.secondary)
                                }
                                Spacer()
                                Text("P\(rule.priority)")
                                    .font(.caption)
                                    .padding(.horizontal, 6)
                                    .background(Color.secondary.opacity(0.2))
                                    .cornerRadius(4)
                            }
                            Text("Contains: \(rule.pattern)")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                            Text(dataStore.categoryName(for: rule.targetCategoryId))
                                .font(.footnote)
                                .foregroundColor(AppTheme.Colors.primary)
                        }
                    }
                    .onDelete { indexSet in
                        let sortedRules = dataStore.rules.sorted { $0.priority > $1.priority }
                        for index in indexSet {
                            let rule = sortedRules[index]
                            dataStore.deleteRule(rule)
                        }
                    }
                }
            }
        }
        .padding()
        .navigationTitle("Automation Rules")
    }
}

struct ReportsView: View {
    @EnvironmentObject private var viewModel: ActivityViewModel
    @EnvironmentObject private var dataStore: LocalDataStore
    @State private var exportStatus: String? = nil
    @State private var isLoadingWeeklyRecap: Bool = false

    private var report: Report {
        let interval: DateInterval
        if viewModel.rangeEnabled {
            let normalized = viewModel.normalizedRange()
            interval = DateInterval(start: normalized.start, end: normalized.end)
        } else {
            let start = Calendar.current.startOfDay(for: viewModel.selectedDate)
            let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
            interval = DateInterval(start: start, end: end)
        }
        
        // Phase 2: We use derived sessions from VM
        // Actually, ReportingService works on [Session] directly.
        return ReportingService.shared.generateReport(for: interval, sessions: dataStore.snapshot().sessions)
    }

    private var totals: [(String, Double, Color)] {
        var items: [(String, Double, Color)] = []
        
        // Categories
        for (categoryId, duration) in report.byCategory {
            let name = dataStore.categoryName(for: categoryId)
            let color = dataStore.categoryColor(for: categoryId)
            items.append((name, duration, color))
        }
        
        return items.sorted { $0.1 > $1.1 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(reportSubtitle)
                .foregroundColor(.secondary)

            dateRangePicker

            weeklyRecapSection

            goalsProgressSection

            if report.totalDuration == 0 {
                EmptyStateView()
            } else {
                Chart {
                    ForEach(Array(totals.enumerated()), id: \.offset) { _, item in
                        BarMark(
                            x: .value("Category", item.0),
                            y: .value("Minutes", item.1 / 60)
                        )
                        .foregroundStyle(item.2)
                    }
                }
                .frame(height: 240)

                List {
                    ForEach(Array(totals.enumerated()), id: \.offset) { _, item in
                        HStack {
                            Text(item.0)
                            Spacer()
                            Text(Formatting.formatDuration(item.1))
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .frame(minHeight: 200)
            }

            HStack {
                Button("Export CSV") {
                    exportCSV()
                }
                Button("Export JSON") {
                    exportJSON()
                }
                if let exportStatus {
                    Text(exportStatus)
                        .foregroundColor(.secondary)
                }
                Spacer()
            }
        }
        .padding()
        .navigationTitle("Reports")
    }

    private var dateRangePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Range", selection: $viewModel.rangeEnabled) {
                Text("Single day").tag(false)
                Text("Date range").tag(true)
            }
            .pickerStyle(.segmented)
            .frame(width: 240)
            .onChange(of: viewModel.rangeEnabled) { _, _ in
                viewModel.refresh()
            }

            if viewModel.rangeEnabled {
                HStack(spacing: 12) {
                    DatePicker("Start", selection: $viewModel.rangeStartDate, displayedComponents: .date)
                    DatePicker("End", selection: $viewModel.rangeEndDate, displayedComponents: .date)
                }
                .onChange(of: viewModel.rangeStartDate) { _, _ in viewModel.refresh() }
                .onChange(of: viewModel.rangeEndDate) { _, _ in viewModel.refresh() }
            } else {
                DatePicker("Date", selection: $viewModel.selectedDate, displayedComponents: .date)
                    .onChange(of: viewModel.selectedDate) { _, _ in
                        viewModel.refresh()
                    }
            }
        }
    }

    private func exportCSV() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "judge-chronos-\(formattedDateForFilename()).csv"
        panel.canCreateDirectories = true
        panel.begin { result in
            guard result == .OK, let url = panel.url else { return }
            do {
                let csv = CSVExporter.export(events: viewModel.events, dataStore: dataStore)
                try csv.write(to: url, atomically: true, encoding: .utf8)
                exportStatus = "Exported to \(url.lastPathComponent)"
            } catch {
                exportStatus = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    private func exportJSON() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "judge-chronos-\(formattedDateForFilename()).json"
        panel.canCreateDirectories = true
        panel.begin { result in
            guard result == .OK, let url = panel.url else { return }
            do {
                let payload = JSONExporter.export(events: viewModel.events, dataStore: dataStore)
                try payload.write(to: url, atomically: true, encoding: .utf8)
                exportStatus = "Exported to \(url.lastPathComponent)"
            } catch {
                exportStatus = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    private func formattedDateForFilename() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        if viewModel.rangeEnabled {
            let normalized = viewModel.normalizedRange()
            let start = formatter.string(from: normalized.start)
            let end = formatter.string(from: normalized.end)
            return "\(start)_to_\(end)"
        }
        return formatter.string(from: viewModel.selectedDate)
    }

    private var reportSubtitle: String {
        if viewModel.rangeEnabled {
            let normalized = viewModel.normalizedRange()
            let start = normalized.start.formatted(date: .abbreviated, time: .omitted)
            let end = normalized.end.formatted(date: .abbreviated, time: .omitted)
            return "Totals for \(start) – \(end)."
        }
        return "Daily totals for \(viewModel.selectedDate.formatted(date: .abbreviated, time: .omitted))."
    }

    private var weeklyRecapSection: some View {
        GroupBox("Weekly Recap") {
            VStack(alignment: .leading, spacing: 8) {
                if !dataStore.preferences.weeklyRecapEnabled {
                    Text("Weekly recap is disabled in Settings.")
                        .foregroundColor(.secondary)
                } else if let recap = viewModel.weeklyRecap {
                    let start = recap.startDate.formatted(date: .abbreviated, time: .omitted)
                    let end = recap.endDate.formatted(date: .abbreviated, time: .omitted)
                    Text("Week of \(start) – \(end)")
                        .font(.subheadline)
                    ForEach(Array(recap.topCategories.enumerated()), id: \.offset) { _, entry in
                        HStack {
                            Text(dataStore.categoryName(for: entry.0))
                            Spacer()
                            Text("\(entry.1) min")
                                .foregroundColor(.secondary)
                        }
                    }
                    Text("Change vs last week: \(recap.deltaMinutes) min")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                } else {
                    Text("Generate a quick summary of this week’s activity.")
                        .foregroundColor(.secondary)
                }

                HStack {
                    Button(isLoadingWeeklyRecap ? "Loading..." : "Generate Weekly Recap") {
                        isLoadingWeeklyRecap = true
                        Task {
                            await viewModel.loadWeeklyRecap()
                            await MainActor.run { isLoadingWeeklyRecap = false }
                        }
                    }
                    .disabled(isLoadingWeeklyRecap || !dataStore.preferences.weeklyRecapEnabled)
                    Spacer()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var goalsProgressSection: some View {
        GroupBox("Goals") {
            VStack(alignment: .leading, spacing: 8) {
                if dataStore.goals.isEmpty {
                    Text("No goals yet. Add one in Settings.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(dataStore.goals) { goal in
                        let spent = Int(viewModel.events.filter { $0.categoryId == goal.categoryId }.reduce(0) { $0 + $1.duration } / 60)
                        let name = dataStore.categoryName(for: goal.categoryId)
                        HStack {
                            Text(name)
                            Spacer()
                            Text("\(spent) / \(goal.minutesPerDay) min")
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var viewModel: ActivityViewModel
    @EnvironmentObject private var dataStore: LocalDataStore
    @StateObject private var accessibilityReader = AccessibilityReader.shared
    @StateObject private var browserHost = BrowserExtensionHost.shared
    @StateObject private var donationService = DonationService.shared
    @State private var exclusionPattern: String = ""
    @State private var goalCategoryId: UUID? = nil
    @State private var goalMinutes: String = "60"

    var body: some View {
        Form {
            if dataStore.activityCapabilities.requiresFullDiskAccess {
                Section("Full Disk Access") {
                    Text("Judge Chronos reads your activity data from the system database.")
                    Text("If the toggle is disabled, unlock System Settings and move the app to /Applications.")
                        .foregroundColor(.secondary)
                    HStack(spacing: 12) {
                        Button("Open System Settings") {
                            openFullDiskAccessSettings()
                        }
                        Button("Reveal App in Finder") {
                            revealAppInFinder()
                        }
                    }
                }
            }

            Section("Permissions Diagnostics") {
                HStack {
                    Text("Activity Recording")
                    Spacer()
                    Text(dataStore.preferences.hasConsentedToActivityRecording ? "Enabled" : "Disabled")
                        .foregroundColor(dataStore.preferences.hasConsentedToActivityRecording ? AppTheme.Colors.statusReady : AppTheme.Colors.statusWarning)
                }
                HStack {
                    Text("Accessibility")
                    Spacer()
                    Text(accessibilityReader.isTrusted ? "Granted" : "Not granted")
                        .foregroundColor(accessibilityReader.isTrusted ? AppTheme.Colors.statusReady : AppTheme.Colors.statusWarning)
                }
                HStack {
                    Text("Calendar")
                    Spacer()
                    Text(CalendarService.shared.hasAccess ? "Granted" : "Not granted")
                        .foregroundColor(CalendarService.shared.hasAccess ? AppTheme.Colors.statusReady : AppTheme.Colors.statusWarning)
                }
                HStack(alignment: .top) {
                    Text("Full Disk Access")
                    Spacer()
                    Text(dataStore.activityCapabilities.requiresFullDiskAccess
                         ? "Not directly readable by apps. If activity import fails, enable it for Judge Chronos and relaunch."
                         : "Not required in this distribution.")
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 360, alignment: .trailing)
                }
                HStack(alignment: .top) {
                    Text("Browser Bridge")
                    Spacer()
                    Text(browserHost.serverStatus)
                        .foregroundColor(browserHost.isListening ? AppTheme.Colors.statusReady : AppTheme.Colors.statusWarning)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 360, alignment: .trailing)
                }
            }

            Section("Work Day") {
                DatePicker("Start", selection: Binding(
                    get: { dateForTime(dataStore.preferences.workDayStart) },
                    set: { newValue in
                        dataStore.updatePreferences { $0.workDayStart = timeFormatter().string(from: newValue) }
                    }
                ), displayedComponents: .hourAndMinute)

                DatePicker("End", selection: Binding(
                    get: { dateForTime(dataStore.preferences.workDayEnd) },
                    set: { newValue in
                        dataStore.updatePreferences { $0.workDayEnd = timeFormatter().string(from: newValue) }
                        Task {
                            if dataStore.preferences.goalNudgesEnabled {
                                await NotificationManager.scheduleGoalNudge(time: newValue)
                            }
                        }
                    }
                ), displayedComponents: .hourAndMinute)
            }

            Section(header: Text("Apple Intelligence"), footer: Text("Requires macOS 15+ and a compatible Mac.")) {
                AIStatusView()
                Button("Refresh AI Status") {
                    viewModel.refreshAIAvailability()
                }
            }

            Section("Privacy") {
                Toggle("Enable local activity recording", isOn: Binding(
                    get: { dataStore.preferences.hasConsentedToActivityRecording },
                    set: { newValue in
                        dataStore.updatePreferences { $0.hasConsentedToActivityRecording = newValue }
                        viewModel.refresh()
                    }
                ))

                Toggle("Private mode (pause tracking)", isOn: Binding(
                    get: { dataStore.preferences.privateModeEnabled },
                    set: { newValue in
                        dataStore.updatePreferences { $0.privateModeEnabled = newValue }
                        viewModel.refresh()
                    }
                ))

                Toggle("Browser tracking with extensions", isOn: Binding(
                    get: { dataStore.preferences.browserTrackingEnabled },
                    set: { newValue in
                        dataStore.updatePreferences { $0.browserTrackingEnabled = newValue }
                    }
                ))
                .disabled(!dataStore.preferences.hasConsentedToActivityRecording)

                Toggle("Post-call logging prompts", isOn: Binding(
                    get: { dataStore.preferences.postCallPromptEnabled },
                    set: { newValue in
                        dataStore.updatePreferences { $0.postCallPromptEnabled = newValue }
                    }
                ))
                .disabled(!dataStore.preferences.hasConsentedToActivityRecording)

                Text("All activity data stays on-device. Browser tracking uses the local extension bridge, and call prompts only appear after detected meetings end.")
                    .font(.footnote)
                    .foregroundColor(.secondary)

                HStack {
                    TextField("Exclude apps containing…", text: $exclusionPattern)
                    Button("Add") {
                        dataStore.addExclusion(pattern: exclusionPattern)
                        exclusionPattern = ""
                    }
                    .disabled(exclusionPattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if dataStore.exclusions.isEmpty {
                    Text("No exclusions yet.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(dataStore.exclusions) { rule in
                        HStack {
                            Text(rule.pattern)
                            Spacer()
                            Button("Remove") {
                                dataStore.deleteExclusion(rule)
                                viewModel.refresh()
                            }
                        }
                    }
                }
            }

            Section("Daily Review") {
                Toggle("Enable daily review reminder", isOn: Binding(
                    get: { dataStore.preferences.reviewReminderEnabled },
                    set: { newValue in
                        dataStore.updatePreferences { $0.reviewReminderEnabled = newValue }
                        Task {
                            if newValue {
                                await NotificationManager.scheduleDailyReview(time: dateForTime(dataStore.preferences.reviewReminderTime))
                            } else {
                                await NotificationManager.clearDailyReview()
                            }
                        }
                    }
                ))
                DatePicker("Reminder time", selection: Binding(
                    get: { dateForTime(dataStore.preferences.reviewReminderTime) },
                    set: { newValue in
                        dataStore.updatePreferences { $0.reviewReminderTime = timeFormatter().string(from: newValue) }
                        Task {
                            if dataStore.preferences.reviewReminderEnabled {
                                await NotificationManager.scheduleDailyReview(time: newValue)
                            }
                        }
                    }
                ), displayedComponents: .hourAndMinute)
            }

            Section("Goals") {
                Picker("Category", selection: $goalCategoryId) {
                    Text("Select category").tag(UUID?.none)
                    ForEach(dataStore.categories) { category in
                        Text(category.name).tag(Optional(category.id))
                    }
                }
                TextField("Minutes per day", text: $goalMinutes)
                    .frame(width: 120)
                Button("Add Goal") {
                    guard let categoryId = goalCategoryId,
                          let minutes = Int(goalMinutes), minutes > 0 else { return }
                    dataStore.addGoal(categoryId: categoryId, minutesPerDay: minutes)
                }

                Toggle("Enable goal nudges", isOn: Binding(
                    get: { dataStore.preferences.goalNudgesEnabled },
                    set: { newValue in
                        dataStore.updatePreferences { $0.goalNudgesEnabled = newValue }
                        Task {
                            if newValue {
                                await NotificationManager.scheduleGoalNudge(time: dateForTime(dataStore.preferences.workDayEnd))
                            } else {
                                await NotificationManager.clearGoalNudge()
                            }
                        }
                    }
                ))

                if dataStore.goals.isEmpty {
                    Text("No goals yet.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(dataStore.goals) { goal in
                        HStack {
                            Text(dataStore.categoryName(for: goal.categoryId))
                            Spacer()
                            Text("\(goal.minutesPerDay) min/day")
                                .foregroundColor(.secondary)
                            Button("Remove") {
                                dataStore.deleteGoal(goal)
                            }
                        }
                    }
                }
            }

            Section("Weekly Recap") {
                Toggle("Enable weekly story recap", isOn: Binding(
                    get: { dataStore.preferences.weeklyRecapEnabled },
                    set: { newValue in
                        dataStore.updatePreferences { $0.weeklyRecapEnabled = newValue }
                    }
                ))
            }

            Section("Currency & Rates") {
                Picker("Currency", selection: Binding(
                    get: { dataStore.preferences.currency },
                    set: { newValue in
                        dataStore.updatePreferences { $0.currency = newValue }
                    }
                )) {
                    ForEach(["USD", "EUR", "GBP", "JPY", "CAD", "AUD", "CHF", "CNY", "INR", "TRY"], id: \.self) { cur in
                        Text(cur).tag(cur)
                    }
                }

                HStack {
                    Text("Default Hourly Rate")
                    Spacer()
                    TextField("0.00", text: Binding(
                        get: { dataStore.preferences.defaultHourlyRate.map { String($0) } ?? "" },
                        set: { newValue in
                            let rate = Double(newValue.replacingOccurrences(of: ",", with: "."))
                            dataStore.updatePreferences { $0.defaultHourlyRate = rate }
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 100)
                    Text(dataStore.preferences.currency)
                }
            }

            Section("Invoicing") {
                HStack {
                    Text("Invoice Number Prefix")
                    Spacer()
                    TextField("INV-", text: Binding(
                        get: { dataStore.preferences.invoiceNumberPrefix },
                        set: { newValue in
                            dataStore.updatePreferences { $0.invoiceNumberPrefix = newValue }
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 100)
                }
                HStack {
                    Text("Next Invoice Number")
                    Spacer()
                    Text("\(dataStore.preferences.invoiceNumberPrefix)\(String(format: "%04d", dataStore.preferences.nextInvoiceNumber))")
                        .foregroundColor(.secondary)
                }
            }

            Section("Work Schedule") {
                let dayNames = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
                HStack {
                    Text("Working Days")
                    Spacer()
                    ForEach(1...7, id: \.self) { day in
                        Toggle(dayNames[day - 1], isOn: Binding(
                            get: { dataStore.preferences.workingDays.contains(day) },
                            set: { isOn in
                                dataStore.updatePreferences { prefs in
                                    if isOn {
                                        if !prefs.workingDays.contains(day) { prefs.workingDays.append(day) }
                                    } else {
                                        prefs.workingDays.removeAll { $0 == day }
                                    }
                                    prefs.workingDays.sort()
                                }
                            }
                        ))
                        .toggleStyle(.checkbox)
                    }
                }

                HStack {
                    Text("Expected Hours Per Day")
                    Spacer()
                    Slider(value: Binding(
                        get: { dataStore.preferences.expectedHoursPerDay },
                        set: { newValue in
                            dataStore.updatePreferences { $0.expectedHoursPerDay = newValue }
                        }
                    ), in: 1...12, step: 0.5)
                    .frame(width: 150)
                    Text(String(format: "%.1fh", dataStore.preferences.expectedHoursPerDay))
                        .monospacedDigit()
                        .frame(width: 40)
                }
            }

            Section("Data Portability") {
                Text("Export all your activity, rules, and categories as a lossless JSON file.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                Button("Export Lossless Data (JSON)") {
                    exportJSON()
                }
            }

            Section("Support Judge Chronos") {
                Text("Optional donations. No feature unlock.")
                    .font(.footnote)
                    .foregroundColor(.secondary)

                if donationService.products.isEmpty {
                    Button(donationService.isLoading ? "Loading..." : "Load Donation Options") {
                        Task {
                            await donationService.loadProducts()
                        }
                    }
                    .disabled(donationService.isLoading)
                } else {
                    ForEach(donationService.products, id: \.id) { product in
                        HStack {
                            Text(product.displayName)
                            Spacer()
                            Button(product.displayPrice) {
                                Task {
                                    await donationService.purchase(productId: product.id)
                                }
                            }
                        }
                    }
                }

                if let message = donationService.purchaseMessage {
                    HStack {
                        Text(message)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                        Spacer()
                        Button("Dismiss") {
                            donationService.clearMessage()
                        }
                    }
                }
            }

            Section("Integrations") {
                HStack {
                    Label(
                        calendarStatusText,
                        systemImage: CalendarService.shared.hasAccess && dataStore.preferences.calendarIntegrationEnabled ? "checkmark.circle.fill" : "xmark.circle"
                    )
                    .foregroundColor(CalendarService.shared.hasAccess && dataStore.preferences.calendarIntegrationEnabled ? AppTheme.Colors.statusReady : AppTheme.Colors.statusWarning)
                    Spacer()
                    if !CalendarService.shared.hasAccess {
                        Button("Grant Access") {
                            Task {
                                _ = try? await CalendarService.shared.requestAccess()
                                await MainActor.run {
                                    viewModel.refresh()
                                }
                            }
                        }
                    }
                }
                Toggle("Correlate sessions with calendar events", isOn: Binding(
                    get: { dataStore.preferences.calendarIntegrationEnabled },
                    set: { newValue in
                        dataStore.updatePreferences { $0.calendarIntegrationEnabled = newValue }
                        viewModel.refresh()
                    }
                ))
                .disabled(!CalendarService.shared.hasAccess || !dataStore.preferences.hasConsentedToActivityRecording)
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Email summary", isOn: .constant(false))
                        .disabled(true)
                        .accessibilityIdentifier("email-summary-toggle")
                    Text("Not available in this release. Judge Chronos keeps summaries local and does not send email yet.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            Section("Data & Backup") {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Back up data to iCloud", isOn: .constant(false))
                        .disabled(true)
                        .accessibilityIdentifier("icloud-backup-toggle")
                    Text("Not available in this release. All data stays in the local Judge Chronos application support folder.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Button("Reveal Local Data Folder") {
                    revealDataFolder()
                }
            }
        }
        .padding()
        .navigationTitle("Settings")
        .accessibilityIdentifier("settings-form")
        .onAppear {
            accessibilityReader.checkPermissions()
            Task {
                await donationService.loadProducts()
            }
        }
    }

    private func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    private func revealAppInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    private func revealDataFolder() {
        let baseURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        let appURL = baseURL?.appendingPathComponent("JudgeChronos", isDirectory: true)
        if let appURL {
            NSWorkspace.shared.activateFileViewerSelecting([appURL])
        }
    }

    private func dateForTime(_ value: String) -> Date {
        let parts = value.split(separator: ":")
        let hour = Int(parts.first ?? "9") ?? 9
        let minute = Int(parts.dropFirst().first ?? "0") ?? 0
        return Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
    }

    private var calendarStatusText: String {
        if !CalendarService.shared.hasAccess {
            return "Calendar meeting correlation is not granted"
        }
        if !dataStore.preferences.calendarIntegrationEnabled {
            return "Calendar meeting correlation is turned off"
        }
        return "Calendar meeting correlation is active"
    }

    private func timeFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }

    private func exportJSON() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let dateString = formatter.string(from: Date())
        panel.nameFieldStringValue = "judge-chronos-backup-\(dateString).json"
        panel.canCreateDirectories = true
        panel.begin { result in
            guard result == .OK, let url = panel.url else { return }
            do {
                let data = try viewModel.exportData()
                try data.write(to: url, options: [.atomic])
            } catch {
                // error handling
            }
        }
    }
}

struct AIStatusView: View {
    @EnvironmentObject private var viewModel: ActivityViewModel

    var body: some View {
        switch viewModel.aiAvailability {
        case .available:
            Label("Apple Intelligence available", systemImage: "checkmark.seal")
                .foregroundColor(AppTheme.Colors.statusReady)
        case .unavailable(let message):
            VStack(alignment: .leading, spacing: 4) {
                Label("Apple Intelligence unavailable", systemImage: "exclamationmark.triangle")
                    .foregroundColor(AppTheme.Colors.statusWarning)
                Text(message)
                    .foregroundColor(.secondary)
                    .font(.footnote)
            }
        }
    }
}

enum CSVExporter {
    @MainActor static func export(events: [ActivityEvent], dataStore: LocalDataStore) -> String {
        var lines: [String] = ["app_name,start_time,end_time,duration_seconds,category"]
        let formatter = ISO8601DateFormatter()
        for event in events {
            let category = event.isIdle ? "Idle" : dataStore.categoryName(for: event.categoryId)
            let start = formatter.string(from: event.startTime)
            let end = formatter.string(from: event.endTime)
            let duration = Int(event.duration)
            let row = [event.appName, start, end, String(duration), category]
                .map { escapeCSV($0) }
                .joined(separator: ",")
            lines.append(row)
        }
        return lines.joined(separator: "\n")
    }

    private static func escapeCSV(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(escaped)\""
        }
        return value
    }
}

enum JSONExporter {
    @MainActor static func export(events: [ActivityEvent], dataStore: LocalDataStore) -> String {
        struct ExportEvent: Codable {
            let appName: String
            let startTime: String
            let endTime: String
            let durationSeconds: Int
            let category: String
        }

        let formatter = ISO8601DateFormatter()
        let payload = events.map { event in
            ExportEvent(
                appName: event.appName,
                startTime: formatter.string(from: event.startTime),
                endTime: formatter.string(from: event.endTime),
                durationSeconds: Int(event.duration),
                category: event.isIdle ? "Idle" : dataStore.categoryName(for: event.categoryId)
            )
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(payload) else {
            return "[]"
        }
        return String(decoding: data, as: UTF8.self)
    }
}

#Preview {
    let store = LocalDataStore()
    ContentView()
        .environmentObject(store)
        .environmentObject(ActivityViewModel(dataStore: store))
}

// MARK: - Command Palette

/// One entry in the ⌘K command palette. A navigation target, a project,
/// client, or category — everything the user might want to jump to.
struct CommandPaletteItem: Identifiable, Hashable {
    enum Kind {
        case screen(SidebarItem)
        case project(UUID)
        case client(UUID)
        case category(UUID)
    }

    let id: String
    let kind: Kind
    let title: String
    let subtitle: String
    let systemImage: String

    // Identity-based equality: `id` is already unique per item, so comparing
    // and hashing by id avoids having to make `Kind` conform to Hashable.
    static func == (lhs: CommandPaletteItem, rhs: CommandPaletteItem) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// ⌘K palette. Lists every navigable screen plus all projects, clients,
/// categories. Type-ahead filter uses a simple substring match.
struct CommandPaletteView: View {
    @EnvironmentObject private var dataStore: LocalDataStore
    @Binding var isPresented: Bool
    let onNavigate: (SidebarItem) -> Void

    @State private var query: String = ""
    @State private var selectedIndex: Int = 0
    @FocusState private var searchFocused: Bool

    private var allItems: [CommandPaletteItem] {
        var items: [CommandPaletteItem] = SidebarItem.allCases.map { item in
            let shortcut = item.shortcutKey.map { " · \u{2318}\($0)" } ?? ""
            return CommandPaletteItem(
                id: "screen-\(item.rawValue)",
                kind: .screen(item),
                title: item.label,
                subtitle: "Screen\(shortcut)",
                systemImage: item.systemImage
            )
        }
        for project in dataStore.projects where !project.archived {
            items.append(CommandPaletteItem(
                id: "project-\(project.id.uuidString)",
                kind: .project(project.id),
                title: project.name,
                subtitle: "Project",
                systemImage: "folder.fill"
            ))
        }
        for client in dataStore.clients where !client.archived {
            items.append(CommandPaletteItem(
                id: "client-\(client.id.uuidString)",
                kind: .client(client.id),
                title: client.name,
                subtitle: "Client",
                systemImage: "person.fill"
            ))
        }
        for category in dataStore.categories {
            items.append(CommandPaletteItem(
                id: "category-\(category.id.uuidString)",
                kind: .category(category.id),
                title: category.name,
                subtitle: "Category",
                systemImage: "tag.fill"
            ))
        }
        return items
    }

    private var filteredItems: [CommandPaletteItem] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return allItems }
        let q = trimmed.lowercased()
        return allItems.filter {
            $0.title.lowercased().contains(q) || $0.subtitle.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: AppTheme.Spacing.s) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                TextField("Jump to screen, project, client…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($searchFocused)
                    .onSubmit { commitSelection() }
                    .onChange(of: query) { _, _ in selectedIndex = 0 }
                Button(action: { isPresented = false }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Close palette")
            }
            .padding(AppTheme.Spacing.m)

            Divider()

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(filteredItems.enumerated()), id: \.element.id) { index, item in
                        paletteRow(item: item, isSelected: index == selectedIndex)
                            .onTapGesture { selectedIndex = index; commitSelection() }
                    }
                    if filteredItems.isEmpty {
                        Text("No matches")
                            .foregroundColor(.secondary)
                            .padding(AppTheme.Spacing.l)
                    }
                }
            }
            .frame(maxHeight: 400)
        }
        .frame(width: 560)
        .background(
            RoundedRectangle(cornerRadius: AppTheme.Radius.l)
                .fill(Color(NSColor.windowBackgroundColor))
        )
        .onAppear { searchFocused = true }
        .onKeyPress(.upArrow) {
            selectedIndex = max(0, selectedIndex - 1)
            return .handled
        }
        .onKeyPress(.downArrow) {
            selectedIndex = min(filteredItems.count - 1, selectedIndex + 1)
            return .handled
        }
    }

    @ViewBuilder
    private func paletteRow(item: CommandPaletteItem, isSelected: Bool) -> some View {
        HStack(spacing: AppTheme.Spacing.m) {
            Image(systemName: item.systemImage)
                .frame(width: 20)
                .foregroundColor(isSelected ? .white : .accentColor)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .foregroundColor(isSelected ? .white : .primary)
                Text(item.subtitle)
                    .font(.caption)
                    .foregroundColor(isSelected ? .white.opacity(0.8) : .secondary)
            }
            Spacer()
        }
        .padding(.horizontal, AppTheme.Spacing.m)
        .padding(.vertical, AppTheme.Spacing.s)
        .background(isSelected ? Color.accentColor : Color.clear)
    }

    private func commitSelection() {
        let filtered = filteredItems
        guard filtered.indices.contains(selectedIndex) else { return }
        let item = filtered[selectedIndex]
        switch item.kind {
        case .screen(let screen):
            onNavigate(screen)
        case .project:
            onNavigate(.projects)
        case .client:
            onNavigate(.clients)
        case .category:
            onNavigate(.rules)
        }
        isPresented = false
    }
}
