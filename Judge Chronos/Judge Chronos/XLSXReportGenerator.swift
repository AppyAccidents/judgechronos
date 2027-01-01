import Foundation

private extension ReportConfiguration {
    var delimitedDisplayEndDate: Date {
        let calendar = Calendar.current
        let startOfEnd = calendar.startOfDay(for: endDate)
        if endDate == startOfEnd {
            return calendar.date(byAdding: .day, value: -1, to: endDate) ?? endDate
        }
        return endDate
    }
}

@MainActor
final class DelimitedReportGenerator {
    static let shared = DelimitedReportGenerator()

    private init() {}

    func generateCSVReport(
        config: ReportConfiguration,
        dataStore: LocalDataStore
    ) -> Data? {
        let sessions = ReportSessionQuery.sessions(for: config, dataStore: dataStore)
            .sorted { $0.startTime < $1.startTime }

        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .short
        dateFormatter.timeStyle = .short

        var lines: [String] = [
            [
                "Date",
                "Project",
                "Description",
                "Source",
                "Start Time",
                "End Time",
                "Duration (hours)",
                "Billable"
            ].joined(separator: ",")
        ]

        for session in sessions {
            let row = [
                dateFormatter.string(from: session.startTime),
                dataStore.effectiveProjectName(for: session),
                session.lastWindowTitle ?? session.sourceApp,
                session.sourceLabel,
                dateFormatter.string(from: session.startTime),
                dateFormatter.string(from: session.endTime),
                String(format: "%.2f", session.duration / 3600),
                ReportSessionQuery.isBillable(session, dataStore: dataStore) ? "Yes" : "No"
            ]
            lines.append(row.map(escapeCSV).joined(separator: ","))
        }

        lines.append("")
        lines.append("SUMMARY")
        lines.append("Project,Total Hours")

        let projectTotals = Dictionary(grouping: sessions) { dataStore.effectiveProjectName(for: $0) }
            .map { (project: $0.key, hours: $0.value.reduce(0) { $0 + $1.duration } / 3600) }
            .sorted { $0.hours > $1.hours }

        for item in projectTotals {
            lines.append([item.project, String(format: "%.2f", item.hours)].map(escapeCSV).joined(separator: ","))
        }

        return lines.joined(separator: "\n").data(using: .utf8)
    }

    func generateHTMLReport(
        config: ReportConfiguration,
        dataStore: LocalDataStore
    ) -> Data? {
        let sessions = ReportSessionQuery.sessions(for: config, dataStore: dataStore)
            .sorted { $0.startTime < $1.startTime }

        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .medium
        dateFormatter.timeStyle = .short

        var html = """
        <!DOCTYPE html>
        <html>
        <head>
            <meta charset="UTF-8">
            <title>Judge Chronos Report</title>
            <style>
                body { font-family: -apple-system, BlinkMacSystemFont, sans-serif; margin: 40px; color: #0f172a; }
                h1 { color: #0f172a; border-bottom: 2px solid #1d4ed8; padding-bottom: 10px; }
                table { width: 100%; border-collapse: collapse; margin: 20px 0; }
                th { background: #1d4ed8; color: white; padding: 12px; text-align: left; }
                td { padding: 10px; border-bottom: 1px solid #ddd; vertical-align: top; }
                tr:nth-child(even) { background: #f8fafc; }
                .summary { background: #eff6ff; padding: 20px; border-radius: 8px; margin-top: 30px; }
                .total { font-weight: bold; font-size: 1.1em; }
            </style>
        </head>
        <body>
            <h1>Judge Chronos Report</h1>
            <p>Period: \(dateFormatter.string(from: config.startDate)) - \(dateFormatter.string(from: config.delimitedDisplayEndDate))</p>
            <table>
                <thead>
                    <tr>
                        <th>Date</th>
                        <th>Project</th>
                        <th>Description</th>
                        <th>Source</th>
                        <th>Start</th>
                        <th>End</th>
                        <th>Duration</th>
                        <th>Billable</th>
                    </tr>
                </thead>
                <tbody>
        """

        for session in sessions {
            html += """
                    <tr>
                        <td>\(escapeHTML(dateFormatter.string(from: session.startTime)))</td>
                        <td>\(escapeHTML(dataStore.effectiveProjectName(for: session)))</td>
                        <td>\(escapeHTML(session.lastWindowTitle ?? session.sourceApp))</td>
                        <td>\(escapeHTML(session.sourceLabel))</td>
                        <td>\(escapeHTML(dateFormatter.string(from: session.startTime)))</td>
                        <td>\(escapeHTML(dateFormatter.string(from: session.endTime)))</td>
                        <td>\(escapeHTML(formatDuration(session.duration)))</td>
                        <td>\(ReportSessionQuery.isBillable(session, dataStore: dataStore) ? "Yes" : "No")</td>
                    </tr>
            """
        }

        let totalHours = sessions.reduce(0) { $0 + $1.duration } / 3600
        html += """
                </tbody>
            </table>
            <div class="summary">
                <p class="total">Total Hours: \(String(format: "%.2f", totalHours))</p>
            </div>
        </body>
        </html>
        """

        return html.data(using: .utf8)
    }

    private func escapeCSV(_ value: String) -> String {
        var escaped = value
        if escaped.contains(",") || escaped.contains("\"") || escaped.contains("\n") {
            escaped = escaped.replacingOccurrences(of: "\"", with: "\"\"")
            escaped = "\"\(escaped)\""
        }
        return escaped
    }

    private func escapeHTML(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private func formatDuration(_ duration: TimeInterval) -> String {
        let hours = Int(duration) / 3600
        let minutes = (Int(duration) % 3600) / 60
        return String(format: "%d:%02d", hours, minutes)
    }
}

typealias XLSXReportGenerator = DelimitedReportGenerator

private extension Session {
    var sourceLabel: String {
        switch source {
        case .appUsage:
            return "Apps"
        case .browser:
            return "Browser"
        case .call:
            return "Calls"
        case .calendar:
            return "Calendar"
        case .idle:
            return "Idle"
        }
    }
}
