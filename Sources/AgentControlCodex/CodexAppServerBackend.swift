import AgentControlCore
import Foundation

public actor CodexAppServerBackend: AgentControlBackend {
    public struct MethodMap: Equatable, Sendable {
        public var listThreads: String
        public var readThread: String
        public var startThread: String
        public var startTurn: String
        public var resolveApproval: String
        public var answerQuestion: String

        public init(
            listThreads: String = "thread/list",
            readThread: String = "thread/read",
            startThread: String = "thread/start",
            startTurn: String = "turn/start",
            resolveApproval: String = "agent/approval/resolve",
            answerQuestion: String = "agent/question/answer"
        ) {
            self.listThreads = listThreads
            self.readThread = readThread
            self.startThread = startThread
            self.startTurn = startTurn
            self.resolveApproval = resolveApproval
            self.answerQuestion = answerQuestion
        }
    }

    public struct RuntimeOptions: Equatable, Sendable {
        public var reasoningEffort: String?
        public var fullAuto: Bool

        public static let `default` = RuntimeOptions(reasoningEffort: nil, fullAuto: true)

        public init(reasoningEffort: String? = nil, fullAuto: Bool = true) {
            let trimmedEffort = reasoningEffort?.trimmingCharacters(in: .whitespacesAndNewlines)
            self.reasoningEffort = trimmedEffort?.isEmpty == false ? trimmedEffort : nil
            self.fullAuto = fullAuto
        }
    }

    private var workspaces: [AgentWorkspace]
    private var sessions: [String: AgentSession]
    private let transport: any CodexAppServerTransport
    private let methods: MethodMap
    private let runtimeOptions: RuntimeOptions
    private let clock: @Sendable () -> Date
    private var changeHandler: (@Sendable () async -> Void)?
    private var notificationTask: Task<Void, Never>?
    private var pendingAssistantCompletions: [String: PendingAssistantCompletion]

    public init(
        workspaces: [AgentWorkspace] = [],
        transport: any CodexAppServerTransport,
        methods: MethodMap = MethodMap(),
        runtimeOptions: RuntimeOptions = .default,
        changeHandler: (@Sendable () async -> Void)? = nil,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.workspaces = workspaces
        self.sessions = [:]
        self.transport = transport
        self.methods = methods
        self.runtimeOptions = runtimeOptions
        self.changeHandler = changeHandler
        self.clock = clock
        self.pendingAssistantCompletions = [:]
    }

    deinit {
        notificationTask?.cancel()
    }

    public func startReceivingNotifications() {
        guard notificationTask == nil,
              let eventTransport = transport as? any CodexAppServerEventTransport else {
            return
        }

        notificationTask = Task.detached { [weak self, eventTransport] in
            for await notification in eventTransport.notifications {
                guard let self else { return }
                await self.ingest(notification)
            }
        }
    }

    public func stopReceivingNotifications() {
        notificationTask?.cancel()
        notificationTask = nil
    }

    public func replaceWorkspaces(_ workspaces: [AgentWorkspace]) {
        self.workspaces = workspaces
    }

    public func setChangeHandler(_ handler: (@Sendable () async -> Void)?) {
        self.changeHandler = handler
    }

    public func listWorkspaces() async throws -> [AgentWorkspace] {
        workspaces
    }

    public func listSessions() async throws -> [AgentSession] {
        try await refreshThreadList()
        return sortedSessions()
    }

    public func session(id: String) async throws -> AgentSession? {
        if let session = sessions[id] ?? bestPrefixMatch(id) {
            return session
        }
        return try await refreshThread(id: id)
    }

    public func conversation(sessionID: String, before cursor: String?, limit: Int) async throws -> AgentConversationResponse {
        let session = try await refreshThread(id: sessionID) ?? sessions[sessionID] ?? bestPrefixMatch(sessionID)
        guard let session else {
            throw AgentControlError.notFound("Session not found")
        }

        let page = AgentConversationPaging.page(
            from: session.conversation,
            before: cursor,
            limit: limit
        )
        return AgentConversationResponse(
            sessionID: session.id,
            conversation: page.conversation,
            hasMore: page.hasMore,
            oldestCursor: page.oldestCursor
        )
    }

    public func startSession(_ request: AgentStartSessionRequest) async throws -> AgentSession {
        let prompt = request.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else {
            throw AgentControlError.badRequest("Prompt is required")
        }
        guard workspaces.isEmpty || workspaces.contains(where: { $0.path == request.cwd }) else {
            throw AgentControlError.badRequest("Workspace is not allowed")
        }

        let threadResponse = try await send(
            methods.startThread,
            params: threadStartParams(cwd: request.cwd, model: request.model)
        )
        let thread = try decodeThread(from: threadResponse.result)
        let session = cacheUserSubmission(
            in: makeSession(from: thread, fallbackCWD: request.cwd, conversation: []),
            text: prompt
        )

        _ = try await send(
            methods.startTurn,
            params: turnStartParams(threadID: session.id, text: prompt, attachments: [], cwd: request.cwd)
        )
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

        let displayText = text.isEmpty ? request.attachments.map(\.displayName).joined(separator: ", ") : text
        session = cacheUserSubmission(in: session, text: displayText)

        _ = try await send(
            methods.startTurn,
            params: turnStartParams(
                threadID: session.id,
                text: displayText,
                attachments: request.attachments,
                cwd: session.cwd
            )
        )
        return session
    }

    private func cacheUserSubmission(in session: AgentSession, text: String) -> AgentSession {
        var updated = session
        let now = clock()
        updated.phase = .processing
        updated.conversation.append(AgentConversationItem(kind: .user, text: text, timestamp: now))
        updated.previewText = text
        updated.lastMessage = text
        updated.lastActivity = now
        sessions[updated.id] = updated
        notifyChange()
        return updated
    }

    public func approve(sessionID: String, request: AgentApprovalRequest) async throws -> AgentSession {
        try await resolveApproval(sessionID: sessionID, decision: "approve", detail: request.scope)
    }

    public func deny(sessionID: String, request: AgentDenyRequest) async throws -> AgentSession {
        try await resolveApproval(sessionID: sessionID, decision: "deny", detail: request.reason)
    }

    public func answer(sessionID: String, request: AgentAnswerRequest) async throws -> AgentSession {
        guard let session = try await session(id: sessionID) else {
            throw AgentControlError.notFound("Session not found")
        }
        guard let requestID = interventionRequestID(in: session) else {
            throw AgentControlError.badRequest("Session is not waiting for an answer")
        }

        _ = try await send(
            methods.answerQuestion,
            params: .object([
                "requestId": .string(requestID),
                "threadId": .string(session.id),
                "answers": .object(request.answers.mapValues { .array($0.map(CodexAppServerJSONValue.string)) }),
            ])
        )

        return cacheResolvedIntervention(
            in: session,
            phase: .processing,
            clearsQuestion: true
        )
    }

    public func ingest(_ notification: CodexAppServerRPCNotification) {
        guard let params = notification.params?.objectValue else { return }
        var didChange = false
        switch notification.method {
        case "thread/updated", "thread/started":
            let threadObject = params["thread"]?.objectValue ?? params
            if let thread = CodexAppServerThreadSnapshot(json: threadObject) {
                if thread.isArchived {
                    sessions.removeValue(forKey: thread.id)
                    pendingAssistantCompletions.removeValue(forKey: thread.id)
                    didChange = true
                    break
                }
                let previous = sessions[thread.id]
                let conversation = completionAwareConversation(
                    from: thread,
                    previous: previous,
                    conversation: previous?.conversation ?? []
                )
                sessions[thread.id] = makeSession(from: thread, fallbackCWD: nil, conversation: conversation)
                didChange = true
            }
        case "thread/status/changed":
            updatePhase(threadID: params.string("threadId") ?? params.string("thread_id"), status: params["status"]?.objectValue)
            didChange = true
        case "turn/started":
            updatePhase(threadID: params.string("threadId") ?? params.string("thread_id"), phase: .processing)
            didChange = true
        case "turn/completed":
            appendAssistantMessage(params: params, terminalPhase: .waitingForInput)
            didChange = true
        case "turn/failed":
            appendFailureMessage(params: params)
            didChange = true
        case "agent/approval/requested":
            markIntervention(params: params, kind: .approval)
            didChange = true
        case "agent/question/requested":
            markIntervention(params: params, kind: .question)
            didChange = true
        default:
            break
        }
        if didChange {
            notifyChange()
        }
    }

    private func resolveApproval(sessionID: String, decision: String, detail: String?) async throws -> AgentSession {
        guard let session = try await session(id: sessionID) else {
            throw AgentControlError.notFound("Session not found")
        }
        guard let requestID = interventionRequestID(in: session) else {
            throw AgentControlError.badRequest("Session is not waiting for approval")
        }

        _ = try await send(
            methods.resolveApproval,
            params: .object([
                "requestId": .string(requestID),
                "threadId": .string(session.id),
                "decision": .string(decision),
                "detail": CodexAppServerJSONValue.stringIfPresent(detail) ?? .null,
            ])
        )

        return cacheResolvedIntervention(
            in: session,
            phase: decision == "approve" ? .processing : .waitingForInput,
            clearsApproval: true
        )
    }

    private func cacheResolvedIntervention(
        in session: AgentSession,
        phase: AgentSessionPhase,
        clearsApproval: Bool = false,
        clearsQuestion: Bool = false
    ) -> AgentSession {
        var updated = session
        if clearsApproval {
            updated.needsApprovalResponse = false
            updated.activePermission = nil
        }
        if clearsQuestion {
            updated.needsQuestionResponse = false
        }
        updated.needsAttention = false
        updated.intervention = nil
        updated.phase = phase
        updated.lastActivity = clock()
        sessions[updated.id] = updated
        notifyChange()
        return updated
    }

    private func notifyChange() {
        guard let changeHandler else { return }
        Task {
            await changeHandler()
        }
    }

    private func refreshThreadList() async throws {
        var threads: [CodexAppServerThreadSnapshot] = []
        var cursor: String?
        var seenCursors = Set<String>()
        repeat {
            var params: [String: CodexAppServerJSONValue] = [
                "limit": .number(1),
                "useStateDbOnly": .bool(true),
            ]
            if let cursor {
                params["cursor"] = .string(cursor)
            }

            let response = try await send(methods.listThreads, params: .object(params))
            threads.append(contentsOf: decodeThreadList(from: response.result))

            let nextCursor = response.result?.objectValue?.string("nextCursor")
                ?? response.result?.objectValue?.string("next_cursor")
            if let nextCursor, seenCursors.insert(nextCursor).inserted {
                cursor = nextCursor
            } else {
                cursor = nil
            }
        } while cursor != nil && threads.count < 25

        let archivedThreadIDs = Set(threads.filter(\.isArchived).map(\.id))
        for threadID in archivedThreadIDs {
            sessions.removeValue(forKey: threadID)
            pendingAssistantCompletions.removeValue(forKey: threadID)
        }
        for thread in threads where !thread.isArchived {
            let previous = sessions[thread.id]
            if shouldRefreshCompletedThread(thread, previous: previous),
               (try? await refreshThread(id: thread.id)) != nil {
                continue
            }
            let conversation = completionAwareConversation(
                from: thread,
                previous: previous,
                conversation: previous?.conversation ?? []
            )
            sessions[thread.id] = makeSession(from: thread, fallbackCWD: nil, conversation: conversation)
        }
    }

    private func refreshThread(id: String) async throws -> AgentSession? {
        let previous = sessions[id] ?? bestPrefixMatch(id)
        let response = try await send(methods.readThread, params: .object([
            "threadId": .string(id),
            "includeTurns": .bool(true),
        ]))
        guard let result = response.result else { return nil }
        let threadObject = result.objectValue?["thread"]?.objectValue ?? result.objectValue
        guard let threadObject, let thread = CodexAppServerThreadSnapshot(json: threadObject) else {
            return nil
        }
        if thread.isArchived {
            sessions.removeValue(forKey: thread.id)
            pendingAssistantCompletions.removeValue(forKey: thread.id)
            return nil
        }
        let conversation = completionAwareConversation(
            from: thread,
            previous: previous,
            conversation: decodeConversation(from: threadObject, threadID: thread.id)
        )
        let session = makeSession(from: thread, fallbackCWD: nil, conversation: conversation)
        sessions[session.id] = session
        return session
    }

    private func send(_ method: String, params: CodexAppServerJSONValue?) async throws -> CodexAppServerRPCResponse {
        let response = try await transport.send(CodexAppServerRPCRequest(method: method, params: params))
        if let error = response.error {
            throw CodexAppServerTransportError.rpc(error)
        }
        return response
    }

    private func threadStartParams(cwd: String, model: String?) -> CodexAppServerJSONValue {
        var params: [String: CodexAppServerJSONValue] = [
            "cwd": .string(cwd),
            "currentWorkingDirectory": .string(cwd),
            "approvalPolicy": .string(runtimeOptions.fullAuto ? "never" : "on-request"),
            "sandbox": .string(runtimeOptions.fullAuto ? "danger-full-access" : "workspace-write"),
        ]
        if let model = CodexAppServerJSONValue.stringIfPresent(model) {
            params["model"] = model
        }
        return .object(params)
    }

    private func turnStartParams(
        threadID: String,
        text: String,
        attachments: [AgentInputAttachment],
        cwd: String
    ) -> CodexAppServerJSONValue {
        var params: [String: CodexAppServerJSONValue] = [
            "threadId": .string(threadID),
            "cwd": .string(cwd),
            "input": .array(userInputItems(text: text, attachments: attachments)),
            "approvalPolicy": .string(runtimeOptions.fullAuto ? "never" : "on-request"),
            "sandboxPolicy": sandboxPolicyParams(),
        ]
        if let effort = CodexAppServerJSONValue.stringIfPresent(runtimeOptions.reasoningEffort) {
            params["effort"] = effort
        }
        return .object(params)
    }

    private func sandboxPolicyParams() -> CodexAppServerJSONValue {
        if runtimeOptions.fullAuto {
            return .object(["type": .string("dangerFullAccess")])
        }
        return .object([
            "type": .string("workspaceWrite"),
            "networkAccess": .bool(false),
            "writableRoots": .array([]),
        ])
    }

    private func userInputItems(text: String, attachments: [AgentInputAttachment]) -> [CodexAppServerJSONValue] {
        var items: [CodexAppServerJSONValue] = []
        if let text = text.nonEmpty {
            items.append(textInputItem(text))
        }

        var fileDescriptions: [String] = []
        for attachment in attachments {
            switch attachment.kind {
            case .image:
                items.append(.object([
                    "type": .string("localImage"),
                    "path": .string(attachment.path),
                ]))
            case .file:
                fileDescriptions.append("\(attachment.displayName): \(attachment.path)")
            }
        }
        if !fileDescriptions.isEmpty {
            items.append(textInputItem("Attachments:\n" + fileDescriptions.joined(separator: "\n")))
        }
        return items
    }

    private func textInputItem(_ text: String) -> CodexAppServerJSONValue {
        .object([
            "type": .string("text"),
            "text": .string(text),
        ])
    }

    private func decodeThread(from value: CodexAppServerJSONValue?) throws -> CodexAppServerThreadSnapshot {
        let object = value?.objectValue?["thread"]?.objectValue ?? value?.objectValue
        guard let object, let thread = CodexAppServerThreadSnapshot(json: object) else {
            throw AgentControlError.failed("Codex app-server response did not include a thread")
        }
        return thread
    }

    private func decodeThreadList(from value: CodexAppServerJSONValue?) -> [CodexAppServerThreadSnapshot] {
        let object = value?.objectValue
        let array = object?["threads"]?.arrayValue
            ?? object?["items"]?.arrayValue
            ?? object?["data"]?.arrayValue
            ?? value?.arrayValue
            ?? []
        return array.compactMap { item in
            guard let object = item.objectValue else { return nil }
            return CodexAppServerThreadSnapshot(json: object)
        }
    }

    private func makeSession(
        from thread: CodexAppServerThreadSnapshot,
        fallbackCWD: String?,
        conversation: [AgentConversationItem]
    ) -> AgentSession {
        let cwd = thread.cwd ?? fallbackCWD ?? NSHomeDirectory()
        let lastMessage = conversation.last?.text.nonEmpty ?? thread.preview
        return AgentSession(
            id: thread.id,
            provider: .codex,
            ingress: "codex-app-server",
            phase: thread.isRunning ? .processing : .waitingForInput,
            cwd: cwd,
            displayTitle: thread.title ?? URL(fileURLWithPath: cwd, isDirectory: true).lastPathComponent,
            previewText: lastMessage,
            lastMessage: lastMessage,
            hasCompletedAssistantReply: conversation.contains { $0.kind == .assistant },
            clientKind: "codex-app-server",
            clientName: "Codex App Server",
            needsAttention: false,
            conversation: conversation,
            lastActivity: thread.updatedAt ?? clock(),
            createdAt: thread.createdAt ?? clock()
        )
    }

    private func shouldRefreshCompletedThread(
        _ thread: CodexAppServerThreadSnapshot,
        previous: AgentSession?
    ) -> Bool {
        guard let previous,
              !thread.isRunning,
              !previous.hasCompletedAssistantReply
        else {
            return false
        }
        return previous.phase.isActive || thread.preview?.nonEmpty != previous.lastMessage?.nonEmpty
    }

    private func completionAwareConversation(
        from thread: CodexAppServerThreadSnapshot,
        previous: AgentSession?,
        conversation: [AgentConversationItem]
    ) -> [AgentConversationItem] {
        if !thread.isRunning, let pendingCompletion = pendingAssistantCompletions.removeValue(forKey: thread.id) {
            guard previous?.hasCompletedAssistantReply != true,
                  !conversation.contains(where: { $0.kind == .assistant }),
                  pendingCompletion.text.nonEmpty != conversation.last?.text.nonEmpty
            else {
                return conversation
            }

            var updated = conversation
            updated.append(AgentConversationItem(
                kind: .assistant,
                text: pendingCompletion.text,
                timestamp: pendingCompletion.timestamp
            ))
            return updated
        }

        guard let previous,
              !thread.isRunning,
              !previous.hasCompletedAssistantReply,
              let preview = thread.preview?.nonEmpty,
              previous.phase.isActive || preview != previous.lastMessage?.nonEmpty,
              preview != conversation.last?.text.nonEmpty
        else {
            return conversation
        }

        var updated = conversation
        updated.append(AgentConversationItem(
            kind: .assistant,
            text: preview,
            timestamp: thread.updatedAt ?? clock()
        ))
        return updated
    }

    private func decodeConversation(
        from threadObject: [String: CodexAppServerJSONValue],
        threadID: String
    ) -> [AgentConversationItem] {
        let turns = threadObject["turns"]?.arrayValue ?? threadObject["messages"]?.arrayValue ?? []
        return turns.flatMap { turn -> [AgentConversationItem] in
            guard let object = turn.objectValue else { return [] }
            if let items = object["items"]?.arrayValue {
                return items.compactMap { item in
                    guard let itemObject = item.objectValue else { return nil }
                    return conversationItem(from: itemObject, threadID: threadID)
                }
            }
            return conversationItem(from: object, threadID: threadID).map { [$0] } ?? []
        }
    }

    private func conversationItem(
        from object: [String: CodexAppServerJSONValue],
        threadID: String
    ) -> AgentConversationItem? {
        let type = object.string("type") ?? object.string("kind")
        let role = object.string("role")
        let text = object.string("text")
            ?? object.string("content")
            ?? object["message"]?.objectValue?.string("text")
            ?? userInputText(from: object["content"]?.arrayValue)
        let timestamp = CodexAppServerDateParser.date(from: object["createdAt"] ?? object["timestamp"])
            ?? clock()

        if type == "userMessage" {
            return userInputText(from: object["content"]?.arrayValue).map {
                AgentConversationItem(kind: .user, text: $0, timestamp: timestamp)
            }
        }
        if type == "agentMessage" {
            return text?.nonEmpty.map { AgentConversationItem(kind: .assistant, text: $0, timestamp: timestamp) }
        }
        if role == "user" {
            return text?.nonEmpty.map { AgentConversationItem(kind: .user, text: $0, timestamp: timestamp) }
        }
        if role == "assistant" {
            return text?.nonEmpty.map { AgentConversationItem(kind: .assistant, text: $0, timestamp: timestamp) }
        }
        if type == "function_call" || type == "tool" || type == "commandExecution" {
            return AgentConversationItem(
                kind: .tool,
                text: text?.nonEmpty ?? object.string("aggregatedOutput") ?? object.string("command") ?? object.string("name") ?? "Tool",
                toolName: object.string("name") ?? object.string("command"),
                toolStatus: toolStatus(from: object.string("status")),
                timestamp: timestamp
            )
        }
        return text?.nonEmpty.map { AgentConversationItem(kind: .assistant, text: $0, timestamp: timestamp) }
    }

    private func userInputText(from items: [CodexAppServerJSONValue]?) -> String? {
        let text = items?.compactMap { item -> String? in
            guard let object = item.objectValue else { return nil }
            switch object.string("type") {
            case "text":
                return object.string("text")
            case "localImage", "image":
                return object.string("path") ?? object.string("url")
            default:
                return object.string("name")
            }
        }.joined(separator: "\n")
        return text?.nonEmpty
    }

    private func toolStatus(from value: String?) -> AgentToolStatus {
        switch value {
        case "completed", "success":
            return .success
        case "failed", "error":
            return .error
        case "inProgress", "running":
            return .running
        default:
            return .pending
        }
    }

    private func updatePhase(threadID: String?, phase: AgentSessionPhase) {
        guard let threadID, var session = sessions[threadID] else { return }
        session.phase = phase
        session.lastActivity = clock()
        sessions[threadID] = session
    }

    private func updatePhase(threadID: String?, status: [String: CodexAppServerJSONValue]?) {
        let statusType = status?.string("type")
        let activeFlags = status?["activeFlags"]?.arrayValue?.compactMap(\.stringValue) ?? []
        let phase: AgentSessionPhase
        if statusType == "active" {
            phase = activeFlags.contains("waitingOnApproval") ? .waitingForApproval : .processing
        } else {
            phase = .waitingForInput
        }
        updatePhase(threadID: threadID, phase: phase)
    }

    private func appendAssistantMessage(
        params: [String: CodexAppServerJSONValue],
        terminalPhase: AgentSessionPhase
    ) {
        guard let threadID = params.string("threadId") ?? params.string("thread_id") else { return }
        let text = assistantCompletionText(from: params)
        let now = clock()

        guard var session = sessions[threadID] else {
            pendingAssistantCompletions[threadID] = PendingAssistantCompletion(text: text, timestamp: now)
            return
        }

        session.conversation.append(AgentConversationItem(kind: .assistant, text: text, timestamp: now))
        session.phase = terminalPhase
        session.previewText = text
        session.lastMessage = text
        session.hasCompletedAssistantReply = true
        session.lastActivity = now
        sessions[threadID] = session
    }

    private func assistantCompletionText(from params: [String: CodexAppServerJSONValue]) -> String {
        params.string("text")
            ?? params.string("message")
            ?? latestAgentMessageText(from: params["turn"]?.objectValue)
            ?? "Codex turn completed."
    }

    private func latestAgentMessageText(from turn: [String: CodexAppServerJSONValue]?) -> String? {
        guard let items = turn?["items"]?.arrayValue else { return nil }
        for item in items.reversed() {
            guard let object = item.objectValue,
                  object.string("type") == "agentMessage",
                  let text = object.string("text") else {
                continue
            }
            return text
        }
        return nil
    }

    private func appendFailureMessage(params: [String: CodexAppServerJSONValue]) {
        guard let threadID = params.string("threadId") ?? params.string("thread_id"),
              var session = sessions[threadID] else { return }
        let text = params.string("message") ?? params.string("error") ?? "Codex turn failed."
        let now = clock()
        session.conversation.append(AgentConversationItem(
            kind: .tool,
            text: text,
            toolName: "codex app-server",
            toolStatus: .error,
            timestamp: now
        ))
        session.phase = .waitingForInput
        session.failureMarker = UUID().uuidString
        session.failureMessage = text
        session.needsAttention = true
        session.lastMessage = text
        session.lastActivity = now
        sessions[threadID] = session
    }

    private func markIntervention(
        params: [String: CodexAppServerJSONValue],
        kind: AgentIntervention.Kind
    ) {
        guard let threadID = params.string("threadId") ?? params.string("thread_id"),
              var session = sessions[threadID] else { return }
        let requestID = params.string("requestId") ?? params.string("request_id") ?? UUID().uuidString
        let message = params.string("message") ?? params.string("prompt") ?? "Codex is waiting for input."
        let now = clock()
        session.phase = kind == .approval ? .waitingForApproval : .waitingForInput
        session.needsAttention = true
        session.needsApprovalResponse = kind == .approval
        session.needsQuestionResponse = kind == .question
        session.intervention = AgentIntervention(
            id: requestID,
            kind: kind,
            title: kind == .approval ? "Approval Required" : "Input Required",
            message: message,
            supportsSessionScope: kind == .approval,
            supportsInlineResponse: kind == .question,
            metadata: ["requestID": requestID]
        )
        session.lastMessage = message
        session.lastActivity = now
        sessions[threadID] = session
    }

    private func interventionRequestID(in session: AgentSession) -> String? {
        session.intervention?.metadata["requestID"] ?? session.intervention?.id ?? session.activePermission?.toolUseID
    }

    private func sortedSessions() -> [AgentSession] {
        sessions.values.sorted {
            if $0.lastActivity == $1.lastActivity {
                return $0.id < $1.id
            }
            return $0.lastActivity > $1.lastActivity
        }
    }

    private func bestPrefixMatch(_ requested: String) -> AgentSession? {
        sortedSessions().first { $0.id.hasPrefix(requested) }
    }
}

private struct PendingAssistantCompletion: Sendable {
    var text: String
    var timestamp: Date
}

public struct CodexAppServerThreadSnapshot: Equatable, Sendable {
    public let id: String
    public let title: String?
    public let cwd: String?
    public let preview: String?
    public let createdAt: Date?
    public let updatedAt: Date?
    public let isRunning: Bool
    public let isArchived: Bool

    public init?(json: [String: CodexAppServerJSONValue]) {
        guard let id = json.string("id") ?? json.string("threadId") ?? json.string("thread_id") else {
            return nil
        }
        self.id = id
        self.title = json.string("title") ?? json.string("name")
        self.cwd = json.string("cwd") ?? json.string("current_working_directory") ?? json.string("workingDirectory")
        self.preview = json.string("preview") ?? json.string("lastMessage") ?? json.string("last_message")
        self.createdAt = CodexAppServerDateParser.date(from: json["createdAt"] ?? json["created_at"])
        self.updatedAt = CodexAppServerDateParser.date(from: json["updatedAt"] ?? json["updated_at"])
        let statusType = json["status"]?.objectValue?.string("type") ?? json.string("status")
        self.isRunning = json.bool("isRunning")
            ?? json.bool("running")
            ?? (statusType == "active" || statusType == "running")
        let hasArchivedTimestamp = json["archivedAt"]?.isPresentValue == true
            || json["archived_at"]?.isPresentValue == true
        let explicitArchived = json.bool("isArchived")
            ?? json.bool("archived")
            ?? json.bool("is_archived")
        self.isArchived = explicitArchived ?? (hasArchivedTimestamp || statusType == "archived")
    }
}

private enum CodexAppServerDateParser {
    static func date(from value: CodexAppServerJSONValue?) -> Date? {
        switch value {
        case .number(let seconds):
            return Date(timeIntervalSince1970: seconds)
        case .string(let text):
            return date(from: text)
        case .bool, .object, .array, .null, nil:
            return nil
        }
    }

    private static func date(from value: String?) -> Date? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        if let numeric = Double(value) {
            return Date(timeIntervalSince1970: numeric > 10_000_000_000 ? numeric / 1_000 : numeric)
        }
        return iso8601Date(from: value, options: [.withInternetDateTime, .withFractionalSeconds])
            ?? iso8601Date(from: value, options: [.withInternetDateTime])
    }

    private static func iso8601Date(
        from value: String,
        options: ISO8601DateFormatter.Options
    ) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = options
        return formatter.date(from: value)
    }
}

private extension CodexAppServerJSONValue {
    var isPresentValue: Bool {
        switch self {
        case .null:
            return false
        case .string(let value):
            return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .number, .bool, .object, .array:
            return true
        }
    }
}

private extension Dictionary where Key == String, Value == CodexAppServerJSONValue {
    func string(_ key: String) -> String? {
        self[key]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
    }

    func bool(_ key: String) -> Bool? {
        self[key]?.boolValue
    }
}

private extension String {
    var nonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
