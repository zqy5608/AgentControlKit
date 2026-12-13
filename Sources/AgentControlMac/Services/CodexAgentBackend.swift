import AgentControlCodex
import AgentControlCore
import Foundation

actor CodexAgentBackend: AgentControlBackend, AgentArchivedSessionProviding {
    private var workspaces: [AgentWorkspace]
    private var sessions: [String: AgentSession]
    private var codexThreadIDs: [String: String]
    private var runningSessionIDs: Set<String>
    private var appControlledSessionIDs: Set<String>
    private var configuration: CodexRuntimeConfiguration
    private let runner: any CodexRuntimeRunning
    private let appServerTransportFactory: @Sendable (URL, CodexAppServerAuthentication) -> any CodexAppServerTransport
    private var appServerBackend: CodexAppServerBackend?
    private var appServerEndpoint: URL?
    private var appServerAuthentication: CodexAppServerAuthentication?
    private var changeHandler: (@Sendable () async -> Void)?
    private let clock: @Sendable () -> Date
    private var codexSessionIndex: CodexSessionIndex
    private let appServerListTimeout: TimeInterval
    private let appServerListCooldown: TimeInterval
    private var nextAppServerListAttemptAt: Date?

    init(
        workspaces: [AgentWorkspace],
        sessions: [AgentSession] = [],
        configuration: CodexRuntimeConfiguration = .default,
        runner: any CodexRuntimeRunning = CodexRuntimeRunner(),
        appServerTransportFactory: @escaping @Sendable (URL, CodexAppServerAuthentication) -> any CodexAppServerTransport = {
            CodexAppServerWebSocketTransport(endpoint: $0, authentication: $1)
        },
        codexSessionIndex: CodexSessionIndex = CodexSessionIndex(),
        appServerListTimeout: TimeInterval = 0.75,
        appServerListCooldown: TimeInterval = 15,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.workspaces = workspaces
        self.sessions = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0) })
        self.codexThreadIDs = [:]
        self.runningSessionIDs = []
        self.appControlledSessionIDs = []
        self.configuration = configuration
        self.runner = runner
        self.appServerTransportFactory = appServerTransportFactory
        self.codexSessionIndex = codexSessionIndex
        self.appServerListTimeout = appServerListTimeout
        self.appServerListCooldown = appServerListCooldown
        self.nextAppServerListAttemptAt = nil
        self.clock = clock
    }

    func updateConfiguration(_ configuration: CodexRuntimeConfiguration) async {
        self.configuration = configuration
        if configuration.mode != .appServer {
            await appServerBackend?.stopReceivingNotifications()
            appServerBackend = nil
            appServerEndpoint = nil
            appServerAuthentication = nil
            return
        }
        _ = try? await activeAppServerBackend()
    }

    func setChangeHandler(_ handler: (@Sendable () async -> Void)?) async {
        self.changeHandler = handler
        await appServerBackend?.setChangeHandler(handler)
    }

    func addWorkspace(path: String) async {
        let workspace = AgentWorkspace(path: path)
        guard !workspaces.contains(where: { $0.path == workspace.path }) else { return }
        workspaces.append(workspace)
        workspaces.sort { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        await appServerBackend?.replaceWorkspaces(workspaces)
    }

    func removeWorkspace(path: String) async {
        workspaces.removeAll { $0.path == path }
        await appServerBackend?.replaceWorkspaces(workspaces)
    }

    func listWorkspaces() async throws -> [AgentWorkspace] {
        importCodexRuntimeSessions()
        return visibleWorkspaces()
    }

    func listSessions() async throws -> [AgentSession] {
        let archivedSessionIDs = archivedSessionIDs()
        let indexedSessionIDs = codexSessionIndex.indexedSessionIDs()
        let visibleWorkspacePaths = codexSessionIndex.visibleWorkspacePaths()
        pruneUnavailableSessions(
            archivedSessionIDs: archivedSessionIDs,
            indexedSessionIDs: indexedSessionIDs,
            visibleWorkspacePaths: visibleWorkspacePaths
        )
        importCodexRuntimeSessions()
        if let nextAppServerListAttemptAt, nextAppServerListAttemptAt > clock() {
            return sortedSessions()
        }
        if let appServerBackend = try await activeAppServerBackend() {
            let appServerSessions: [AgentSession]
            do {
                appServerSessions = try await withTimeout(seconds: appServerListTimeout) {
                    try await appServerBackend.listSessions()
                }
            } catch {
                nextAppServerListAttemptAt = clock().addingTimeInterval(appServerListCooldown)
                return sortedSessions()
            }
            nextAppServerListAttemptAt = nil
            importCodexRuntimeSessions()
            return mergedSessions(
                primary: appServerSessions,
                archivedSessionIDs: archivedSessionIDs,
                indexedSessionIDs: indexedSessionIDs,
                visibleWorkspacePaths: visibleWorkspacePaths
            )
        }
        return sortedSessions()
    }

    func session(id: String) async throws -> AgentSession? {
        let archivedSessionIDs = archivedSessionIDs()
        let indexedSessionIDs = codexSessionIndex.indexedSessionIDs()
        let visibleWorkspacePaths = codexSessionIndex.visibleWorkspacePaths()
        pruneUnavailableSessions(
            archivedSessionIDs: archivedSessionIDs,
            indexedSessionIDs: indexedSessionIDs,
            visibleWorkspacePaths: visibleWorkspacePaths
        )
        if isUnavailableSessionRequest(id, archivedSessionIDs: archivedSessionIDs, indexedSessionIDs: indexedSessionIDs) {
            return nil
        }
        if let appServerBackend = try await activeAppServerBackend() {
            importCodexRuntimeSessions()
            if let session = try? await appServerBackend.session(id: id) {
                if isUnavailableSession(
                    session,
                    archivedSessionIDs: archivedSessionIDs,
                    indexedSessionIDs: indexedSessionIDs,
                    visibleWorkspacePaths: visibleWorkspacePaths
                ) {
                    sessions.removeValue(forKey: session.id)
                    codexThreadIDs.removeValue(forKey: session.id)
                    return nil
                }
                return preferredSession(primary: session)
            }
            return sessions[id] ?? bestPrefixMatch(id)
        }
        importCodexRuntimeSessions()
        return sessions[id] ?? bestPrefixMatch(id)
    }

    func conversation(sessionID: String, before cursor: String?, limit: Int) async throws -> AgentConversationResponse {
        if let appServerBackend = try await activeAppServerBackend() {
            importCodexRuntimeSessions()
            if let appServerSession = try? await appServerBackend.session(id: sessionID),
               preferredSession(primary: appServerSession).id == appServerSession.id,
               !shouldPreferIndexedSession(sessions[appServerSession.id], over: appServerSession) {
                do {
                    return try await appServerBackend.conversation(sessionID: sessionID, before: cursor, limit: limit)
                } catch {
                    guard Self.canFallbackFromAppServerConversationError(error) else {
                        throw error
                    }
                }
            }
        }
        guard let session = try await session(id: sessionID) else {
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

    func startSession(_ request: AgentStartSessionRequest) async throws -> AgentSession {
        if let appServerBackend = try await activeAppServerBackend() {
            let session = try await appServerBackend.startSession(AgentStartSessionRequest(
                cwd: request.cwd,
                prompt: request.prompt,
                provider: request.provider,
                model: request.model ?? configuration.model
            ))
            sessions[session.id] = session
            appControlledSessionIDs.insert(session.id)
            codexThreadIDs[session.id] = session.id
            return session
        }

        let prompt = request.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else {
            throw AgentControlError.badRequest("Prompt is required")
        }
        guard workspaces.isEmpty || workspaces.contains(where: { $0.path == request.cwd }) else {
            throw AgentControlError.badRequest("Workspace is not allowed")
        }

        let now = clock()
        let session = AgentSession(
            provider: request.provider ?? .codex,
            ingress: "mac",
            phase: .processing,
            cwd: request.cwd,
            previewText: prompt,
            lastMessage: "Codex Runtime 正在执行...",
            hasCompletedAssistantReply: false,
            clientKind: "native-mac",
            clientName: "AgentControlMac",
            needsAttention: false,
            conversation: [
                AgentConversationItem(kind: .user, text: prompt, timestamp: now),
                AgentConversationItem(
                    kind: .tool,
                    text: "已启动本机 Codex Runtime。",
                    toolName: "codex exec",
                    toolStatus: .running,
                    timestamp: now
                ),
            ],
            lastActivity: now,
            createdAt: now
        )
        sessions[session.id] = session
        runningSessionIDs.insert(session.id)
        appControlledSessionIDs.insert(session.id)
        notifyChange()
        Task {
            await runCodexTurn(sessionID: session.id, prompt: prompt, attachments: [], resumeThreadID: nil)
        }
        return session
    }

    func sendMessage(sessionID: String, request: AgentSessionMessageRequest) async throws -> AgentSession {
        if let appServerBackend = try await activeAppServerBackend() {
            return try await appServerBackend.sendMessage(sessionID: sessionID, request: request)
        }

        guard var session = try await session(id: sessionID) else {
            throw AgentControlError.notFound("Session not found")
        }
        guard !runningSessionIDs.contains(session.id) else {
            throw AgentControlError.badRequest("Codex is already running for this session")
        }

        let text = request.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !request.attachments.isEmpty else {
            throw AgentControlError.badRequest("Message text or attachment is required")
        }

        let now = clock()
        let displayText = text.isEmpty
            ? request.attachments.map(\.displayName).joined(separator: ", ")
            : text
        session.conversation.append(AgentConversationItem(kind: .user, text: displayText, timestamp: now))

        if !request.attachments.isEmpty {
            let names = request.attachments.map(\.displayName).joined(separator: ", ")
            session.conversation.append(AgentConversationItem(
                kind: .tool,
                text: "收到附件：\(names)",
                toolName: "Attachment Import",
                toolStatus: .success,
                timestamp: now
            ))
        }

        session.conversation.append(AgentConversationItem(
            kind: .tool,
            text: "已提交给本机 Codex Runtime。",
            toolName: "codex exec resume",
            toolStatus: .running,
            timestamp: now
        ))
        session.lastMessage = "Codex Runtime 正在执行..."
        session.previewText = displayText
        session.phase = .processing
        session.failureMarker = nil
        session.failureMessage = nil
        session.hasCompletedAssistantReply = false
        session.needsAttention = false
        session.needsApprovalResponse = false
        session.needsQuestionResponse = false
        session.lastActivity = now
        sessions[session.id] = session
        runningSessionIDs.insert(session.id)
        appControlledSessionIDs.insert(session.id)
        notifyChange()
        Task {
            await runCodexTurn(
                sessionID: session.id,
                prompt: displayText,
                attachments: request.attachments,
                resumeThreadID: codexThreadIDs[session.id]
            )
        }
        return session
    }

    func approve(sessionID: String, request: AgentApprovalRequest) async throws -> AgentSession {
        if let appServerBackend = try await activeAppServerBackend() {
            return try await appServerBackend.approve(sessionID: sessionID, request: request)
        }

        guard var session = try await session(id: sessionID) else {
            throw AgentControlError.notFound("Session not found")
        }
        let now = clock()
        let text = request.scope == "session" ? "已批准本会话后续同类操作。" : "已批准本次操作。"
        guard session.needsApprovalResponse else {
            throw AgentControlError.badRequest("Session is not waiting for approval")
        }
        session.phase = .processing
        session.needsAttention = false
        session.needsApprovalResponse = false
        session.intervention = nil
        session.activePermission = nil
        session.conversation.append(AgentConversationItem(kind: .assistant, text: text, timestamp: now))
        session.lastMessage = text
        session.lastActivity = now
        sessions[session.id] = session
        notifyChange()
        return session
    }

    func deny(sessionID: String, request: AgentDenyRequest) async throws -> AgentSession {
        if let appServerBackend = try await activeAppServerBackend() {
            return try await appServerBackend.deny(sessionID: sessionID, request: request)
        }

        guard var session = try await session(id: sessionID) else {
            throw AgentControlError.notFound("Session not found")
        }
        let now = clock()
        let reason = request.reason?.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = reason?.isEmpty == false ? "已拒绝：\(reason!)" : "已拒绝本次操作。"
        guard session.needsApprovalResponse else {
            throw AgentControlError.badRequest("Session is not waiting for approval")
        }
        session.phase = .waitingForInput
        session.needsAttention = false
        session.needsApprovalResponse = false
        session.intervention = nil
        session.activePermission = nil
        session.conversation.append(AgentConversationItem(kind: .assistant, text: text, timestamp: now))
        session.lastMessage = text
        session.lastActivity = now
        sessions[session.id] = session
        notifyChange()
        return session
    }

    func answer(sessionID: String, request: AgentAnswerRequest) async throws -> AgentSession {
        if let appServerBackend = try await activeAppServerBackend() {
            return try await appServerBackend.answer(sessionID: sessionID, request: request)
        }

        guard var session = try await session(id: sessionID) else {
            throw AgentControlError.notFound("Session not found")
        }
        let now = clock()
        let flattened = request.answers
            .sorted { $0.key < $1.key }
            .map { "\($0.key): \($0.value.joined(separator: ", "))" }
            .joined(separator: "\n")
        let text = flattened.isEmpty ? "已提交回答。" : "已提交回答：\n\(flattened)"
        guard session.needsQuestionResponse else {
            throw AgentControlError.badRequest("Session is not waiting for an answer")
        }
        session.phase = .processing
        session.needsAttention = false
        session.needsQuestionResponse = false
        session.intervention = nil
        session.conversation.append(AgentConversationItem(kind: .assistant, text: text, timestamp: now))
        session.lastMessage = text
        session.lastActivity = now
        sessions[session.id] = session
        notifyChange()
        return session
    }

    private func activeAppServerBackend() async throws -> CodexAppServerBackend? {
        guard configuration.mode == .appServer else { return nil }
        let endpoint = try CodexAppServerEndpoint(configuration.appServerEndpoint).webSocketURL
        let authentication = CodexAppServerAuthentication(bearerToken: configuration.appServerAuthToken)

        if appServerBackend == nil || appServerEndpoint != endpoint || appServerAuthentication != authentication {
            await appServerBackend?.stopReceivingNotifications()
            appServerEndpoint = endpoint
            appServerAuthentication = authentication
            let nextBackend = CodexAppServerBackend(
                workspaces: workspaces,
                transport: appServerTransportFactory(endpoint, authentication),
                runtimeOptions: CodexAppServerBackend.RuntimeOptions(
                    reasoningEffort: CodexRuntimeConfiguration.normalizedReasoningEffort(configuration.reasoningEffort),
                    fullAuto: configuration.fullAuto
                ),
                changeHandler: changeHandler,
                clock: clock
            )
            await nextBackend.startReceivingNotifications()
            appServerBackend = nextBackend
        } else {
            await appServerBackend?.setChangeHandler(changeHandler)
        }
        return appServerBackend
    }

    private func sortedSessions() -> [AgentSession] {
        sortedSessions(Array(sessions.values))
    }

    private func sortedSessions(_ sessions: [AgentSession]) -> [AgentSession] {
        sessions.sorted {
            if $0.lastActivity == $1.lastActivity {
                return $0.id < $1.id
            }
            return $0.lastActivity > $1.lastActivity
        }
    }

    private func visibleWorkspaces() -> [AgentWorkspace] {
        let archivedWorkspacePaths = Set(codexSessionIndex.archivedWorkspacePaths().map(Self.normalizedWorkspacePath))
        guard !archivedWorkspacePaths.isEmpty else {
            return workspaces
        }

        let activeWorkspacePaths = Set(sessions.values.map { Self.normalizedWorkspacePath($0.cwd) })
            .union(codexSessionIndex.activeWorkspacePaths().map(Self.normalizedWorkspacePath))
        return workspaces.filter { workspace in
            let workspacePath = Self.normalizedWorkspacePath(workspace.path)
            return !archivedWorkspacePaths.contains(workspacePath) || activeWorkspacePaths.contains(workspacePath)
        }
    }

    private static func normalizedWorkspacePath(_ path: String) -> String {
        URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL.path
    }

    private func mergedSessions(
        primary appServerSessions: [AgentSession],
        archivedSessionIDs: Set<String>,
        indexedSessionIDs: Set<String>?,
        visibleWorkspacePaths: Set<String>?
    ) -> [AgentSession] {
        var merged = sessions
        for session in appServerSessions where !isUnavailableSession(
            session,
            archivedSessionIDs: archivedSessionIDs,
            indexedSessionIDs: indexedSessionIDs,
            visibleWorkspacePaths: visibleWorkspacePaths
        ) {
            merged[session.id] = preferredSession(primary: session)
        }
        for sessionID in archivedSessionIDs {
            merged.removeValue(forKey: sessionID)
        }
        if indexedSessionIDs != nil || visibleWorkspacePaths != nil {
            merged = merged.filter { _, session in
                !isUnavailableSession(
                    session,
                    archivedSessionIDs: archivedSessionIDs,
                    indexedSessionIDs: indexedSessionIDs,
                    visibleWorkspacePaths: visibleWorkspacePaths
                )
            }
        }
        return sortedSessions(Array(merged.values))
    }

    private func preferredSession(primary appServerSession: AgentSession) -> AgentSession {
        guard shouldPreferIndexedSession(sessions[appServerSession.id], over: appServerSession),
              let indexedSession = sessions[appServerSession.id] else {
            return appServerSession
        }
        return indexedSession
    }

    private func shouldPreferIndexedSession(_ indexedSession: AgentSession?, over appServerSession: AgentSession) -> Bool {
        guard let indexedSession,
              !appServerSession.phase.isActive,
              indexedSession.hasCompletedAssistantReply,
              !appServerSession.hasCompletedAssistantReply else {
            return false
        }
        return true
    }

    private func importCodexRuntimeSessions() {
        let archivedSessionIDs = archivedSessionIDs()
        let indexedSessionIDs = codexSessionIndex.indexedSessionIDs()
        let visibleWorkspacePaths = codexSessionIndex.visibleWorkspacePaths()
        pruneUnavailableSessions(
            archivedSessionIDs: archivedSessionIDs,
            indexedSessionIDs: indexedSessionIDs,
            visibleWorkspacePaths: visibleWorkspacePaths
        )
        let threadIDsOwnedByAppSessions = Set(codexThreadIDs.compactMap { sessionID, threadID in
            sessionID == threadID ? nil : threadID
        })
        guard let indexedSessions = try? codexSessionIndex.loadSessions() else {
            return
        }

        for indexedSession in indexedSessions where !threadIDsOwnedByAppSessions.contains(indexedSession.id) {
            guard !archivedSessionIDs.contains(indexedSession.id) else { continue }
            guard !runningSessionIDs.contains(indexedSession.id) else { continue }
            guard !appControlledSessionIDs.contains(indexedSession.id) else { continue }
            sessions[indexedSession.id] = indexedSession
            codexThreadIDs[indexedSession.id] = indexedSession.id
        }
    }

    func archivedSessionIDs() -> Set<String> {
        codexSessionIndex.archivedSessionIDs()
    }

    func archivedSessionIDsForClients() async -> Set<String> {
        archivedSessionIDs()
    }

    private func pruneUnavailableSessions(
        archivedSessionIDs: Set<String>,
        indexedSessionIDs: Set<String>?,
        visibleWorkspacePaths: Set<String>?
    ) {
        guard !archivedSessionIDs.isEmpty || indexedSessionIDs != nil || visibleWorkspacePaths != nil else { return }
        let sessionPairs = Array(sessions)
        for (sessionID, session) in sessionPairs where isUnavailableSession(
            session,
            archivedSessionIDs: archivedSessionIDs,
            indexedSessionIDs: indexedSessionIDs,
            visibleWorkspacePaths: visibleWorkspacePaths
        ) {
            sessions.removeValue(forKey: sessionID)
            codexThreadIDs.removeValue(forKey: sessionID)
            runningSessionIDs.remove(sessionID)
            appControlledSessionIDs.remove(sessionID)
        }
        codexThreadIDs = codexThreadIDs.filter { _, threadID in
            !isUnavailableSessionID(
                threadID,
                archivedSessionIDs: archivedSessionIDs,
                indexedSessionIDs: indexedSessionIDs
            )
        }
    }

    private func isUnavailableSession(
        _ session: AgentSession,
        archivedSessionIDs: Set<String>,
        indexedSessionIDs: Set<String>?,
        visibleWorkspacePaths: Set<String>?
    ) -> Bool {
        if archivedSessionIDs.contains(session.id) { return true }
        let isLocallyControlled = appControlledSessionIDs.contains(session.id) || runningSessionIDs.contains(session.id)
        if let indexedSessionIDs, !indexedSessionIDs.contains(session.id), !isLocallyControlled {
            return true
        }
        if let visibleWorkspacePaths,
           !visibleWorkspacePaths.contains(Self.normalizedWorkspacePath(session.cwd)),
           !isLocallyControlled {
            return true
        }
        return false
    }

    private func isUnavailableSessionRequest(
        _ requested: String,
        archivedSessionIDs: Set<String>,
        indexedSessionIDs: Set<String>?
    ) -> Bool {
        if archivedSessionIDs.contains(requested) || archivedSessionIDs.contains(where: { $0.hasPrefix(requested) }) {
            return true
        }
        guard let indexedSessionIDs else { return false }
        if indexedSessionIDs.contains(requested) || indexedSessionIDs.contains(where: { $0.hasPrefix(requested) }) {
            return false
        }
        return !appControlledSessionIDs.contains(requested) && !runningSessionIDs.contains(requested)
    }

    private func isUnavailableSessionID(
        _ sessionID: String,
        archivedSessionIDs: Set<String>,
        indexedSessionIDs: Set<String>?
    ) -> Bool {
        if archivedSessionIDs.contains(sessionID) { return true }
        guard let indexedSessionIDs else { return false }
        return !indexedSessionIDs.contains(sessionID)
            && !appControlledSessionIDs.contains(sessionID)
            && !runningSessionIDs.contains(sessionID)
    }

    private func bestPrefixMatch(_ requested: String) -> AgentSession? {
        sortedSessions().first { $0.id.hasPrefix(requested) }
    }

    private static func canFallbackFromAppServerConversationError(_ error: Error) -> Bool {
        if let controlError = error as? AgentControlError {
            switch controlError {
            case .notFound:
                return true
            case .badRequest, .unauthorized, .failed:
                return false
            }
        }

        guard let transportError = error as? CodexAppServerTransportError,
              case .rpc(let rpcError) = transportError else {
            return false
        }

        let normalizedMessage = rpcError.message.lowercased()
        return rpcError.code == -32004
            || normalizedMessage.contains("thread not found")
            || normalizedMessage.contains("not found")
    }

    private func withTimeout<T: Sendable>(
        seconds: TimeInterval,
        operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            let gate = TimeoutContinuationGate<T>()
            let canceller = TimeoutTaskCanceller()

            let operationTask = Task {
                do {
                    let value = try await operation()
                    if gate.resume(returning: value, continuation: continuation) {
                        canceller.cancelAll()
                    }
                } catch {
                    if gate.resume(throwing: error, continuation: continuation) {
                        canceller.cancelAll()
                    }
                }
            }
            canceller.setOperationTask(operationTask)

            let timeoutTask = Task {
                let nanoseconds = UInt64(max(0, seconds) * 1_000_000_000)
                do {
                    try await Task.sleep(nanoseconds: nanoseconds)
                    if gate.resume(throwing: AgentControlError.failed("Codex app-server list timed out"), continuation: continuation) {
                        canceller.cancelAll()
                    }
                } catch {
                    if gate.resume(throwing: error, continuation: continuation) {
                        canceller.cancelAll()
                    }
                }
            }
            canceller.setTimeoutTask(timeoutTask)
        }
    }

    private func runCodexTurn(
        sessionID: String,
        prompt: String,
        attachments: [AgentInputAttachment],
        resumeThreadID: String?
    ) async {
        let cwd = sessions[sessionID]?.cwd ?? NSHomeDirectory()
        let currentConfiguration = self.configuration

        do {
            let result = try await runner.run(
                prompt: prompt,
                cwd: cwd,
                resumeThreadID: resumeThreadID,
                attachments: attachments,
                configuration: currentConfiguration,
                eventHandler: { [weak self] event in
                    await self?.applyRuntimeEvent(event, sessionID: sessionID)
                }
            )
            await completeCodexTurn(sessionID: sessionID, result: result)
        } catch {
            await failCodexTurn(sessionID: sessionID, error: error)
        }
    }

    private func completeCodexTurn(sessionID: String, result: CodexRuntimeResult) async {
        guard var session = sessions[sessionID] else { return }
        let now = clock()
        if let threadID = result.threadID {
            codexThreadIDs[session.id] = threadID
        }

        appendConversationItemIfNeeded(
            AgentConversationItem(
                kind: .tool,
                text: result.threadID.map { "Codex thread: \($0)" } ?? "Codex Runtime 已完成。",
                toolName: "codex exec",
                toolStatus: .success,
                timestamp: now
            ),
            to: &session
        )
        if session.conversation.last(where: { $0.kind == .assistant })?.text != result.finalMessage {
            session.conversation.append(AgentConversationItem(kind: .assistant, text: result.finalMessage, timestamp: now))
        }
        session.phase = .waitingForInput
        session.previewText = result.finalMessage
        session.lastMessage = result.finalMessage
        session.failureMarker = nil
        session.failureMessage = nil
        session.hasCompletedAssistantReply = true
        session.needsAttention = false
        session.lastActivity = now
        sessions[session.id] = session
        runningSessionIDs.remove(session.id)
        notifyChange()
    }

    private func failCodexTurn(sessionID: String, error: Error) async {
        guard var session = sessions[sessionID] else { return }
        let now = clock()
        let message = error.localizedDescription
        session.conversation.append(AgentConversationItem(
            kind: .tool,
            text: message,
            toolName: "codex exec",
            toolStatus: .error,
            timestamp: now
        ))
        session.phase = .waitingForInput
        session.lastMessage = message
        session.failureMarker = UUID().uuidString
        session.failureMessage = message
        session.hasCompletedAssistantReply = false
        session.needsAttention = true
        session.lastActivity = now
        sessions[session.id] = session
        runningSessionIDs.remove(session.id)
        notifyChange()
    }

    private func applyRuntimeEvent(_ event: CodexRuntimeStreamEvent, sessionID: String) async {
        guard var session = sessions[sessionID] else { return }
        guard runningSessionIDs.contains(session.id) else { return }
        let now = clock()
        switch event {
        case .threadStarted(let threadID):
            codexThreadIDs[session.id] = threadID
            appendConversationItemIfNeeded(
                AgentConversationItem(
                    kind: .tool,
                    text: "Codex thread: \(threadID)",
                    toolName: "codex exec",
                    toolStatus: .running,
                    timestamp: now
                ),
                to: &session
            )
        case .agentMessage(let text):
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            if session.conversation.last(where: { $0.kind == .assistant })?.text != text {
                session.conversation.append(AgentConversationItem(kind: .assistant, text: text, timestamp: now))
            }
            session.previewText = text
            session.lastMessage = text
            session.hasCompletedAssistantReply = true
        case .toolUpdate(let name, let text, let status):
            appendConversationItemIfNeeded(
                AgentConversationItem(
                    kind: .tool,
                    text: text,
                    toolName: name,
                    toolStatus: status,
                    timestamp: now
                ),
                to: &session
            )
            session.lastMessage = text
        case .failure(let message):
            session.conversation.append(AgentConversationItem(
                kind: .tool,
                text: message,
                toolName: "codex exec",
                toolStatus: .error,
                timestamp: now
            ))
            session.failureMarker = UUID().uuidString
            session.failureMessage = message
            session.needsAttention = true
            session.phase = .waitingForInput
            session.lastMessage = message
        }
        session.lastActivity = now
        sessions[session.id] = session
        notifyChange()
    }

    private func appendConversationItemIfNeeded(_ item: AgentConversationItem, to session: inout AgentSession) {
        guard !session.conversation.contains(where: {
            $0.kind == item.kind
                && $0.toolName == item.toolName
                && $0.toolStatus == item.toolStatus
                && $0.text == item.text
        }) else {
            return
        }
        session.conversation.append(item)
    }

    private func notifyChange() {
        guard let changeHandler else { return }
        Task {
            await changeHandler()
        }
    }
}

private final class TimeoutContinuationGate<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var didResume = false

    func resume(returning value: sending T, continuation: CheckedContinuation<T, Error>) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard !didResume else { return false }
        didResume = true
        continuation.resume(returning: value)
        return true
    }

    func resume(throwing error: sending Error, continuation: CheckedContinuation<T, Error>) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard !didResume else { return false }
        didResume = true
        continuation.resume(throwing: error)
        return true
    }
}

private final class TimeoutTaskCanceller: @unchecked Sendable {
    private let lock = NSLock()
    private var operationTask: Task<Void, Never>?
    private var timeoutTask: Task<Void, Never>?

    func setOperationTask(_ task: Task<Void, Never>) {
        lock.lock()
        defer { lock.unlock() }
        operationTask = task
    }

    func setTimeoutTask(_ task: Task<Void, Never>) {
        lock.lock()
        defer { lock.unlock() }
        timeoutTask = task
    }

    func cancelAll() {
        lock.lock()
        let tasks = [operationTask, timeoutTask]
        lock.unlock()
        tasks.forEach { $0?.cancel() }
    }
}
