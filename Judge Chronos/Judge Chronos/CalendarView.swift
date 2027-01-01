import SwiftUI

struct CalendarView: View {
    @EnvironmentObject private var dataStore: LocalDataStore
    @State private var selectedDate = Date()
    @State private var viewMode: CalendarViewMode = .month

    enum CalendarViewMode: String, CaseIterable {
        case month = "Month"
        case week = "Week"
    }

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "Calendar", systemImage: "calendar") {
                HStack(spacing: AppTheme.Spacing.s) {
                    Button(action: { navigateDate(by: -1) }) {
                        Image(systemName: "chevron.left")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(viewMode == .month ? "Previous month" : "Previous week")

                    Text(headerTitle)
                        .font(.headline)
                        .frame(minWidth: 150)

                    Button(action: { navigateDate(by: 1) }) {
                        Image(systemName: "chevron.right")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(viewMode == .month ? "Next month" : "Next week")

                    Button("Today") { selectedDate = Date() }
                        .controlSize(.small)

                    Picker("View", selection: $viewMode) {
                        ForEach(CalendarViewMode.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 150)
                }
            }
            .padding()

            Divider()

            switch viewMode {
            case .month:
                MonthGridView(selectedDate: $selectedDate, dataStore: dataStore)
            case .week:
                WeekGridView(selectedDate: $selectedDate, dataStore: dataStore)
            }
        }
    }

    private var headerTitle: String {
        let formatter = DateFormatter()
        switch viewMode {
        case .month:
            formatter.dateFormat = "MMMM yyyy"
        case .week:
            formatter.dateFormat = "MMM d, yyyy"
        }
        return formatter.string(from: selectedDate)
    }

    private func navigateDate(by value: Int) {
        let component: Calendar.Component = viewMode == .month ? .month : .weekOfYear
        if let newDate = Calendar.current.date(byAdding: component, value: value, to: selectedDate) {
            selectedDate = newDate
        }
    }
}

// MARK: - Month Grid
struct MonthGridView: View {
    @Binding var selectedDate: Date
    @ObservedObject var dataStore: LocalDataStore

    private let calendar = Calendar.current
    private let dayNames = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    private var monthDays: [Date?] {
        guard let monthInterval = calendar.dateInterval(of: .month, for: selectedDate) else { return [] }
        let firstDay = monthInterval.start
        let firstWeekday = calendar.component(.weekday, from: firstDay) - 1

        var days: [Date?] = Array(repeating: nil, count: firstWeekday)

        var current = firstDay
        while current < monthInterval.end {
            days.append(current)
            current = calendar.date(byAdding: .day, value: 1, to: current) ?? current.addingTimeInterval(86400)
        }

        return days
    }

    var body: some View {
        VStack(spacing: 0) {
            // Day headers
            HStack(spacing: 0) {
                ForEach(dayNames, id: \.self) { day in
                    Text(day)
                        .font(.caption)
                        .fontWeight(.medium)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 8)

            // Calendar grid
            let columns = Array(repeating: GridItem(.flexible(), spacing: 1), count: 7)
            LazyVGrid(columns: columns, spacing: 1) {
                ForEach(Array(monthDays.enumerated()), id: \.offset) { _, date in
                    if let date = date {
                        MonthDayCell(date: date, isSelected: calendar.isDate(date, inSameDayAs: selectedDate), dataStore: dataStore)
                            .onTapGesture { selectedDate = date }
                    } else {
                        Color.clear
                            .frame(height: 80)
                    }
                }
            }

            Divider()

            // Day detail
            DayDetailView(date: selectedDate, dataStore: dataStore)
        }
    }
}

// MARK: - Month Day Cell
struct MonthDayCell: View {
    let date: Date
    let isSelected: Bool
    @ObservedObject var dataStore: LocalDataStore

    private var dayNumber: Int {
        Calendar.current.component(.day, from: date)
    }

    private var isToday: Bool {
        Calendar.current.isDateInToday(date)
    }

    private var daySessions: [Session] {
        let start = Calendar.current.startOfDay(for: date)
        guard let end = Calendar.current.date(byAdding: .day, value: 1, to: start) else { return [] }
        return dataStore.sessions.filter { $0.startTime >= start && $0.startTime < end && !$0.isIdle }
    }

    private var totalHours: Double {
        daySessions.reduce(0) { $0 + $1.duration } / 3600
    }

    private var projectColors: [Color] {
        projectSummary.map { $0.color }
    }

    /// Ordered (color, name, hours) per project that appeared on this day.
    /// Used both for the colored dots and for a native NSToolTip on hover so
    /// the user can peek which projects the row represents without opening
    /// the day detail pane.
    private var projectSummary: [(id: UUID, color: Color, name: String, hours: Double)] {
        let sessionsByProject = Dictionary(grouping: daySessions, by: { $0.projectId })
        let items: [(id: UUID, color: Color, name: String, hours: Double)] = sessionsByProject.compactMap { key, sessions in
            guard let pid = key,
                  let project = dataStore.projects.first(where: { $0.id == pid }) else { return nil }
            let hours = sessions.reduce(0) { $0 + $1.duration } / 3600
            return (pid, Color(hex: project.colorHex) ?? .gray, project.name, hours)
        }
        return items.sorted { $0.hours > $1.hours }.prefix(4).map { $0 }
    }

    private var tooltipText: String {
        guard !projectSummary.isEmpty else { return "" }
        return projectSummary.map { String(format: "%@: %.1fh", $0.name, $0.hours) }.joined(separator: "\n")
    }

    var body: some View {
        VStack(spacing: 4) {
            Text("\(dayNumber)")
                .font(.system(size: 12, weight: isToday ? .bold : .regular))
                .foregroundColor(isToday ? .accentColor : .primary)

            if totalHours > 0 {
                Text(String(format: "%.1fh", totalHours))
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)

                HStack(spacing: 2) {
                    ForEach(Array(projectColors.enumerated()), id: \.offset) { _, color in
                        Circle()
                            .fill(color)
                            .frame(width: 5, height: 5)
                    }
                }
            }

            Spacer()
        }
        .padding(4)
        .frame(height: 80)
        .background(isSelected ? Color.accentColor.opacity(AppTheme.Opacity.faint) : Color(NSColor.controlBackgroundColor))
        .border(isSelected ? Color.accentColor : Color.clear, width: 1)
        .help(tooltipText)
    }
}

// MARK: - Week Grid
struct WeekGridView: View {
    @Binding var selectedDate: Date
    @ObservedObject var dataStore: LocalDataStore

    private let calendar = Calendar.current

    private var weekDays: [Date] {
        guard let weekStart = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: selectedDate)) else { return [] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: weekStart) }
    }

    private var hours: [Int] {
        let prefs = dataStore.preferences
        let workStart = CalendarView.hourFromTimeString(prefs.workDayStart, fallback: 9)
        let workEnd = CalendarView.hourFromTimeString(prefs.workDayEnd, fallback: 17)

        var startHour = max(0, workStart - 2)
        var endHour = min(24, workEnd + 2)

        // Expand to cover any session that falls outside the work-hour window this week.
        if let weekStartDate = weekDays.first,
           let weekEndDate = calendar.date(byAdding: .day, value: 7, to: weekStartDate) {
            let weekSessions = dataStore.sessions.filter {
                $0.startTime >= weekStartDate && $0.startTime < weekEndDate && !$0.isIdle
            }
            for session in weekSessions {
                let sHour = calendar.component(.hour, from: session.startTime)
                let endDate = session.startTime.addingTimeInterval(session.duration)
                let eHour = calendar.component(.hour, from: endDate)
                startHour = min(startHour, sHour)
                // Add 1 so sessions ending mid-hour still have a row visible below.
                endHour = max(endHour, min(24, eHour + 1))
            }
        }

        if endHour <= startHour { endHour = min(24, startHour + 1) }
        return Array(startHour..<endHour)
    }

    var body: some View {
        ScrollView {
            HStack(alignment: .top, spacing: 0) {
                // Hour labels
                VStack(spacing: 0) {
                    ForEach(hours, id: \.self) { hour in
                        Text(String(format: "%02d:00", hour))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .frame(width: 40, height: 40, alignment: .topTrailing)
                            .padding(.trailing, 4)
                            .accessibilityLabel("\(hour) o'clock")
                    }
                }

                // Day columns
                ForEach(weekDays, id: \.self) { day in
                    WeekDayColumn(date: day, hours: hours, dataStore: dataStore)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

extension CalendarView {
    /// Parses a "HH:MM" preference string into an hour component. Used by calendar views
    /// so the display range tracks the user's actual workday instead of a fixed 6–22.
    static func hourFromTimeString(_ value: String, fallback: Int) -> Int {
        let parts = value.split(separator: ":")
        guard let first = parts.first, let hour = Int(first) else { return fallback }
        return max(0, min(23, hour))
    }
}

// MARK: - Week Day Column
struct WeekDayColumn: View {
    let date: Date
    let hours: [Int]
    @ObservedObject var dataStore: LocalDataStore

    private let calendar = Calendar.current

    private var daySessions: [Session] {
        let start = calendar.startOfDay(for: date)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        return dataStore.sessions.filter { $0.startTime >= start && $0.startTime < end && !$0.isIdle }
    }

    private var dayName: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE d"
        return formatter.string(from: date)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Day header
            Text(dayName)
                .font(.caption)
                .fontWeight(calendar.isDateInToday(date) ? .bold : .regular)
                .foregroundColor(calendar.isDateInToday(date) ? .accentColor : .primary)
                .padding(.bottom, 4)

            // Hour slots
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    ForEach(hours, id: \.self) { _ in
                        Rectangle()
                            .fill(Color.gray.opacity(AppTheme.Opacity.faint))
                            .frame(height: 40)
                            .border(Color.gray.opacity(AppTheme.Opacity.subtle), width: 0.5)
                    }
                }

                // "Now" indicator — only on today's column and only if current
                // time falls inside the displayed hour range.
                if calendar.isDateInToday(date), let offset = nowOffset {
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(Color.red)
                            .frame(height: 1.5)
                        Circle()
                            .fill(Color.red)
                            .frame(width: 7, height: 7)
                            .offset(x: -3.5)
                    }
                    .offset(y: offset)
                    .accessibilityLabel("Current time")
                }

                // Session blocks
                ForEach(daySessions) { session in
                    SessionBlock(session: session, dayStart: calendar.startOfDay(for: date), firstHour: hours.first ?? 6, dataStore: dataStore)
                }
            }
        }
    }

    /// Pixel offset of "now" inside the hour grid, or nil if now is outside the
    /// displayed range. Each hour slot is 40pt tall.
    private var nowOffset: CGFloat? {
        let first = hours.first ?? 0
        let last = (hours.last ?? 23) + 1
        let nowHourFraction = Double(calendar.component(.hour, from: Date())) +
                              Double(calendar.component(.minute, from: Date())) / 60
        guard nowHourFraction >= Double(first), nowHourFraction <= Double(last) else { return nil }
        return CGFloat(nowHourFraction - Double(first)) * 40
    }
}

// MARK: - Session Block
struct SessionBlock: View {
    let session: Session
    let dayStart: Date
    let firstHour: Int
    @ObservedObject var dataStore: LocalDataStore

    private var yOffset: CGFloat {
        let sessionStart = session.startTime.timeIntervalSince(dayStart)
        let hourOffset = sessionStart / 3600 - Double(firstHour)
        return CGFloat(hourOffset) * 40
    }

    private var height: CGFloat {
        max(4, CGFloat(session.duration / 3600) * 40)
    }

    private var color: Color {
        if let projectId = dataStore.effectiveProjectId(for: session),
           let project = dataStore.projects.first(where: { $0.id == projectId }) {
            return Color(hex: project.colorHex) ?? .accentColor
        }
        return .accentColor
    }

    /// Pick a foreground color that stays legible on top of the project color.
    /// Uses perceived luminance (sRGB-weighted) rather than a fixed `.white` so
    /// light project colors don't produce a WCAG-failing contrast.
    private var readableForeground: Color {
        let base = color.opacity(0.7)
        #if canImport(AppKit)
        let ns = NSColor(base).usingColorSpace(.deviceRGB) ?? NSColor(base)
        let luminance = 0.299 * ns.redComponent + 0.587 * ns.greenComponent + 0.114 * ns.blueComponent
        return luminance > 0.6 ? .black : .white
        #else
        return .white
        #endif
    }

    private var accessibilitySummary: String {
        let minutes = Int(session.duration / 60)
        let time = DateFormatter.localizedString(from: session.startTime, dateStyle: .none, timeStyle: .short)
        return "\(session.sourceApp), \(minutes) minutes, starting \(time)"
    }

    var body: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(color.opacity(0.7))
            .frame(height: height)
            .overlay(
                Text(session.sourceApp)
                    .font(.caption2)
                    .foregroundColor(readableForeground)
                    .lineLimit(1)
                    .padding(.horizontal, 2),
                alignment: .topLeading
            )
            .offset(y: yOffset)
            .padding(.horizontal, 1)
            .accessibilityElement()
            .accessibilityLabel(accessibilitySummary)
    }
}

// MARK: - Day Detail
struct DayDetailView: View {
    let date: Date
    @ObservedObject var dataStore: LocalDataStore

    /// Collapsed mode shows a horizontal summary strip (preview). Expanded mode
    /// reveals a full vertical list of all sessions so users don't have to
    /// horizontally scroll past 20+ items on busy days.
    @State private var isExpanded: Bool = false

    private var daySessions: [Session] {
        let start = Calendar.current.startOfDay(for: date)
        guard let end = Calendar.current.date(byAdding: .day, value: 1, to: start) else { return [] }
        return dataStore.sessions
            .filter { $0.startTime >= start && $0.startTime < end && !$0.isIdle }
            .sorted { $0.startTime < $1.startTime }
    }

    private var totalHours: Double {
        daySessions.reduce(0) { $0 + $1.duration } / 3600
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            HStack {
                Text({
                    let f = DateFormatter()
                    f.dateStyle = .full
                    return f.string(from: date)
                }())
                    .font(.headline)
                Text("\u{2022}")
                    .foregroundColor(.secondary)
                Text(String(format: "%.1f hours", totalHours))
                    .foregroundColor(.secondary)
                if !daySessions.isEmpty {
                    Text("\u{2022}")
                        .foregroundColor(.secondary)
                    Text("\(daySessions.count) sessions")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                if !daySessions.isEmpty {
                    Button(action: { isExpanded.toggle() }) {
                        Label(isExpanded ? "Collapse" : "Expand",
                              systemImage: isExpanded ? "chevron.up" : "chevron.down")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(isExpanded ? "Collapse session list" : "Expand session list")
                }
            }
            .padding(.horizontal)
            .padding(.top, AppTheme.Spacing.s)

            if daySessions.isEmpty {
                Text("No activity recorded for this day")
                    .foregroundColor(.secondary)
                    .font(.caption)
                    .padding(.horizontal)
            } else if isExpanded {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(daySessions) { session in
                            HStack {
                                Text(Formatting.formatTime(session.startTime))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .frame(width: 70, alignment: .leading)
                                Text(session.sourceApp)
                                    .font(.caption)
                                    .lineLimit(1)
                                Spacer()
                                Text(Formatting.formatDuration(session.duration))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .monospacedDigit()
                            }
                            .padding(.horizontal, AppTheme.Spacing.s)
                            .padding(.vertical, 2)
                        }
                    }
                    .padding(.horizontal)
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: AppTheme.Spacing.xs) {
                        ForEach(daySessions.prefix(20)) { session in
                            VStack(spacing: 2) {
                                Text(session.sourceApp)
                                    .font(.caption2)
                                    .lineLimit(1)
                                Text(Formatting.formatDuration(session.duration))
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            .padding(AppTheme.Spacing.xs)
                            .background(Color(NSColor.controlBackgroundColor))
                            .cornerRadius(AppTheme.Radius.s)
                        }
                        if daySessions.count > 20 {
                            Button("+\(daySessions.count - 20) more") { isExpanded = true }
                                .buttonStyle(.borderless)
                                .font(.caption)
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
        .frame(minHeight: 80, maxHeight: isExpanded ? 280 : 80)
    }
}
