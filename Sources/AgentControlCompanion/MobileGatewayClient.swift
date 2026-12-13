#if os(iOS)
import AgentControlCore
import AgentControlGitSafety
import AgentControlLAN
import Foundation
import os.log

struct MobileGatewayClient {
    private let client: AgentLocalNetworkClient
    private let logger = Logger(subsystem: "com.agentcontrolkit.companion", category: "MobileGateway")

    init(session: URLSession = .shared) {
        self.client = AgentLocalNetworkClient(session: session)
    }

    func pair(endpoint: CompanionEndpoint, deviceName: String, pairingCode: String) async throws -> CompanionConnection {
        try await client.pair(
            endpoint: endpoint,
            deviceName: deviceName,
            pairingCode: pairingCode
        )
    }

    func sessions(connection: CompanionConnection) async throws -> [CompanionSession] {
        try await client.sessions(connection: connection)
    }

    func workspaces(connection: CompanionConnection) async throws -> [CompanionWorkspace] {
        try await client.workspaces(connection: connection)
    }

    func sendLog(
        connection: CompanionConnection,
        level: AgentClientLogLevel,
        category: String,
        message: String,
        detail: String? = nil,
        metadata: [String: String] = [:]
    ) async {
        do {
            try await client.sendClientLog(
                connection: connection,
                level: level,
                source: "iPhone",
                category: category,
                message: message,
                detail: detail,
                metadata: metadata
            )
        } catch {
            logger.debug("Failed to send client log: \(error.localizedDescription, privacy: .public)")
        }
    }

    func conversation(
        connection: CompanionConnection,
        sessionID: String,
        before cursor: String? = nil,
        limit: Int = 12
    ) async throws -> CompanionConversationResponse {
        try await client.conversation(
            connection: connection,
            sessionID: sessionID,
            before: cursor,
            limit: limit
        )
    }

    func startCodexSession(
        connection: CompanionConnection,
        cwd: String,
        prompt: String,
        model: String? = nil
    ) async throws -> CompanionSession {
        try await client.startSession(
            connection: connection,
            cwd: cwd,
            prompt: prompt,
            provider: .codex,
            model: model
        )
    }

    func sendMessage(
        connection: CompanionConnection,
        sessionID: String,
        text: String,
        expectedTurnId: String? = nil
    ) async throws -> CompanionSession {
        logger.info(
            "Sending session message session=\(sessionID, privacy: .public) textLength=\(text.count, privacy: .public) expectedTurnProvided=\((expectedTurnId?.isEmpty == false), privacy: .public)"
        )
        return try await client.sendMessage(
            connection: connection,
            sessionID: sessionID,
            text: text,
            expectedTurnID: expectedTurnId
        )
    }

    func approve(
        connection: CompanionConnection,
        sessionID: String,
        forSession: Bool
    ) async throws -> CompanionSession {
        try await client.approve(
            connection: connection,
            sessionID: sessionID,
            forSession: forSession
        )
    }

    func deny(
        connection: CompanionConnection,
        sessionID: String,
        reason: String? = nil
    ) async throws -> CompanionSession {
        try await client.deny(
            connection: connection,
            sessionID: sessionID,
            reason: reason
        )
    }

    func answer(
        connection: CompanionConnection,
        sessionID: String,
        answers: [String: [String]]
    ) async throws -> CompanionSession {
        try await client.answer(
            connection: connection,
            sessionID: sessionID,
            answers: answers
        )
    }

    func runGitWorkspaceAction(
        connection: CompanionConnection,
        request: AgentGitWorkspaceRequest
    ) async throws -> AgentGitWorkspaceResult {
        try await client.runGitWorkspaceAction(connection: connection, request: request)
    }
}
#endif
