import SwiftUI
import UniformTypeIdentifiers
import PDFKit

struct ReportBuilderView: View {
    @EnvironmentObject private var dataStore: LocalDataStore
    
    // Report Configuration
    @State private var selectedTemplate: ReportTemplate = .timesheet
    @State private var startDate = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
    @State private var endDate = Date()
    @State private var selectedProjectIds: Set<UUID> = []
    @State private var includeSubprojects = true
    @State private var groupBy: GroupingOption = .day
    @State private var companyName = ""
    @State private var clientName = ""
    @State private var notes = ""
    @State private var hourlyRate: String = ""
    @State private var taxRate: String = ""
    @State private var showBillableOnly = false
    
    // UI State
    @State private var isGenerating = false
    @State private var showingPreview = false
    @State private var generatedPDF: PDFDocument?
    @State private var exportData: Data?
    @State private var exportFormat: ExportFormat?
    @State private var showingExportSheet = false

    /// Returns a human-readable error string if the invoice template has invalid rates.
    /// Only runs when the invoice template is selected — other templates don't read these fields.
    private var invoiceBlockingError: String? {
        guard selectedTemplate == .invoice else { return nil }
        let errors = InvoiceDetailsSection.validationErrors(hourlyRate: hourlyRate, taxRate: taxRate)
        return errors.isEmpty ? nil : errors.joined(separator: " ")
    }
    
    enum ExportFormat: String, CaseIterable {
        case pdf = "PDF"
        case csv = "CSV (Excel-compatible)"
        case html = "HTML"
        
        var fileExtension: String {
            switch self {
            case .pdf: return "pdf"
            case .csv: return "csv"
            case .html: return "html"
            }
        }
        
        var utType: UTType {
            switch self {
            case .pdf: return .pdf
            case .csv: return .commaSeparatedText
            case .html: return .html
            }
        }
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Header
            HStack {
                Image(systemName: "doc.text")
                    .font(.title2)
                Text("Report Builder")
                    .font(.title2)
                    .accessibilityIdentifier("report-builder-title")
                Spacer()
            }
            
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    // Template Selection
                    TemplateSection(
                        selectedTemplate: $selectedTemplate
                    )
                    
                    // Date Range
                    DateRangeSection(
                        startDate: $startDate,
                        endDate: $endDate
                    )
                    
                    // Project Selection
                    ProjectSelectionSection(
                        projects: dataStore.projects,
                        selectedIds: $selectedProjectIds,
                        includeSubprojects: $includeSubprojects
                    )
                    
                    // Grouping
                    GroupingSection(
                        groupBy: $groupBy
                    )
                    
                    // Invoice Details (conditional)
                    if selectedTemplate == .invoice {
                        InvoiceDetailsSection(
                            companyName: $companyName,
                            clientName: $clientName,
                            hourlyRate: $hourlyRate,
                            taxRate: $taxRate,
                            notes: $notes,
                            showBillableOnly: $showBillableOnly
                        )
                    }
                    
                    // Preview Summary
                    PreviewSummarySection(
                        config: currentConfiguration(),
                        dataStore: dataStore
                    )
                }
                .padding()
            }
            
            // Inline validation banner — shown when invoice fields are invalid so the
            // user understands why Preview/Export are disabled.
            if let error = invoiceBlockingError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundColor(.orange)
                    .padding(.horizontal)
                    .accessibilityLabel("Invoice validation error: \(error)")
            }

            // Action Buttons
            HStack(spacing: 12) {
                if isGenerating {
                    ProgressView()
                        .controlSize(.small)
                    Text("Generating…")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Button("Preview") {
                    guard invoiceBlockingError == nil else { return }
                    generatePreview()
                }
                .disabled(isGenerating || invoiceBlockingError != nil)
                .help(invoiceBlockingError ?? "Generate a PDF preview of the report")

                Spacer()

                Menu("Export") {
                    Button("Export as PDF") {
                        exportFormat = .pdf
                        generateExport()
                    }
                    Button("Export as CSV (Excel-compatible)") {
                        exportFormat = .csv
                        generateExport()
                    }
                    Button("Export as HTML") {
                        exportFormat = .html
                        generateExport()
                    }
                }
                .disabled(isGenerating || invoiceBlockingError != nil)
                .buttonStyle(.borderedProminent)
                .help(invoiceBlockingError ?? "Export the report")
            }
            .padding()
        }
        .sheet(isPresented: $showingPreview) {
            if let pdf = generatedPDF {
                PDFPreviewSheet(pdf: pdf)
            }
        }
        .sheet(isPresented: $showingExportSheet) {
            if let data = exportData {
                ExportSheet(data: data, format: exportFormat ?? .pdf, config: currentConfiguration())
            }
        }
        .accessibilityIdentifier("report-builder-screen")
    }
    
    // MARK: - Configuration
    private func currentConfiguration() -> ReportConfiguration {
        let calendar = Calendar.current
        let normalizedStart = calendar.startOfDay(for: startDate)
        let normalizedEndDay = calendar.startOfDay(for: endDate)
        let normalizedEnd = calendar.date(byAdding: .day, value: 1, to: normalizedEndDay) ?? endDate
        return ReportConfiguration(
            template: selectedTemplate,
            startDate: normalizedStart,
            endDate: normalizedEnd,
            projectIds: Array(selectedProjectIds),
            includeSubprojects: includeSubprojects,
            groupBy: groupBy,
            companyName: companyName,
            companyLogo: nil,
            clientName: clientName,
            notes: notes,
            hourlyRate: Double(hourlyRate),
            taxRate: Double(taxRate),
            showBillableOnly: showBillableOnly
        )
    }
    
    // MARK: - Actions
    private func generatePreview() {
        isGenerating = true

        Task { @MainActor in
            let config = currentConfiguration()
            generatedPDF = PDFReportGenerator.shared.generateReport(
                config: config,
                dataStore: dataStore
            )
            showingPreview = generatedPDF != nil
            isGenerating = false
        }
    }
    
    private func generateExport() {
        guard let format = exportFormat else { return }
        isGenerating = true

        Task { @MainActor in
            let config = currentConfiguration()
            var data: Data?

            switch format {
            case .pdf:
                if let pdf = PDFReportGenerator.shared.generateReport(config: config, dataStore: dataStore) {
                    data = pdf.dataRepresentation()
                }
            case .csv:
                data = DelimitedReportGenerator.shared.generateCSVReport(config: config, dataStore: dataStore)
            case .html:
                data = DelimitedReportGenerator.shared.generateHTMLReport(config: config, dataStore: dataStore)
            }

            exportData = data
            isGenerating = false

            showingExportSheet = true
        }
    }
    
    private func generateFileName(for format: ExportFormat) -> String {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let dateStr = dateFormatter.string(from: Date())
        let templateStr = selectedTemplate.rawValue.lowercased().replacingOccurrences(of: " ", with: "_")
        return "judge_chronos_\(templateStr)_\(dateStr).\(format.fileExtension)"
    }
}

// MARK: - Template Section
struct TemplateSection: View {
    @Binding var selectedTemplate: ReportTemplate
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Template")
                .font(.headline)
            
            Picker("Template", selection: $selectedTemplate) {
                ForEach(ReportTemplate.allCases, id: \.self) { template in
                    Text(template.rawValue).tag(template)
                }
            }
            .pickerStyle(.segmented)
            
            Text(templateDescription(selectedTemplate))
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }
    
    private func templateDescription(_ template: ReportTemplate) -> String {
        switch template {
        case .invoice:
            return "Professional invoice with line items, rates, and totals"
        case .timesheet:
            return "Detailed timesheet showing all time entries"
        case .detailedLog:
            return "Complete activity log with all metadata"
        case .projectSummary:
            return "Summary report grouped by project"
        case .productivityReport:
            return "Analytics and productivity insights"
        }
    }
}

// MARK: - Date Range Section
struct DateRangeSection: View {
    @Binding var startDate: Date
    @Binding var endDate: Date
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Date Range")
                    .font(.headline)
                Spacer()
                // Presets collapsed into a dropdown so they stop competing
                // visually with the date pickers.
                Menu("Presets") {
                    Button("Today") { applyToday() }
                    Button("This Week") { applyThisWeek() }
                    Button("This Month") { applyThisMonth() }
                    Divider()
                    Button("Last 7 Days") { applyLastDays(7) }
                    Button("Last 30 Days") { applyLastDays(30) }
                    Button("Last 90 Days") { applyLastDays(90) }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            HStack(spacing: 16) {
                DatePicker("Start", selection: $startDate, displayedComponents: .date)
                DatePicker("End", selection: $endDate, displayedComponents: .date)
            }
        }
    }

    private func applyToday() {
        startDate = Calendar.current.startOfDay(for: Date())
        endDate = Date()
    }
    private func applyThisWeek() {
        startDate = Calendar.current.date(from: Calendar.current.dateComponents([.yearForWeekOfYear, .weekOfYear], from: Date())) ?? Date()
        endDate = Date()
    }
    private func applyThisMonth() {
        let components = Calendar.current.dateComponents([.year, .month], from: Date())
        startDate = Calendar.current.date(from: components) ?? Date()
        endDate = Date()
    }
    private func applyLastDays(_ days: Int) {
        startDate = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        endDate = Date()
    }
}

struct PresetButton: View {
    let title: String
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }
}

// MARK: - Project Selection Section
struct ProjectSelectionSection: View {
    let projects: [Project]
    @Binding var selectedIds: Set<UUID>
    @Binding var includeSubprojects: Bool
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Projects")
                .font(.headline)
            
            if projects.isEmpty {
                Text("No projects created yet")
                    .foregroundColor(.secondary)
                    .font(.caption)
            } else {
                // All projects toggle
                Toggle("All Projects", isOn: .init(
                    get: { selectedIds.isEmpty },
                    set: { isAll in
                        if isAll {
                            selectedIds.removeAll()
                        }
                    }
                ))
                
                // Individual project toggles
                if !selectedIds.isEmpty || true {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(projects) { project in
                                ProjectToggleChip(
                                    project: project,
                                    isSelected: selectedIds.contains(project.id)
                                ) {
                                    if selectedIds.contains(project.id) {
                                        selectedIds.remove(project.id)
                                    } else {
                                        selectedIds.insert(project.id)
                                    }
                                }
                            }
                        }
                    }
                    .frame(height: 40)
                }
                
                if !selectedIds.isEmpty {
                    Toggle("Include subprojects", isOn: $includeSubprojects)
                        .font(.caption)
                }
            }
        }
    }
}

struct ProjectToggleChip: View {
    let project: Project
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Circle()
                    .fill(Color(hex: project.colorHex) ?? .gray)
                    .frame(width: 8, height: 8)
                Text(project.name)
                    .font(.caption)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(isSelected ? Color.accentColor.opacity(0.2) : Color(NSColor.controlBackgroundColor))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 1)
            )
            .cornerRadius(14)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Grouping Section
struct GroupingSection: View {
    @Binding var groupBy: GroupingOption
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Group By")
                .font(.headline)
            
            Picker("Grouping", selection: $groupBy) {
                ForEach(GroupingOption.allCases, id: \.self) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            .pickerStyle(.segmented)
        }
    }
}

// MARK: - Invoice Details Section
struct InvoiceDetailsSection: View {
    @Binding var companyName: String
    @Binding var clientName: String
    @Binding var hourlyRate: String
    @Binding var taxRate: String
    @Binding var notes: String
    @Binding var showBillableOnly: Bool

    /// Non-negative numeric-or-empty check. Empty is allowed; this lets the user
    /// clear the field without the form screaming at them mid-edit.
    private static func isValidRate(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return true }
        guard let value = Double(trimmed) else { return false }
        return value >= 0 && value.isFinite
    }

    private var hourlyRateValid: Bool { Self.isValidRate(hourlyRate) }
    private var taxRateValid: Bool { Self.isValidRate(taxRate) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Invoice Details")
                .font(.headline)

            TextField("Your Company Name", text: $companyName)
                .textFieldStyle(.roundedBorder)

            TextField("Client Name", text: $clientName)
                .textFieldStyle(.roundedBorder)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    TextField("Hourly Rate", text: $hourlyRate)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Hourly rate in dollars")
                    Text("$")
                }
                if !hourlyRateValid {
                    Label("Enter a non-negative number (e.g. 85 or 85.50)", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    TextField("Tax Rate", text: $taxRate)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Tax rate percent")
                    Text("%")
                }
                if !taxRateValid {
                    Label("Enter a non-negative number (e.g. 7.25)", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            }

            Toggle("Billable projects only", isOn: $showBillableOnly)

            TextEditor(text: $notes)
                .frame(height: 60)
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(Color.secondary.opacity(0.2))
                )
        }
    }
}

/// Exposes validation helpers to the parent view so the Preview / Export buttons
/// can short-circuit when the user has entered garbage in the invoice section.
extension InvoiceDetailsSection {
    static func validationErrors(hourlyRate: String, taxRate: String) -> [String] {
        var errors: [String] = []
        if !isValidRate(hourlyRate) { errors.append("Hourly rate must be a non-negative number.") }
        if !isValidRate(taxRate) { errors.append("Tax rate must be a non-negative number.") }
        return errors
    }
}

// MARK: - Preview Summary Section
struct PreviewSummarySection: View {
    let config: ReportConfiguration
    @ObservedObject var dataStore: LocalDataStore
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Summary")
                .font(.headline)
            
            let sessions = ReportSessionQuery.sessions(for: config, dataStore: dataStore)
            let totalHours = sessions.reduce(0) { $0 + $1.duration } / 3600
            
            HStack(spacing: 20) {
                StatBox(title: "Sessions", value: "\(sessions.count)")
                StatBox(title: "Total Hours", value: String(format: "%.1f", totalHours))
                StatBox(title: "Projects", value: "\(Set(sessions.compactMap { $0.projectId }).count)")
            }
        }
    }
}

struct StatBox: View {
    let title: String
    let value: String
    
    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 24, weight: .bold))
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(8)
    }
}

// MARK: - Preview Sheet
struct PDFPreviewSheet: View {
    let pdf: PDFDocument
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Preview")
                    .font(.headline)
                Spacer()
                Button(action: { openInPreviewApp() }) {
                    Label("Open in Preview", systemImage: "arrow.up.forward.app")
                }
                .help("Open this PDF in the macOS Preview app for full controls")
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()

            PDFKitView(document: pdf)
        }
        // Min frame keeps it usable on small displays; ideal is larger.
        // No fixed max — the sheet follows the window so the user can resize.
        .frame(minWidth: 600, idealWidth: 900, minHeight: 500, idealHeight: 720)
    }

    private func openInPreviewApp() {
        guard let data = pdf.dataRepresentation() else { return }
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("judge-chronos-preview-\(UUID().uuidString.prefix(8)).pdf")
        do {
            try data.write(to: tempURL)
            NSWorkspace.shared.open(tempURL)
        } catch {
            ToastCenter.shared.error("Could not open preview: \(error.localizedDescription)")
        }
    }
}

struct PDFKitView: NSViewRepresentable {
    let document: PDFDocument
    
    func makeNSView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.document = document
        pdfView.autoScales = true
        return pdfView
    }
    
    func updateNSView(_ nsView: PDFView, context: Context) {
        nsView.document = document
    }
}

// MARK: - Export Sheet
struct ExportSheet: View {
    let data: Data
    let format: ReportBuilderView.ExportFormat
    let config: ReportConfiguration
    @Environment(\.dismiss) private var dismiss

    /// User-editable filename, pre-populated with a template-aware suggestion.
    @State private var filename: String = ""

    /// Persisted bookmark data of the last directory the user saved into,
    /// so repeated exports remember the destination instead of defaulting
    /// to Downloads every time. Uses a security-scoped bookmark so the
    /// sandboxed save panel can reopen it later.
    @AppStorage("exportLastDirectoryBookmark") private var lastDirectoryBookmark: Data = Data()

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.m) {
            Text("Export Report")
                .font(.title2)
                .fontWeight(.semibold)
            Text("Your report is ready to save.")
                .foregroundColor(.secondary)

            VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                Text("Filename")
                    .font(.caption)
                    .foregroundColor(.secondary)
                HStack(spacing: 4) {
                    TextField("filename", text: $filename)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Export filename")
                    Text(".\(format.fileExtension)")
                        .foregroundColor(.secondary)
                        .font(.callout)
                }
            }

            HStack(spacing: AppTheme.Spacing.m) {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save") { saveFile() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(filename.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(AppTheme.Spacing.l)
        .frame(width: 460)
        .onAppear {
            if filename.isEmpty { filename = defaultFileName() }
        }
    }

    private func saveFile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [format.utType]
        let trimmed = filename.trimmingCharacters(in: .whitespaces)
        panel.nameFieldStringValue = trimmed.isEmpty ? defaultFileName() : trimmed

        if let url = resolveLastDirectory() {
            panel.directoryURL = url
        }

        panel.begin { result in
            if result == .OK, let url = panel.url {
                do {
                    try data.write(to: url)
                    rememberDirectory(url.deletingLastPathComponent())
                    ToastCenter.shared.success("Exported to \(url.lastPathComponent)")
                } catch {
                    ToastCenter.shared.error("Export failed: \(error.localizedDescription)")
                }
            }
            dismiss()
        }
    }

    private func defaultFileName() -> String {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let dateStr = dateFormatter.string(from: Date())
        let templateStr = config.template.rawValue.lowercased().replacingOccurrences(of: " ", with: "_")
        return "judge_chronos_\(templateStr)_\(dateStr)"
    }

    private func resolveLastDirectory() -> URL? {
        guard !lastDirectoryBookmark.isEmpty else { return nil }
        var isStale = false
        let url = try? URL(
            resolvingBookmarkData: lastDirectoryBookmark,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        )
        return url
    }

    private func rememberDirectory(_ url: URL) {
        if let bookmark = try? url.bookmarkData(options: [.withSecurityScope]) {
            lastDirectoryBookmark = bookmark
        }
    }
}

// MARK: - Recent Export Model
struct RecentExport: Identifiable {
    let id = UUID()
    let date: Date
    let template: ReportTemplate
    let format: ReportBuilderView.ExportFormat
    let fileName: String
}

// MARK: - Preview
#Preview {
    ReportBuilderView()
        .environmentObject(LocalDataStore.shared)
        .frame(width: 700, height: 800)
}
