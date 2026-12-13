import AgentControlCore
import Darwin
import Foundation
import OSLog
import SQLite3

struct CodexSessionIndex {
    private static let logger = Logger(subsystem: "com.agentcontrolkit.mac", category: "CodexSessionIndex")

    private let rootURL: URL
    private let archivedRootURL: URL
    private let sessionIndexURL: URL
    private let stateDatabaseURL: URL
    private let globalStateURL: URL
    private let fileManager: FileManager
    private var cachedSessions: [URL: CachedSession] = [:]

    var sessionsRootURL: URL { rootURL }
    var archivedSessionsRootURL: URL { archivedRootURL }
    var desktopSessionIndexURL: URL { sessionIndexURL }
    var desktopStateDatabaseURL: URL { stateDatabaseURL }
    var desktopGlobalStateURL: URL { globalStateURL }

    init(
        rootURL: URL = Self.defaultSessionsURL(),
        archivedRootURL: URL? = nil,
        sessionIndexURL: URL? = nil,
        stateDatabaseURL: URL? = nil,
        globalStateURL: URL? = nil,
        fileManager: FileManager = .default
    ) {
        self.rootURL = rootURL
        self.archivedRootURL = archivedRootURL ?? Self.defaultArchivedSessionsURL(forSessionsURL: rootURL)
        self.sessionIndexURL = sessionIndexURL ?? Self.defaultSessionIndexURL(forSessionsURL: rootURL)
        self.stateDatabaseURL = stateDatabaseURL ?? Self.defaultStateDatabaseURL(forSessionsURL: rootURL)
        self.globalStateURL = globalStateURL ?? Self.defaultGlobalStateURL(forSessionsURL: rootURL)
        self.fileManager = fileManager
    }

    static func defaultSessionsURL() -> URL {
        defaultCodexHomeURL()
            .appendingPathComponent("sessions", isDirectory: true)
    }

    static func defaultArchivedSessionsURL() -> URL {
        defaultCodexHomeURL()
            .appendingPathComponent("archived_sessions", isDirectory: true)
    }

    static func defaultArchivedSessionsURL(forSessionsURL sessionsURL: URL) -> URL {
        if sessionsURL.lastPathComponent == "sessions" {
            return sessionsURL.deletingLastPathComponent()
                .appendingPathComponent("archived_sessions", isDirectory: true)
        }
        return sessionsURL.appendingPathComponent("archived_sessions", isDirectory: true)
    }

    static func defaultSessionIndexURL(forSessionsURL sessionsURL: URL) -> URL {
        if sessionsURL.lastPathComponent == "sessions" {
            return sessionsURL.deletingLastPathComponent()
                .appendingPathComponent("session_index.jsonl", isDirectory: false)
        }
        return sessionsURL.appendingPathComponent("session_index.jsonl", isDirectory: false)
    }

    static func defaultStateDatabaseURL(forSessionsURL sessionsURL: URL) -> URL {
        if sessionsURL.lastPathComponent == "sessions" {
            return sessionsURL.deletingLastPathComponent()
                .appendingPathComponent("state_5.sqlite", isDirectory: false)
        }
        return sessionsURL.appendingPathComponent("state_5.sqlite", isDirectory: false)
    }

    static func defaultGlobalStateURL(forSessionsURL sessionsURL: URL) -> URL {
        if sessionsURL.lastPathComponent == "sessions" {
            return sessionsURL.deletingLastPathComponent()
                .appendingPathComponent(".codex-global-state.json", isDirectory: false)
        }
        return sessionsURL.appendingPathComponent(".codex-global-state.json", isDirectory: false)
    }

    private static func defaultCodexHomeURL() -> URL {
        if let codexHome = ProcessInfo.processInfo.environment["CODEX_HOME"]?.nonEmpty {
            return URL(fileURLWithPath: codexHome, isDirectory: true)
        }

        if let passwordRecord = getpwuid(getuid()),
           let home = passwordRecord.pointee.pw_dir.flatMap({ String(validatingUTF8: $0) })?.nonEmpty {
            return URL(fileURLWithPath: home, isDirectory: true)
                .appendingPathComponent(".codex", isDirectory: true)
        }

        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex", isDirectory: true)
    }

    mutating func loadSessions() throws -> [AgentSession] {
        try loadSessionRecords().map(\.session)
    }

    mutating func loadSessionRecords(
        mode: CodexSessionFileParseMode = .summary
    ) throws -> [CodexSessionRecord] {
        let files = sessionFiles()
        let archivedIDs = archivedSessionIDs()
        let indexedIDs = indexedSessionIDs()
        let visibleWorkspacePaths = visibleWorkspacePaths()
        let candidateFiles = files.filter {
            shouldConsiderSessionFile($0, archivedIDs: archivedIDs, indexedIDs: indexedIDs)
        }
        var records: [CodexSessionRecord] = []
        records.reserveCapacity(candidateFiles.count)

        for file in candidateFiles {
            guard let attributes = try? fileManager.attributesOfItem(atPath: file.path),
                  let modifiedAt = attributes[.modificationDate] as? Date else {
                continue
            }
            let size = attributes[.size] as? NSNumber
            let byteCount = size?.intValue ?? 0
            let signature = FileSignature(modifiedAt: modifiedAt, byteCount: byteCount)

            if mode == .summary, let cached = cachedSessions[file], cached.signature == signature {
                if isVisibleSession(
                    cached.session,
                    archivedIDs: archivedIDs,
                    indexedIDs: indexedIDs,
                    visibleWorkspacePaths: visibleWorkspacePaths
                ) {
                    records.append(CodexSessionRecord(session: cached.session, fileURL: file))
                }
                continue
            }

            guard let session = try? CodexSessionFileParser(fileURL: file).parse(mode: mode),
                  isVisibleSession(
                    session,
                    archivedIDs: archivedIDs,
                    indexedIDs: indexedIDs,
                    visibleWorkspacePaths: visibleWorkspacePaths
                  ) else {
                continue
            }
            if mode == .summary {
                cachedSessions[file] = CachedSession(signature: signature, session: session)
            }
            records.append(CodexSessionRecord(session: session, fileURL: file))
        }

        let currentFiles = Set(files)
        cachedSessions = cachedSessions.filter { currentFiles.contains($0.key) }
        let rootPath = rootURL.path
        Self.logger.info("Loaded Codex sessions root=\(rootPath, privacy: .public) files=\(files.count) candidates=\(candidateFiles.count) sessions=\(records.count)")
        return records.sorted {
            if $0.session.lastActivity == $1.session.lastActivity {
                return $0.session.id < $1.session.id
            }
            return $0.session.lastActivity > $1.session.lastActivity
        }
    }

    func archivedSessionIDs() -> Set<String> {
        Set(sessionFiles(in: archivedRootURL).compactMap(Self.sessionID(from:)))
            .union(stateThreadIndex()?.archivedSessionIDs ?? [])
    }

    func archivedWorkspacePaths() -> Set<String> {
        let archivedFilePaths = Set(sessionFiles(in: archivedRootURL).compactMap { fileURL -> String? in
            do {
                return try CodexSessionFileParser(fileURL: fileURL).parse(mode: .summary)?.cwd.nonEmpty
            } catch {
                return nil
            }
        })
        return archivedFilePaths.union(stateThreadIndex()?.archivedWorkspacePaths ?? [])
    }

    func activeWorkspacePaths() -> Set<String> {
        guard let stateIndex = stateThreadIndex() else { return [] }
        let activePaths: Set<String>
        if let indexedSessionIDs = indexedSessionIDs() {
            activePaths = stateIndex.activeWorkspacePaths(for: indexedSessionIDs)
        } else {
            activePaths = stateIndex.activeWorkspacePaths
        }

        let normalizedActivePaths = Set(activePaths.map(Self.normalizedWorkspacePath))
        guard let visibleWorkspacePaths = visibleWorkspacePaths() else {
            return normalizedActivePaths
        }
        return normalizedActivePaths.intersection(visibleWorkspacePaths)
    }

    func indexedSessionIDs() -> Set<String>? {
        let fileSessionIDs = indexedSessionIDsFromFile()
        let stateIndex = stateThreadIndex()
        if fileSessionIDs == nil, stateIndex == nil {
            return nil
        }

        return fileSessionIDs ?? stateIndex?.activeSessionIDs
    }

    func visibleWorkspacePaths() -> Set<String>? {
        CodexGlobalProjectState.load(from: globalStateURL, fileManager: fileManager)?.visibleWorkspacePaths
    }

    private func indexedSessionIDsFromFile() -> Set<String>? {
        guard fileManager.fileExists(atPath: sessionIndexURL.path),
              let data = try? Data(contentsOf: sessionIndexURL) else {
            return nil
        }
        let contents = String(decoding: data, as: UTF8.self)
        var sessionIDs = Set<String>()
        for line in contents.split(whereSeparator: \.isNewline) {
            guard let data = line.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let id = (object["id"] as? String)?.nonEmpty else {
                continue
            }
            sessionIDs.insert(id)
        }
        return sessionIDs
    }

    private func stateThreadIndex() -> CodexStateThreadIndex? {
        CodexStateThreadIndex.load(from: stateDatabaseURL, fileManager: fileManager)
    }

    private func isVisibleSession(
        _ session: AgentSession,
        archivedIDs: Set<String>,
        indexedIDs: Set<String>?,
        visibleWorkspacePaths: Set<String>?
    ) -> Bool {
        guard !archivedIDs.contains(session.id) else { return false }
        if let indexedIDs, !indexedIDs.contains(session.id) {
            return false
        }
        if let visibleWorkspacePaths, !visibleWorkspacePaths.contains(Self.normalizedWorkspacePath(session.cwd)) {
            return false
        }
        return true
    }

    private func shouldConsiderSessionFile(
        _ fileURL: URL,
        archivedIDs: Set<String>,
        indexedIDs: Set<String>?
    ) -> Bool {
        guard let sessionID = Self.sessionID(from: fileURL) else {
            return indexedIDs == nil
        }
        if archivedIDs.contains(sessionID) {
            return false
        }
        if let indexedIDs, !indexedIDs.contains(sessionID) {
            return false
        }
        return true
    }

    private func sessionFiles() -> [URL] {
        sessionFiles(in: rootURL)
    }

    private func sessionFiles(in directoryURL: URL) -> [URL] {
        guard fileManager.fileExists(atPath: directoryURL.path),
              let enumerator = fileManager.enumerator(
                at: directoryURL,
                includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                options: [.skipsHiddenFiles]
              ) else {
            return []
        }

        var files: [URL] = []
        for case let fileURL as URL in enumerator where fileURL.pathExtension == "jsonl" {
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey]),
                  values.isRegularFile == true else {
                continue
            }
            files.append(fileURL)
        }
        return files
    }

    static func sessionID(from fileURL: URL) -> String? {
        let stem = fileURL.deletingPathExtension().lastPathComponent
        let parts = stem.split(separator: "-")
        guard parts.count >= 5 else { return nil }
        return parts.suffix(5).joined(separator: "-")
    }

    static func normalizedWorkspacePath(_ path: String) -> String {
        URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL.path
    }
}

struct CodexSessionRecord {
    let session: AgentSession
    let fileURL: URL
}

struct CodexSessionFileParser {
    let fileURL: URL
    private let headByteLimit = 512 * 1024
    private let tailByteLimit = 768 * 1024

    func parse(mode: CodexSessionFileParseMode = .summary) throws -> AgentSession? {
        let contents = try sampledContents()
        var sessionID: String?
        var cwd: String?
        var createdAt: Date?
        var lastActivity: Date?
        var sawTaskStart = false
        var sawTaskComplete = false
        var conversation: [AgentConversationItem] = []

        contents.enumerateLines { line, _ in
            if mode == .summary, shouldSkipLineForSummary(line) {
                return
            }
            guard let data = line.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return
            }

            let timestamp = CodexSessionDateParser.date(from: object["timestamp"] as? String)
            if let timestamp {
                lastActivity = timestamp
            }

            switch object["type"] as? String {
            case "session_meta":
                if let payload = object["payload"] as? [String: Any] {
                    sessionID = payload["id"] as? String ?? sessionID
                    cwd = payload["cwd"] as? String ?? cwd
                    createdAt = CodexSessionDateParser.date(from: payload["timestamp"] as? String)
                        ?? timestamp
                        ?? createdAt
                }
            case "turn_context":
                if let payload = object["payload"] as? [String: Any] {
                    cwd = payload["cwd"] as? String ?? cwd
                }
            case "event_msg":
                if let payload = object["payload"] as? [String: Any] {
                    if payload["type"] as? String == "task_started" {
                        sawTaskStart = true
                        sawTaskComplete = false
                    } else if payload["type"] as? String == "task_complete" {
                        sawTaskComplete = true
                    }
                }
            case "response_item":
                if let item = conversationItem(
                    from: object,
                    timestamp: timestamp,
                    includeToolItems: mode == .full
                ) {
                    conversation.append(item)
                }
            default:
                return
            }
        }

        guard let resolvedSessionID = sessionID ?? sessionIDFromFilename() else {
            return nil
        }

        let resolvedCWD = cwd?.nonEmpty ?? NSHomeDirectory()
        let resolvedCreatedAt = createdAt ?? lastActivity ?? fileCreationDate() ?? Date()
        let resolvedLastActivity = lastActivity ?? resolvedCreatedAt
        let assistantMessages = conversation.filter { $0.kind == .assistant }
        let userMessages = conversation.filter { $0.kind == .user }
        let lastAssistantMessage = assistantMessages.last?.text.nonEmpty
        let lastMessage = lastAssistantMessage ?? conversation.last?.text.nonEmpty
        let title = userMessages.first?.text.firstMeaningfulLine
            ?? URL(fileURLWithPath: resolvedCWD, isDirectory: true).lastPathComponent.nonEmpty
            ?? "Codex Session"
        let phase: AgentSessionPhase = sawTaskStart && !sawTaskComplete ? .processing : .waitingForInput

        return AgentSession(
            id: resolvedSessionID,
            provider: .codex,
            ingress: "codex-runtime",
            phase: phase,
            cwd: resolvedCWD,
            displayTitle: title,
            previewText: lastMessage,
            lastMessage: lastMessage,
            hasCompletedAssistantReply: lastAssistantMessage != nil,
            clientKind: "codex-runtime",
            clientName: "Codex Runtime",
            needsAttention: false,
            conversation: conversation,
            lastActivity: resolvedLastActivity,
            createdAt: resolvedCreatedAt
        )
    }

    private func shouldSkipLineForSummary(_ line: String) -> Bool {
        guard line.range(of: #""type":"response_item""#) != nil else {
            return false
        }
        return line.range(of: #""payload":{"type":"message""#) == nil
    }

    private func sampledContents() throws -> String {
        let attributes = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let byteCount = (attributes[.size] as? NSNumber)?.uint64Value ?? 0
        let headLimit = UInt64(headByteLimit)
        let tailLimit = UInt64(tailByteLimit)

        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        if byteCount <= headLimit + tailLimit {
            let data = try handle.readToEnd() ?? Data()
            return String(decoding: data, as: UTF8.self)
        }

        let headData = try handle.read(upToCount: headByteLimit) ?? Data()
        try handle.seek(toOffset: byteCount - tailLimit)
        let tailData = try handle.readToEnd() ?? Data()

        return String(decoding: headData, as: UTF8.self)
            + "\n"
            + String(decoding: tailData, as: UTF8.self)
    }

    private func conversationItem(
        from object: [String: Any],
        timestamp: Date?,
        includeToolItems: Bool
    ) -> AgentConversationItem? {
        guard let payload = object["payload"] as? [String: Any],
              let type = payload["type"] as? String else {
            return nil
        }

        let itemTimestamp = timestamp ?? Date()
        if type == "message" {
            guard let role = payload["role"] as? String,
                  let text = textContent(from: payload["content"], role: role)?.nonEmpty else {
                return nil
            }
            return AgentConversationItem(
                kind: role == "user" ? .user : .assistant,
                text: text,
                timestamp: itemTimestamp
            )
        }

        guard includeToolItems else {
            return nil
        }

        if type == "function_call" {
            let name = payload["name"] as? String ?? "tool"
            let arguments = payload["arguments"] as? String
            return AgentConversationItem(
                kind: .tool,
                text: arguments?.nonEmpty ?? name,
                toolName: name,
                toolStatus: .running,
                timestamp: itemTimestamp
            )
        }

        if type == "function_call_output" {
            let output = payload["output"] as? String
            return AgentConversationItem(
                kind: .tool,
                text: output?.nonEmpty ?? "Tool output",
                toolName: "tool output",
                toolStatus: .success,
                timestamp: itemTimestamp
            )
        }

        return nil
    }

    private func textContent(from content: Any?, role: String) -> String? {
        let texts: [String]
        if let text = content as? String {
            texts = [text]
        } else if let items = content as? [[String: Any]] {
            texts = items.compactMap { item -> String? in
                item["text"] as? String
            }
        } else {
            return nil
        }
        guard !texts.isEmpty else { return nil }

        if role == "user" {
            let visibleTexts = texts.compactMap { visibleUserText(from: $0) }
            return visibleTexts.last
        }

        return texts.joined(separator: "\n\n")
    }

    private func visibleUserText(from text: String) -> String? {
        var visible = text

        if visible.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("# AGENTS.md instructions") {
            guard let closingRange = visible.range(of: "</INSTRUCTIONS>") else {
                return nil
            }
            visible = String(visible[closingRange.upperBound...])
        }

        for block in Self.hiddenUserBlocks {
            visible = visible.removingTaggedBlock(open: block.open, close: block.close)
        }

        let trimmed = visible.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !Self.isHiddenUserBootstrapText(trimmed) else {
            return nil
        }
        return trimmed.nonEmpty
    }

    private static let hiddenUserBlocks: [(open: String, close: String)] = [
        ("<environment_context>", "</environment_context>"),
        ("<permissions instructions>", "</permissions instructions>"),
        ("<app-context>", "</app-context>"),
        ("<collaboration_mode>", "</collaboration_mode>"),
        ("<apps_instructions>", "</apps_instructions>"),
        ("<skills_instructions>", "</skills_instructions>"),
        ("<plugins_instructions>", "</plugins_instructions>")
    ]

    private static func isHiddenUserBootstrapText(_ text: String) -> Bool {
        text.hasPrefix("# AGENTS.md instructions")
            || text.hasPrefix("<environment_context>")
            || text.hasPrefix("<permissions instructions>")
            || text.hasPrefix("<app-context>")
            || text.hasPrefix("<collaboration_mode>")
            || text.hasPrefix("<apps_instructions>")
            || text.hasPrefix("<skills_instructions>")
            || text.hasPrefix("<plugins_instructions>")
    }

    private func sessionIDFromFilename() -> String? {
        CodexSessionIndex.sessionID(from: fileURL)
    }

    private func fileCreationDate() -> Date? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path) else {
            return nil
        }
        return attributes[.creationDate] as? Date
    }
}

enum CodexSessionFileParseMode {
    case summary
    case full
}

private struct CachedSession {
    let signature: FileSignature
    let session: AgentSession
}

private struct FileSignature: Equatable {
    let modifiedAt: Date
    let byteCount: Int
}

private struct CodexStateThreadIndex {
    let activeSessionIDs: Set<String>
    let archivedSessionIDs: Set<String>
    let activeWorkspacePaths: Set<String>
    let archivedWorkspacePaths: Set<String>
    private let activeWorkspacePathsBySessionID: [String: String]

    static func load(from databaseURL: URL, fileManager: FileManager) -> CodexStateThreadIndex? {
        guard fileManager.fileExists(atPath: databaseURL.path) else {
            return nil
        }

        var database: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(databaseURL.path, &database, flags, nil) == SQLITE_OK,
              let database else {
            sqlite3_close(database)
            return nil
        }
        defer { sqlite3_close(database) }

        let query = "SELECT id, cwd, archived FROM threads"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, query, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            sqlite3_finalize(statement)
            return nil
        }
        defer { sqlite3_finalize(statement) }

        var activeSessionIDs = Set<String>()
        var archivedSessionIDs = Set<String>()
        var activeWorkspacePaths = Set<String>()
        var archivedWorkspacePaths = Set<String>()
        var activeWorkspacePathsBySessionID: [String: String] = [:]

        while sqlite3_step(statement) == SQLITE_ROW {
            guard let id = Self.string(at: 0, statement: statement)?.nonEmpty else {
                continue
            }
            let cwd = Self.string(at: 1, statement: statement)?.nonEmpty
            let archived = sqlite3_column_int(statement, 2) != 0

            if archived {
                archivedSessionIDs.insert(id)
                if let cwd {
                    archivedWorkspacePaths.insert(cwd)
                }
            } else {
                activeSessionIDs.insert(id)
                if let cwd {
                    activeWorkspacePaths.insert(cwd)
                    activeWorkspacePathsBySessionID[id] = cwd
                }
            }
        }

        return CodexStateThreadIndex(
            activeSessionIDs: activeSessionIDs,
            archivedSessionIDs: archivedSessionIDs,
            activeWorkspacePaths: activeWorkspacePaths,
            archivedWorkspacePaths: archivedWorkspacePaths,
            activeWorkspacePathsBySessionID: activeWorkspacePathsBySessionID
        )
    }

    func activeWorkspacePaths(for sessionIDs: Set<String>) -> Set<String> {
        Set(sessionIDs.compactMap { activeWorkspacePathsBySessionID[$0] })
    }

    private static func string(at index: Int32, statement: OpaquePointer) -> String? {
        guard let text = sqlite3_column_text(statement, index) else {
            return nil
        }
        return String(cString: text)
    }
}

private struct CodexGlobalProjectState {
    let visibleWorkspacePaths: Set<String>

    static func load(from fileURL: URL, fileManager: FileManager) -> CodexGlobalProjectState? {
        guard fileManager.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        var paths = Set<String>()
        for key in ["electron-saved-workspace-roots", "project-order", "active-workspace-roots"] {
            guard let values = object[key] as? [String] else { continue }
            paths.formUnion(values.compactMap { value in
                value.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
            })
        }

        guard !paths.isEmpty else { return nil }
        return CodexGlobalProjectState(
            visibleWorkspacePaths: Set(paths.map(CodexSessionIndex.normalizedWorkspacePath))
        )
    }
}

private enum CodexSessionDateParser {
    static func date(from value: String?) -> Date? {
        guard let value else { return nil }
        return iso8601Date(from: value, options: [.withInternetDateTime, .withFractionalSeconds])
            ?? iso8601Date(from: value, options: [.withInternetDateTime])
    }

    private static func iso8601Date(
        from value: String,
        options: ISO8601DateFormatter.Options
    ) -> Date? {
        formatter(options: options).date(from: value)
    }

    private static func formatter(options: ISO8601DateFormatter.Options) -> ISO8601DateFormatter {
        let key = "AgentControlKit.CodexSessionDateParser.\(options.rawValue)"
        if let formatter = Thread.current.threadDictionary[key] as? ISO8601DateFormatter {
            return formatter
        }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = options
        Thread.current.threadDictionary[key] = formatter
        return formatter
    }
}

private extension String {
    func removingTaggedBlock(open: String, close: String) -> String {
        var result = self
        while let startRange = result.range(of: open) {
            guard let endRange = result.range(of: close, range: startRange.upperBound..<result.endIndex) else {
                result.removeSubrange(startRange.lowerBound..<result.endIndex)
                return result
            }
            result.removeSubrange(startRange.lowerBound..<endRange.upperBound)
        }
        return result
    }

    var firstMeaningfulLine: String? {
        split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
    }

    var nonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
