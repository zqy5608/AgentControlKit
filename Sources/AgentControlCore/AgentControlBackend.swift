import Foundation

public protocol AgentControlBackend: Sendable {
    func listWorkspaces() async throws -> [AgentWorkspace]
    func listSessions() async throws -> [AgentSession]
    func session(id: String) async throws -> AgentSession?
    func conversation(sessionID: String, before cursor: String?, limit: Int) async throws -> AgentConversationResponse
    func startSession(_ request: AgentStartSessionRequest) async throws -> AgentSession
    func sendMessage(sessionID: String, request: AgentSessionMessageRequest) async throws -> AgentSession
    func approve(sessionID: String, request: AgentApprovalRequest) async throws -> AgentSession
    func deny(sessionID: String, request: AgentDenyRequest) async throws -> AgentSession
    func answer(sessionID: String, request: AgentAnswerRequest) async throws -> AgentSession
}

public protocol AgentArchivedSessionProviding: Sendable {
    func archivedSessionIDsForClients() async -> Set<String>
}

public enum AgentConversationPaging {
    public static let defaultPageLimit = 12
    public static let minPageLimit = 5
    public static let maxPageLimit = 50

    public static func clampedLimit(_ rawValue: String?) -> Int {
        let requested = rawValue.flatMap(Int.init) ?? defaultPageLimit
        return min(max(requested, minPageLimit), maxPageLimit)
    }

    public static func page(
        from history: [AgentConversationItem],
        before cursor: String?,
        limit: Int
    ) -> AgentConversationResponse {
        guard !history.isEmpty else {
            return AgentConversationResponse(sessionID: "", conversation: [], hasMore: false, oldestCursor: nil)
        }

        let endIndex: Int
        if let cursor, !cursor.isEmpty, let cursorIndex = history.firstIndex(where: { $0.id == cursor }) {
            endIndex = cursorIndex
        } else {
            endIndex = history.endIndex
        }

        guard endIndex > history.startIndex else {
            return AgentConversationResponse(sessionID: "", conversation: [], hasMore: false, oldestCursor: nil)
        }

        let startIndex = max(history.startIndex, endIndex - max(limit, 1))
        let pageItems = Array(history[startIndex..<endIndex])
        return AgentConversationResponse(
            sessionID: "",
            conversation: pageItems,
            hasMore: startIndex > history.startIndex,
            oldestCursor: pageItems.first?.id
        )
    }
}

public actor InMemoryAgentControlBackend: AgentControlBackend {
    private var workspaces: [AgentWorkspace]
    private var sessions: [String: AgentSession]
    private let clock: @Sendable () -> Date

    public init(
        workspaces: [AgentWorkspace] = [],
        sessions: [AgentSession] = [],
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.workspaces = workspaces
        self.sessions = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0) })
        self.clock = clock
    }

    public func replaceWorkspaces(_ workspaces: [AgentWorkspace]) {
        self.workspaces = workspaces
    }

    public func upsertSession(_ session: AgentSession) {
        sessions[session.id] = session
    }

    public func listWorkspaces() async throws -> [AgentWorkspace] {
        workspaces
    }

    public func listSessions() async throws -> [AgentSession] {
        sessions.values.sorted {
            if $0.lastActivity == $1.lastActivity {
                return $0.id < $1.id
            }
            return $0.lastActivity > $1.lastActivity
        }
    }

    public func session(id: String) async throws -> AgentSession? {
        sessions[id] ?? bestPrefixMatch(id)
    }

    public func conversation(sessionID: String, before cursor: String?, limit: Int) async throws -> AgentConversationResponse {
        guard let session = try await session(id: sessionID) else {
            throw AgentControlError.notFound("Session not found")
        }

        var response = AgentConversationPaging.page(
            from: session.conversation,
            before: cursor,
            limit: limit
        )
        response = AgentConversationResponse(
            sessionID: session.id,
            conversation: response.conversation,
            hasMore: response.hasMore,
            oldestCursor: response.oldestCursor
        )
        return response
    }

    public func startSession(_ request: AgentStartSessionRequest) async throws -> AgentSession {
        let prompt = request.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else {
            throw AgentControlError.badRequest("Prompt is required")
        }
        guard workspaces.isEmpty || workspaces.contains(where: { $0.path == request.cwd }) else {
            throw AgentControlError.badRequest("Workspace is not allowed")
        }

        let now = clock()
        let userItem = AgentConversationItem(kind: .user, text: prompt, timestamp: now)
        let session = AgentSession(
            provider: request.provider ?? .codex,
            phase: .waitingForInput,
            cwd: request.cwd,
            previewText: prompt,
            lastMessage: prompt,
            hasCompletedAssistantReply: false,
            conversation: [userItem],
            lastActivity: now,
            createdAt: now
        )
        sessions[session.id] = session
        return session
    }

    public func sendMessage(sessionID: String, request: AgentSessionMessageRequest) async throws -> AgentSession {
        guard var session = try await session(id: sessionID) else {
            throw AgentControlError.notFound("Session not found")
        }

        let text = request.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !request.attachments.isEmpty else {
            throw AgentControlError.badRequest("Message text or attachment is required")
        }

        let now = clock()
        var displayText = text
        if displayText.isEmpty {
            displayText = request.attachments.map(\.displayName).joined(separator: ", ")
        }
        session.conversation.append(AgentConversationItem(kind: .user, text: displayText, timestamp: now))
        session.lastMessage = displayText
        session.previewText = displayText
        session.phase = .processing
        session.lastActivity = now
        session.needsAttention = false
        sessions[session.id] = session
        return session
    }

    public func approve(sessionID: String, request: AgentApprovalRequest) async throws -> AgentSession {
        guard var session = try await session(id: sessionID) else {
            throw AgentControlError.notFound("Session not found")
        }
        session.phase = .processing
        session.needsApprovalResponse = false
        session.intervention = nil
        session.lastActivity = clock()
        sessions[session.id] = session
        return session
    }

    public func deny(sessionID: String, request: AgentDenyRequest) async throws -> AgentSession {
        guard var session = try await session(id: sessionID) else {
            throw AgentControlError.notFound("Session not found")
        }
        session.phase = .waitingForInput
        session.needsApprovalResponse = false
        session.intervention = nil
        session.lastMessage = request.reason ?? "Denied"
        session.lastActivity = clock()
        sessions[session.id] = session
        return session
    }

    public func answer(sessionID: String, request: AgentAnswerRequest) async throws -> AgentSession {
        guard var session = try await session(id: sessionID) else {
            throw AgentControlError.notFound("Session not found")
        }
        session.phase = .processing
        session.needsQuestionResponse = false
        session.intervention = nil
        session.lastActivity = clock()
        sessions[session.id] = session
        return session
    }

    private func bestPrefixMatch(_ requested: String) -> AgentSession? {
        let matches = sessions.values.filter { $0.id.hasPrefix(requested) }
        return matches.sorted {
            if $0.lastActivity != $1.lastActivity {
                return $0.lastActivity > $1.lastActivity
            }
            return $0.id > $1.id
        }.first
    }
}
