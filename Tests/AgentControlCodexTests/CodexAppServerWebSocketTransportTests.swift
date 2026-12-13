@testable import AgentControlCodex
import Foundation
import XCTest

final class CodexAppServerWebSocketTransportTests: XCTestCase {
    func testRoutesNotificationMessagesWhileWaitingForResponse() async throws {
        let connection = FakeCodexWebSocketConnection { message, connection in
            if try await Self.handleHandshakeIfNeeded(message, connection: connection) {
                return
            }
            let requestID = try Self.requestID(from: message)
            await connection.pushString("""
            {"method":"turn/completed","params":{"threadId":"thread-1","text":"Done"}}
            """)
            await connection.pushString("""
            {"id":"\(requestID)","result":{"ok":true}}
            """)
        }
        let transport = CodexAppServerWebSocketTransport(
            endpoint: URL(string: "ws://127.0.0.1:1455")!,
            connectionFactory: { _ in connection }
        )
        let notificationTask = Task {
            var iterator = transport.notifications.makeAsyncIterator()
            return await iterator.next()
        }

        let response = try await transport.send(CodexAppServerRPCRequest(
            id: "request-1",
            method: "turn/start"
        ))

        let notification = await notificationTask.value
        XCTAssertEqual(response.id, "request-1")
        XCTAssertEqual(response.result?.objectValue?["ok"]?.boolValue, true)
        XCTAssertEqual(notification?.method, "turn/completed")
        XCTAssertEqual(notification?.params?.objectValue?["text"]?.stringValue, "Done")
    }

    func testNotificationStreamStaysOpenAfterTransientDisconnect() async throws {
        let firstConnection = FakeCodexWebSocketConnection { _, connection in
            await connection.fail(TestWebSocketError.disconnected)
        }
        let secondConnection = FakeCodexWebSocketConnection { message, connection in
            if try await Self.handleHandshakeIfNeeded(message, connection: connection) {
                return
            }
            let requestID = try Self.requestID(from: message)
            await connection.pushString("""
            {"method":"turn/started","params":{"threadId":"thread-2"}}
            """)
            await connection.pushString("""
            {"id":"\(requestID)","result":{"ok":true}}
            """)
        }
        let factory = FakeCodexWebSocketConnectionFactory([firstConnection, secondConnection])
        let transport = CodexAppServerWebSocketTransport(
            endpoint: URL(string: "ws://127.0.0.1:1455")!,
            connectionFactory: { request in factory.makeConnection(request) }
        )
        let notificationTask = Task {
            var iterator = transport.notifications.makeAsyncIterator()
            return await iterator.next()
        }

        do {
            _ = try await transport.send(CodexAppServerRPCRequest(id: "request-1", method: "thread/list"))
            XCTFail("Expected transient disconnect to fail the first request")
        } catch {
            // Expected; the next send should create a fresh connection while keeping notifications open.
        }

        let response = try await transport.send(CodexAppServerRPCRequest(id: "request-2", method: "thread/list"))
        let notification = await notificationTask.value

        XCTAssertEqual(response.id, "request-2")
        XCTAssertEqual(response.result?.objectValue?["ok"]?.boolValue, true)
        XCTAssertEqual(notification?.method, "turn/started")
        XCTAssertEqual(notification?.params?.objectValue?["threadId"]?.stringValue, "thread-2")
        XCTAssertEqual(factory.createdConnectionCount(), 2)
    }

    func testAddsBearerTokenToWebSocketRequest() async throws {
        let connection = FakeCodexWebSocketConnection { message, connection in
            if try await Self.handleHandshakeIfNeeded(message, connection: connection) {
                return
            }
            let requestID = try Self.requestID(from: message)
            await connection.pushString("""
            {"id":"\(requestID)","result":{"ok":true}}
            """)
        }
        let capturedRequest = CapturedWebSocketRequest()
        let transport = CodexAppServerWebSocketTransport(
            endpoint: URL(string: "ws://127.0.0.1:1455")!,
            authentication: CodexAppServerAuthentication(bearerToken: " secret-token "),
            connectionFactory: { request in
                capturedRequest.set(request)
                return connection
            }
        )

        _ = try await transport.send(CodexAppServerRPCRequest(id: "request-auth", method: "thread/list"))

        XCTAssertEqual(capturedRequest.value()?.value(forHTTPHeaderField: "Authorization"), "Bearer secret-token")
    }

    func testRequestsIncludeEmptyObjectParamsWhenAbsent() throws {
        let data = try JSONEncoder().encode(CodexAppServerRPCRequest(
            id: "request-empty-params",
            method: "thread/list"
        ))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        XCTAssertTrue(object.keys.contains("params"))
        XCTAssertEqual((object["params"] as? [String: Any])?.count, 0)
    }

    func testInitializedNotificationOmitsParamsWhenAbsent() throws {
        let data = try JSONEncoder().encode(CodexAppServerRPCNotification(method: "initialized"))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        XCTAssertFalse(object.keys.contains("params"))
    }

    func testInitializesConnectionBeforeSendingBusinessRequest() async throws {
        let connection = FakeCodexWebSocketConnection { message, connection in
            let envelope = try Self.envelope(from: message)
            switch envelope.method {
            case "initialize":
                await connection.pushString("""
                {"id":"\(envelope.id ?? "")","result":{"userAgent":"test"}}
                """)
            case "initialized":
                break
            case "thread/list":
                await connection.pushString("""
                {"id":"\(envelope.id ?? "")","result":{"ok":true}}
                """)
            default:
                throw TestWebSocketError.invalidMessage
            }
        }
        let transport = CodexAppServerWebSocketTransport(
            endpoint: URL(string: "ws://127.0.0.1:1455")!,
            connectionFactory: { _ in connection }
        )

        _ = try await transport.send(CodexAppServerRPCRequest(id: "request-list", method: "thread/list"))

        let sentMethods = try await connection.sentMethods()
        XCTAssertEqual(sentMethods, ["initialize", "initialized", "thread/list"])
    }

    private static func requestID(from message: URLSessionWebSocketTask.Message) throws -> String {
        guard let id = try envelope(from: message).id else {
            throw TestWebSocketError.invalidMessage
        }
        return id
    }

    private static func handleHandshakeIfNeeded(
        _ message: URLSessionWebSocketTask.Message,
        connection: FakeCodexWebSocketConnection
    ) async throws -> Bool {
        let envelope = try envelope(from: message)
        switch envelope.method {
        case "initialize":
            await connection.pushString("""
            {"id":"\(envelope.id ?? "")","result":{"userAgent":"test"}}
            """)
            return true
        case "initialized":
            return true
        default:
            return false
        }
    }

    fileprivate static func envelope(from message: URLSessionWebSocketTask.Message) throws -> RequestEnvelope {
        let data: Data
        switch message {
        case .string(let text):
            data = Data(text.utf8)
        case .data(let messageData):
            data = messageData
        @unknown default:
            throw TestWebSocketError.invalidMessage
        }
        return try JSONDecoder().decode(RequestEnvelope.self, from: data)
    }
}

private struct RequestEnvelope: Decodable {
    let id: String?
    let method: String?
}

private final class FakeCodexWebSocketConnection: CodexAppServerWebSocketConnection, @unchecked Sendable {
    typealias SendHandler = @Sendable (URLSessionWebSocketTask.Message, FakeCodexWebSocketConnection) async throws -> Void

    private let inbox = FakeCodexWebSocketInbox()
    private let sentStore = FakeCodexWebSocketSentStore()
    private let sendHandler: SendHandler

    init(sendHandler: @escaping SendHandler) {
        self.sendHandler = sendHandler
    }

    func resume() {}

    func send(_ message: URLSessionWebSocketTask.Message) async throws {
        await sentStore.append(message)
        try await sendHandler(message, self)
    }

    func receive() async throws -> URLSessionWebSocketTask.Message {
        try await inbox.next()
    }

    func close() {
        Task {
            await inbox.fail(CodexAppServerTransportError.disconnected)
        }
    }

    func pushString(_ text: String) async {
        await inbox.push(.string(text))
    }

    func fail(_ error: Error) async {
        await inbox.fail(error)
    }

    func sentMethods() async throws -> [String] {
        let messages = await sentStore.allMessages()
        return try messages.map { try CodexAppServerWebSocketTransportTests.envelope(from: $0).method ?? "" }
    }
}

private actor FakeCodexWebSocketInbox {
    typealias Message = URLSessionWebSocketTask.Message

    private var messages: [Result<Message, Error>] = []
    private var waiters: [CheckedContinuation<Message, Error>] = []

    func push(_ message: Message) {
        if !waiters.isEmpty {
            let waiter = waiters.removeFirst()
            waiter.resume(returning: message)
            return
        }
        messages.append(.success(message))
    }

    func fail(_ error: Error) {
        if !waiters.isEmpty {
            let waiter = waiters.removeFirst()
            waiter.resume(throwing: error)
            return
        }
        messages.append(.failure(error))
    }

    func next() async throws -> Message {
        if !messages.isEmpty {
            return try messages.removeFirst().get()
        }
        return try await withCheckedThrowingContinuation { continuation in
            waiters.append(continuation)
        }
    }
}

private actor FakeCodexWebSocketSentStore {
    private var storedMessages: [URLSessionWebSocketTask.Message] = []

    func append(_ message: URLSessionWebSocketTask.Message) {
        storedMessages.append(message)
    }

    func allMessages() -> [URLSessionWebSocketTask.Message] {
        storedMessages
    }
}

private final class CapturedWebSocketRequest: @unchecked Sendable {
    private let lock = NSLock()
    private var request: URLRequest?

    func set(_ request: URLRequest) {
        lock.lock()
        self.request = request
        lock.unlock()
    }

    func value() -> URLRequest? {
        lock.lock()
        defer { lock.unlock() }
        return request
    }
}

private final class FakeCodexWebSocketConnectionFactory: @unchecked Sendable {
    private let lock = NSLock()
    private var connections: [FakeCodexWebSocketConnection]
    private var createdCount = 0

    init(_ connections: [FakeCodexWebSocketConnection]) {
        self.connections = connections
    }

    func makeConnection(_ request: URLRequest) -> any CodexAppServerWebSocketConnection {
        lock.lock()
        defer { lock.unlock() }
        createdCount += 1
        return connections.removeFirst()
    }

    func createdConnectionCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return createdCount
    }
}

private enum TestWebSocketError: Error {
    case disconnected
    case invalidMessage
}
