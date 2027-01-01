import Foundation

struct ContextEvent: Codable, Identifiable, Hashable {
    let id: UUID
    let timestamp: Date
    let bundleId: String
    let appName: String
    let windowTitle: String?
    let documentPath: String?
    let repoRoot: String?
    let gitBranch: String?

    init(
        id: UUID,
        timestamp: Date,
        bundleId: String,
        appName: String,
        windowTitle: String?,
        documentPath: String?,
        repoRoot: String? = nil,
        gitBranch: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.bundleId = bundleId
        self.appName = appName
        self.windowTitle = windowTitle
        self.documentPath = documentPath
        self.repoRoot = repoRoot
        self.gitBranch = gitBranch
    }
    
    // Privacy: sanitize before saving
    static func sanitize(_ text: String) -> String {
        // Simple heuristic: remove potential email addresses
        // This is a basic implementation; robust PII stripping is complex
        let emailRegex = try? NSRegularExpression(pattern: "[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,64}")
        let range = NSRange(location: 0, length: text.utf16.count)
        return emailRegex?.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "[REDACTED_EMAIL]") ?? text
    }
}

struct GitMetadata: Hashable {
    let repoRoot: String?
    let gitBranch: String?
}

final class GitMetadataResolver {
    static let shared = GitMetadataResolver()

    private let fileManager = FileManager.default
    private let lock = NSLock()
    private var cache: [String: GitMetadata] = [:]

    func metadata(for documentPath: String?) -> GitMetadata {
        guard let documentPath, !documentPath.isEmpty else {
            return GitMetadata(repoRoot: nil, gitBranch: nil)
        }

        let normalizedPath = URL(fileURLWithPath: documentPath).standardizedFileURL.path
        lock.lock()
        if let cached = cache[normalizedPath] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let resolved = resolveMetadata(for: normalizedPath)

        lock.lock()
        cache[normalizedPath] = resolved
        lock.unlock()
        return resolved
    }

    private func resolveMetadata(for path: String) -> GitMetadata {
        var candidateURL = URL(fileURLWithPath: path)
        var isDirectory: ObjCBool = false
        if !fileManager.fileExists(atPath: candidateURL.path, isDirectory: &isDirectory) {
            candidateURL.deleteLastPathComponent()
        } else if !isDirectory.boolValue {
            candidateURL.deleteLastPathComponent()
        }

        while true {
            let gitEntry = candidateURL.appendingPathComponent(".git")
            if fileManager.fileExists(atPath: gitEntry.path) {
                let gitDirectory = resolveGitDirectory(from: gitEntry, repoRoot: candidateURL)
                let branch = gitDirectory.flatMap(resolveBranchName(from:))
                return GitMetadata(repoRoot: candidateURL.path, gitBranch: branch)
            }

            let parent = candidateURL.deletingLastPathComponent()
            if parent.path == candidateURL.path {
                break
            }
            candidateURL = parent
        }

        return GitMetadata(repoRoot: nil, gitBranch: nil)
    }

    private func resolveGitDirectory(from gitEntry: URL, repoRoot: URL) -> URL? {
        var isDirectory: ObjCBool = false
        if fileManager.fileExists(atPath: gitEntry.path, isDirectory: &isDirectory), isDirectory.boolValue {
            return gitEntry
        }

        guard let contents = try? String(contentsOf: gitEntry, encoding: .utf8) else {
            return nil
        }
        let prefix = "gitdir:"
        guard let range = contents.range(of: prefix) else {
            return nil
        }
        let rawPath = contents[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawPath.isEmpty else { return nil }
        if rawPath.hasPrefix("/") {
            return URL(fileURLWithPath: rawPath)
        }
        return repoRoot.appendingPathComponent(rawPath).standardizedFileURL
    }

    private func resolveBranchName(from gitDirectory: URL) -> String? {
        let headURL = gitDirectory.appendingPathComponent("HEAD")
        guard let head = try? String(contentsOf: headURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !head.isEmpty else {
            return nil
        }

        let prefix = "ref: "
        if head.hasPrefix(prefix) {
            let ref = String(head.dropFirst(prefix.count))
            if ref.hasPrefix("refs/heads/") {
                return String(ref.dropFirst("refs/heads/".count))
            }
            return ref
        }

        return String(head.prefix(12))
    }
}
