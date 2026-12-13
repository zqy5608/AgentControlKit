#if os(iOS)
import AgentControlGitSafety
import AgentControlLAN
import Combine
import Foundation
import os.log
import UIKit

@MainActor
final class CompanionViewModel: ObservableObject {
    @Published private(set) var connection: CompanionConnection?
    @Published private(set) var savedConnections: [CompanionConnection] = []
    @Published private(set) var sessions: [CompanionSession] = []
    @Published private(set) var conversations: [String: [CompanionConversationItem]] = [:]
    @Published private(set) var conversationHasMore: [String: Bool] = [:]
    @Published private(set) var loadingEarlierConversationIDs = Set<String>()
    @Published private(set) var sessionErrorMessages: [String: String] = [:]
    @Published private(set) var workspaces: [CompanionWorkspace] = []
    @Published var pairingCode = ""
    @Published var manualAddress = ""
    @Published var isWorking = false
    @Published var errorMessage: String?
    @Published private(set) var gitResultText: String?
    @Published private(set) var connectionState: CompanionConnectionState = .disconnected
    @Published private(set) var lastDisconnectReason: String?
    @Published private(set) var nextReconnectAt: Date?

    private let client: MobileGatewayClient
    private let credentialStore: CompanionCredentialStore
    private let biometricAuthorizer = BiometricAuthorizer()
    private let notificationCenter = CompanionNotificationCenter.shared
    private var eventStream: MobileEventStream?
    private var eventStreamConnectionID: UUID?
    private var eventStreamStartedAt: Date?
    private var reconnectTask: Task<Void, Never>?
    private var reconnectAttempt = 0
    private var appIsActive = true
    private var archivedSessionIDs = Set<String>()
    private var loadingRecentConversationIDs = Set<String>()
    private var sessionNotificationKeys = Set<String>()
    private let conversationPageLimit = 12
    private let logger = Logger(subsystem: "com.agentcontrolkit.companion", category: "CompanionViewModel")

    init() {
        let client = MobileGatewayClient()
        let credentialStore = CompanionCredentialStore()

        self.client = client
        self.credentialStore = credentialStore
        self.savedConnections = credentialStore.loadConnections()
        let storedConnection = credentialStore.load()
        self.connection = storedConnection
        self.connectionState = storedConnection == nil ? .disconnected : .connecting
        self.notificationCenter.configureForegroundPresentation()
    }

    var manualAddressIsValid: Bool {
        manualEndpoint != nil
    }

    var connectionDetailText: String {
        if let nextReconnectAt, connectionState == .reconnecting {
            let seconds = max(1, Int(nextReconnectAt.timeIntervalSinceNow.rounded(.up)))
            return "将在 \(seconds) 秒后自动重连"
        }
        if let lastDisconnectReason, connectionState == .offline || connectionState == .reconnecting {
            return lastDisconnectReason
        }
        return connectionState.detail
    }

    func conversation(for sessionID: String) -> [CompanionConversationItem] {
        conversations[sessionID] ?? []
    }

    func conversationCanLoadEarlier(for sessionID: String) -> Bool {
        conversationHasMore[sessionID] ?? false
    }

    func isLoadingEarlierConversation(for sessionID: String) -> Bool {
        loadingEarlierConversationIDs.contains(sessionID)
    }

    func sessionError(for sessionID: String) -> String? {
        sessionErrorMessages[sessionID]
    }

    func pair(endpoint: CompanionEndpoint) async {
        let code = pairingCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else {
            errorMessage = "请先输入 Mac 端显示的配对码。"
            return
        }

        await perform {
            connectionState = .connecting
            let connection = try await client.pair(
                endpoint: endpoint,
                deviceName: UIDevice.current.name,
                pairingCode: code
            )
            credentialStore.save(connection)
            savedConnections = credentialStore.loadConnections()
            pairingCode = ""
            manualAddress = ""
            try await connect(to: connection)
            await client.sendLog(
                connection: connection,
                level: .success,
                category: "pairing",
                message: "iPhone paired with Mac",
                metadata: ["deviceName": UIDevice.current.name]
            )
            _ = await notificationCenter.requestAuthorizationIfNeeded()
        }
    }

    func pairManualAddress() async {
        guard let endpoint = manualEndpoint else {
            errorMessage = "请输入有效的 Mac 地址，例如 192.168.1.10:41731。"
            return
        }
        await pair(endpoint: endpoint)
    }

    func pair(invite: AgentPairingInvite) async {
        pairingCode = invite.pairingCode
        manualAddress = invite.baseURL.absoluteString
        await pair(
            endpoint: CompanionEndpoint(
                id: invite.baseURL.absoluteString,
                name: invite.serverName,
                baseURL: invite.baseURL
            )
        )
    }

    func refresh() async {
        guard let connection else { return }

        cancelReconnect()
        isWorking = true
        errorMessage = nil
        connectionState = .connecting
        defer { isWorking = false }

        do {
            try await connect(to: connection)
        } catch {
            handleConnectionError(error, connection: connection)
        }
    }

    func resume() async {
        appIsActive = true
        await refresh()
    }

    func setAppActive(_ isActive: Bool) {
        appIsActive = isActive
        guard !isActive else { return }
        cancelReconnect()
        if connectionState == .reconnecting {
            connectionState = .offline
        }
    }

    func startCodexTask(cwd: String, prompt: String, model: String? = nil) async -> Bool {
        guard let connection else { return false }
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPrompt.isEmpty else {
            errorMessage = "请输入要执行的任务。"
            return false
        }

        var didStart = false
        await perform {
            let session = try await client.startCodexSession(
                connection: connection,
                cwd: cwd,
                prompt: trimmedPrompt,
                model: model
            )
            upsert(session)
            await client.sendLog(
                connection: connection,
                level: .success,
                category: "session",
                message: "Started Codex task from iPhone",
                metadata: ["sessionID": session.id, "cwd": cwd]
            )
            didStart = true
        }
        return didStart
    }

    func sendMessage(sessionID: String, text: String) async -> Bool {
        guard let connection else { return false }
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else {
            errorMessage = "Enter a message."
            return false
        }

        var didSend = false
        await perform(sessionID: sessionID) {
            logger.info("Continue session tapped session=\(sessionID, privacy: .public) textLength=\(trimmedText.count, privacy: .public)")
            let session = try await client.sendMessage(
                connection: connection,
                sessionID: sessionID,
                text: trimmedText
            )
            upsert(session)
            logger.info("Continue session succeeded session=\(sessionID, privacy: .public)")
            await client.sendLog(
                connection: connection,
                level: .success,
                category: "session",
                message: "Sent message from iPhone",
                metadata: ["sessionID": sessionID]
            )
            didSend = true
        }
        return didSend
    }

    func approve(sessionID: String, forSession: Bool) async -> Bool {
        guard let connection else { return false }

        if forSession {
            do {
                try await biometricAuthorizer.authorize(reason: "Confirm session-wide approval for this Mac task.")
            } catch {
                errorMessage = error.localizedDescription
                return false
            }
        }

        var didApprove = false
        await perform(sessionID: sessionID) {
            let session = try await client.approve(
                connection: connection,
                sessionID: sessionID,
                forSession: forSession
            )
            upsert(session)
            await client.sendLog(
                connection: connection,
                level: .info,
                category: "approval",
                message: forSession ? "Approved session from iPhone" : "Approved once from iPhone",
                metadata: ["sessionID": sessionID]
            )
            didApprove = true
        }
        return didApprove
    }

    func deny(sessionID: String) async -> Bool {
        guard let connection else { return false }
        var didDeny = false
        await perform(sessionID: sessionID) {
            let session = try await client.deny(
                connection: connection,
                sessionID: sessionID
            )
            upsert(session)
            await client.sendLog(
                connection: connection,
                level: .warning,
                category: "approval",
                message: "Denied request from iPhone",
                metadata: ["sessionID": sessionID]
            )
            didDeny = true
        }
        return didDeny
    }

    func answer(sessionID: String, answers: [String: [String]]) async -> Bool {
        guard let connection else { return false }
        guard answers.values.contains(where: { !$0.isEmpty }) else {
            errorMessage = "Enter an answer."
            return false
        }

        var didAnswer = false
        await perform(sessionID: sessionID) {
            let session = try await client.answer(
                connection: connection,
                sessionID: sessionID,
                answers: answers
            )
            upsert(session)
            await client.sendLog(
                connection: connection,
                level: .info,
                category: "session",
                message: "Answered prompt from iPhone",
                metadata: ["sessionID": sessionID]
            )
            didAnswer = true
        }
        return didAnswer
    }

    func runGitWorkspaceAction(
        cwd: String,
        action: AgentGitWorkspaceAction,
        confirm: Bool = false,
        message: String? = nil,
        branchName: String? = nil,
        remoteName: String? = nil
    ) async -> Bool {
        guard let connection else { return false }

        var didRun = false
        await perform {
            let result = try await client.runGitWorkspaceAction(
                connection: connection,
                request: AgentGitWorkspaceRequest(
                    cwd: cwd,
                    action: action,
                    message: message,
                    branchName: branchName,
                    remoteName: remoteName,
                    confirm: confirm
                )
            )
            gitResultText = result.outputText.isEmpty ? result.decision.auditSummary : result.outputText
            didRun = true
            await client.sendLog(
                connection: connection,
                level: .success,
                category: "git",
                message: "Ran git workspace action from iPhone",
                metadata: ["action": action.rawValue, "cwd": cwd]
            )
        }
        return didRun
    }

    @discardableResult
    func loadRecentConversation(sessionID: String) async -> Bool {
        guard let connection else { return false }
        guard !loadingRecentConversationIDs.contains(sessionID) else { return false }
        loadingRecentConversationIDs.insert(sessionID)
        defer { loadingRecentConversationIDs.remove(sessionID) }

        do {
            let response = try await client.conversation(
                connection: connection,
                sessionID: sessionID,
                limit: conversationPageLimit
            )
            let hadConversation = !(conversations[sessionID]?.isEmpty ?? true)
            mergeConversationItems(response.conversation, sessionID: sessionID)
            if !hadConversation || conversationHasMore[sessionID] == nil {
                conversationHasMore[sessionID] = response.hasMore
            }
            sessionErrorMessages.removeValue(forKey: sessionID)
            markConnected()
            return true
        } catch {
            guard !Self.isCancellation(error) else { return false }
            sessionErrorMessages[sessionID] = Self.userFacingErrorMessage(error)
            return false
        }
    }

    func loadEarlierConversation(sessionID: String) async {
        guard let connection else { return }
        guard !loadingEarlierConversationIDs.contains(sessionID) else { return }

        if conversations[sessionID]?.first?.id == nil {
            guard await loadRecentConversation(sessionID: sessionID) else { return }
        }

        guard conversationCanLoadEarlier(for: sessionID) else { return }
        guard let cursor = conversations[sessionID]?.first?.id else { return }

        loadingEarlierConversationIDs.insert(sessionID)
        defer { loadingEarlierConversationIDs.remove(sessionID) }

        do {
            let response = try await client.conversation(
                connection: connection,
                sessionID: sessionID,
                before: cursor,
                limit: conversationPageLimit
            )
            mergeConversationItems(response.conversation, sessionID: sessionID)
            conversationHasMore[sessionID] = response.hasMore
            sessionErrorMessages.removeValue(forKey: sessionID)
            markConnected()
        } catch {
            guard !Self.isCancellation(error) else { return }
            sessionErrorMessages[sessionID] = Self.userFacingErrorMessage(error)
        }
    }

    func clearConversationCache(sessionID: String) {
        conversations.removeValue(forKey: sessionID)
        conversationHasMore.removeValue(forKey: sessionID)
        sessionErrorMessages.removeValue(forKey: sessionID)
        loadingRecentConversationIDs.remove(sessionID)
        loadingEarlierConversationIDs.remove(sessionID)
    }

    func clearAllConversationCache() {
        conversations = [:]
        conversationHasMore = [:]
        sessionErrorMessages = [:]
        loadingRecentConversationIDs = []
        loadingEarlierConversationIDs = []
    }

    func activateConnection(deviceID: UUID) async {
        guard connection?.deviceID != deviceID else { return }
        guard let selectedConnection = credentialStore.setActive(deviceID: deviceID) else { return }
        savedConnections = credentialStore.loadConnections()

        await perform {
            try await connect(to: selectedConnection)
        }
    }

    func removeCurrentConnection() async {
        guard let deviceID = connection?.deviceID else { return }
        await removeConnection(deviceID: deviceID)
    }

    func removeConnection(deviceID: UUID) async {
        let removesActiveConnection = connection?.deviceID == deviceID
        let nextConnection = credentialStore.remove(deviceID: deviceID)
        savedConnections = credentialStore.loadConnections()

        guard removesActiveConnection else { return }

        stopConnectionRuntime()
        clearConnectionScopedState()

        guard let nextConnection else {
            connection = nil
            connectionState = .disconnected
            errorMessage = nil
            return
        }

        await perform {
            try await connect(to: nextConnection)
        }
    }

    private func clearConnectionScopedState() {
        connection = nil
        sessions = []
        archivedSessionIDs = []
        clearAllConversationCache()
        workspaces = []
        sessionNotificationKeys = []
        lastDisconnectReason = nil
        nextReconnectAt = nil
    }

    private var manualEndpoint: CompanionEndpoint? {
        let trimmed = manualAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let candidate = trimmed.contains("://") ? trimmed : "http://\(trimmed)"
        guard var components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty else {
            return nil
        }

        if components.port == nil {
            components.port = 41731
        }
        components.path = ""
        components.query = nil
        components.fragment = nil

        guard let url = components.url else { return nil }
        return CompanionEndpoint(id: url.absoluteString, name: host, baseURL: url)
    }

    private func perform(sessionID: String? = nil, _ operation: () async throws -> Void) async {
        isWorking = true
        if let sessionID {
            sessionErrorMessages.removeValue(forKey: sessionID)
        } else {
            errorMessage = nil
        }
        defer { isWorking = false }

        do {
            try await operation()
        } catch {
            guard !Self.isCancellation(error) else { return }
            let userMessage = Self.userFacingErrorMessage(error)
            if let connection, shouldReconnect(after: error) {
                handleConnectionError(error, connection: connection)
            } else if connection == nil {
                connectionState = .disconnected
            } else if connectionState == .connecting {
                connectionState = .offline
            }
            logger.error("Companion operation failed: \(error.localizedDescription, privacy: .public)")
            if let connection {
                await client.sendLog(
                    connection: connection,
                    level: .error,
                    category: "operation",
                    message: "iPhone operation failed",
                    detail: error.localizedDescription
                )
            }
            if let sessionID {
                sessionErrorMessages[sessionID] = userMessage
            } else {
                errorMessage = userMessage
            }
        }
    }

    private func reload(connection: CompanionConnection) async throws {
        let loadedSessions = try await client.sessions(connection: connection)
        let loadedWorkspaces = try await client.workspaces(connection: connection)
        replaceSessions(loadedSessions)
        workspaces = loadedWorkspaces
    }

    private func connect(to connection: CompanionConnection) async throws {
        let isSameConnection = self.connection?.deviceID == connection.deviceID
        stopConnectionRuntime()
        if !isSameConnection {
            clearConnectionScopedState()
        }
        self.connection = connection
        connectionState = .connecting
        try await reload(connection: connection)
        startEventStream(connection: connection, force: true)
        markConnected()
        if appIsActive {
            _ = await notificationCenter.requestAuthorizationIfNeeded()
        }
        await client.sendLog(
            connection: connection,
            level: .success,
            category: "connection",
            message: "iPhone connected to Mac",
            metadata: ["serverName": connection.serverName]
        )
    }

    private func stopConnectionRuntime() {
        cancelReconnect()
        eventStream?.cancel()
        eventStream = nil
        eventStreamConnectionID = nil
        eventStreamStartedAt = nil
    }

    private func startEventStream(connection: CompanionConnection, force: Bool = false) {
        guard force || eventStreamConnectionID != connection.deviceID else { return }
        eventStream?.cancel()
        let stream = MobileEventStream(connection: connection)
        eventStream = stream
        eventStreamConnectionID = connection.deviceID
        eventStreamStartedAt = Date()
        stream.start(
            onEvent: { [weak self] event in
                self?.apply(event)
            },
            onDisconnect: { [weak self] reason in
                self?.handleEventStreamDisconnect(connectionID: connection.deviceID, reason: reason)
            }
        )
    }

    private func apply(_ event: CompanionGatewayEvent) {
        markConnected(clearError: false)
        if let archivedSessionIDs = event.archivedSessionIDs {
            removeArchivedSessions(Set(archivedSessionIDs))
        }
        if let sessions = event.sessions {
            replaceSessions(sessions, clearError: false)
        }
        if let workspaces = event.workspaces {
            self.workspaces = workspaces
        }
        if let session = event.session {
            upsert(session, clearError: false)
        }
    }

    private func upsert(_ session: CompanionSession, clearError: Bool = true) {
        markConnected(clearError: clearError)
        guard !archivedSessionIDs.contains(session.id) else {
            removeArchivedSessions([session.id])
            return
        }
        let previous = sessions.first { $0.id == session.id }
        sessions.removeAll { $0.id == session.id }
        sessions.append(session)
        sessions.sort { $0.lastActivity > $1.lastActivity }
        mergeConversationIfObserved(from: session)
        notifyIfNeeded(for: session, previous: previous)
    }

    private func replaceSessions(_ sessions: [CompanionSession], clearError: Bool = true) {
        markConnected(clearError: clearError)
        let previousSessions = Dictionary(uniqueKeysWithValues: self.sessions.map { ($0.id, $0) })
        let visibleSessions = sessions.filter { !archivedSessionIDs.contains($0.id) }
        self.sessions = visibleSessions.sorted { $0.lastActivity > $1.lastActivity }
        let sessionIDs = Set(visibleSessions.map(\.id))
        conversations = conversations.filter { sessionIDs.contains($0.key) }
        conversationHasMore = conversationHasMore.filter { sessionIDs.contains($0.key) }
        sessionErrorMessages = sessionErrorMessages.filter { sessionIDs.contains($0.key) }
        loadingRecentConversationIDs = loadingRecentConversationIDs.filter { sessionIDs.contains($0) }
        loadingEarlierConversationIDs = loadingEarlierConversationIDs.filter { sessionIDs.contains($0) }
        for session in visibleSessions {
            mergeConversationIfObserved(from: session)
        }
        self.sessions.forEach { session in
            notifyIfNeeded(for: session, previous: previousSessions[session.id])
        }
    }

    private func removeArchivedSessions(_ sessionIDs: Set<String>) {
        guard !sessionIDs.isEmpty else { return }
        archivedSessionIDs.formUnion(sessionIDs)
        sessions.removeAll { sessionIDs.contains($0.id) }
        conversations = conversations.filter { !sessionIDs.contains($0.key) }
        conversationHasMore = conversationHasMore.filter { !sessionIDs.contains($0.key) }
        sessionErrorMessages = sessionErrorMessages.filter { !sessionIDs.contains($0.key) }
        loadingRecentConversationIDs = loadingRecentConversationIDs.filter { !sessionIDs.contains($0) }
        loadingEarlierConversationIDs = loadingEarlierConversationIDs.filter { !sessionIDs.contains($0) }
        sessionNotificationKeys = sessionNotificationKeys.filter { key in
            !sessionIDs.contains { sessionID in key.hasPrefix("\(sessionID)-") }
        }
    }

    private func mergeConversationIfObserved(from session: CompanionSession) {
        guard conversations[session.id] != nil || conversationHasMore[session.id] != nil else { return }
        guard !session.conversation.isEmpty else { return }
        mergeConversationItems(session.conversation, sessionID: session.id)
    }

    private func mergeConversationItems(_ items: [CompanionConversationItem], sessionID: String) {
        guard !items.isEmpty else { return }

        var itemsByID: [String: CompanionConversationItem] = [:]
        for item in conversations[sessionID] ?? [] {
            itemsByID[item.id] = item
        }
        for item in items {
            itemsByID[item.id] = item
        }
        conversations[sessionID] = itemsByID.values.sorted { lhs, rhs in
            if lhs.timestamp == rhs.timestamp {
                return lhs.id < rhs.id
            }
            return lhs.timestamp < rhs.timestamp
        }
    }

    private func markConnected(clearError: Bool = true) {
        reconnectAttempt = 0
        connectionState = .connected
        lastDisconnectReason = nil
        nextReconnectAt = nil
        if clearError {
            errorMessage = nil
        }
    }

    private func handleEventStreamDisconnect(connectionID: UUID, reason: String?) {
        guard let connection, connection.deviceID == connectionID else { return }
        let uptime = eventStreamStartedAt.map { Date().timeIntervalSince($0) }
        eventStream = nil
        eventStreamConnectionID = nil
        eventStreamStartedAt = nil
        connectionState = .offline
        lastDisconnectReason = reason

        var metadata: [String: String] = [:]
        if let uptime {
            metadata["uptimeSeconds"] = String(format: "%.2f", uptime)
        }

        Task {
            await client.sendLog(
                connection: connection,
                level: .warning,
                category: "connection",
                message: "iPhone event stream disconnected",
                detail: reason,
                metadata: metadata
            )
        }
        scheduleReconnect(connection: connection)
    }

    private func scheduleReconnect(connection: CompanionConnection) {
        guard reconnectTask == nil else { return }
        guard appIsActive else {
            nextReconnectAt = nil
            return
        }
        reconnectAttempt += 1
        connectionState = .reconnecting

        let baseDelay = min(30.0, Double(1 << min(reconnectAttempt, 5)))
        let jitter = min(3.0, baseDelay * 0.15)
        let delay = baseDelay + Double.random(in: 0...jitter)
        nextReconnectAt = Date().addingTimeInterval(delay)
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self?.reconnect(connectionID: connection.deviceID)
        }
    }

    private func reconnect(connectionID: UUID) async {
        reconnectTask = nil
        nextReconnectAt = nil
        guard let connection, connection.deviceID == connectionID else { return }

        do {
            try await reload(connection: connection)
            startEventStream(connection: connection, force: true)
            markConnected()
            await client.sendLog(
                connection: connection,
                level: .success,
                category: "connection",
                message: "iPhone reconnected to Mac"
            )
        } catch {
            handleConnectionError(error, connection: connection)
        }
    }

    private func handleConnectionError(_ error: Error, connection: CompanionConnection) {
        guard !Self.isCancellation(error) else { return }
        let userMessage = Self.userFacingErrorMessage(error)
        errorMessage = userMessage
        connectionState = .offline
        lastDisconnectReason = userMessage
        Task {
            await client.sendLog(
                connection: connection,
                level: .error,
                category: "connection",
                message: "iPhone connection error",
                detail: error.localizedDescription
            )
        }

        guard shouldReconnect(after: error) else {
            return
        }

        scheduleReconnect(connection: connection)
    }

    private func shouldReconnect(after error: Error) -> Bool {
        guard !Self.isCancellation(error) else { return false }
        if let gatewayError = error as? MobileGatewayClientError {
            switch gatewayError {
            case .cancelled:
                return false
            case .transport:
                return true
            case .requestFailed(let statusCode, _):
                return statusCode == -1 || statusCode >= 500
            case .invalidURL:
                return false
            }
        }

        return error is URLError
    }

    private static func userFacingErrorMessage(_ error: Error) -> String {
        userFacingErrorMessage(error.localizedDescription)
    }

    private static func userFacingErrorMessage(_ message: String) -> String {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.lowercased()
        if trimmed.contains("信息太长") || normalized.contains("message too long") {
            return "消息太长，请缩短后再发送。"
        }
        return trimmed.isEmpty ? "操作失败。" : trimmed
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError {
            return true
        }

        if let urlError = error as? URLError {
            return urlError.code == .cancelled
        }

        if let gatewayError = error as? MobileGatewayClientError {
            switch gatewayError {
            case .cancelled:
                return true
            case .transport(let detail):
                let normalizedDetail = detail
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                return normalizedDetail == "cancelled"
                    || normalizedDetail == "canceled"
                    || normalizedDetail.contains("cancelled")
                    || normalizedDetail.contains("canceled")
            case .invalidURL, .requestFailed:
                return false
            }
        }

        let nsError = error as NSError
        return nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled
    }

    private func cancelReconnect() {
        reconnectTask?.cancel()
        reconnectTask = nil
        reconnectAttempt = 0
        nextReconnectAt = nil
    }

    private func notifyIfNeeded(for session: CompanionSession, previous: CompanionSession?) {
        guard let notification = pendingNotification(for: session, previous: previous),
              shouldPresentNotification(kind: notification.kind, previous: previous) else { return }
        let key = "\(session.id)-\(notification.kind.identifier)-\(notification.marker)"
        guard sessionNotificationKeys.insert(key).inserted else { return }

        Task { [notificationCenter] in
            await notificationCenter.notify(notification.kind, for: session, marker: notification.marker)
        }
    }

    private func shouldPresentNotification(
        kind: CompanionSessionNotificationKind,
        previous: CompanionSession?
    ) -> Bool {
        if !appIsActive {
            return true
        }
        return kind == .completed && previous != nil
    }

    private func pendingNotification(
        for session: CompanionSession,
        previous: CompanionSession?
    ) -> (kind: CompanionSessionNotificationKind, marker: String)? {
        if let marker = failureMarker(for: session),
           failureMarker(for: previous) != marker {
            return (.failed, marker)
        }

        if let marker = attentionMarker(for: session),
           attentionMarker(for: previous) != marker {
            return (.approvalRequired, marker)
        }

        if let marker = completionMarker(for: session),
           completionMarker(for: previous) == nil {
            return (.completed, marker)
        }

        return nil
    }

    private func attentionMarker(for session: CompanionSession?) -> String? {
        guard let session, session.needsApprovalResponse || session.needsQuestionResponse else { return nil }
        let marker = session.intervention?.id
            ?? session.activePermission?.toolUseId
            ?? session.phase.value
        return marker
    }

    private func completionMarker(for session: CompanionSession?) -> String? {
        guard let session else { return nil }
        guard failureMarker(for: session) == nil else { return nil }

        if session.hasCompletedAssistantReply == true {
            return "reply-\(session.lastActivity.timeIntervalSince1970)"
        }
        if session.phase == .ended, !session.needsAttention {
            return "ended-\(session.lastActivity.timeIntervalSince1970)"
        }
        return nil
    }

    private func failureMarker(for session: CompanionSession?) -> String? {
        guard let session else { return nil }
        if let marker = session.failureMarker, !marker.isEmpty {
            return marker
        }
        guard let message = session.failureMessage, !message.isEmpty else { return nil }
        return message
    }
}
#endif
