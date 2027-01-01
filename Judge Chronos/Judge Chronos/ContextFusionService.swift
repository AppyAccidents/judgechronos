import Foundation

struct MeetingContext {
    let id: String
    let startDate: Date
    let endDate: Date
    let title: String?
}

struct WorkInferenceSuggestion {
    let projectId: UUID?
    let activityId: UUID?
    let categoryId: UUID?
    let confidence: Double
    let reasons: [InferenceReason]
}

struct WorkFingerprint {
    let titleTokens: [String]
    let repoNames: [String]
    let repoRoots: [String]
    let ticketIds: [String]
    let fileNames: [String]
    let branchHints: [String]
    let gitBranches: [String]
}

final class ContextFusionService {
    static let shared = ContextFusionService()

    private let maxTitleSamples = 5
    private let stopWords: Set<String> = [
        "and", "app", "call", "com", "for", "from", "http", "https", "meeting",
        "page", "tab", "the", "www"
    ]
    private let ticketPattern = try! NSRegularExpression(pattern: "\\b[A-Z][A-Z0-9]{1,9}-\\d{1,6}\\b", options: [.caseInsensitive])
    private let branchPattern = try! NSRegularExpression(pattern: "\\b(?:feature|bugfix|fix|hotfix|release|chore|task|refactor|docs|spike|experiment|dev)[/_-][A-Za-z0-9._/-]+\\b", options: [.caseInsensitive])

    func enrichSessions(
        sessions: [Session],
        contextEvents: [ContextEvent],
        meetings: [MeetingContext]
    ) -> [Session] {
        guard !sessions.isEmpty else { return [] }
        let sortedContext = contextEvents.sorted { $0.timestamp < $1.timestamp }
        return sessions.map { session in
            enrich(session: session, contextEvents: sortedContext, meetings: meetings)
        }
    }

    private func enrich(session: Session, contextEvents: [ContextEvent], meetings: [MeetingContext]) -> Session {
        guard !session.isIdle else { return resetInference(on: session) }

        let lowerBound = session.startTime.addingTimeInterval(-60)
        let upperBound = session.endTime.addingTimeInterval(60)
        let candidates = contextEvents.filter { event in
            event.timestamp >= lowerBound &&
            event.timestamp <= upperBound &&
            event.appName.localizedCaseInsensitiveContains(session.sourceApp)
        }

        let bundle = mostFrequent(candidates.map(\.bundleId)) ?? session.bundleId
        let titlesOrdered = candidates
            .compactMap(\.windowTitle)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let documentPaths = candidates
            .compactMap(\.documentPath)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let repoRoots = candidates
            .compactMap(\.repoRoot)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let gitBranches = candidates
            .compactMap(\.gitBranch)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let preservedTitles = titlesOrdered.isEmpty ? session.windowTitleSamples : titlesOrdered
        let titleSamples = Array(NSOrderedSet(array: preservedTitles).array as? [String] ?? []).suffix(maxTitleSamples)
        let preservedDocumentPaths = documentPaths.isEmpty ? session.documentPathSamples : documentPaths
        let documentPathSamples = Array(NSOrderedSet(array: preservedDocumentPaths).array as? [String] ?? []).suffix(maxTitleSamples)
        let preservedRepoRoots = repoRoots.isEmpty ? session.repoRootSamples : repoRoots
        let repoRootSamples = Array(NSOrderedSet(array: preservedRepoRoots).array as? [String] ?? []).suffix(maxTitleSamples)
        let preservedGitBranches = gitBranches.isEmpty ? session.gitBranchSamples : gitBranches
        let gitBranchSamples = Array(NSOrderedSet(array: preservedGitBranches).array as? [String] ?? []).suffix(maxTitleSamples)
        let meetingIds = meetings
            .filter { overlaps(startA: session.startTime, endA: session.endTime, startB: $0.startDate, endB: $0.endDate) }
            .map(\.id)
            .sorted()

        var updated = session
        updated.bundleId = bundle
        updated.windowTitleSamples = Array(titleSamples)
        updated.documentPathSamples = Array(documentPathSamples)
        updated.repoRootSamples = Array(repoRootSamples)
        updated.gitBranchSamples = Array(gitBranchSamples)
        updated.lastWindowTitle = titleSamples.last ?? session.lastWindowTitle
        updated.overlappingMeetingIds = meetingIds
        updated.inferenceConfidence = inferenceConfidence(
            hasBundle: bundle != nil,
            hasTitle: updated.lastWindowTitle?.isEmpty == false || !titleSamples.isEmpty,
            hasMeeting: !meetingIds.isEmpty
        )
        return updated
    }

    func suggestAutomaticCategoryName(for session: Session) -> String? {
        guard !session.isIdle else { return nil }
        if session.source == .call {
            return "Meetings"
        }
        if !session.overlappingMeetingIds.isEmpty {
            return "Meetings"
        }

        let app = session.sourceApp.lowercased()
        let titleText = ((session.lastWindowTitle ?? "") + " " + session.windowTitleSamples.joined(separator: " ")).lowercased()
        let bundle = session.bundleId?.lowercased() ?? ""

        if session.source == .browser || bundle.hasPrefix("browser.") {
            if app.contains("github") || app.contains("gitlab") || app.contains("bitbucket") || titleText.contains("pull request") {
                return "Development"
            }
            if app.contains("jira") || app.contains("linear") || app.contains("asana") || titleText.contains("ticket") || titleText.contains("sprint") {
                return "Project Management"
            }
            if app.contains("figma") {
                return "Design"
            }
            if app.contains("slack") || app.contains("discord") || app.contains("meet.google.com") {
                return "Communication"
            }
        }
        if app.contains("terminal") || app.contains("ghostty") || app.contains("iterm") || app.contains("warp") || bundle.contains("terminal") {
            return "Development"
        }
        if app.contains("code") || app.contains("xcode") || bundle.contains("vscode") || bundle.contains("xcode") {
            return "Development"
        }
        if app.contains("jira") || bundle.contains("jira") || titleText.contains("jira") || titleText.contains("ticket") || titleText.contains("sprint") {
            return "Project Management"
        }
        if app.contains("slack") || app.contains("teams") || app.contains("discord") {
            return "Communication"
        }
        return nil
    }

    func suggestWorkAssignment(
        for session: Session,
        projects: [Project],
        clients: [Client],
        activities: [Activity],
        priorSessions: [Session],
        learnedCorrections: [LearnedCorrection],
        browserProjectHint: String?
    ) -> WorkInferenceSuggestion {
        guard !session.isIdle else {
            return WorkInferenceSuggestion(projectId: nil, activityId: nil, categoryId: nil, confidence: 0, reasons: [])
        }

        let contextText = normalizedContextText(for: session)
        let contextTokens = tokens(from: contextText)
        let fingerprint = fingerprint(for: session)
        var reasons: [InferenceReason] = []

        let historical = bestHistoricalAssignment(
            for: session,
            activities: activities,
            priorSessions: priorSessions
        )
        let learned = bestLearnedCorrection(
            for: session,
            fingerprint: fingerprint,
            contextTokens: contextTokens,
            learnedCorrections: learnedCorrections
        )
        let chosenCategoryId = learned?.categoryId
        let projectMatch = bestProjectMatch(
            contextText: contextText,
            contextTokens: contextTokens,
            projects: projects,
            clients: clients,
            browserProjectHint: browserProjectHint
        )

        var chosenProjectId = projectMatch?.project.id
        var confidence = projectMatch?.score ?? 0

        if let learned, learned.score >= confidence {
            chosenProjectId = learned.projectId ?? chosenProjectId
            confidence = learned.score
            reasons.append(
                InferenceReason(
                    summary: "Matched \(learned.usageCount)x previous manual correction for \(session.sourceApp)",
                    confidence: learned.score
                )
            )
        }

        if let historical, historical.score > confidence {
            chosenProjectId = historical.projectId
            confidence = historical.score
            reasons.append(
                InferenceReason(
                    summary: "Matched a similar previously labeled session",
                    confidence: historical.score
                )
            )
        }

        if let projectMatch {
            reasons.append(
                InferenceReason(
                    summary: projectMatch.reason,
                    confidence: projectMatch.score
                )
            )
        }

        let candidateActivities = activities.filter { activity in
            guard !activity.archived else { return false }
            guard let chosenProjectId else { return true }
            return activity.projectId == nil || activity.projectId == chosenProjectId
        }
        let activityMatch = bestActivityMatch(
            contextText: contextText,
            contextTokens: contextTokens,
            activities: candidateActivities
        )

        var chosenActivityId = activityMatch?.activity.id
        if let activityProjectId = activityMatch?.activity.projectId, chosenProjectId == nil {
            chosenProjectId = activityProjectId
            confidence = max(confidence, activityMatch?.score ?? 0)
        }
        if let activityMatch {
            reasons.append(
                InferenceReason(
                    summary: "Matched activity '\(activityMatch.activity.name)' from the captured title/context",
                    confidence: activityMatch.score
                )
            )
        }

        if let historical, historical.score >= (activityMatch?.score ?? 0), historical.activityId != nil {
            chosenActivityId = historical.activityId
        }
        if let learned, learned.score >= (activityMatch?.score ?? 0), learned.activityId != nil {
            chosenActivityId = learned.activityId
        }

        if chosenProjectId == nil,
           let browserProjectHint,
           let browserProject = projects.first(where: {
               normalized($0.name) == normalized(browserProjectHint)
           }) {
            chosenProjectId = browserProject.id
            confidence = max(confidence, 0.55)
            reasons.append(
                InferenceReason(
                    summary: "Browser domain/title matched '\(browserProject.name)'",
                    confidence: 0.55
                )
            )
        }

        if chosenProjectId == nil, chosenActivityId == nil {
            return WorkInferenceSuggestion(projectId: nil, activityId: nil, categoryId: chosenCategoryId, confidence: 0, reasons: [])
        }

        confidence = max(confidence, activityMatch?.score ?? 0)
        return WorkInferenceSuggestion(
            projectId: chosenProjectId,
            activityId: chosenActivityId,
            categoryId: chosenCategoryId,
            confidence: min(confidence, 0.98),
            reasons: prioritizedReasons(reasons)
        )
    }

    func fingerprint(for session: Session) -> WorkFingerprint {
        let text = normalizedContextText(for: session)
        let documentPaths = session.documentPathSamples

        return WorkFingerprint(
            titleTokens: Array(tokens(from: text)).sorted(),
            repoNames: Array(extractRepoNames(from: text, documentPaths: documentPaths)).sorted(),
            repoRoots: Array(extractRepoRoots(from: session.repoRootSamples)).sorted(),
            ticketIds: Array(extractTicketIds(from: text)).sorted(),
            fileNames: Array(extractFileNames(from: documentPaths)).sorted(),
            branchHints: Array(extractBranchHints(from: text, documentPaths: documentPaths)).sorted(),
            gitBranches: Array(extractGitBranches(from: session.gitBranchSamples)).sorted()
        )
    }

    private func resetInference(on session: Session) -> Session {
        var updated = session
        updated.bundleId = nil
        updated.lastWindowTitle = nil
        updated.windowTitleSamples = []
        updated.documentPathSamples = []
        updated.repoRootSamples = []
        updated.gitBranchSamples = []
        updated.overlappingMeetingIds = []
        updated.inferenceConfidence = 0
        return updated
    }

    private func overlaps(startA: Date, endA: Date, startB: Date, endB: Date) -> Bool {
        startA < endB && endA > startB
    }

    private func inferenceConfidence(hasBundle: Bool, hasTitle: Bool, hasMeeting: Bool) -> Double {
        var value = 0.4
        if hasBundle { value += 0.25 }
        if hasTitle { value += 0.25 }
        if hasMeeting { value += 0.1 }
        return min(value, 1)
    }

    private func mostFrequent(_ values: [String]) -> String? {
        let counts = Dictionary(values.map { ($0, 1) }, uniquingKeysWith: +)
        return counts.max { lhs, rhs in
            if lhs.value == rhs.value {
                return lhs.key > rhs.key
            }
            return lhs.value < rhs.value
        }?.key
    }

    private func normalizedContextText(for session: Session) -> String {
        let pieces: [String?] = [
            session.sourceApp,
            session.bundleId,
            session.lastWindowTitle,
            session.windowTitleSamples.joined(separator: " "),
            session.documentPathSamples.joined(separator: " "),
            session.repoRootSamples.joined(separator: " "),
            session.gitBranchSamples.joined(separator: " ")
        ]
        return pieces
            .compactMap { $0 }
            .joined(separator: " ")
            .lowercased()
    }

    private func bestHistoricalAssignment(
        for session: Session,
        activities: [Activity],
        priorSessions: [Session]
    ) -> (projectId: UUID?, activityId: UUID?, score: Double)? {
        priorSessions
            .compactMap { candidate -> (projectId: UUID?, activityId: UUID?, score: Double)? in
                guard candidate.id != session.id else { return nil }
                guard !candidate.isIdle else { return nil }
                let candidateProjectId = candidate.projectId ?? candidate.activityId.flatMap { activityId in
                    activities.first(where: { $0.id == activityId })?.projectId
                }
                guard candidateProjectId != nil || candidate.activityId != nil else {
                    return nil
                }

                let score = sessionSimilarity(lhs: session, rhs: candidate)
                guard score >= 0.58 else { return nil }
                return (candidateProjectId, candidate.activityId, score)
            }
            .max { lhs, rhs in lhs.score < rhs.score }
    }

    private func bestProjectMatch(
        contextText: String,
        contextTokens: Set<String>,
        projects: [Project],
        clients: [Client],
        browserProjectHint: String?
    ) -> (project: Project, score: Double, reason: String)? {
        let clientById = Dictionary(uniqueKeysWithValues: clients.map { ($0.id, $0) })
        return projects
            .filter { !$0.archived }
            .compactMap { project -> (project: Project, score: Double, reason: String)? in
                var score = scoreMatch(name: project.name, contextText: contextText, contextTokens: contextTokens)
                var reason = "Matched project '\(project.name)' from the captured title/context"
                if let clientId = project.clientId,
                   let client = clientById[clientId] {
                    let clientScore = scoreMatch(name: client.name, contextText: contextText, contextTokens: contextTokens) * 0.8
                    if clientScore > score {
                        score = clientScore
                        reason = "Matched client '\(client.name)' linked to project '\(project.name)'"
                    }
                }
                if let browserProjectHint,
                   normalized(project.name) == normalized(browserProjectHint) {
                    score = max(score, 0.55)
                }
                guard score >= 0.55 else { return nil }
                return (project, score, reason)
            }
            .max { lhs, rhs in lhs.score < rhs.score }
    }

    private func bestActivityMatch(
        contextText: String,
        contextTokens: Set<String>,
        activities: [Activity]
    ) -> (activity: Activity, score: Double)? {
        activities
            .compactMap { activity -> (activity: Activity, score: Double)? in
                let score = scoreMatch(name: activity.name, contextText: contextText, contextTokens: contextTokens)
                guard score >= 0.62 else { return nil }
                return (activity, score)
            }
            .max { lhs, rhs in lhs.score < rhs.score }
    }

    private func bestLearnedCorrection(
        for session: Session,
        fingerprint: WorkFingerprint,
        contextTokens: Set<String>,
        learnedCorrections: [LearnedCorrection]
    ) -> (projectId: UUID?, activityId: UUID?, categoryId: UUID?, score: Double, usageCount: Int)? {
        learnedCorrections
            .compactMap { correction -> (projectId: UUID?, activityId: UUID?, categoryId: UUID?, score: Double, usageCount: Int)? in
                guard correction.source == session.source else { return nil }
                var score = 0.0
                if normalized(correction.sourceApp) == normalized(session.sourceApp) {
                    score += 0.35
                }
                if normalized(correction.bundleId) == normalized(session.bundleId), correction.bundleId != nil {
                    score += 0.25
                }
                score += tokenOverlap(Set(correction.titleTokens), contextTokens) * 0.4
                score += exactHintBonus(lhs: correction.ticketIds, rhs: fingerprint.ticketIds, weight: 0.22)
                score += exactHintBonus(lhs: correction.repoNames, rhs: fingerprint.repoNames, weight: 0.22)
                score += exactHintBonus(lhs: correction.repoRoots, rhs: fingerprint.repoRoots, weight: 0.18)
                score += exactHintBonus(lhs: correction.fileNames, rhs: fingerprint.fileNames, weight: 0.15)
                score += exactHintBonus(lhs: correction.branchHints, rhs: fingerprint.branchHints, weight: 0.18)
                score += exactHintBonus(lhs: correction.gitBranches, rhs: fingerprint.gitBranches, weight: 0.24)
                score += min(Double(correction.usageCount), 5) * 0.03
                guard score >= 0.6 else { return nil }
                return (correction.projectId, correction.activityId, correction.categoryId, min(score, 0.98), correction.usageCount)
            }
            .max { lhs, rhs in lhs.score < rhs.score }
    }

    private func sessionSimilarity(lhs: Session, rhs: Session) -> Double {
        var score = 0.0
        let lhsFingerprint = fingerprint(for: lhs)
        let rhsFingerprint = fingerprint(for: rhs)
        if normalized(lhs.sourceApp) == normalized(rhs.sourceApp) {
            score += 0.3
        }
        if normalized(lhs.bundleId) == normalized(rhs.bundleId), lhs.bundleId != nil {
            score += 0.25
        }
        if normalized(lhs.lastWindowTitle) == normalized(rhs.lastWindowTitle), lhs.lastWindowTitle != nil {
            score += 0.25
        }
        if lhs.source == rhs.source {
            score += 0.1
        }
        let lhsTokens = tokens(from: [lhs.lastWindowTitle, lhs.windowTitleSamples.joined(separator: " ")].compactMap { $0 }.joined(separator: " "))
        let rhsTokens = tokens(from: [rhs.lastWindowTitle, rhs.windowTitleSamples.joined(separator: " ")].compactMap { $0 }.joined(separator: " "))
        score += tokenOverlap(lhsTokens, rhsTokens) * 0.35
        score += exactHintBonus(lhs: lhsFingerprint.ticketIds, rhs: rhsFingerprint.ticketIds, weight: 0.25)
        score += exactHintBonus(lhs: lhsFingerprint.repoNames, rhs: rhsFingerprint.repoNames, weight: 0.25)
        score += exactHintBonus(lhs: lhsFingerprint.repoRoots, rhs: rhsFingerprint.repoRoots, weight: 0.18)
        score += exactHintBonus(lhs: lhsFingerprint.fileNames, rhs: rhsFingerprint.fileNames, weight: 0.18)
        score += exactHintBonus(lhs: lhsFingerprint.branchHints, rhs: rhsFingerprint.branchHints, weight: 0.18)
        score += exactHintBonus(lhs: lhsFingerprint.gitBranches, rhs: rhsFingerprint.gitBranches, weight: 0.24)
        return min(score, 0.98)
    }

    private func scoreMatch(name: String, contextText: String, contextTokens: Set<String>) -> Double {
        let nameText = normalized(name)
        guard !nameText.isEmpty else { return 0 }
        if contextText.contains(nameText) {
            return 0.88
        }
        let overlap = tokenOverlap(tokens(from: nameText), contextTokens)
        if overlap >= 0.75 {
            return 0.8
        }
        if overlap >= 0.5 {
            return 0.68
        }
        if overlap >= 0.33 {
            return 0.56
        }
        return 0
    }

    private func normalized(_ value: String?) -> String {
        value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""
    }

    private func tokens(from text: String) -> Set<String> {
        Set(
            text
                .lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.count > 2 && !stopWords.contains($0) }
        )
    }

    private func tokenOverlap(_ lhs: Set<String>, _ rhs: Set<String>) -> Double {
        guard !lhs.isEmpty, !rhs.isEmpty else { return 0 }
        let intersection = lhs.intersection(rhs).count
        let union = lhs.union(rhs).count
        guard union > 0 else { return 0 }
        return Double(intersection) / Double(union)
    }

    private func exactHintBonus(lhs: [String], rhs: [String], weight: Double) -> Double {
        let overlap = Set(lhs).intersection(Set(rhs))
        return overlap.isEmpty ? 0 : weight
    }

    private func extractTicketIds(from text: String) -> Set<String> {
        matches(in: text, regex: ticketPattern)
    }

    private func extractBranchHints(from text: String, documentPaths: [String]) -> Set<String> {
        let pathText = documentPaths.joined(separator: " ")
        return matches(in: text + " " + pathText, regex: branchPattern)
    }

    private func extractRepoNames(from text: String, documentPaths: [String]) -> Set<String> {
        var repos: Set<String> = []
        for path in documentPaths {
            let components = path.split(separator: "/").map(String.init)
            if let gitIndex = components.lastIndex(of: ".git"), gitIndex > 0 {
                repos.insert(components[gitIndex - 1].lowercased())
            }
            if let worktreeIndex = components.lastIndex(where: { $0 == "src" || $0 == "repos" || $0 == "projects" }),
               components.indices.contains(worktreeIndex + 1) {
                repos.insert(components[worktreeIndex + 1].lowercased())
            }
        }

        let slashPairs = text.components(separatedBy: CharacterSet.whitespacesAndNewlines)
        for token in slashPairs where token.contains("/") {
            let parts = token.split(separator: "/").map { String($0).lowercased() }
            if parts.count == 2,
               parts[0].rangeOfCharacter(from: .alphanumerics) != nil,
               parts[1].rangeOfCharacter(from: .alphanumerics) != nil {
                repos.insert(parts[1])
            }
        }
        return repos
    }

    private func extractRepoRoots(from repoRoots: [String]) -> Set<String> {
        Set(repoRoots.map { URL(fileURLWithPath: $0).lastPathComponent.lowercased() }.filter { !$0.isEmpty })
    }

    private func extractFileNames(from paths: [String]) -> Set<String> {
        Set(paths.map { URL(fileURLWithPath: $0).lastPathComponent.lowercased() }.filter { !$0.isEmpty })
    }

    private func extractGitBranches(from branches: [String]) -> Set<String> {
        Set(branches.map { $0.lowercased() }.filter { !$0.isEmpty })
    }

    private func matches(in text: String, regex: NSRegularExpression) -> Set<String> {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return Set(regex.matches(in: text, range: range).compactMap {
            Range($0.range, in: text).map { String(text[$0]).lowercased() }
        })
    }

    private func prioritizedReasons(_ reasons: [InferenceReason]) -> [InferenceReason] {
        Array(
            Dictionary(grouping: reasons) { $0.summary }
                .compactMap { _, grouped in
                    grouped.max { $0.confidence < $1.confidence }
                }
                .sorted { $0.confidence > $1.confidence }
                .prefix(3)
        )
    }
}
