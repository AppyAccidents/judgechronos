import SwiftUI

// MARK: - Project Tree Node
struct ProjectNode: Identifiable {
    let id: UUID
    let project: Project
    var children: [ProjectNode]
    var level: Int
    var isExpanded: Bool
}

// MARK: - Project Hierarchy View
struct ProjectHierarchyView: View {
    @EnvironmentObject private var dataStore: LocalDataStore
    @State private var expandedProjectIds: Set<UUID> = []
    @State private var selectedProjectId: UUID?
    @State private var showingAddSheet = false
    @State private var editingProject: Project?
    @State private var draggedProject: Project?
    @State private var dropTargetId: UUID?
    @State private var searchText = ""
    @State private var showArchived = false
    @State private var projectPendingDeletion: Project?
    
    private var projectTree: [ProjectNode] {
        buildTree(projects: filteredProjects, parentId: nil, level: 0)
    }
    
    private var filteredProjects: [Project] {
        let base = showArchived ? dataStore.projects : dataStore.projects.filter { !$0.archived }
        guard !searchText.isEmpty else { return base }
        return base.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            searchBar
            projectList
            bottomToolbar
        }
        .sheet(isPresented: $showingAddSheet) {
            ProjectEditorView(project: nil) { newProject in
                dataStore.addProject(newProject)
                showingAddSheet = false
            }
        }
        .sheet(item: $editingProject) { project in
            ProjectEditorView(project: project) { updated in
                dataStore.updateProject(updated)
                editingProject = nil
            }
        }
        .modifier(DeleteProjectConfirmationModifier(
            pendingDeletion: $projectPendingDeletion,
            selectedProjectId: $selectedProjectId,
            onConfirm: { project in dataStore.deleteProject(project) },
            titleProvider: deletionPromptTitle,
            messageProvider: deletionPromptMessage
        ))
    }

    @ViewBuilder private var searchBar: some View {
        HStack {
            Image(systemName: "magnifyingglass")
                .foregroundColor(.secondary)
                .accessibilityHidden(true)
            TextField("Search projects...", text: $searchText)
                .textFieldStyle(.plain)
                .accessibilityLabel("Search projects")
            if !searchText.isEmpty {
                Button(action: { searchText = "" }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
            Toggle("Show Archived", isOn: $showArchived)
                .toggleStyle(.checkbox)
        }
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
    }

    @ViewBuilder private var projectList: some View {
        List {
            ForEach(projectTree) { node in
                ProjectNodeView(
                    node: node,
                    expandedIds: $expandedProjectIds,
                    selectedId: $selectedProjectId,
                    dropTargetId: $dropTargetId,
                    onExpandToggle: { toggleExpansion(node.id) },
                    onSelect: { selectedProjectId = node.id },
                    onEdit: { editingProject = node.project },
                    onDelete: { deleteProject(node.project) },
                    onDrop: { handleDrop(dropped: $0, onto: node.project) },
                    onDropAbove: { handleReorder(dropped: $0, relativeTo: node.project, insertBefore: true) },
                    onDropBelow: { handleReorder(dropped: $0, relativeTo: node.project, insertBefore: false) },
                    resolveDroppedProject: { id in dataStore.projects.first(where: { $0.id == id }) }
                )
                .listRowBackground(selectedProjectId == node.id ? Color.accentColor.opacity(0.1) : Color.clear)
            }

            if projectTree.isEmpty {
                EmptyProjectsView()
            }
        }
        .listStyle(.plain)
    }

    @ViewBuilder private var bottomToolbar: some View {
        HStack {
            Button(action: { showingAddSheet = true }) {
                Label("Add Project", systemImage: "plus")
            }
            Spacer()
            if let selectedId = selectedProjectId,
               let project = dataStore.projects.first(where: { $0.id == selectedId }) {
                Text("\(project.name) selected")
                    .foregroundColor(.secondary)
                    .font(.caption)
            }
        }
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
    }

    private func childCount(of project: Project) -> Int {
        dataStore.projects.filter { $0.parentId == project.id }.count
    }

    private func sessionCount(for project: Project) -> Int {
        dataStore.sessions.filter { $0.projectId == project.id }.count
    }

    private func deletionPromptTitle(for project: Project?) -> String {
        guard let project = project else { return "" }
        return "Delete \u{201C}\(project.name)\u{201D}?"
    }

    private func deletionPromptMessage(for project: Project) -> String {
        var lines: [String] = []
        let children = childCount(of: project)
        let sessions = sessionCount(for: project)
        if children > 0 {
            lines.append("\(children) sub-project\(children == 1 ? "" : "s") will be orphaned.")
        }
        if sessions > 0 {
            lines.append("\(sessions) time entr\(sessions == 1 ? "y" : "ies") will lose their project assignment.")
        }
        lines.append("This cannot be undone.")
        return lines.joined(separator: " ")
    }
    
    // MARK: - Tree Building
    private func buildTree(projects: [Project], parentId: UUID?, level: Int) -> [ProjectNode] {
        projects
            .filter { $0.parentId == parentId }
            .sorted { $0.createdAt < $1.createdAt }
            .map { project in
                ProjectNode(
                    id: project.id,
                    project: project,
                    children: buildTree(projects: projects, parentId: project.id, level: level + 1),
                    level: level,
                    isExpanded: expandedProjectIds.contains(project.id)
                )
            }
    }
    
    // MARK: - Actions
    private func toggleExpansion(_ projectId: UUID) {
        if expandedProjectIds.contains(projectId) {
            expandedProjectIds.remove(projectId)
        } else {
            expandedProjectIds.insert(projectId)
        }
    }
    
    private func deleteProject(_ project: Project) {
        // Route through the confirmation dialog. The dialog builds a message that
        // surfaces how many child projects and sessions will be affected so the user
        // understands the blast radius before committing to the delete.
        projectPendingDeletion = project
    }
    
    private func handleDrop(dropped: Project, onto target: Project) {
        // Prevent dropping onto itself or its descendants
        guard dropped.id != target.id else { return }
        guard !isDescendant(projectId: target.id, of: dropped.id) else { return }

        // Center-zone drop = nest as child of the target.
        dataStore.moveProject(dropped.id, toParent: target.id)
        dropTargetId = nil
        ToastCenter.shared.success("\u{201C}\(dropped.name)\u{201D} is now a sub-project of \u{201C}\(target.name)\u{201D}")
    }

    /// Insert `dropped` as a sibling of `target`, positioned just above or just
    /// below it. Uses `createdAt` as the sort key (the tree already sorts by
    /// createdAt), shifting the dropped project's timestamp by 1 millisecond so
    /// it lands in the expected slot without adding a new `sortOrder` field.
    private func handleReorder(dropped: Project, relativeTo target: Project, insertBefore: Bool) {
        guard dropped.id != target.id else { return }
        guard !isDescendant(projectId: target.id, of: dropped.id) else {
            ToastCenter.shared.warning("Can't drop a project into its own sub-project.")
            return
        }

        // First move it under the same parent so they become siblings.
        if dropped.parentId != target.parentId {
            dataStore.moveProject(dropped.id, toParent: target.parentId)
        }

        // Nudge createdAt so sibling sort puts it in the requested position.
        let delta: TimeInterval = insertBefore ? -0.001 : 0.001
        let newTimestamp = target.createdAt.addingTimeInterval(delta)

        // Update in place. `updateProject` preserves the record while writing
        // the new timestamp back to persistent storage.
        var updated = dataStore.projects.first(where: { $0.id == dropped.id }) ?? dropped
        updated.createdAt = newTimestamp
        dataStore.updateProject(updated)

        dropTargetId = nil
        let position = insertBefore ? "above" : "below"
        ToastCenter.shared.success("\u{201C}\(dropped.name)\u{201D} moved \(position) \u{201C}\(target.name)\u{201D}")
    }
    
    private func isDescendant(projectId: UUID, of ancestorId: UUID) -> Bool {
        let children = dataStore.projects.filter { $0.parentId == ancestorId }
        for child in children {
            if child.id == projectId || isDescendant(projectId: projectId, of: child.id) {
                return true
            }
        }
        return false
    }
}

// MARK: - Delete Confirmation Modifier
/// Extracted from `ProjectHierarchyView.body` to keep the main view's expression
/// under the Swift type-checker's complexity budget. Presents a destructive
/// confirmation with a dynamic message describing affected sub-projects and
/// sessions, so the user understands the blast radius before deleting.
private struct DeleteProjectConfirmationModifier: ViewModifier {
    @Binding var pendingDeletion: Project?
    @Binding var selectedProjectId: UUID?
    let onConfirm: (Project) -> Void
    let titleProvider: (Project?) -> String
    let messageProvider: (Project) -> String

    func body(content: Content) -> some View {
        content.confirmationDialog(
            titleProvider(pendingDeletion),
            isPresented: isPresentedBinding,
            titleVisibility: .visible,
            presenting: pendingDeletion
        ) { project in
            Button("Delete", role: .destructive) {
                onConfirm(project)
                if selectedProjectId == project.id { selectedProjectId = nil }
                pendingDeletion = nil
            }
            Button("Cancel", role: .cancel) {
                pendingDeletion = nil
            }
        } message: { project in
            Text(messageProvider(project))
        }
    }

    private var isPresentedBinding: Binding<Bool> {
        Binding(
            get: { pendingDeletion != nil },
            set: { if !$0 { pendingDeletion = nil } }
        )
    }
}

// MARK: - Project Node View
struct ProjectNodeView: View {
    let node: ProjectNode
    @Binding var expandedIds: Set<UUID>
    @Binding var selectedId: UUID?
    @Binding var dropTargetId: UUID?
    let onExpandToggle: () -> Void
    let onSelect: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    /// Drop on the middle 50% of the row → nest as child.
    let onDrop: (Project) -> Void
    /// Drop on top 25% → insert as sibling above this row.
    var onDropAbove: ((Project) -> Void)? = nil
    /// Drop on bottom 25% → insert as sibling below this row.
    var onDropBelow: ((Project) -> Void)? = nil
    /// Resolves a dragged UUID string back into the full `Project` so we can
    /// pass it to the drop handlers.
    var resolveDroppedProject: ((UUID) -> Project?)? = nil

    @State private var isDragging = false
    @State private var isTargeted = false           // Center zone (nest)
    @State private var isTargetedAbove = false      // Top zone (insert above)
    @State private var isTargetedBelow = false      // Bottom zone (insert below)

    private enum DropIntent { case above, below, nest }

    /// Extracts the first UUID-stringy payload from the drop providers and
    /// dispatches to the appropriate parent callback.
    private func handleZoneDrop(providers: [NSItemProvider], intent: DropIntent) -> Bool {
        guard let provider = providers.first else { return false }
        _ = provider.loadObject(ofClass: NSString.self) { payload, _ in
            guard let string = payload as? String,
                  let id = UUID(uuidString: string) else { return }
            Task { @MainActor in
                guard let dropped = resolveDroppedProject?(id) else { return }
                switch intent {
                case .above: onDropAbove?(dropped)
                case .below: onDropBelow?(dropped)
                case .nest:  onDrop(dropped)
                }
            }
        }
        return true
    }
    
    var body: some View {
        HStack(spacing: 4) {
            // Indentation
            ForEach(0..<node.level, id: \.self) { _ in
                Rectangle()
                    .fill(Color.clear)
                    .frame(width: 16)
            }
            
            // Expand/Collapse Button
            if node.children.isEmpty {
                Rectangle()
                    .fill(Color.clear)
                    .frame(width: 20, height: 20)
            } else {
                Button(action: onExpandToggle) {
                    Image(systemName: expandedIds.contains(node.id) ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .frame(width: 20, height: 20)
            }
            
            // Project Color Indicator
            Circle()
                .fill(Color(hex: node.project.colorHex) ?? .gray)
                .frame(width: 10, height: 10)
            
            // Project Name
            Text(node.project.name)
                .font(.system(size: 13))
            
            if node.project.archived {
                Text("(Archived)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            // Productivity Indicator
            if let rating = node.project.productivityRating {
                Image(systemName: rating.icon)
                    .foregroundColor(rating.color)
                    .font(.caption)
                    .help(rating.label)
            }
            
            // Budget Indicator
            BudgetIndicatorView(projectId: node.project.id)

            // Billable Indicator
            if node.project.isBillable {
                Image(systemName: "dollarsign.circle")
                    .foregroundColor(.green)
                    .font(.caption)
                    .help("Billable")
            }
            
            // Context Menu
            Button(action: onEdit) {
                Image(systemName: "pencil")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .opacity(0.6)
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 4)
        // Center zone nest target — lights up the whole row when the middle
        // 50% is the current hover zone.
        .background((isTargeted && !isTargetedAbove && !isTargetedBelow)
                    ? Color.accentColor.opacity(AppTheme.Opacity.subtle)
                    : Color.clear)
        .cornerRadius(4)
        // Insertion bars — a 2pt accent line slides in above or below the row
        // when the user hovers the top / bottom 25% zones with a dragged item.
        .overlay(alignment: .top) {
            if isTargetedAbove {
                Capsule()
                    .fill(Color.accentColor)
                    .frame(height: 2)
                    .padding(.horizontal, 4)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) {
            if isTargetedBelow {
                Capsule()
                    .fill(Color.accentColor)
                    .frame(height: 2)
                    .padding(.horizontal, 4)
                    .transition(.opacity)
            }
        }
        // Top 25% strip — sibling-above insertion target. Overlays hit-test
        // first, so this catches drops even though the full row is also a
        // drop target below.
        .overlay(alignment: .top) {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: 7)
                .contentShape(Rectangle())
                .onDrop(of: [.text], isTargeted: $isTargetedAbove) { providers in
                    handleZoneDrop(providers: providers, intent: .above)
                }
        }
        // Bottom 25% strip — sibling-below insertion target.
        .overlay(alignment: .bottom) {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: 7)
                .contentShape(Rectangle())
                .onDrop(of: [.text], isTargeted: $isTargetedBelow) { providers in
                    handleZoneDrop(providers: providers, intent: .below)
                }
        }
        .onTapGesture { onSelect() }
        .onDrag {
            isDragging = true
            return NSItemProvider(object: node.id.uuidString as NSString)
        }
        // Remaining middle area — nest-as-child target. Top/bottom overlays
        // capture the 7pt strips; everything else falls through here.
        .onDrop(of: [.text], isTargeted: $isTargeted) { providers in
            handleZoneDrop(providers: providers, intent: .nest)
        }
        .animation(.easeInOut(duration: 0.1), value: isTargeted)
        .animation(.easeInOut(duration: 0.1), value: isTargetedAbove)
        .animation(.easeInOut(duration: 0.1), value: isTargetedBelow)
        .contextMenu {
            Button(action: onEdit) {
                Label("Edit", systemImage: "pencil")
            }
            
            Button(action: { /* Add child */ }) {
                Label("Add Child Project", systemImage: "plus")
            }
            
            Divider()
            
            Button(action: onDelete) {
                Label("Delete", systemImage: "trash")
                    .foregroundColor(.red)
            }
        }
        
        // Render children if expanded. Recursive ProjectNodeView propagates
        // all drop callbacks so nested rows also support the full above/
        // below/nest zone set.
        if expandedIds.contains(node.id) {
            ForEach(node.children) { childNode in
                ProjectNodeView(
                    node: childNode,
                    expandedIds: $expandedIds,
                    selectedId: $selectedId,
                    dropTargetId: $dropTargetId,
                    onExpandToggle: {
                        if expandedIds.contains(childNode.id) {
                            expandedIds.remove(childNode.id)
                        } else {
                            expandedIds.insert(childNode.id)
                        }
                    },
                    onSelect: { selectedId = childNode.id },
                    onEdit: onEdit,
                    onDelete: onDelete,
                    onDrop: onDrop,
                    onDropAbove: onDropAbove,
                    onDropBelow: onDropBelow,
                    resolveDroppedProject: resolveDroppedProject
                )
            }
        }
    }
}

// MARK: - Empty State
struct EmptyProjectsView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "folder.badge.plus")
                .font(.system(size: 40))
                .foregroundColor(.secondary)
            
            Text("No Projects Yet")
                .font(.headline)
            
            Text("Create your first project to organize your time")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, minHeight: 200)
    }
}

// MARK: - Project Editor View
struct ProjectEditorView: View {
    let project: Project?
    let onSave: (Project) -> Void
    
    @Environment(\.dismiss) private var dismiss
    
    @State private var name = ""
    @State private var selectedColor: Color = .blue
    @State private var parentId: UUID?
    @State private var clientId: UUID?
    @State private var productivityRating: ProductivityRating?
    @State private var hourlyRate: String = ""
    @State private var isBillable = false
    @State private var archived = false
    @State private var timeBudgetHours: String = ""
    @State private var moneyBudget: String = ""
    @State private var showingAddActivity = false
    @State private var editingActivity: Activity?
    
    @EnvironmentObject private var dataStore: LocalDataStore
    
    private var isEditing: Bool { project != nil }
    
    private var availableParents: [Project] {
        dataStore.projects.filter { $0.id != project?.id }
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(isEditing ? "Edit Project" : "New Project")
                .font(.title2)
            
            Form {
                // Name
                TextField("Project Name", text: $name)
                    .textFieldStyle(.roundedBorder)
                
                // Color
                HStack {
                    Text("Color")
                    Spacer()
                    ColorPicker("", selection: $selectedColor)
                        .labelsHidden()
                }
                
                // Client
                Picker("Client", selection: $clientId) {
                    Text("No Client").tag(UUID?.none)
                    ForEach(dataStore.clients.filter { !$0.archived }) { client in
                        Text(client.name).tag(Optional(client.id))
                    }
                }

                // Parent Project
                Picker("Parent Project", selection: $parentId) {
                    Text("None (Top Level)").tag(UUID?.none)
                    ForEach(availableParents) { parent in
                        Text(parent.name).tag(Optional(parent.id))
                    }
                }
                
                // Productivity Rating
                Picker("Productivity", selection: $productivityRating) {
                    Text("Not Set").tag(ProductivityRating?.none)
                    ForEach(ProductivityRating.allCases, id: \.self) { rating in
                        HStack {
                            Image(systemName: rating.icon)
                                .foregroundColor(rating.color)
                            Text(rating.label)
                        }
                        .tag(Optional(rating))
                    }
                }
                
                // Billable
                Toggle("Billable", isOn: $isBillable)
                
                if isBillable {
                    HStack {
                        Text("Hourly Rate")
                        TextField("0.00", text: $hourlyRate)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 100)
                        Text("$")
                    }
                }
                
                // Budget
                Section("Budget") {
                    HStack {
                        Text("Time Budget (hours)")
                        TextField("0", text: $timeBudgetHours)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 80)
                    }
                    HStack {
                        Text("Money Budget")
                        TextField("0.00", text: $moneyBudget)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 100)
                    }
                }

                // Activities
                if isEditing {
                    Section("Activities") {
                        let projectActivities = dataStore.activities.filter { $0.projectId == project?.id }
                        if projectActivities.isEmpty {
                            Text("No activities yet")
                                .foregroundColor(.secondary)
                                .font(.caption)
                        } else {
                            ForEach(projectActivities) { activity in
                                HStack {
                                    Text(activity.name)
                                    Spacer()
                                    if activity.isBillable {
                                        Image(systemName: "dollarsign.circle")
                                            .font(.caption)
                                            .foregroundColor(.green)
                                    }
                                    Button(action: { editingActivity = activity }) {
                                        Image(systemName: "pencil")
                                            .font(.caption)
                                    }
                                    .buttonStyle(.plain)
                                    Button(action: { dataStore.deleteActivity(activity) }) {
                                        Image(systemName: "trash")
                                            .font(.caption)
                                            .foregroundColor(.red)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        Button("Add Activity") { showingAddActivity = true }
                    }
                }

                if isEditing {
                    Toggle("Archived", isOn: $archived)
                }
            }
            
            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding()
        .frame(width: 400)
        .onAppear {
            if let project = project {
                name = project.name
                selectedColor = Color(hex: project.colorHex) ?? .blue
                parentId = project.parentId
                clientId = project.clientId
                productivityRating = project.productivityRating
                hourlyRate = project.hourlyRate.map { String($0) } ?? ""
                isBillable = project.isBillable
                archived = project.archived
                timeBudgetHours = project.timeBudgetSeconds.map { String($0 / 3600) } ?? ""
                moneyBudget = project.moneyBudget.map { String($0) } ?? ""
            }
        }
        .sheet(isPresented: $showingAddActivity) {
            ActivityEditorView(activity: nil, projectId: project?.id) { newActivity in
                dataStore.addActivity(newActivity)
                showingAddActivity = false
            }
        }
        .sheet(item: $editingActivity) { activity in
            ActivityEditorView(activity: activity, projectId: project?.id) { updated in
                dataStore.updateActivity(updated)
                editingActivity = nil
            }
        }
    }
    
    private func save() {
        let rate = Double(hourlyRate.replacingOccurrences(of: ",", with: "."))
        let timeBudget = Double(timeBudgetHours.replacingOccurrences(of: ",", with: ".")).map { $0 * 3600 }
        let budget = Double(moneyBudget.replacingOccurrences(of: ",", with: "."))

        let newProject = Project(
            id: project?.id ?? UUID(),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            colorHex: selectedColor.toHex(),
            parentId: parentId,
            clientId: clientId,
            productivityRating: productivityRating,
            hourlyRate: rate,
            isBillable: isBillable,
            archived: archived,
            createdAt: project?.createdAt ?? Date(),
            timeBudgetSeconds: timeBudget,
            moneyBudget: budget
        )

        onSave(newProject)
    }
}

// MARK: - Budget Indicator
struct BudgetIndicatorView: View {
    let projectId: UUID
    @EnvironmentObject private var dataStore: LocalDataStore

    var body: some View {
        let pct = BudgetService.shared.budgetPercentage(for: projectId, dataStore: dataStore)
        if let timePct = pct.time {
            BudgetMiniBar(percentage: timePct, label: "Time")
        }
        if let moneyPct = pct.money {
            BudgetMiniBar(percentage: moneyPct, label: "Budget")
        }
    }
}

struct BudgetMiniBar: View {
    let percentage: Double
    let label: String

    private var barColor: Color {
        if percentage > 0.9 { return .red }
        if percentage > 0.75 { return .yellow }
        return .green
    }

    var body: some View {
        HStack(spacing: 2) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(Color.gray.opacity(0.2))
                    Rectangle()
                        .fill(barColor)
                        .frame(width: geo.size.width * min(1, percentage))
                }
                .cornerRadius(2)
            }
            .frame(width: 30, height: 6)
            .help("\(label): \(Int(percentage * 100))%")
        }
    }
}

// MARK: - Activity Editor
struct ActivityEditorView: View {
    let activity: Activity?
    let projectId: UUID?
    let onSave: (Activity) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var isBillable = true
    @State private var hourlyRate = ""
    @State private var colorHex = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(activity != nil ? "Edit Activity" : "New Activity")
                .font(.title2)

            Form {
                TextField("Activity Name", text: $name)
                    .textFieldStyle(.roundedBorder)
                Toggle("Billable", isOn: $isBillable)
                if isBillable {
                    HStack {
                        Text("Hourly Rate Override")
                        TextField("Use project rate", text: $hourlyRate)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 100)
                    }
                }
            }

            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Button("Save") {
                    let rate = Double(hourlyRate.replacingOccurrences(of: ",", with: "."))
                    let newActivity = Activity(
                        id: activity?.id ?? UUID(),
                        name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                        projectId: projectId,
                        colorHex: colorHex.isEmpty ? nil : colorHex,
                        isBillable: isBillable,
                        hourlyRate: rate,
                        archived: false,
                        createdAt: activity?.createdAt ?? Date()
                    )
                    onSave(newActivity)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding()
        .frame(width: 400)
        .onAppear {
            if let act = activity {
                name = act.name
                isBillable = act.isBillable
                hourlyRate = act.hourlyRate.map { String($0) } ?? ""
                colorHex = act.colorHex ?? ""
            }
        }
    }
}
