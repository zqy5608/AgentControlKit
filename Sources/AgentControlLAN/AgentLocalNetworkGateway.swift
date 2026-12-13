import AgentControlCore
import AgentControlGitSafety
import CryptoKit
import Foundation
import Network

public struct AgentLocalNetworkGatewayStatus: Equatable, Sendable {
    public let isRunning: Bool
    public let port: UInt16
    public let message: String

    public init(isRunning: Bool, port: UInt16, message: String) {
        self.isRunning = isRunning
        self.port = port
        self.message = message
    }

    public static func stopped(port: UInt16) -> AgentLocalNetworkGatewayStatus {
        AgentLocalNetworkGatewayStatus(isRunning: false, port: port, message: "Stopped")
    }
}

@MainActor
public final class AgentLocalNetworkGateway {
    public nonisolated static let defaultPort: UInt16 = 41731
    public nonisolated static let bonjourType = "_agentcontrol._tcp"

    public private(set) var status: AgentLocalNetworkGatewayStatus
    public var clientLogHandler: (@MainActor (AgentClientLogRequest, AgentPairedDeviceRecord) -> Void)?

    private let backend: AgentControlBackend
    private let gitWorkspaceService: (any AgentGitWorkspaceServicing)?
    private let pairingStore: AgentPairingStore
    private let queue = DispatchQueue(label: "agent-control.local-network", qos: .userInitiated)
    private let port: UInt16
    private let bonjourType: String
    private var listener: NWListener?
    private var webSocketClients: [UUID: AgentWebSocketClient] = [:]

    public init(
        port: UInt16 = AgentLocalNetworkGateway.defaultPort,
        bonjourType: String = AgentLocalNetworkGateway.bonjourType,
        backend: AgentControlBackend,
        gitWorkspaceService: (any AgentGitWorkspaceServicing)? = nil,
        pairingStore: AgentPairingStore = AgentPairingStore()
    ) {
        self.port = port
        self.bonjourType = bonjourType
        self.backend = backend
        self.gitWorkspaceService = gitWorkspaceService
        self.pairingStore = pairingStore
        self.status = .stopped(port: port)
    }

    public var displayURL: String {
        advertisedBaseURL
    }

    private var advertisedBaseURL: String {
        let host = AgentNetworkAddressing.preferredHost(fallbacks: Self.currentHostNameCandidates())
        return AgentNetworkAddressing.baseURLString(host: host, port: port)
    }

    public func start() throws {
        guard listener == nil else { return }
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            status = AgentLocalNetworkGatewayStatus(isRunning: false, port: port, message: "Invalid port")
            return
        }

        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.includePeerToPeer = true
        let listener = try NWListener(using: parameters, on: nwPort)
        let baseURL = advertisedBaseURL
        listener.service = NWListener.Service(
            name: Self.currentServerName(),
            type: bonjourType,
            domain: nil,
            txtRecord: AgentBonjourTXTRecord.make(baseURL: baseURL)
        )
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor [weak self] in
                guard let self else {
                    connection.cancel()
                    return
                }
                AgentHTTPConnection(connection: connection, server: self).start()
            }
        }
        listener.stateUpdateHandler = { [weak self] state in
            Task { @MainActor [weak self] in
                self?.handleListenerState(state)
            }
        }

        self.listener = listener
        listener.start(queue: queue)
        status = AgentLocalNetworkGatewayStatus(isRunning: true, port: port, message: "Running")
    }

    public func stop() {
        for client in webSocketClients.values {
            client.cancel()
        }
        webSocketClients.removeAll()

        listener?.cancel()
        listener = nil
        status = .stopped(port: port)
    }

    public func broadcastSessions(_ sessions: [AgentSession]) async {
        guard !webSocketClients.isEmpty else { return }
        let archivedSessionIDs = await archivedSessionIDsForClients()
        let workspaces = try? await backend.listWorkspaces()
        let event = AgentGatewayEvent(
            type: "session.updated",
            sessions: transportSessions(sessions, archivedSessionIDs: archivedSessionIDs),
            workspaces: workspaces,
            archivedSessionIDs: Array(archivedSessionIDs).sorted()
        )
        for client in webSocketClients.values {
            client.send(event: event)
        }
    }

    func handle(_ request: AgentHTTPRequest, connection: NWConnection) async {
        if request.matches("POST", "/v1/pair") {
            await sendPairingResponse(for: request, on: connection)
            return
        }

        guard let authorizedDevice = await pairingStore.authorizedDevice(headers: request.headers) else {
            send(.unauthorized(), on: connection)
            return
        }

        if request.matches("GET", "/v1/sessions") {
            await sendSessions(on: connection)
            return
        }

        if request.matches("GET", "/v1/workspaces") {
            await sendWorkspaces(on: connection)
            return
        }

        if request.matches("POST", "/v1/client/logs") {
            receiveClientLog(request: request, device: authorizedDevice, on: connection)
            return
        }

        if request.matches("POST", "/v1/workspace/git") {
            await runGitWorkspaceAction(request: request, device: authorizedDevice, on: connection)
            return
        }

        if request.matches("POST", "/v1/agent/sessions") || request.matches("POST", "/v1/codex/sessions") {
            await startSession(request: request, device: authorizedDevice, on: connection)
            return
        }

        if request.hasMethod("POST"),
           let sessionID = request.sessionIDFromPath(prefix: "/v1/sessions/", suffix: "/messages") {
            await sendSessionMessage(sessionID: sessionID, request: request, device: authorizedDevice, on: connection)
            return
        }

        if request.hasMethod("POST"),
           let sessionID = request.sessionIDFromPath(prefix: "/v1/sessions/", suffix: "/approve") {
            await sendSessionCommand(
                sessionID: sessionID,
                request: request,
                device: authorizedDevice,
                action: "session.approve",
                on: connection,
                using: backend.approve(sessionID:request:)
            )
            return
        }

        if request.hasMethod("POST"),
           let sessionID = request.sessionIDFromPath(prefix: "/v1/sessions/", suffix: "/deny") {
            await sendSessionCommand(
                sessionID: sessionID,
                request: request,
                device: authorizedDevice,
                action: "session.deny",
                on: connection,
                using: backend.deny(sessionID:request:)
            )
            return
        }

        if request.hasMethod("POST"),
           let sessionID = request.sessionIDFromPath(prefix: "/v1/sessions/", suffix: "/answer") {
            await sendSessionCommand(
                sessionID: sessionID,
                request: request,
                device: authorizedDevice,
                action: "session.answer",
                on: connection,
                using: backend.answer(sessionID:request:)
            )
            return
        }

        if request.hasMethod("GET"),
           let sessionID = request.sessionIDFromPath(prefix: "/v1/sessions/", suffix: "/conversation") {
            await sendSessionConversation(sessionID: sessionID, request: request, on: connection)
            return
        }

        if request.hasMethod("GET"), let sessionID = request.sessionIDFromPath(prefix: "/v1/sessions/") {
            await sendSession(sessionID: sessionID, on: connection)
            return
        }

        if request.matches("GET", "/v1/events") {
            await acceptWebSocket(request: request, connection: connection)
            return
        }

        send(.notFound(), on: connection)
    }

    private func handleListenerState(_ state: NWListener.State) {
        switch state {
        case .ready:
            status = AgentLocalNetworkGatewayStatus(isRunning: true, port: port, message: "Running")
        case .failed(let error):
            status = AgentLocalNetworkGatewayStatus(isRunning: false, port: port, message: error.localizedDescription)
            listener?.cancel()
            listener = nil
        case .cancelled:
            status = .stopped(port: port)
        default:
            break
        }
    }

    private func sendSessions(on connection: NWConnection) async {
        do {
            let sessions = try await backend.listSessions()
            let archivedSessionIDs = await archivedSessionIDsForClients()
            send(
                json: AgentSessionListResponse(
                    sessions: transportSessions(sessions, archivedSessionIDs: archivedSessionIDs),
                    archivedSessionIDs: Array(archivedSessionIDs).sorted()
                ),
                on: connection
            )
        } catch {
            send(.serverError(error.localizedDescription), on: connection)
        }
    }

    private func sendSession(sessionID: String, on connection: NWConnection) async {
        do {
            guard !(await isArchivedSessionID(sessionID)) else {
                send(.notFound(), on: connection)
                return
            }
            guard let session = try await backend.session(id: sessionID) else {
                send(.notFound(), on: connection)
                return
            }
            send(json: AgentSessionResponse(session: session.transportSummary), on: connection)
        } catch {
            send(.serverError(error.localizedDescription), on: connection)
        }
    }

    private func sendSessionConversation(sessionID: String, request: AgentHTTPRequest, on connection: NWConnection) async {
        do {
            guard !(await isArchivedSessionID(sessionID)) else {
                send(.notFound(), on: connection)
                return
            }
            let response = try await backend.conversation(
                sessionID: sessionID,
                before: request.queryValue("before"),
                limit: AgentConversationPaging.clampedLimit(request.queryValue("limit"))
            )
            send(json: response, on: connection)
        } catch let error as AgentControlError {
            send(error.response, on: connection)
        } catch {
            send(.serverError(error.localizedDescription), on: connection)
        }
    }

    private func sendWorkspaces(on connection: NWConnection) async {
        do {
            let workspaces = try await backend.listWorkspaces()
            send(json: AgentWorkspaceListResponse(workspaces: workspaces), on: connection)
        } catch {
            send(.serverError(error.localizedDescription), on: connection)
        }
    }

    private func receiveClientLog(
        request: AgentHTTPRequest,
        device: AgentPairedDeviceRecord,
        on connection: NWConnection
    ) {
        do {
            let logRequest = try JSONDecoder().decode(AgentClientLogRequest.self, from: request.body)
            clientLogHandler?(logRequest, device)
            send(json: AgentOKResponse(), on: connection)
        } catch {
            send(.badRequest("Invalid client log"), on: connection)
        }
    }

    private func runGitWorkspaceAction(request: AgentHTTPRequest, device: AgentPairedDeviceRecord, on connection: NWConnection) async {
        guard let gitWorkspaceService else {
            send(.notFound(), on: connection)
            return
        }

        do {
            let gitRequest = try JSONDecoder().decode(AgentGitWorkspaceRequest.self, from: request.body)
            let result = try await gitWorkspaceService.runGitWorkspaceAction(gitRequest)
            send(json: AgentGitWorkspaceResponse(result: result), on: connection)
        } catch let error as AgentGitWorkspaceError {
            send(error.response, on: connection)
        } catch {
            send(.serverError(error.localizedDescription), on: connection)
        }
    }

    private func startSession(request: AgentHTTPRequest, device: AgentPairedDeviceRecord, on connection: NWConnection) async {
        do {
            let decoder = JSONDecoder()
            let startRequest = try decoder.decode(AgentStartSessionRequest.self, from: request.body)
            let session = try await backend.startSession(startRequest)
            send(json: AgentSessionResponse(session: session.transportSummary), on: connection)
        } catch let error as AgentControlError {
            send(error.response, on: connection)
        } catch {
            send(.serverError(error.localizedDescription), on: connection)
        }
    }

    private func sendSessionMessage(
        sessionID: String,
        request: AgentHTTPRequest,
        device: AgentPairedDeviceRecord,
        on connection: NWConnection
    ) async {
        do {
            let messageRequest = try JSONDecoder().decode(AgentSessionMessageRequest.self, from: request.body)
            let session = try await backend.sendMessage(sessionID: sessionID, request: messageRequest)
            send(json: AgentSessionResponse(session: session.transportSummary), on: connection)
        } catch let error as AgentControlError {
            send(error.response, on: connection)
        } catch {
            send(.serverError(error.localizedDescription), on: connection)
        }
    }

    private func sendPairingResponse(for request: AgentHTTPRequest, on connection: NWConnection) async {
        do {
            let pairRequest = try JSONDecoder().decode(AgentPairRequest.self, from: request.body)
            let baseURL = pairingBaseURL()
            let serverName = Self.currentServerName()
            let response = try await pairingStore.pairDevice(
                pairRequest,
                baseURL: baseURL,
                serverName: serverName,
                bridge: AgentBridgeDescriptor.localMacBridge(
                    serverName: serverName,
                    baseURL: baseURL,
                    includesGitWorkspaceActions: gitWorkspaceService != nil,
                    includesTelegramSubscriptions: true
                )
            )
            send(json: response, on: connection)
        } catch let error as AgentPairingError {
            send(.badRequest(error.localizedDescription), on: connection)
        } catch {
            send(.badRequest("Invalid pairing request"), on: connection)
        }
    }

    private func pairingBaseURL() -> String {
        advertisedBaseURL
    }

    private func sendSessionCommand<Request: Decodable & Sendable>(
        sessionID: String,
        request: AgentHTTPRequest,
        device: AgentPairedDeviceRecord,
        action: String,
        on connection: NWConnection,
        using operation: (String, Request) async throws -> AgentSession
    ) async {
        do {
            let command = try JSONDecoder().decode(Request.self, from: request.body)
            let session = try await operation(sessionID, command)
            send(json: AgentSessionResponse(session: session.transportSummary), on: connection)
        } catch let error as AgentControlError {
            send(error.response, on: connection)
        } catch {
            send(.serverError(error.localizedDescription), on: connection)
        }
    }

    private func acceptWebSocket(request: AgentHTTPRequest, connection: NWConnection) async {
        guard request.isWebSocketUpgrade,
              let key = request.header("sec-websocket-key"),
              !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            send(.badRequest("Invalid WebSocket upgrade request"), on: connection)
            return
        }

        let clientID = UUID()
        let response = AgentHTTPResponse(
            statusCode: 101,
            reason: "Switching Protocols",
            headers: [
                "Upgrade": "websocket",
                "Connection": "Upgrade",
                "Sec-WebSocket-Accept": Self.webSocketAcceptValue(for: key),
            ],
            body: Data()
        )

        connection.send(content: response.encoded(), completion: .contentProcessed { [weak self] error in
            guard error == nil else {
                connection.cancel()
                return
            }

            Task { @MainActor [weak self] in
                guard let self else { return }
                let client = AgentWebSocketClient(id: clientID, connection: connection)
                self.webSocketClients[clientID] = client
                client.onDisconnect = { [weak self] id in
                    Task { @MainActor [weak self] in
                        self?.webSocketClients.removeValue(forKey: id)
                    }
                }
                await self.sendInitialSessionUpdate(to: client)
            }
        })
    }

    private func sendInitialSessionUpdate(to client: AgentWebSocketClient) async {
        guard let sessions = try? await backend.listSessions() else { return }
        let archivedSessionIDs = await archivedSessionIDsForClients()
        let workspaces = try? await backend.listWorkspaces()
        client.send(event: AgentGatewayEvent(
            type: "session.updated",
            sessions: transportSessions(sessions, archivedSessionIDs: archivedSessionIDs),
            workspaces: workspaces,
            archivedSessionIDs: Array(archivedSessionIDs).sorted()
        ))
    }

    private func send<T: Encodable>(json value: T, on connection: NWConnection) {
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(value)
            send(.json(data), on: connection)
        } catch {
            send(.serverError(error.localizedDescription), on: connection)
        }
    }

    private func send(_ response: AgentHTTPResponse, on connection: NWConnection) {
        connection.send(content: response.encoded(), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func sortedSessions(_ sessions: [AgentSession]) -> [AgentSession] {
        sessions.sorted { lhs, rhs in
            if lhs.lastActivity == rhs.lastActivity {
                return lhs.id < rhs.id
            }
            return lhs.lastActivity > rhs.lastActivity
        }
    }

    private func archivedSessionIDsForClients() async -> Set<String> {
        guard let provider = backend as? AgentArchivedSessionProviding else { return [] }
        return await provider.archivedSessionIDsForClients()
    }

    private func isArchivedSessionID(_ sessionID: String) async -> Bool {
        let archivedSessionIDs = await archivedSessionIDsForClients()
        return archivedSessionIDs.contains(sessionID)
            || archivedSessionIDs.contains(where: { $0.hasPrefix(sessionID) })
    }

    private func transportSessions(_ sessions: [AgentSession], archivedSessionIDs: Set<String> = []) -> [AgentSession] {
        sortedSessions(sessions)
            .filter { !archivedSessionIDs.contains($0.id) }
            .map(\.transportSummary)
    }

    private static func webSocketAcceptValue(for key: String) -> String {
        let magic = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
        let data = Data((key.trimmingCharacters(in: .whitespacesAndNewlines) + magic).utf8)
        let digest = Insecure.SHA1.hash(data: data)
        return Data(digest).base64EncodedString()
    }

    private static func currentHostNameCandidates() -> [String] {
        var candidates = [Foundation.ProcessInfo.processInfo.hostName]
#if os(macOS)
        candidates.append(contentsOf: [
            Host.current().name,
            Host.current().localizedName,
        ].compactMap { $0 })
#endif
        return candidates.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private static func currentServerName() -> String {
        currentHostNameCandidates()
            .compactMap(sanitizedServerName(_:))
            .first
            ?? "Agent Control"
    }

    private static func sanitizedServerName(_ rawName: String) -> String? {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let withoutLocalSuffix = trimmed.lowercased().hasSuffix(".local")
            ? String(trimmed.dropLast(".local".count))
            : trimmed
        return withoutLocalSuffix.isEmpty ? nil : withoutLocalSuffix
    }
}

private extension AgentControlError {
    var response: AgentHTTPResponse {
        switch self {
        case .badRequest(let message):
            return .badRequest(message)
        case .unauthorized:
            return .unauthorized()
        case .notFound:
            return .notFound()
        case .failed(let message):
            return .serverError(message)
        }
    }
}

private extension AgentGitWorkspaceError {
    var response: AgentHTTPResponse {
        switch self {
        case .workspaceMissing, .workspaceNotAllowed, .unsupportedAction, .confirmationRequired, .blockedByPolicy:
            return .badRequest(localizedDescription)
        case .commandFailed(let exitCode, let message):
            return .badRequest(message.isEmpty ? "Git command failed with exit code \(exitCode)." : message)
        case .launchFailed(let message):
            return .serverError(message)
        }
    }
}

private extension AgentHTTPRequest {
    func hasMethod(_ method: String) -> Bool {
        self.method == method
    }

    func matches(_ method: String, _ path: String) -> Bool {
        hasMethod(method) && self.path == path
    }
}
