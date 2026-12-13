import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct CodexAppServerRPCRequest: Codable, Equatable, Sendable {
    public let id: String
    public let method: String
    public let params: CodexAppServerJSONValue?

    private enum CodingKeys: String, CodingKey {
        case id
        case method
        case params
    }

    public init(
        id: String = UUID().uuidString,
        method: String,
        params: CodexAppServerJSONValue? = nil
    ) {
        self.id = id
        self.method = method
        self.params = params
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        method = try container.decode(String.self, forKey: .method)
        params = try container.decodeIfPresent(CodexAppServerJSONValue.self, forKey: .params)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(method, forKey: .method)
        try container.encode(params ?? .object([:]), forKey: .params)
    }
}

public struct CodexAppServerRPCResponse: Codable, Equatable, Sendable {
    public let id: String?
    public let result: CodexAppServerJSONValue?
    public let error: CodexAppServerRPCError?

    public init(
        id: String?,
        result: CodexAppServerJSONValue? = nil,
        error: CodexAppServerRPCError? = nil
    ) {
        self.id = id
        self.result = result
        self.error = error
    }
}

public struct CodexAppServerRPCNotification: Codable, Equatable, Sendable {
    public let method: String
    public let params: CodexAppServerJSONValue?

    public init(method: String, params: CodexAppServerJSONValue? = nil) {
        self.method = method
        self.params = params
    }
}

public struct CodexAppServerRPCError: Codable, Error, Equatable, Sendable {
    public let code: Int
    public let message: String
    public let data: CodexAppServerJSONValue?

    public init(code: Int, message: String, data: CodexAppServerJSONValue? = nil) {
        self.code = code
        self.message = message
        self.data = data
    }
}

public struct CodexAppServerAuthentication: Equatable, Sendable {
    public let bearerToken: String?

    public static let none = CodexAppServerAuthentication(bearerToken: nil)

    public init(bearerToken: String?) {
        let trimmed = bearerToken?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.bearerToken = trimmed?.isEmpty == false ? trimmed : nil
    }

    public var authorizationHeaderValue: String? {
        bearerToken.map { "Bearer \($0)" }
    }
}

public protocol CodexAppServerTransport: Sendable {
    func send(_ request: CodexAppServerRPCRequest) async throws -> CodexAppServerRPCResponse
}

public protocol CodexAppServerEventTransport: CodexAppServerTransport {
    var notifications: AsyncStream<CodexAppServerRPCNotification> { get }
}

public enum CodexAppServerTransportError: LocalizedError, Equatable, Sendable {
    case disconnected
    case unexpectedMessage
    case rpc(CodexAppServerRPCError)

    public var errorDescription: String? {
        switch self {
        case .disconnected:
            return "Codex app-server is not connected."
        case .unexpectedMessage:
            return "Codex app-server returned an unexpected message."
        case .rpc(let error):
            return error.message
        }
    }
}

public final class CodexAppServerWebSocketTransport: CodexAppServerEventTransport, CodexAppServerConnectionClosing, @unchecked Sendable {
    private let endpoint: URL
    private let authentication: CodexAppServerAuthentication
    private let connectionFactory: @Sendable (URLRequest) -> any CodexAppServerWebSocketConnection
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private let responseWaiter = CodexAppServerResponseWaiter()
    private let notificationContinuation: AsyncStream<CodexAppServerRPCNotification>.Continuation
    private let lock = NSLock()
    private var task: (any CodexAppServerWebSocketConnection)?
    private var receiveTask: Task<Void, Never>?
    private var initializedTask: ObjectIdentifier?
    private var initializationTask: Task<Void, Error>?

    private enum InitializationAction {
        case alreadyInitialized
        case awaitExisting(Task<Void, Error>)
        case start(Task<Void, Error>)
    }

    public let notifications: AsyncStream<CodexAppServerRPCNotification>

    public init(
        endpoint: URL,
        authentication: CodexAppServerAuthentication = .none,
        session: URLSession = .shared
    ) {
        self.endpoint = endpoint
        self.authentication = authentication
        self.connectionFactory = { request in
            URLSessionCodexAppServerWebSocketConnection(task: session.webSocketTask(with: request))
        }
        let notificationStream = Self.makeNotificationStream()
        self.notifications = notificationStream.stream
        self.notificationContinuation = notificationStream.continuation
    }

    init(
        endpoint: URL,
        authentication: CodexAppServerAuthentication = .none,
        connectionFactory: @escaping @Sendable (URLRequest) -> any CodexAppServerWebSocketConnection
    ) {
        let notificationStream = Self.makeNotificationStream()
        self.endpoint = endpoint
        self.authentication = authentication
        self.connectionFactory = connectionFactory
        self.notifications = notificationStream.stream
        self.notificationContinuation = notificationStream.continuation
    }

    public func send(_ request: CodexAppServerRPCRequest) async throws -> CodexAppServerRPCResponse {
        let task = try activeTask()
        if request.method != "initialize" {
            try await ensureInitialized(task)
        }

        return try await sendRequest(request, task: task)
    }

    private func sendRequest(
        _ request: CodexAppServerRPCRequest,
        task: any CodexAppServerWebSocketConnection
    ) async throws -> CodexAppServerRPCResponse {
        let payload = try encoder.encode(request)
        guard let text = String(data: payload, encoding: .utf8) else {
            throw CodexAppServerTransportError.unexpectedMessage
        }

        await responseWaiter.prepare(id: request.id)
        do {
            try await task.send(.string(text))
        } catch {
            clearTask(task)
            await responseWaiter.reject(id: request.id, error)
            throw error
        }
        let response = try await responseWaiter.wait(for: request.id)
        if let error = response.error {
            throw CodexAppServerTransportError.rpc(error)
        }
        return response
    }

    public func disconnect() {
        lock.lock()
        let currentTask = task
        let currentReceiveTask = receiveTask
        task = nil
        receiveTask = nil
        initializedTask = nil
        initializationTask = nil
        lock.unlock()
        currentReceiveTask?.cancel()
        currentTask?.close()
        Task {
            await responseWaiter.rejectAll(CodexAppServerTransportError.disconnected)
        }
        notificationContinuation.finish()
    }

    private func activeTask() throws -> any CodexAppServerWebSocketConnection {
        lock.lock()
        defer { lock.unlock() }
        if let task {
            return task
        }

        let nextTask = connectionFactory(Self.webSocketRequest(endpoint: endpoint, authentication: authentication))
        nextTask.resume()
        task = nextTask
        initializedTask = nil
        initializationTask = nil
        receiveTask = Task { [weak self, nextTask] in
            await self?.receiveLoop(task: nextTask)
        }
        return nextTask
    }

    private func ensureInitialized(_ task: any CodexAppServerWebSocketConnection) async throws {
        let taskID = ObjectIdentifier(task)
        switch initializationAction(for: task, taskID: taskID) {
        case .alreadyInitialized:
            return
        case .awaitExisting(let initializationTask):
            try await initializationTask.value
        case .start(let initializationTask):
            do {
                try await initializationTask.value
                finishInitialization(taskID: taskID, succeeded: true)
            } catch {
                finishInitialization(taskID: taskID, succeeded: false)
                throw error
            }
        }
    }

    private func initializationAction(
        for task: any CodexAppServerWebSocketConnection,
        taskID: ObjectIdentifier
    ) -> InitializationAction {
        lock.lock()
        defer { lock.unlock() }

        if initializedTask == taskID {
            return .alreadyInitialized
        }
        if let initializationTask {
            return .awaitExisting(initializationTask)
        }

        let initializationTask = Task { [weak self, task] in
            guard let self else {
                throw CodexAppServerTransportError.disconnected
            }
            try await self.performInitialization(on: task)
        }
        self.initializationTask = initializationTask
        return .start(initializationTask)
    }

    private func finishInitialization(taskID: ObjectIdentifier, succeeded: Bool) {
        lock.lock()
        defer { lock.unlock() }

        if succeeded, let currentTask = task, ObjectIdentifier(currentTask) == taskID {
            initializedTask = taskID
        }
        initializationTask = nil
    }

    private func performInitialization(on task: any CodexAppServerWebSocketConnection) async throws {
        _ = try await sendRequest(Self.initializeRequest(), task: task)
        let payload = try encoder.encode(CodexAppServerRPCNotification(method: "initialized"))
        guard let text = String(data: payload, encoding: .utf8) else {
            throw CodexAppServerTransportError.unexpectedMessage
        }
        try await task.send(.string(text))
    }

    private func receiveLoop(task: any CodexAppServerWebSocketConnection) async {
        do {
            while !Task.isCancelled {
                let message = try await task.receive()
                try await handle(message)
            }
        } catch {
            clearTask(task)
            await responseWaiter.rejectAll(error)
        }
    }

    private func handle(_ message: URLSessionWebSocketTask.Message) async throws {
        let data: Data
        switch message {
        case .data(let messageData):
            data = messageData
        case .string(let text):
            data = Data(text.utf8)
        @unknown default:
            throw CodexAppServerTransportError.unexpectedMessage
        }

        let decoded = try decoder.decode(CodexAppServerWireMessage.self, from: data)
        if let id = decoded.id {
            await responseWaiter.resolve(CodexAppServerRPCResponse(
                id: id,
                result: decoded.result,
                error: decoded.error
            ))
            return
        }
        if let method = decoded.method {
            notificationContinuation.yield(CodexAppServerRPCNotification(
                method: method,
                params: decoded.params
            ))
            return
        }
        throw CodexAppServerTransportError.unexpectedMessage
    }

    private func clearTask(_ completedTask: any CodexAppServerWebSocketConnection) {
        lock.lock()
        if let currentTask = task, ObjectIdentifier(currentTask) == ObjectIdentifier(completedTask) {
            task = nil
            receiveTask = nil
            initializedTask = nil
            initializationTask = nil
        }
        lock.unlock()
    }

    private static func makeNotificationStream() -> (
        stream: AsyncStream<CodexAppServerRPCNotification>,
        continuation: AsyncStream<CodexAppServerRPCNotification>.Continuation
    ) {
        var continuation: AsyncStream<CodexAppServerRPCNotification>.Continuation?
        let stream = AsyncStream<CodexAppServerRPCNotification> { streamContinuation in
            continuation = streamContinuation
        }
        return (stream, continuation!)
    }

    private static func webSocketRequest(
        endpoint: URL,
        authentication: CodexAppServerAuthentication
    ) -> URLRequest {
        var request = URLRequest(url: endpoint)
        if let authorization = authentication.authorizationHeaderValue {
            request.setValue(authorization, forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private static func initializeRequest() -> CodexAppServerRPCRequest {
        CodexAppServerRPCRequest(
            method: "initialize",
            params: .object([
                "clientInfo": .object([
                    "name": .string("AgentControlKit"),
                    "title": .string("Agent Control Kit"),
                    "version": .string("0.0.0"),
                ]),
                "capabilities": .object([
                    "experimentalApi": .bool(true),
                ]),
            ])
        )
    }
}

protocol CodexAppServerWebSocketConnection: AnyObject, Sendable {
    func resume()
    func send(_ message: URLSessionWebSocketTask.Message) async throws
    func receive() async throws -> URLSessionWebSocketTask.Message
    func close()
}

private final class URLSessionCodexAppServerWebSocketConnection: CodexAppServerWebSocketConnection, @unchecked Sendable {
    private let task: URLSessionWebSocketTask

    init(task: URLSessionWebSocketTask) {
        self.task = task
    }

    func resume() {
        task.resume()
    }

    func send(_ message: URLSessionWebSocketTask.Message) async throws {
        try await task.send(message)
    }

    func receive() async throws -> URLSessionWebSocketTask.Message {
        try await task.receive()
    }

    func close() {
        task.cancel(with: .goingAway, reason: nil)
    }
}

private actor CodexAppServerResponseWaiter {
    private enum Slot {
        case waiting(CheckedContinuation<CodexAppServerRPCResponse, Error>)
        case resolved(Result<CodexAppServerRPCResponse, Error>)
    }

    private var slots: [String: Slot] = [:]

    func prepare(id: String) {
        slots[id] = nil
    }

    func wait(for id: String) async throws -> CodexAppServerRPCResponse {
        if case .resolved(let result) = slots[id] {
            slots[id] = nil
            return try result.get()
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                slots[id] = .waiting(continuation)
            }
        } onCancel: {
            Task {
                await self.cancel(id: id)
            }
        }
    }

    func resolve(_ response: CodexAppServerRPCResponse) {
        guard let id = response.id else { return }
        complete(id: id, result: .success(response))
    }

    func reject(id: String, _ error: Error) {
        complete(id: id, result: .failure(error))
    }

    func rejectAll(_ error: Error) {
        let current = slots
        slots = [:]
        for slot in current.values {
            if case .waiting(let continuation) = slot {
                continuation.resume(throwing: error)
            }
        }
    }

    private func cancel(id: String) {
        slots[id] = nil
    }

    private func complete(id: String, result: Result<CodexAppServerRPCResponse, Error>) {
        switch slots[id] {
        case .waiting(let continuation):
            slots[id] = nil
            continuation.resume(with: result)
        default:
            slots[id] = .resolved(result)
        }
    }
}

private struct CodexAppServerWireMessage: Decodable {
    let id: String?
    let method: String?
    let params: CodexAppServerJSONValue?
    let result: CodexAppServerJSONValue?
    let error: CodexAppServerRPCError?
}
