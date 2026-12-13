import AgentControlCore
import AgentControlGitSafety
import Foundation

public struct AgentLocalNetworkClient: Sendable {
    private let session: URLSession
    private let requestTimeout: TimeInterval

    public init(session: URLSession = .shared, requestTimeout: TimeInterval = 15) {
        self.session = session
        self.requestTimeout = requestTimeout
    }

    public func pair(endpoint: AgentEndpoint, deviceName: String, pairingCode: String) async throws -> AgentConnection {
        var request = URLRequest(url: endpoint.baseURL.appending(path: "v1/pair"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(AgentPairRequest(deviceName: deviceName, pairingCode: pairingCode))

        let response: AgentPairResponse = try await send(request)
        return AgentConnection(
            deviceID: response.deviceID,
            deviceName: response.deviceName,
            serverName: response.serverName,
            baseURL: Self.pairedBaseURL(from: response, fallback: endpoint.baseURL),
            token: response.token,
            bridge: response.bridge
        )
    }

    public func sessions(connection: AgentConnection) async throws -> [AgentSession] {
        var request = URLRequest(url: connection.baseURL.appending(path: "v1/sessions"))
        authorize(&request, connection: connection)
        let response: AgentSessionListResponse = try await send(request)
        let archivedSessionIDs = Set(response.archivedSessionIDs)
        return response.sessions.filter { !archivedSessionIDs.contains($0.id) }
    }

    public func workspaces(connection: AgentConnection) async throws -> [AgentWorkspace] {
        var request = URLRequest(url: connection.baseURL.appending(path: "v1/workspaces"))
        authorize(&request, connection: connection)
        let response: AgentWorkspaceListResponse = try await send(request)
        return response.workspaces
    }

    public func sendClientLog(
        connection: AgentConnection,
        level: AgentClientLogLevel,
        source: String,
        category: String,
        message: String,
        detail: String? = nil,
        metadata: [String: String] = [:]
    ) async throws {
        var request = URLRequest(url: connection.baseURL.appending(path: "v1/client/logs"))
        request.httpMethod = "POST"
        authorize(&request, connection: connection)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(AgentClientLogRequest(
            level: level,
            source: source,
            category: category,
            message: message,
            detail: detail,
            metadata: metadata
        ))
        let _: AgentOKResponse = try await send(request)
    }

    public func conversation(
        connection: AgentConnection,
        sessionID: String,
        before cursor: String? = nil,
        limit: Int = AgentConversationPaging.defaultPageLimit
    ) async throws -> AgentConversationResponse {
        let encodedSessionID = sessionID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? sessionID
        let conversationURL = connection.baseURL.appending(path: "v1/sessions/\(encodedSessionID)/conversation")
        guard var components = URLComponents(url: conversationURL, resolvingAgainstBaseURL: false) else {
            throw AgentLocalNetworkClientError.invalidURL
        }
        components.queryItems = [URLQueryItem(name: "limit", value: "\(limit)")]
        if let cursor, !cursor.isEmpty {
            components.queryItems?.append(URLQueryItem(name: "before", value: cursor))
        }
        guard let url = components.url else {
            throw AgentLocalNetworkClientError.invalidURL
        }

        var request = URLRequest(url: url)
        authorize(&request, connection: connection)
        return try await send(request)
    }

    public func startSession(
        connection: AgentConnection,
        cwd: String,
        prompt: String,
        provider: AgentProvider? = nil,
        model: String? = nil
    ) async throws -> AgentSession {
        var request = URLRequest(url: connection.baseURL.appending(path: "v1/agent/sessions"))
        request.httpMethod = "POST"
        authorize(&request, connection: connection)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(AgentStartSessionRequest(
            cwd: cwd,
            prompt: prompt,
            provider: provider,
            model: model
        ))

        let response: AgentSessionResponse = try await send(request)
        return response.session
    }

    public func sendMessage(
        connection: AgentConnection,
        sessionID: String,
        text: String,
        expectedTurnID: String? = nil,
        attachments: [AgentInputAttachment] = []
    ) async throws -> AgentSession {
        try await postSessionAction(
            connection: connection,
            sessionID: sessionID,
            action: "messages",
            body: AgentSessionMessageRequest(
                text: text,
                expectedTurnID: expectedTurnID,
                attachments: attachments
            )
        )
    }

    public func approve(connection: AgentConnection, sessionID: String, forSession: Bool) async throws -> AgentSession {
        try await postSessionAction(
            connection: connection,
            sessionID: sessionID,
            action: "approve",
            body: AgentApprovalRequest(scope: forSession ? "session" : "once")
        )
    }

    public func deny(connection: AgentConnection, sessionID: String, reason: String? = nil) async throws -> AgentSession {
        try await postSessionAction(
            connection: connection,
            sessionID: sessionID,
            action: "deny",
            body: AgentDenyRequest(reason: reason)
        )
    }

    public func answer(connection: AgentConnection, sessionID: String, answers: [String: [String]]) async throws -> AgentSession {
        try await postSessionAction(
            connection: connection,
            sessionID: sessionID,
            action: "answer",
            body: AgentAnswerRequest(answers: answers)
        )
    }

    public func runGitWorkspaceAction(
        connection: AgentConnection,
        request gitRequest: AgentGitWorkspaceRequest
    ) async throws -> AgentGitWorkspaceResult {
        var request = URLRequest(url: connection.baseURL.appending(path: "v1/workspace/git"))
        request.httpMethod = "POST"
        authorize(&request, connection: connection)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(gitRequest)

        let response: AgentGitWorkspaceResponse = try await send(request)
        return response.result
    }

    private func postSessionAction<T: Encodable>(
        connection: AgentConnection,
        sessionID: String,
        action: String,
        body: T
    ) async throws -> AgentSession {
        let encodedSessionID = sessionID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? sessionID
        var request = URLRequest(url: connection.baseURL.appending(path: "v1/sessions/\(encodedSessionID)/\(action)"))
        request.httpMethod = "POST"
        authorize(&request, connection: connection)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)

        let response: AgentSessionResponse = try await send(request)
        return response.session
    }

    private func send<T: Decodable>(_ request: URLRequest) async throws -> T {
        var request = request
        request.timeoutInterval = requestTimeout

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw AgentLocalNetworkClientError.cancelled
        } catch let error as URLError where error.code == .cancelled {
            throw AgentLocalNetworkClientError.cancelled
        } catch let error as URLError {
            throw AgentLocalNetworkClientError.transport(error.localizedDescription)
        } catch {
            throw AgentLocalNetworkClientError.transport(error.localizedDescription)
        }

        guard let httpResponse = response as? HTTPURLResponse,
              200..<300 ~= httpResponse.statusCode else {
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? -1
            let message = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw AgentLocalNetworkClientError.requestFailed(statusCode, message)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(T.self, from: data)
    }

    private func authorize(_ request: inout URLRequest, connection: AgentConnection) {
        request.setValue("Bearer \(connection.token)", forHTTPHeaderField: "Authorization")
    }

    static func pairedBaseURL(from response: AgentPairResponse, fallback: URL) -> URL {
        AgentNetworkAddressing.normalizedBaseURL(from: response.baseURL) ?? fallback
    }
}

public enum AgentLocalNetworkClientError: LocalizedError, Equatable, Sendable {
    case invalidURL
    case cancelled
    case transport(String)
    case requestFailed(Int, String?)

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid request URL."
        case .cancelled:
            return "Request cancelled."
        case .transport(let detail):
            return "Mac connection failed: \(detail)."
        case .requestFailed(let statusCode, let message):
            if let message, !message.isEmpty {
                return message
            }
            return statusCode == 401 ? "This device is not authorized." : "Request failed with HTTP \(statusCode)."
        }
    }
}
