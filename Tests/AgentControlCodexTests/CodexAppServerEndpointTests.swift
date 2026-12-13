import AgentControlCodex
import XCTest

final class CodexAppServerEndpointTests: XCTestCase {
    func testNormalizesHTTPToWebSocketEndpoint() throws {
        let endpoint = try CodexAppServerEndpoint("http://127.0.0.1:1455")

        XCTAssertEqual(endpoint.webSocketURL.absoluteString, "ws://127.0.0.1:1455")
        XCTAssertEqual(endpoint.httpBaseURL.absoluteString, "http://127.0.0.1:1455")
    }

    func testPreservesSecureWebSocketEndpoint() throws {
        let endpoint = try CodexAppServerEndpoint("wss://example.com:443/app")

        XCTAssertEqual(endpoint.webSocketURL.absoluteString, "wss://example.com:443/app")
        XCTAssertEqual(endpoint.httpBaseURL.absoluteString, "https://example.com:443/app")
    }

    func testRejectsEndpointWithoutPort() {
        XCTAssertThrowsError(try CodexAppServerEndpoint("ws://127.0.0.1")) { error in
            XCTAssertEqual(error as? CodexAppServerEndpointError, .missingPort)
        }
    }

    func testRejectsUnsupportedScheme() {
        XCTAssertThrowsError(try CodexAppServerEndpoint("ftp://127.0.0.1:1455")) { error in
            XCTAssertEqual(error as? CodexAppServerEndpointError, .unsupportedScheme("ftp"))
        }
    }

    func testHealthCheckerReportsReachableEndpoint() async throws {
        let endpoint = try CodexAppServerEndpoint("ws://127.0.0.1:1455")
        let transport = HealthCheckTransport(response: CodexAppServerRPCResponse(
            id: "health",
            result: .object(["threads": .array([])])
        ))
        let checker = CodexAppServerWebSocketHealthChecker(
            transportFactory: { _, _ in transport },
            clock: { Date(timeIntervalSince1970: 100) }
        )

        let status = await checker.check(endpoint)
        let methods = transport.methods()
        let didDisconnect = transport.didDisconnect()

        XCTAssertEqual(status.state, .reachable)
        XCTAssertEqual(status.checkedAt, Date(timeIntervalSince1970: 100))
        XCTAssertEqual(methods, ["thread/list"])
        XCTAssertTrue(didDisconnect)
    }

    func testHealthCheckerReportsUnreachableEndpoint() async throws {
        let endpoint = try CodexAppServerEndpoint("ws://127.0.0.1:1455")
        let transport = HealthCheckTransport(error: TestHealthError.failed)
        let checker = CodexAppServerWebSocketHealthChecker(
            transportFactory: { _, _ in transport },
            clock: { Date(timeIntervalSince1970: 200) }
        )

        let status = await checker.check(endpoint)
        let didDisconnect = transport.didDisconnect()

        XCTAssertEqual(status.state, .unreachable)
        XCTAssertEqual(status.checkedAt, Date(timeIntervalSince1970: 200))
        XCTAssertEqual(status.detail, TestHealthError.failed.localizedDescription)
        XCTAssertTrue(didDisconnect)
    }

    func testHealthCheckerPassesAuthenticationToTransportFactory() async throws {
        let endpoint = try CodexAppServerEndpoint("ws://127.0.0.1:1455")
        let transport = HealthCheckTransport(response: CodexAppServerRPCResponse(
            id: "health",
            result: .object(["threads": .array([])])
        ))
        let capturedAuthentication = CapturedHealthAuthentication()
        let checker = CodexAppServerWebSocketHealthChecker(
            authentication: CodexAppServerAuthentication(bearerToken: "secret-token"),
            transportFactory: { _, authentication in
                capturedAuthentication.set(authentication)
                return transport
            }
        )

        _ = await checker.check(endpoint)

        XCTAssertEqual(
            capturedAuthentication.value()?.authorizationHeaderValue,
            "Bearer secret-token"
        )
    }
}

private final class HealthCheckTransport: CodexAppServerTransport, CodexAppServerConnectionClosing, @unchecked Sendable {
    private let queue = DispatchQueue(label: "AgentControlKitTests.HealthCheckTransport")
    private var sentMethods: [String] = []
    private var disconnected = false
    private let response: CodexAppServerRPCResponse?
    private let error: Error?

    init(response: CodexAppServerRPCResponse) {
        self.response = response
        self.error = nil
    }

    init(error: Error) {
        self.response = nil
        self.error = error
    }

    func send(_ request: CodexAppServerRPCRequest) async throws -> CodexAppServerRPCResponse {
        queue.sync {
            sentMethods.append(request.method)
        }
        if let error {
            throw error
        }
        return response ?? CodexAppServerRPCResponse(id: request.id)
    }

    func disconnect() {
        queue.sync {
            disconnected = true
        }
    }

    func methods() -> [String] {
        queue.sync { sentMethods }
    }

    func didDisconnect() -> Bool {
        queue.sync { disconnected }
    }
}

private final class CapturedHealthAuthentication: @unchecked Sendable {
    private let queue = DispatchQueue(label: "AgentControlKitTests.CapturedHealthAuthentication")
    private var authentication: CodexAppServerAuthentication?

    func set(_ authentication: CodexAppServerAuthentication) {
        queue.sync {
            self.authentication = authentication
        }
    }

    func value() -> CodexAppServerAuthentication? {
        queue.sync { authentication }
    }
}

private enum TestHealthError: LocalizedError {
    case failed

    var errorDescription: String? {
        "health failed"
    }
}
