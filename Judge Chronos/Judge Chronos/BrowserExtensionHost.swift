import AppKit
import Foundation
import Network

// MARK: - Browser Extension Message
struct BrowserMessage: Codable {
    let browser: String
    let url: String
    let title: String
    let domain: String
    let timestamp: Date
    let tabId: String?
    let windowFocused: Bool
}

private struct BrowserExtensionEvent: Decodable {
    private static let fallbackTimestampFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    let type: String
    let browser: String?
    let url: String?
    let title: String?
    let domain: String?
    let timestamp: Date
    let tabId: String?
    let windowFocused: Bool?

    private enum CodingKeys: String, CodingKey {
        case type
        case browser
        case url
        case title
        case domain
        case timestamp
        case tabId
        case windowFocused
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decode(String.self, forKey: .type)
        browser = try container.decodeIfPresent(String.self, forKey: .browser)
        url = try container.decodeIfPresent(String.self, forKey: .url)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        domain = try container.decodeIfPresent(String.self, forKey: .domain)
        windowFocused = try container.decodeIfPresent(Bool.self, forKey: .windowFocused)
        if let date = try container.decodeIfPresent(Date.self, forKey: .timestamp) {
            timestamp = date
        } else if let text = try container.decodeIfPresent(String.self, forKey: .timestamp),
                  let parsed = Self.fallbackTimestampFormatter.date(from: text) ?? ISO8601DateFormatter().date(from: text) {
            timestamp = parsed
        } else {
            timestamp = Date()
        }
        if let tab = try container.decodeIfPresent(String.self, forKey: .tabId) {
            tabId = tab
        } else if let tab = try container.decodeIfPresent(Int.self, forKey: .tabId) {
            tabId = String(tab)
        } else {
            tabId = nil
        }
    }
}

// MARK: - Browser Session Tracker
struct BrowserSession: Identifiable, Codable {
    let id: UUID
    let browser: String
    let domain: String
    let url: String
    let title: String
    let startTime: Date
    let tabId: String?
    var lastActivityAt: Date
    var endTime: Date?
    var isActive: Bool

    var duration: TimeInterval {
        let end = endTime ?? lastActivityAt
        return max(0, end.timeIntervalSince(startTime))
    }
}

// MARK: - Browser Extension Host
@MainActor
final class BrowserExtensionHost: ObservableObject {
    static let shared = BrowserExtensionHost()

    @Published private(set) var activeSessions: [BrowserSession] = []
    @Published private(set) var recentSessions: [BrowserSession] = []
    @Published private(set) var isListening = false
    @Published private(set) var serverStatus: String = "Stopped"
    @Published private(set) var lastMessageAt: Date?
    @Published private(set) var connectionToken: String

    private weak var dataStore: LocalDataStore?
    private var timer: Timer?
    private var loopbackServer: BrowserLoopbackServer?
    private let minSessionDuration: TimeInterval = 5
    private let staleThreshold: TimeInterval = 60
    private let serverPort: UInt16 = 8765
    private let tokenDefaultsKey = "JudgeChronosBrowserBridgeToken"

    // MARK: - URL Categorization
    private let productiveDomains: Set<String> = [
        "github.com", "gitlab.com", "bitbucket.org",
        "stackoverflow.com", "docs.microsoft.com", "developer.apple.com",
        "figma.com", "sketch.com", "linear.app", "jira.com", "asana.com",
        "notion.so", "confluence.atlassian.com",
        "slack.com", "discord.com",
    ]

    private let distractingDomains: Set<String> = [
        "facebook.com", "twitter.com", "x.com", "instagram.com",
        "tiktok.com", "youtube.com", "reddit.com", "netflix.com",
        "twitch.tv", "9gag.com"
    ]

    private init() {
        // Test launches get a throwaway token and leave the user's defaults alone.
        guard UITestingConfiguration.current == nil else {
            connectionToken = UUID().uuidString.replacingOccurrences(of: "-", with: "")
            return
        }
        let defaults = UserDefaults.standard
        if let existing = defaults.string(forKey: tokenDefaultsKey), !existing.isEmpty {
            connectionToken = existing
        } else {
            let generated = UUID().uuidString.replacingOccurrences(of: "-", with: "")
            defaults.set(generated, forKey: tokenDefaultsKey)
            connectionToken = generated
        }
    }

    // MARK: - Lifecycle
    func configure(dataStore: LocalDataStore) {
        self.dataStore = dataStore
        loadPersistedHistory()
    }

    func startListening(dataStore: LocalDataStore) {
        configure(dataStore: dataStore)
        guard !isListening else { return }
        isListening = true

        startServer()
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.cleanupStaleSessions()
            }
        }
    }

    func stopListening() {
        isListening = false
        timer?.invalidate()
        timer = nil
        loopbackServer?.stop()
        loopbackServer = nil
        serverStatus = "Stopped"

        if isCaptureAllowed {
            for index in activeSessions.indices where activeSessions[index].isActive {
                finishSession(at: index, endedAt: Date())
            }
        } else {
            // Consent withdrawn or Private Mode: drop open visits, keep nothing in memory.
            activeSessions.removeAll()
        }
        loadPersistedHistory()
    }

    // MARK: - Message Handling
    func processIncomingPayload(_ payload: Data) {
        guard isListening, isIngestionAllowed else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let event = try? decoder.decode(BrowserExtensionEvent.self, from: payload) else {
            serverStatus = "Received malformed browser payload"
            return
        }
        lastMessageAt = event.timestamp

        switch event.type {
        case "CONNECTED":
            serverStatus = "Connected to \(event.browser?.capitalized ?? "browser") extension"
        case "URL_ACTIVE":
            guard let message = browserMessage(from: event) else { return }
            handleMessage(message)
            serverStatus = "Receiving browser activity"
        case "URL_INACTIVE", "BROWSER_BLUR":
            if let browser = event.browser {
                handleBrowserLostFocus(browser: browser)
            }
        case "TAB_CLOSED":
            if let browser = event.browser {
                handleTabClosed(browser: browser, tabId: event.tabId)
            }
        default:
            break
        }
    }

    func handleMessage(_ message: BrowserMessage) {
        guard isListening else { return }
        handleMessage(message, bypassListenerRequirement: false)
    }

    #if DEBUG
    func processTestMessage(_ message: BrowserMessage) {
        handleMessage(message, bypassListenerRequirement: true)
    }

    func closeTestSession(browser: String, endedAt: Date) {
        closeActiveSession(for: browser, endedAt: endedAt)
    }
    #endif

    // Read live from preferences, so revocation applies before the capture
    // coordinator has had a chance to stop the listener.
    private var isCaptureAllowed: Bool {
        dataStore?.isRealtimeCaptureEnabled == true
    }

    private var isIngestionAllowed: Bool {
        isCaptureAllowed && dataStore?.preferences.browserTrackingEnabled == true
    }

    private func handleMessage(_ message: BrowserMessage, bypassListenerRequirement: Bool) {
        guard isListening || bypassListenerRequirement, isIngestionAllowed else { return }

        if let existingIndex = activeSessions.firstIndex(where: {
            $0.isActive &&
            $0.browser == message.browser &&
            $0.tabId == message.tabId
        }) {
            if activeSessions[existingIndex].url != message.url || activeSessions[existingIndex].title != URLParser.sanitizeTitle(message.title) {
                finishSession(at: existingIndex, endedAt: message.timestamp)
            } else {
                activeSessions[existingIndex].lastActivityAt = message.timestamp
                activeSessions[existingIndex].endTime = nil
                return
            }
        }

        if let matchingSessionIndex = activeSessions.firstIndex(where: {
            $0.isActive &&
            $0.browser == message.browser &&
            $0.tabId == message.tabId &&
            $0.url == message.url &&
            $0.title == URLParser.sanitizeTitle(message.title)
        }) {
            activeSessions[matchingSessionIndex].lastActivityAt = message.timestamp
            activeSessions[matchingSessionIndex].endTime = nil
            return
        }

        closeActiveSession(for: message.browser, endedAt: message.timestamp)
        let session = BrowserSession(
            id: UUID(),
            browser: message.browser,
            domain: message.domain,
            url: message.url,
            title: URLParser.sanitizeTitle(message.title),
            startTime: message.timestamp,
            tabId: message.tabId,
            lastActivityAt: message.timestamp,
            endTime: nil,
            isActive: true
        )
        activeSessions.append(session)
    }

    func handleBrowserLostFocus(browser: String) {
        closeActiveSession(for: browser, endedAt: Date())
    }

    func handleTabClosed(browser: String, tabId: String?) {
        guard let index = activeSessions.firstIndex(where: {
            $0.isActive &&
            $0.browser == browser &&
            (tabId == nil || $0.tabId == tabId)
        }) else {
            return
        }
        finishSession(at: index, endedAt: activeSessions[index].lastActivityAt)
    }

    private func closeActiveSession(for browser: String, endedAt: Date) {
        if let index = activeSessions.firstIndex(where: { $0.isActive && $0.browser == browser }) {
            finishSession(at: index, endedAt: endedAt)
        }
    }

    private func finishSession(at index: Int, endedAt: Date) {
        guard activeSessions.indices.contains(index) else { return }
        activeSessions[index].isActive = false
        activeSessions[index].endTime = max(endedAt, activeSessions[index].startTime)
        let session = activeSessions[index]
        persist(session: session)
    }

    private func cleanupStaleSessions() {
        let now = Date()
        for index in activeSessions.indices where activeSessions[index].isActive {
            if now.timeIntervalSince(activeSessions[index].lastActivityAt) > staleThreshold {
                finishSession(at: index, endedAt: activeSessions[index].lastActivityAt)
            }
        }
        activeSessions.removeAll { session in
            !session.isActive && (session.endTime ?? session.lastActivityAt) < now.addingTimeInterval(-86_400)
        }
        trimRecentHistory(referenceDate: now)
    }

    private func persist(session: BrowserSession) {
        guard isCaptureAllowed, session.duration >= minSessionDuration else { return }
        dataStore?.addBrowserSession(session)
        insertRecentHistory(session)
    }

    private func loadPersistedHistory(limit: Int = 25) {
        guard let dataStore else {
            recentSessions = []
            return
        }
        let startDate = Date().addingTimeInterval(-7 * 86_400)
        recentSessions = Array(
            dataStore.browserHistory(from: startDate, to: Date())
                .prefix(limit)
                .map { record in
                    BrowserSession(
                        id: record.id,
                        browser: record.browser,
                        domain: record.domain,
                        url: record.url,
                        title: record.title,
                        startTime: record.startTime,
                        tabId: nil,
                        lastActivityAt: record.endTime,
                        endTime: record.endTime,
                        isActive: false
                    )
                }
        )
    }

    private func insertRecentHistory(_ session: BrowserSession) {
        let cutoff = Date().addingTimeInterval(-7 * 86_400)
        let sessionEnd = session.endTime ?? session.lastActivityAt
        guard sessionEnd >= cutoff else { return }
        recentSessions.removeAll { $0.id == session.id }
        recentSessions.insert(session, at: 0)
        trimRecentHistory(referenceDate: Date())
    }

    private func trimRecentHistory(referenceDate: Date) {
        let cutoff = referenceDate.addingTimeInterval(-7 * 86_400)
        recentSessions = recentSessions
            .filter { ($0.endTime ?? $0.lastActivityAt) >= cutoff }
            .sorted { lhs, rhs in
                (lhs.endTime ?? lhs.lastActivityAt) > (rhs.endTime ?? rhs.lastActivityAt)
            }
        if recentSessions.count > 25 {
            recentSessions = Array(recentSessions.prefix(25))
        }
    }

    private func browserMessage(from event: BrowserExtensionEvent) -> BrowserMessage? {
        guard let browser = event.browser,
              let url = event.url,
              let title = event.title,
              URLParser.isValidURL(url) else {
            return nil
        }
        let domain = event.domain ?? URLParser.extractDomain(from: url)
        guard !domain.isEmpty else { return nil }
        return BrowserMessage(
            browser: browser,
            url: url,
            title: title,
            domain: domain,
            timestamp: event.timestamp,
            tabId: event.tabId,
            windowFocused: event.windowFocused ?? true
        )
    }

    private func startServer() {
        loopbackServer = BrowserLoopbackServer(
            port: serverPort,
            requiredToken: connectionToken
        ) { [weak self] payload in
            Task { @MainActor [weak self] in
                self?.processIncomingPayload(payload)
            }
        }
        do {
            try loopbackServer?.start()
            serverStatus = "Listening on localhost:\(serverPort)"
        } catch {
            serverStatus = "Browser bridge failed: \(error.localizedDescription)"
        }
    }

    // MARK: - URL Analysis
    func categorizeDomain(_ domain: String) -> ProductivityRating? {
        let lowercased = domain.lowercased()
        if productiveDomains.contains(where: { lowercased.contains($0) }) {
            return .productive
        }
        if distractingDomains.contains(where: { lowercased.contains($0) }) {
            return .distracting
        }
        return nil
    }

    func suggestProject(for domain: String, title: String) -> String? {
        let domainProjects: [String: String] = [
            "github.com": "Development",
            "gitlab.com": "Development",
            "stackoverflow.com": "Research",
            "figma.com": "Design",
            "linear.app": "Project Management",
            "jira.com": "Project Management",
            "notion.so": "Documentation",
            "slack.com": "Communication"
        ]

        let combined = "\(domain) \(title)".lowercased()
        for (key, project) in domainProjects where combined.contains(key) {
            return project
        }
        return nil
    }

    func exportSessions(from startDate: Date, to endDate: Date) -> [BrowserSession] {
        (activeSessions + recentSessions).filter { session in
            let sessionEnd = session.endTime ?? session.lastActivityAt
            return session.startTime < endDate && sessionEnd > startDate
        }
    }

    func clearHistory() {
        activeSessions.removeAll()
        recentSessions.removeAll()
    }
}

// MARK: - URL Parser
enum URLParser {
    static func extractDomain(from urlString: String) -> String {
        guard let url = URL(string: urlString),
              let host = url.host else {
            return urlString
        }
        return host.replacingOccurrences(of: "www.", with: "")
    }

    static func isValidURL(_ urlString: String) -> Bool {
        guard let url = URL(string: urlString) else { return false }
        return url.scheme?.hasPrefix("http") ?? false
    }

    static func sanitizeTitle(_ title: String, maxLength: Int = 100) -> String {
        let sanitized = title
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if sanitized.count > maxLength {
            let index = sanitized.index(sanitized.startIndex, offsetBy: maxLength)
            return String(sanitized[..<index]) + "..."
        }
        return sanitized
    }
}

// MARK: - Loopback HTTP Bridge
private final class BrowserLoopbackServer {
    private let listener: NWListener
    private let requiredToken: String
    private let callback: (Data) -> Void

    init(port: UInt16, requiredToken: String, callback: @escaping (Data) -> Void) {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(
            host: NWEndpoint.Host("127.0.0.1"),
            port: NWEndpoint.Port(rawValue: port)!
        )
        self.listener = try! NWListener(using: parameters)
        self.requiredToken = requiredToken
        self.callback = callback
    }

    func start() throws {
        listener.newConnectionHandler = { [callback, requiredToken] connection in
            let handler = BrowserLoopbackConnection(
                connection: connection,
                requiredToken: requiredToken,
                callback: callback
            )
            handler.start()
        }
        listener.start(queue: DispatchQueue(label: "JudgeChronos.BrowserLoopback"))
    }

    func stop() {
        listener.cancel()
    }
}

private final class BrowserLoopbackConnection {
    private let connection: NWConnection
    private let requiredToken: String
    private let callback: (Data) -> Void
    private var buffer = Data()
    private var expectedBodyLength: Int?
    private var responseOrigin: String?

    init(connection: NWConnection, requiredToken: String, callback: @escaping (Data) -> Void) {
        self.connection = connection
        self.requiredToken = requiredToken
        self.callback = callback
    }

    func start() {
        connection.start(queue: DispatchQueue(label: "JudgeChronos.BrowserLoopback.Connection"))
        receive()
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                self.buffer.append(data)
                if self.tryProcessRequest() {
                    return
                }
            }
            if isComplete || error != nil {
                self.respond(status: "400 Bad Request", body: #"{"ok":false}"#)
                return
            }
            self.receive()
        }
    }

    private func tryProcessRequest() -> Bool {
        guard isLoopback(endpoint: connection.endpoint) else {
            respond(status: "403 Forbidden", body: #"{"ok":false,"error":"loopback-only"}"#)
            return true
        }
        guard let headerRange = buffer.range(of: Data("\r\n\r\n".utf8)) else {
            return false
        }
        let headerData = buffer.subdata(in: 0..<headerRange.lowerBound)
        guard let headerText = String(data: headerData, encoding: .utf8) else {
            respond(status: "400 Bad Request", body: #"{"ok":false}"#)
            return true
        }
        let headerLines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = headerLines.first, requestLine.hasPrefix("POST ") else {
            respond(status: "405 Method Not Allowed", body: #"{"ok":false,"error":"method"}"#)
            return true
        }
        let headers: [String: String] = Dictionary(headerLines.dropFirst().compactMap { line in
            let parts = line.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return nil }
            return (parts[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                    parts[1].trimmingCharacters(in: .whitespacesAndNewlines))
        }, uniquingKeysWith: { first, _ in first })
        guard headers["x-judge-chronos-token"] == requiredToken else {
            respond(status: "401 Unauthorized", body: #"{"ok":false,"error":"token"}"#)
            return true
        }
        if let origin = headers["origin"], isExtensionOrigin(origin) {
            responseOrigin = origin
        }
        if expectedBodyLength == nil {
            expectedBodyLength = max(0, headers["content-length"].flatMap(Int.init) ?? 0)
        }
        guard let expectedBodyLength else { return false }
        let bodyStart = headerRange.upperBound
        let bodyLength = buffer.count - bodyStart
        guard bodyLength >= expectedBodyLength else { return false }

        let body = buffer.subdata(in: bodyStart..<(bodyStart + expectedBodyLength))
        callback(body)
        respond(status: "200 OK", body: #"{"ok":true}"#)
        return true
    }

    private func respond(status: String, body: String) {
        var response = "HTTP/1.1 \(status)\r\n" +
            "Content-Type: application/json\r\n"
        if let responseOrigin {
            response += "Access-Control-Allow-Origin: \(responseOrigin)\r\nVary: Origin\r\n"
        }
        response += "Content-Length: \(body.utf8.count)\r\n" +
            "Connection: close\r\n\r\n" +
            body
        connection.send(content: Data(response.utf8), completion: .contentProcessed { [weak self] _ in
            self?.connection.cancel()
        })
    }

    private func isLoopback(endpoint: NWEndpoint) -> Bool {
        guard case let .hostPort(host, _) = endpoint else { return false }
        let description = host.debugDescription
        return description == "127.0.0.1" || description == "::1" || description == "[::1]"
    }

    private func isExtensionOrigin(_ origin: String) -> Bool {
        origin.hasPrefix("chrome-extension://") || origin.hasPrefix("safari-web-extension://")
    }
}
