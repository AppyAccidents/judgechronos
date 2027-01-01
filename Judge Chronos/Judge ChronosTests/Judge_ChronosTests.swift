import Foundation
import SQLite3
import Testing
@testable import Judge_Chronos

@MainActor
struct Judge_ChronosTests {

    @Test func macAbsoluteConversion() async throws {
        let date = ActivityDatabase.macAbsoluteToDate(0)
        #expect(date == Date(timeIntervalSinceReferenceDate: 0))
    }

    @Test func durationFormatting() async throws {
        let formatted = Formatting.formatDuration(125)
        #expect(formatted == "2m 05s")
    }

    @Test func idleInsertion() async throws {
        let tempURL = makeTempStoreURL()
        let store = LocalDataStore(fileURL: tempURL)
        let viewModel = ActivityViewModel(dataStore: store)
        let start = Date()
        let first = ActivityEvent(
            id: UUID(),
            eventKey: ActivityEventKey.make(appName: "AppA", startTime: start, endTime: start.addingTimeInterval(60)),
            appName: "AppA",
            startTime: start,
            endTime: start.addingTimeInterval(60),
            duration: 60,
            categoryId: nil,
            isIdle: false,
            source: .appUsage
        )
        let second = ActivityEvent(
            id: UUID(),
            eventKey: ActivityEventKey.make(appName: "AppB", startTime: start.addingTimeInterval(600), endTime: start.addingTimeInterval(900)),
            appName: "AppB",
            startTime: start.addingTimeInterval(600),
            endTime: start.addingTimeInterval(900),
            duration: 300,
            categoryId: nil,
            isIdle: false,
            source: .appUsage
        )
        let output = viewModel.insertIdleEvents(into: [first, second])
        #expect(output.count == 3)
        #expect(output[1].isIdle == true)
    }

    @Test func applySuggestionCreatesCategory() async throws {
        let tempURL = makeTempStoreURL()
        let store = LocalDataStore(fileURL: tempURL)
        let viewModel = ActivityViewModel(dataStore: store, aiService: MockAICategoryService())
        let start = Date()
        let event = ActivityEvent(
            id: UUID(),
            eventKey: ActivityEventKey.make(appName: "AppA", startTime: start, endTime: start.addingTimeInterval(60)),
            appName: "AppA",
            startTime: start,
            endTime: start.addingTimeInterval(60),
            duration: 60,
            categoryId: nil,
            isIdle: false,
            source: .appUsage
        )
        viewModel.suggestions[event.eventKey] = AISuggestion(category: "Focus", rationale: nil)
        viewModel.applySuggestion(for: event)
        #expect(store.categories.contains(where: { $0.name == "Focus" }))
        #expect(store.assignmentForEvent(event) != nil)
    }

    @Test func knowledgeCTimestampDecodingSupportsNumericTypes() async throws {
        #expect(KnowledgeCReader.toTimeInterval(123.5) == 123.5)
        #expect(KnowledgeCReader.toTimeInterval(Int64(124)) == 124.0)
        #expect(KnowledgeCReader.toTimeInterval(125) == 125.0)
        #expect(KnowledgeCReader.toTimeInterval(NSNumber(value: 126)) == 126.0)
    }

    @Test func knowledgeCReaderFetchesEventsFromFixtureDatabase() async throws {
        let dbURL = try makeKnowledgeCFixtureDatabase()
        let lastImport = Date(timeIntervalSince1970: 1_700_000_000)
        let events = try KnowledgeCReader.shared.fetchEvents(since: lastImport, databasePath: dbURL.path, searchedPaths: [dbURL.path])
        #expect(events.count == 1)
        #expect(events.first?.appName == "Visual Studio Code")
        #expect((events.first?.duration ?? 0) > 0)
    }

    @Test func watermarkAdvancesWhenAllImportedRowsAreDuplicates() async throws {
        let tempURL = makeTempStoreURL()
        let store = LocalDataStore(fileURL: tempURL)
        store.updatePreferences { $0.hasConsentedToActivityRecording = true }
        let start = Date()
        let existing = RawEvent(
            id: UUID(),
            timestamp: start,
            duration: 60,
            bundleId: "com.example.app",
            appName: "Example",
            windowTitle: nil,
            source: .appUsage,
            metadataHash: "hash-1",
            importedAt: start
        )
        store.addRawEvent(existing)
        let later = start.addingTimeInterval(3600)
        let duplicateRow = RawEvent(
            id: UUID(),
            timestamp: later,
            duration: 60,
            bundleId: "com.example.app",
            appName: "Example",
            windowTitle: nil,
            source: .appUsage,
            metadataHash: "hash-1",
            importedAt: later
        )

        let addedCount = store.applyImportedEvents([duplicateRow])

        #expect(addedCount == 0)
        #expect(store.preferences.lastImportTimestamp == later)
    }

    @Test func contextEventsAreCappedAtRetentionLimit() async throws {
        let tempURL = makeTempStoreURL()
        let store = LocalDataStore(fileURL: tempURL)
        store.updatePreferences { $0.hasConsentedToActivityRecording = true }
        for i in 0..<2105 {
            let event = ContextEvent(
                id: UUID(),
                timestamp: Date().addingTimeInterval(TimeInterval(i)),
                bundleId: "com.example.app",
                appName: "Example",
                windowTitle: "Window \(i)",
                documentPath: nil
            )
            store.addContextEvent(event)
        }
        #expect(store.contextEvents.count == 2000)
    }

    @Test func accessibilityReaderCooldownDeduplicatesContext() async throws {
        let reader = AccessibilityReader()
        let now = Date()
        let first = reader.shouldRecordAndMarkContext(appName: "Safari", windowTitle: "Doc", now: now)
        let second = reader.shouldRecordAndMarkContext(appName: "Safari", windowTitle: "Doc", now: now.addingTimeInterval(5))
        let third = reader.shouldRecordAndMarkContext(appName: "Safari", windowTitle: "Doc", now: now.addingTimeInterval(25))

        #expect(first == true)
        #expect(second == false)
        #expect(third == true)
    }

    @Test func contextFusionAppliesMeetingAndWindowContext() async throws {
        let start = Date()
        let session = Session(
            id: UUID(),
            startTime: start,
            endTime: start.addingTimeInterval(600),
            sourceApp: "Visual Studio Code",
            rawEventIds: [],
            isIdle: false
        )
        let contextEvents = [
            ContextEvent(
                id: UUID(),
                timestamp: start.addingTimeInterval(120),
                bundleId: "com.microsoft.VSCode",
                appName: "Visual Studio Code",
                windowTitle: "Jira ticket ABC-123",
                documentPath: "/Users/test/src/mobile-app/Sources/FeatureView.swift"
            )
        ]
        let meetings = [
            MeetingContext(
                id: "meeting-1",
                startDate: start.addingTimeInterval(60),
                endDate: start.addingTimeInterval(300),
                title: "Daily Standup"
            )
        ]

        let enriched = ContextFusionService.shared.enrichSessions(sessions: [session], contextEvents: contextEvents, meetings: meetings)
        #expect(enriched.count == 1)
        #expect(enriched[0].bundleId == "com.microsoft.VSCode")
        #expect(enriched[0].lastWindowTitle == "Jira ticket ABC-123")
        #expect(enriched[0].documentPathSamples == ["/Users/test/src/mobile-app/Sources/FeatureView.swift"])
        #expect(enriched[0].overlappingMeetingIds == ["meeting-1"])
        #expect(enriched[0].inferenceConfidence > 0.5)
    }

    @Test func workFingerprintExtractsRepoTicketFileAndBranchHints() async throws {
        let session = Session(
            id: UUID(),
            startTime: Date(),
            endTime: Date().addingTimeInterval(300),
            sourceApp: "Xcode",
            bundleId: "com.apple.dt.Xcode",
            lastWindowTitle: "ABC-123 feature/login polish",
            windowTitleSamples: ["ABC-123 feature/login polish"],
            documentPathSamples: ["/Users/test/src/mobile-app/feature/login/ProfileView.swift"],
            repoRootSamples: ["/Users/test/src/mobile-app"],
            gitBranchSamples: ["feature/login"],
            rawEventIds: [],
            isIdle: false
        )

        let fingerprint = ContextFusionService.shared.fingerprint(for: session)

        #expect(fingerprint.ticketIds.contains("abc-123"))
        #expect(fingerprint.branchHints.contains("feature/login"))
        #expect(fingerprint.fileNames.contains("profileview.swift"))
        #expect(fingerprint.repoNames.contains("mobile-app"))
        #expect(fingerprint.repoRoots.contains("mobile-app"))
        #expect(fingerprint.gitBranches.contains("feature/login"))
    }

    @Test func gitMetadataResolverReadsRepoRootAndBranch() async throws {
        let tempRoot = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("judge-chronos-git-\(UUID().uuidString)", isDirectory: true)
        let repoRoot = tempRoot.appendingPathComponent("mobile-app", isDirectory: true)
        let gitDir = repoRoot.appendingPathComponent(".git", isDirectory: true)
        let refsDir = gitDir.appendingPathComponent("refs/heads/feature", isDirectory: true)
        let fileURL = repoRoot.appendingPathComponent("Sources/ProfileView.swift")

        try FileManager.default.createDirectory(at: refsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "ref: refs/heads/feature/login\n".write(to: gitDir.appendingPathComponent("HEAD"), atomically: true, encoding: .utf8)
        try "abc123\n".write(to: refsDir.appendingPathComponent("login"), atomically: true, encoding: .utf8)
        try "// swift".write(to: fileURL, atomically: true, encoding: .utf8)

        let metadata = GitMetadataResolver.shared.metadata(for: fileURL.path)

        #expect(metadata.repoRoot == repoRoot.path)
        #expect(metadata.gitBranch == "feature/login")
    }

    @Test func contextFusionSuggestsExpectedCategoryFromJiraAndTerminal() async throws {
        let now = Date()
        let jiraSession = Session(
            id: UUID(),
            startTime: now,
            endTime: now.addingTimeInterval(300),
            sourceApp: "Google Chrome",
            bundleId: "com.google.Chrome",
            lastWindowTitle: "Jira - Sprint Board",
            windowTitleSamples: ["Jira - Sprint Board"],
            rawEventIds: [],
            isIdle: false
        )
        let terminalSession = Session(
            id: UUID(),
            startTime: now,
            endTime: now.addingTimeInterval(300),
            sourceApp: "Ghostty",
            bundleId: "com.mitchellh.ghostty",
            rawEventIds: [],
            isIdle: false
        )

        #expect(ContextFusionService.shared.suggestAutomaticCategoryName(for: jiraSession) == "Project Management")
        #expect(ContextFusionService.shared.suggestAutomaticCategoryName(for: terminalSession) == "Development")
    }

    @Test func ruleMatcherHonorsPriorityAndWindowTitle() async throws {
        let session = Session(
            id: UUID(),
            startTime: Date(),
            endTime: Date().addingTimeInterval(900),
            sourceApp: "Google Chrome",
            bundleId: "com.google.Chrome",
            lastWindowTitle: "Jira ABC-123 planning",
            windowTitleSamples: ["Jira ABC-123 planning"],
            rawEventIds: [],
            isIdle: false
        )

        let low = Rule(
            id: UUID(),
            name: "Generic Chrome",
            priority: 5,
            isEnabled: true,
            bundleIdPattern: "chrome",
            appNamePattern: "Chrome",
            windowTitlePattern: nil,
            minDuration: nil,
            targetProjectId: nil,
            targetCategoryId: UUID(),
            targetTagIds: [],
            markAsPrivate: false
        )
        let high = Rule(
            id: UUID(),
            name: "Jira Work",
            priority: 20,
            isEnabled: true,
            bundleIdPattern: nil,
            appNamePattern: "Chrome",
            windowTitlePattern: "jira",
            minDuration: 60,
            targetProjectId: nil,
            targetCategoryId: UUID(),
            targetTagIds: [],
            markAsPrivate: false
        )

        let evaluation = RuleMatcher.shared.evaluate(session: session, rules: [low, high])
        #expect(evaluation?.rule.id == high.id)
    }

    @Test func rulesEngineAppliesTargetActivity() async throws {
        let activityId = UUID()
        let rule = Rule(
            id: UUID(),
            name: "Match Activity",
            priority: 10,
            isEnabled: true,
            bundleIdPattern: "chrome",
            appNamePattern: "Chrome",
            windowTitlePattern: nil,
            minDuration: nil,
            targetProjectId: nil,
            targetCategoryId: nil,
            targetActivityId: activityId,
            targetTagIds: [],
            markAsPrivate: false
        )
        let match = RuleMatch(
            id: UUID(),
            ruleId: rule.id,
            sessionId: UUID(),
            timestamp: Date(),
            appliedChanges: ""
        )
        var session = Session(
            id: match.sessionId,
            startTime: Date(),
            endTime: Date().addingTimeInterval(300),
            sourceApp: "Google Chrome",
            rawEventIds: [],
            isIdle: false
        )

        RulesEngine.shared.apply(match: match, to: &session, using: [rule])

        #expect(session.activityId == activityId)
    }

    @Test func localDataStoreAppliesAutomaticCategoryForContextualSessions() async throws {
        let tempURL = makeTempStoreURL()
        let store = LocalDataStore(fileURL: tempURL)
        store.updatePreferences { $0.hasConsentedToActivityRecording = true }
        let start = Date()
        let raw = RawEvent(
            id: UUID(),
            timestamp: start,
            duration: 300,
            bundleId: "com.google.Chrome",
            appName: "Google Chrome",
            windowTitle: nil,
            source: .appUsage,
            metadataHash: UUID().uuidString,
            importedAt: start
        )
        store.addRawEvent(raw)
        store.addContextEvent(
            ContextEvent(
                id: UUID(),
                timestamp: start.addingTimeInterval(20),
                bundleId: "com.google.Chrome",
                appName: "Google Chrome",
                windowTitle: "Jira - Sprint planning",
                documentPath: nil
            )
        )

        let dayEvents = store.events(from: start.addingTimeInterval(-60), to: start.addingTimeInterval(600))
        let categorized = store.applyCategories(to: dayEvents)
        let categoryNames = Set(categorized.compactMap { store.categoryName(for: $0.categoryId) })
        #expect(categoryNames.contains("Project Management") || categoryNames.contains("Development"))
    }

    @Test func localDataStoreInfersProjectAndActivityFromContext() async throws {
        let tempURL = makeTempStoreURL()
        let store = LocalDataStore(fileURL: tempURL)
        let project = Project(name: "Website Refresh", colorHex: "#3366FF")
        let activity = Activity(name: "Planning", projectId: project.id)
        store.addProject(project)
        store.addActivity(activity)

        store.addSession(
            Session(
                id: UUID(),
                startTime: Date(),
                endTime: Date().addingTimeInterval(1800),
                sourceApp: "Figma",
                lastWindowTitle: "Website Refresh planning board",
                windowTitleSamples: ["Website Refresh planning board"],
                rawEventIds: [],
                isIdle: false
            )
        )

        let session = try #require(store.sessions.first)
        #expect(session.inferredProjectId == project.id)
        #expect(session.activityId == activity.id)
    }

    @Test func manualCorrectionsTrainFutureInferenceAndReasons() async throws {
        let tempURL = makeTempStoreURL()
        let store = LocalDataStore(fileURL: tempURL)
        let project = Project(name: "Client Alpha", colorHex: "#2255FF")
        let activity = Activity(name: "Sprint Planning", projectId: project.id)
        store.addProject(project)
        store.addActivity(activity)

        let base = Date()
        store.addSession(
            Session(
                id: UUID(),
                startTime: base,
                endTime: base.addingTimeInterval(900),
                sourceApp: "Google Chrome",
                source: .browser,
                bundleId: "com.google.Chrome",
                lastWindowTitle: "ALPHA-12 feature/login planning",
                windowTitleSamples: ["ALPHA-12 feature/login planning"],
                documentPathSamples: ["/Users/test/src/client-alpha-app/feature/login/Planning.md"],
                rawEventIds: [],
                isIdle: false
            )
        )
        let firstSession = try #require(store.sessions.first)
        store.updateSessionProject(sessionId: firstSession.id, projectId: project.id)
        store.updateSessionActivity(sessionId: firstSession.id, activityId: activity.id)

        store.addSession(
            Session(
                id: UUID(),
                startTime: base.addingTimeInterval(1800),
                endTime: base.addingTimeInterval(2700),
                sourceApp: "Google Chrome",
                source: .browser,
                bundleId: "com.google.Chrome",
                lastWindowTitle: "ALPHA-12 feature/login implementation notes",
                windowTitleSamples: ["ALPHA-12 feature/login implementation notes"],
                documentPathSamples: ["/Users/test/src/client-alpha-app/feature/login/Todo.md"],
                rawEventIds: [],
                isIdle: false
            )
        )

        let learnedSession = try #require(store.sessions.last)
        #expect(learnedSession.id != firstSession.id)
        #expect(learnedSession.inferredProjectId == project.id || learnedSession.projectId == project.id)
        #expect(learnedSession.activityId == activity.id)
        #expect(learnedSession.inferenceReasons.contains(where: { $0.summary.contains("manual correction") }))
    }

    @Test func inferenceReasonsExplainProjectMatch() async throws {
        let tempURL = makeTempStoreURL()
        let store = LocalDataStore(fileURL: tempURL)
        let project = Project(name: "Roadmap", colorHex: "#6633FF")
        store.addProject(project)

        store.addSession(
            Session(
                id: UUID(),
                startTime: Date(),
                endTime: Date().addingTimeInterval(600),
                sourceApp: "Figma",
                lastWindowTitle: "Roadmap exploration board",
                windowTitleSamples: ["Roadmap exploration board"],
                rawEventIds: [],
                isIdle: false
            )
        )

        let session = try #require(store.sessions.first)
        #expect(session.inferredProjectId == project.id)
        #expect(session.inferenceReasons.isEmpty == false)
    }

    @Test func reportSessionQueryUsesInferredProjectFallback() async throws {
        let tempURL = makeTempStoreURL()
        let store = LocalDataStore(fileURL: tempURL)
        let project = Project(name: "Client Work", colorHex: "#123456", isBillable: true)
        store.addProject(project)
        store.addSession(
            Session(
                id: UUID(),
                startTime: Date(),
                endTime: Date().addingTimeInterval(600),
                sourceApp: "Linear",
                rawEventIds: [],
                inferredProjectId: project.id,
                isIdle: false
            )
        )

        let config = ReportConfiguration(
            template: .timesheet,
            startDate: Date().addingTimeInterval(-60),
            endDate: Date().addingTimeInterval(3600),
            projectIds: [project.id],
            includeSubprojects: false,
            groupBy: .project,
            companyName: "",
            companyLogo: nil,
            clientName: nil,
            notes: "",
            hourlyRate: nil,
            taxRate: nil,
            showBillableOnly: false
        )

        let sessions = ReportSessionQuery.sessions(for: config, dataStore: store)

        #expect(sessions.count == 1)
        let session = try #require(sessions.first)
        #expect(store.effectiveProjectId(for: session) == project.id)
    }

    @Test func localDataStoreUsesInjectedIngestionProvider() async throws {
        let tempURL = makeTempStoreURL()
        let start = Date()
        let provider = MockIngestionProvider(events: [
            RawEvent(
                id: UUID(),
                timestamp: start,
                duration: 120,
                bundleId: "com.microsoft.VSCode",
                appName: "Visual Studio Code",
                windowTitle: "feature.swift",
                source: .appUsage,
                metadataHash: UUID().uuidString,
                importedAt: start
            )
        ])
        let store = LocalDataStore(
            fileURL: tempURL,
            channel: .macAppStore,
            ingestionProvider: provider
        )
        store.updatePreferences { $0.hasConsentedToActivityRecording = true }

        try await store.performIncrementalImport()

        #expect(store.activityCapabilities.supportsHistoricalImport == false)
        #expect(store.rawEvents.isEmpty == false)
        #expect(store.sessions.isEmpty == false)
    }

    @Test func incrementalImportRequiresRecordingConsent() async throws {
        let tempURL = makeTempStoreURL()
        let start = Date()
        let provider = MockIngestionProvider(events: [
            RawEvent(
                id: UUID(),
                timestamp: start,
                duration: 60,
                bundleId: "com.example.app",
                appName: "Example",
                windowTitle: "Window",
                source: .appUsage,
                metadataHash: UUID().uuidString,
                importedAt: start
            )
        ])
        let store = LocalDataStore(
            fileURL: tempURL,
            channel: .macAppStore,
            ingestionProvider: provider
        )

        try await store.performIncrementalImport()

        #expect(store.rawEvents.isEmpty)
        #expect(store.sessions.isEmpty)
    }

    @Test func browserSessionsArePersistedIntoTimeline() async throws {
        let tempURL = makeTempStoreURL()
        let store = LocalDataStore(fileURL: tempURL)
        store.updatePreferences { $0.hasConsentedToActivityRecording = true }
        let start = Date()
        let session = BrowserSession(
            id: UUID(),
            browser: "chrome",
            domain: "github.com",
            url: "https://github.com/openai/openai-python",
            title: "openai/openai-python",
            startTime: start,
            tabId: "7",
            lastActivityAt: start.addingTimeInterval(120),
            endTime: start.addingTimeInterval(120),
            isActive: false
        )

        store.addBrowserSession(session)

        let events = store.events(from: start.addingTimeInterval(-10), to: start.addingTimeInterval(300))
        #expect(events.count == 1)
        #expect(events.first?.source == .browser)
        #expect(events.first?.appDisplayName == "github.com")
        #expect(events.first?.windowTitle == "openai/openai-python")
    }

    @Test func callSessionsArePersistedAsMeetings() async throws {
        let tempURL = makeTempStoreURL()
        let store = LocalDataStore(fileURL: tempURL)
        store.updatePreferences { $0.hasConsentedToActivityRecording = true }
        let start = Date()
        let call = DetectedCall(
            app: .zoom,
            startTime: start,
            endTime: start.addingTimeInterval(1800),
            title: "Client Review",
            participants: nil,
            isActive: false
        )

        store.addCallSession(from: call, projectId: nil, categoryId: nil, note: "Discussed scope")

        #expect(store.sessions.count == 1)
        #expect(store.sessions.first?.source == .call)
        #expect(store.categoryName(for: store.sessions.first?.categoryId) == "Meetings")
        #expect(store.sessions.first?.note == "Discussed scope")
    }

    @Test func realtimeCaptureRequiresConsentAcrossManualPipelines() async throws {
        let tempURL = makeTempStoreURL()
        let store = LocalDataStore(fileURL: tempURL)
        let start = Date()

        store.addContextEvent(
            ContextEvent(
                id: UUID(),
                timestamp: start,
                bundleId: "com.example.app",
                appName: "Example",
                windowTitle: "Ignored",
                documentPath: nil
            )
        )
        store.addBrowserSession(
            BrowserSession(
                id: UUID(),
                browser: "chrome",
                domain: "example.com",
                url: "https://example.com/page",
                title: "Example",
                startTime: start,
                tabId: "1",
                lastActivityAt: start.addingTimeInterval(30),
                endTime: start.addingTimeInterval(30),
                isActive: false
            )
        )
        store.addCallSession(
            from: DetectedCall(
                app: .zoom,
                startTime: start,
                endTime: start.addingTimeInterval(300),
                title: "Blocked Call",
                participants: nil,
                isActive: false
            ),
            projectId: nil,
            categoryId: nil,
            note: nil
        )

        #expect(store.contextEvents.isEmpty)
        #expect(store.browserHistory(from: start.addingTimeInterval(-60), to: start.addingTimeInterval(600)).isEmpty)
        #expect(store.sessions.isEmpty)
    }

    @Test func browserHistoryReturnsPersistedVisits() async throws {
        let tempURL = makeTempStoreURL()
        let store = LocalDataStore(fileURL: tempURL)
        store.updatePreferences { $0.hasConsentedToActivityRecording = true }
        let start = Date()
        store.addBrowserSession(
            BrowserSession(
                id: UUID(),
                browser: "chrome",
                domain: "docs.example.com",
                url: "https://docs.example.com/guide",
                title: "Guide",
                startTime: start,
                tabId: "4",
                lastActivityAt: start.addingTimeInterval(45),
                endTime: start.addingTimeInterval(45),
                isActive: false
            )
        )

        let history = store.browserHistory(from: start.addingTimeInterval(-60), to: start.addingTimeInterval(360))

        #expect(history.count == 1)
        #expect(history.first?.domain == "docs.example.com")
        #expect(history.first?.title == "Guide")
    }

    @Test func browserHostSplitsSessionsWhenPageChangesOnSameDomain() async throws {
        let tempURL = makeTempStoreURL()
        let store = LocalDataStore(fileURL: tempURL)
        store.updatePreferences {
            $0.hasConsentedToActivityRecording = true
            $0.browserTrackingEnabled = true
        }

        let host = BrowserExtensionHost.shared
        host.stopListening()
        host.clearHistory()
        host.configure(dataStore: store)

        let start = Date()
        host.processTestMessage(
            BrowserMessage(
                browser: "chrome",
                url: "https://github.com/org/repo/issues",
                title: "Issues",
                domain: "github.com",
                timestamp: start,
                tabId: "tab-1",
                windowFocused: true
            )
        )
        host.processTestMessage(
            BrowserMessage(
                browser: "chrome",
                url: "https://github.com/org/repo/pulls",
                title: "Pull Requests",
                domain: "github.com",
                timestamp: start.addingTimeInterval(30),
                tabId: "tab-1",
                windowFocused: true
            )
        )
        host.closeTestSession(browser: "chrome", endedAt: start.addingTimeInterval(75))

        let history = store.browserHistory(from: start.addingTimeInterval(-60), to: start.addingTimeInterval(600))

        #expect(history.count == 2)
        #expect(Set(history.map(\.title)) == Set(["Issues", "Pull Requests"]))
    }

    @Test func reportSessionQueryIncludesOverlappingBillableSubprojects() async throws {
        let tempURL = makeTempStoreURL()
        let store = LocalDataStore(fileURL: tempURL)

        let parent = Project(name: "Client Work", colorHex: "#3366FF", isBillable: true)
        let child = Project(name: "Sprint", colorHex: "#33AA66", parentId: parent.id, isBillable: true)
        store.addProject(parent)
        store.addProject(child)

        let start = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_700_000_000))
        store.addSession(
            Session(
                id: UUID(),
                startTime: start.addingTimeInterval(23 * 3600),
                endTime: start.addingTimeInterval(25 * 3600),
                sourceApp: "Xcode",
                rawEventIds: [],
                projectId: child.id,
                isIdle: false
            )
        )

        let config = ReportConfiguration(
            template: .timesheet,
            startDate: start.addingTimeInterval(24 * 3600),
            endDate: start.addingTimeInterval(48 * 3600),
            projectIds: [parent.id],
            includeSubprojects: true,
            groupBy: .day,
            companyName: "",
            companyLogo: nil,
            clientName: nil,
            notes: "",
            hourlyRate: nil,
            taxRate: nil,
            showBillableOnly: true
        )

        let sessions = ReportSessionQuery.sessions(for: config, dataStore: store)

        #expect(sessions.count == 1)
        #expect(sessions.first?.projectId == child.id)
    }

    @Test func reportWeekGroupingDoesNotMergeDifferentYears() async throws {
        let sessions = [
            Session(
                id: UUID(),
                startTime: DateComponents(calendar: .current, year: 2025, month: 1, day: 2, hour: 9).date!,
                endTime: DateComponents(calendar: .current, year: 2025, month: 1, day: 2, hour: 10).date!,
                sourceApp: "Xcode",
                rawEventIds: [],
                isIdle: false
            ),
            Session(
                id: UUID(),
                startTime: DateComponents(calendar: .current, year: 2026, month: 1, day: 1, hour: 9).date!,
                endTime: DateComponents(calendar: .current, year: 2026, month: 1, day: 1, hour: 10).date!,
                sourceApp: "Safari",
                rawEventIds: [],
                isIdle: false
            )
        ]

        let grouped = ReportSessionQuery.groupedSessions(sessions, by: .week, dataStore: LocalDataStore(fileURL: makeTempStoreURL()))

        #expect(grouped.count == 2)
    }

    private func makeKnowledgeCFixtureDatabase() throws -> URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("knowledgec-\(UUID().uuidString).sqlite")
        var db: OpaquePointer?
        guard sqlite3_open(url.path, &db) == SQLITE_OK, let db else {
            throw NSError(domain: "JudgeChronosTests", code: 1)
        }
        defer { sqlite3_close(db) }

        let create = """
        CREATE TABLE ZOBJECT (
            ZVALUESTRING TEXT,
            ZSTARTDATE REAL,
            ZENDDATE REAL,
            ZSTREAMNAME TEXT
        );
        """
        guard sqlite3_exec(db, create, nil, nil, nil) == SQLITE_OK else {
            throw NSError(domain: "JudgeChronosTests", code: 2)
        }

        let base = Date(timeIntervalSince1970: 1_700_000_000).timeIntervalSince1970 - KnowledgeCReader.macAbsoluteTimeIntervalSince1970
        let insert = """
        INSERT INTO ZOBJECT (ZVALUESTRING, ZSTARTDATE, ZENDDATE, ZSTREAMNAME)
        VALUES ('Visual Studio Code', \(base + 600), \(base + 900), '/app/usage'),
               ('Terminal', \(base - 600), \(base - 300), '/app/usage');
        """
        guard sqlite3_exec(db, insert, nil, nil, nil) == SQLITE_OK else {
            throw NSError(domain: "JudgeChronosTests", code: 3)
        }
        return url
    }

    private func makeTempStoreURL() -> URL {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("judge-chronos-tests-\(UUID().uuidString)", isDirectory: true)
        return directory.appendingPathComponent("local_data.json")
    }
}

final class MockAICategoryService: AICategoryServiceType {
    var availability: AIAvailability = .available
    func refreshAvailability() async -> AIAvailability { availability }
    func suggestCategory(for event: ActivityEvent) async throws -> AISuggestion {
        AISuggestion(category: "Focus", rationale: nil)
    }
    func suggestCategories(from events: [ActivityEvent]) async throws -> [String] {
        ["Focus", "Meetings"]
    }
}

@MainActor
final class MockIngestionProvider: ActivityIngestionProvider {
    let capabilities = ActivityCapabilities(
        supportsHistoricalImport: false,
        requiresFullDiskAccess: false,
        supportsBrowserTracking: true,
        supportsCallDetection: true,
        supportsWindowTitles: true
    )
    private let events: [RawEvent]

    init(events: [RawEvent]) {
        self.events = events
    }

    func fetchIncremental(since lastImport: Date?) async throws -> [RawEvent] {
        events
    }
}

@MainActor
struct BrowserConsentRevocationTests {

    enum Revocation: CaseIterable {
        case consentWithdrawn, privateMode, trackingDisabled
    }

    @Test(arguments: Revocation.allCases)
    func revocationStopsBrowserIngestionImmediately(_ revocation: Revocation) async throws {
        let (store, host) = makeTrackingHost()
        revoke(revocation, in: store)

        // No coordinator `apply` here: the host itself must refuse the visit.
        host.processTestMessage(visit("https://example.com/after", at: Date()))

        #expect(host.activeSessions.isEmpty)
    }

    @Test(arguments: [Revocation.consentWithdrawn, .privateMode])
    func revocationDiscardsTheOpenVisit(_ revocation: Revocation) async throws {
        let (store, host) = makeTrackingHost()
        let start = Date().addingTimeInterval(-60)
        host.processTestMessage(visit("https://example.com/open", at: start))
        revoke(revocation, in: store)

        host.stopListening()

        #expect(host.activeSessions.isEmpty)
        #expect(host.recentSessions.isEmpty)
        #expect(host.exportSessions(from: start.addingTimeInterval(-60), to: Date()).isEmpty)
        #expect(store.browserVisitRecords.isEmpty)
    }

    @Test func turningOffBrowserTrackingKeepsTheConsentedVisit() async throws {
        let (store, host) = makeTrackingHost()
        host.processTestMessage(visit("https://example.com/open", at: Date().addingTimeInterval(-60)))
        revoke(.trackingDisabled, in: store)

        host.stopListening()

        #expect(store.browserVisitRecords.map(\.url) == ["https://example.com/open"])
    }

    private func makeTrackingHost() -> (LocalDataStore, BrowserExtensionHost) {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("judge-chronos-revocation-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("local_data.json")
        let store = LocalDataStore(fileURL: url)
        store.updatePreferences {
            $0.hasConsentedToActivityRecording = true
            $0.privateModeEnabled = false
            $0.browserTrackingEnabled = true
        }
        let host = BrowserExtensionHost.shared
        host.stopListening()
        host.clearHistory()
        host.configure(dataStore: store)
        return (store, host)
    }

    private func revoke(_ revocation: Revocation, in store: LocalDataStore) {
        store.updatePreferences {
            switch revocation {
            case .consentWithdrawn: $0.hasConsentedToActivityRecording = false
            case .privateMode: $0.privateModeEnabled = true
            case .trackingDisabled: $0.browserTrackingEnabled = false
            }
        }
    }

    private func visit(_ url: String, at timestamp: Date) -> BrowserMessage {
        BrowserMessage(
            browser: "chrome",
            url: url,
            title: "Example",
            domain: "example.com",
            timestamp: timestamp,
            tabId: "tab-1",
            windowFocused: true
        )
    }
}

@MainActor
struct UITestingIsolationTests {

    private let allFlags = [
        "app",
        "--ui-testing-complete-onboarding",
        "--ui-testing-enable-recording",
        "--ui-testing-enable-browser-tracking"
    ]

    @Test func normalLaunchHasNoTestingConfiguration() async throws {
        let environment = ["JUDGE_CHRONOS_STORE_DIR": "/tmp/anywhere", "JUDGE_CHRONOS_CHANNEL": "macAppStore"]
        #expect(UITestingConfiguration.resolve(arguments: ["app"], environment: environment) == nil)
    }

    @Test func testLaunchStorageCannotBeRedirected() async throws {
        let temporary = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let testing = try #require(UITestingConfiguration.resolve(
            arguments: allFlags,
            environment: ["JUDGE_CHRONOS_STORE_DIR": "/tmp/real-data"],
            temporaryDirectory: temporary
        ))

        #expect(testing.storeFileURL.path.hasPrefix(temporary.path + "/judge-chronos-testing-"))
    }

    @Test func hostedUnitTestsUseIsolatedStorage() async throws {
        let testing = UITestingConfiguration.resolve(
            arguments: ["app"],
            environment: ["XCTestConfigurationFilePath": "/tmp/config"]
        )
        #expect(testing != nil)
    }

    @Test func launchFlagsApplyToTheIsolatedStore() async throws {
        let testing = try #require(UITestingConfiguration.resolve(arguments: allFlags, environment: [:]))
        let store = LocalDataStore(fileURL: testing.storeFileURL)

        store.applyUITestingLaunchFlags(testing)

        #expect(store.preferences.hasCompletedOnboarding)
        #expect(store.preferences.hasConsentedToActivityRecording)
        #expect(store.preferences.browserTrackingEnabled)
    }

    @Test func launchFlagsNeverTouchAnyOtherStore() async throws {
        let testing = try #require(UITestingConfiguration.resolve(arguments: allFlags, environment: [:]))
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("judge-chronos-user-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("local_data.json")
        let store = LocalDataStore(fileURL: url)
        store.updatePreferences {
            $0.hasCompletedOnboarding = false
            $0.hasConsentedToActivityRecording = false
            $0.privateModeEnabled = true
            $0.browserTrackingEnabled = false
        }

        store.applyUITestingLaunchFlags(testing)

        #expect(!store.preferences.hasCompletedOnboarding)
        #expect(!store.preferences.hasConsentedToActivityRecording)
        #expect(store.preferences.privateModeEnabled)
        #expect(!store.preferences.browserTrackingEnabled)
    }
}
