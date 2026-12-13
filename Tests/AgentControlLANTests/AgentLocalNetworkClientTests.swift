import AgentControlCore
import AgentControlGitSafety
import AgentControlLAN
import XCTest

final class AgentLocalNetworkClientTests: XCTestCase {
    override func tearDown() {
        super.tearDown()
        AgentLocalNetworkClientURLProtocol.reset()
    }

    func testAuthorizedRequestsUseConfiguredTimeout() async throws {
        let capturedRequest = CapturedRequest()
        AgentLocalNetworkClientURLProtocol.setHandler { request in
            capturedRequest.set(request)
            return (
                HTTPURLResponse(
                    url: request.url!,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: ["Content-Type": "application/json"]
                )!,
                Data(#"{"workspaces":[]}"#.utf8)
            )
        }

        let client = AgentLocalNetworkClient(
            session: Self.mockSession(),
            requestTimeout: 3
        )
        let connection = AgentConnection(
            deviceID: UUID(),
            deviceName: "iPhone",
            serverName: "Mac",
            baseURL: URL(string: "http://127.0.0.1:41731")!,
            token: "secret-token"
        )

        _ = try await client.workspaces(connection: connection)

        XCTAssertEqual(capturedRequest.value()?.timeoutInterval, 3)
        XCTAssertEqual(capturedRequest.value()?.value(forHTTPHeaderField: "Authorization"), "Bearer secret-token")
    }

    func testTransportErrorIsMappedForReconnectHandling() async {
        AgentLocalNetworkClientURLProtocol.setHandler { _ in
            throw URLError(.timedOut)
        }
        let client = AgentLocalNetworkClient(session: Self.mockSession(), requestTimeout: 1)
        let connection = AgentConnection(
            deviceID: UUID(),
            deviceName: "iPhone",
            serverName: "Mac",
            baseURL: URL(string: "http://127.0.0.1:41731")!,
            token: "secret-token"
        )

        do {
            _ = try await client.sessions(connection: connection)
            XCTFail("Expected transport error")
        } catch let error as AgentLocalNetworkClientError {
            guard case .transport(let detail) = error else {
                XCTFail("Expected transport error, got \(error)")
                return
            }
            XCTAssertFalse(detail.isEmpty)
        } catch {
            XCTFail("Expected AgentLocalNetworkClientError, got \(error)")
        }
    }

    func testCancellationIsMappedSeparatelyFromTransportError() async {
        AgentLocalNetworkClientURLProtocol.setHandler { _ in
            throw URLError(.cancelled)
        }
        let client = AgentLocalNetworkClient(session: Self.mockSession(), requestTimeout: 1)
        let connection = AgentConnection(
            deviceID: UUID(),
            deviceName: "iPhone",
            serverName: "Mac",
            baseURL: URL(string: "http://127.0.0.1:41731")!,
            token: "secret-token"
        )

        do {
            _ = try await client.sessions(connection: connection)
            XCTFail("Expected cancellation error")
        } catch let error as AgentLocalNetworkClientError {
            XCTAssertEqual(error, .cancelled)
        } catch {
            XCTFail("Expected AgentLocalNetworkClientError, got \(error)")
        }
    }

    func testSessionsFilterArchivedIDsFromResponse() async throws {
        let active = AgentSession(id: "active-session", cwd: "/tmp/active", displayTitle: "Active")
        let archived = AgentSession(id: "archived-session", cwd: "/tmp/archived", displayTitle: "Archived")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let responseData = try encoder.encode(AgentSessionListResponse(
            sessions: [archived, active],
            archivedSessionIDs: [archived.id]
        ))

        AgentLocalNetworkClientURLProtocol.setHandler { request in
            XCTAssertEqual(request.url?.path, "/v1/sessions")
            return (
                HTTPURLResponse(
                    url: request.url!,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: ["Content-Type": "application/json"]
                )!,
                responseData
            )
        }

        let client = AgentLocalNetworkClient(session: Self.mockSession())
        let connection = AgentConnection(
            deviceID: UUID(),
            deviceName: "iPhone",
            serverName: "Mac",
            baseURL: URL(string: "http://127.0.0.1:41731")!,
            token: "secret-token"
        )

        let sessions = try await client.sessions(connection: connection)

        XCTAssertEqual(sessions.map(\.id), [active.id])
    }

    func testPairingPersistsCanonicalBaseURLFromMacResponse() async throws {
        AgentLocalNetworkClientURLProtocol.setHandler { request in
            XCTAssertEqual(request.url?.absoluteString, "http://macbook.local:41731/v1/pair")
            return (
                HTTPURLResponse(
                    url: request.url!,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: ["Content-Type": "application/json"]
                )!,
                Data(
                    """
                    {
                      "deviceID": "11111111-1111-1111-1111-111111111111",
                      "deviceName": "iPhone",
                      "serverName": "MacBook",
                      "baseURL": "http://192.168.1.44:41731",
                      "token": "secret-token"
                    }
                    """.utf8
                )
            )
        }

        let client = AgentLocalNetworkClient(session: Self.mockSession())
        let endpoint = AgentEndpoint(
            id: "bonjour",
            name: "MacBook",
            baseURL: URL(string: "http://macbook.local:41731")!
        )

        let connection = try await client.pair(
            endpoint: endpoint,
            deviceName: "iPhone",
            pairingCode: "123456"
        )

        XCTAssertEqual(connection.baseURL.absoluteString, "http://192.168.1.44:41731")
    }

    func testPairingPersistsBridgeDescriptorFromMacResponse() async throws {
        AgentLocalNetworkClientURLProtocol.setHandler { request in
            (
                HTTPURLResponse(
                    url: request.url!,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: ["Content-Type": "application/json"]
                )!,
                Data(
                    """
                    {
                      "deviceID": "33333333-3333-3333-3333-333333333333",
                      "deviceName": "iPhone",
                      "serverName": "MacBook",
                      "baseURL": "http://192.168.1.44:41731",
                      "token": "secret-token",
                      "bridge": {
                        "productName": "Agent Control",
                        "protocolVersion": 1,
                        "serverName": "MacBook",
                        "baseURL": "http://192.168.1.44:41731",
                        "transport": "localNetwork",
                        "securityMode": "pairingCodeBearerToken",
                        "capabilities": [
                          "codexAppServer",
                          "gitWorkspaceActions",
                          "sessionStreaming",
                          "telegramSubscriptions",
                          "trustedReconnect"
                        ]
                      }
                    }
                    """.utf8
                )
            )
        }

        let client = AgentLocalNetworkClient(session: Self.mockSession())
        let endpoint = AgentEndpoint(
            id: "bonjour",
            name: "MacBook",
            baseURL: URL(string: "http://macbook.local:41731")!
        )

        let connection = try await client.pair(
            endpoint: endpoint,
            deviceName: "iPhone",
            pairingCode: "123456"
        )

        XCTAssertEqual(connection.bridge?.transport, .localNetwork)
        XCTAssertEqual(connection.bridge?.securityMode, .pairingCodeBearerToken)
        XCTAssertEqual(
            Set(connection.bridge?.capabilities ?? []),
            [.codexAppServer, .gitWorkspaceActions, .sessionStreaming, .telegramSubscriptions, .trustedReconnect]
        )
    }

    func testLegacyStoredConnectionDecodesWithoutBridgeDescriptor() throws {
        let legacyJSON = """
        {
          "deviceID": "44444444-4444-4444-4444-444444444444",
          "deviceName": "iPhone",
          "serverName": "MacBook",
          "baseURL": "http://192.168.1.44:41731",
          "token": "secret-token"
        }
        """

        let connection = try JSONDecoder().decode(AgentConnection.self, from: Data(legacyJSON.utf8))

        XCTAssertEqual(connection.deviceName, "iPhone")
        XCTAssertEqual(connection.baseURL.absoluteString, "http://192.168.1.44:41731")
        XCTAssertNil(connection.bridge)
    }

    func testPairingFallsBackToDiscoveryEndpointWhenMacBaseURLIsInvalid() async throws {
        AgentLocalNetworkClientURLProtocol.setHandler { request in
            (
                HTTPURLResponse(
                    url: request.url!,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: ["Content-Type": "application/json"]
                )!,
                Data(
                    """
                    {
                      "deviceID": "22222222-2222-2222-2222-222222222222",
                      "deviceName": "iPhone",
                      "serverName": "MacBook",
                      "baseURL": "not a url",
                      "token": "secret-token"
                    }
                    """.utf8
                )
            )
        }

        let client = AgentLocalNetworkClient(session: Self.mockSession())
        let endpointURL = URL(string: "http://192.168.1.55:41731")!
        let endpoint = AgentEndpoint(id: "manual", name: "MacBook", baseURL: endpointURL)

        let connection = try await client.pair(
            endpoint: endpoint,
            deviceName: "iPhone",
            pairingCode: "123456"
        )

        XCTAssertEqual(connection.baseURL, endpointURL)
    }

    func testGitWorkspaceActionPostsToProviderNeutralRoute() async throws {
        let capturedRequest = CapturedRequest()
        AgentLocalNetworkClientURLProtocol.setHandler { request in
            capturedRequest.set(request)
            return (
                HTTPURLResponse(
                    url: request.url!,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: ["Content-Type": "application/json"]
                )!,
                Data(
                    """
                    {
                      "result": {
                        "decision": {
                          "action": "status",
                          "risk": "readOnly",
                          "isAllowedByDefault": true,
                          "requiresExplicitConfirmation": false,
                          "auditSummary": "status is allowed as readOnly"
                        },
                        "command": ["git", "status", "--short", "--branch"],
                        "cwd": "/tmp/project",
                        "exitCode": 0,
                        "standardOutput": "## main",
                        "standardError": ""
                      }
                    }
                    """.utf8
                )
            )
        }

        let client = AgentLocalNetworkClient(session: Self.mockSession())
        let connection = AgentConnection(
            deviceID: UUID(),
            deviceName: "iPhone",
            serverName: "Mac",
            baseURL: URL(string: "http://127.0.0.1:41731")!,
            token: "secret-token"
        )

        let result = try await client.runGitWorkspaceAction(
            connection: connection,
            request: AgentGitWorkspaceRequest(cwd: "/tmp/project", action: .status)
        )

        XCTAssertEqual(capturedRequest.value()?.url?.path, "/v1/workspace/git")
        XCTAssertEqual(capturedRequest.value()?.httpMethod, "POST")
        XCTAssertEqual(result.command, ["git", "status", "--short", "--branch"])
        XCTAssertEqual(result.standardOutput, "## main")
    }

    private static func mockSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AgentLocalNetworkClientURLProtocol.self]
        return URLSession(configuration: configuration)
    }
}

private final class CapturedRequest: @unchecked Sendable {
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

private final class AgentLocalNetworkClientURLProtocol: URLProtocol {
    typealias Handler = (URLRequest) throws -> (HTTPURLResponse, Data)

    private static let lock = NSLock()
    private static var handler: Handler?

    static func setHandler(_ handler: @escaping Handler) {
        lock.lock()
        self.handler = handler
        lock.unlock()
    }

    static func reset() {
        lock.lock()
        handler = nil
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        Self.lock.lock()
        let handler = Self.handler
        Self.lock.unlock()

        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }

        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
