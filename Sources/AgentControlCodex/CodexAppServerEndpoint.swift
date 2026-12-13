import Foundation

public struct CodexAppServerEndpoint: Equatable, Sendable {
    public let rawValue: String
    public let webSocketURL: URL
    public let httpBaseURL: URL

    public init(_ rawValue: String) throws {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw CodexAppServerEndpointError.empty
        }
        guard let parsedURL = URL(string: trimmed),
              let parsedComponents = URLComponents(url: parsedURL, resolvingAgainstBaseURL: false) else {
            throw CodexAppServerEndpointError.invalidURL(trimmed)
        }
        guard let scheme = parsedComponents.scheme?.lowercased() else {
            throw CodexAppServerEndpointError.unsupportedScheme("")
        }

        let webSocketScheme: String
        let httpScheme: String
        switch scheme {
        case "ws":
            webSocketScheme = "ws"
            httpScheme = "http"
        case "wss":
            webSocketScheme = "wss"
            httpScheme = "https"
        case "http":
            webSocketScheme = "ws"
            httpScheme = "http"
        case "https":
            webSocketScheme = "wss"
            httpScheme = "https"
        default:
            throw CodexAppServerEndpointError.unsupportedScheme(scheme)
        }

        guard parsedComponents.host?.isEmpty == false else {
            throw CodexAppServerEndpointError.missingHost
        }
        guard parsedComponents.port != nil else {
            throw CodexAppServerEndpointError.missingPort
        }

        var webSocketComponents = parsedComponents
        webSocketComponents.scheme = webSocketScheme
        var httpComponents = parsedComponents
        httpComponents.scheme = httpScheme

        guard let webSocketURL = webSocketComponents.url,
              let httpBaseURL = httpComponents.url else {
            throw CodexAppServerEndpointError.invalidURL(trimmed)
        }

        self.rawValue = trimmed
        self.webSocketURL = webSocketURL
        self.httpBaseURL = httpBaseURL
    }

    public func httpURL(appendingPath path: String) -> URL {
        guard !path.isEmpty else { return httpBaseURL }
        var base = httpBaseURL
        for component in path.split(separator: "/") {
            base.appendPathComponent(String(component))
        }
        return base
    }
}

public enum CodexAppServerEndpointError: LocalizedError, Equatable, Sendable {
    case empty
    case invalidURL(String)
    case unsupportedScheme(String)
    case missingHost
    case missingPort

    public var errorDescription: String? {
        switch self {
        case .empty:
            return "Codex app-server endpoint is required."
        case .invalidURL(let value):
            return "Codex app-server endpoint is invalid: \(value)"
        case .unsupportedScheme(let scheme):
            return scheme.isEmpty
                ? "Codex app-server endpoint must include ws://, wss://, http://, or https://."
                : "Codex app-server endpoint scheme is not supported: \(scheme)"
        case .missingHost:
            return "Codex app-server endpoint must include a host."
        case .missingPort:
            return "Codex app-server endpoint must include a port."
        }
    }
}

public struct CodexAppServerHealthStatus: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        case reachable
        case unreachable
    }

    public let state: State
    public let endpoint: CodexAppServerEndpoint
    public let checkedAt: Date
    public let detail: String?

    public init(
        state: State,
        endpoint: CodexAppServerEndpoint,
        checkedAt: Date = Date(),
        detail: String? = nil
    ) {
        self.state = state
        self.endpoint = endpoint
        self.checkedAt = checkedAt
        self.detail = detail
    }
}

public protocol CodexAppServerHealthChecking: Sendable {
    func check(_ endpoint: CodexAppServerEndpoint) async -> CodexAppServerHealthStatus
}

public struct CodexAppServerWebSocketHealthChecker: CodexAppServerHealthChecking {
    private let timeoutNanoseconds: UInt64
    private let authentication: CodexAppServerAuthentication
    private let transportFactory: @Sendable (URL, CodexAppServerAuthentication) -> any CodexAppServerTransport
    private let clock: @Sendable () -> Date

    public init(
        timeoutNanoseconds: UInt64 = 2_000_000_000,
        authentication: CodexAppServerAuthentication = .none,
        transportFactory: @escaping @Sendable (URL, CodexAppServerAuthentication) -> any CodexAppServerTransport = {
            CodexAppServerWebSocketTransport(endpoint: $0, authentication: $1)
        },
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.timeoutNanoseconds = timeoutNanoseconds
        self.authentication = authentication
        self.transportFactory = transportFactory
        self.clock = clock
    }

    public func check(_ endpoint: CodexAppServerEndpoint) async -> CodexAppServerHealthStatus {
        let transport = transportFactory(endpoint.webSocketURL, authentication)
        do {
            _ = try await withThrowingTaskGroup(of: CodexAppServerRPCResponse.self) { group in
                group.addTask {
                    try await transport.send(CodexAppServerRPCRequest(
                        method: "thread/list",
                        params: .object([
                            "limit": .number(1),
                            "useStateDbOnly": .bool(true),
                        ])
                    ))
                }
                group.addTask {
                    try await Task.sleep(nanoseconds: timeoutNanoseconds)
                    throw CodexAppServerHealthError.timeout
                }

                guard let response = try await group.next() else {
                    throw CodexAppServerHealthError.timeout
                }
                group.cancelAll()
                return response
            }
            if let closable = transport as? CodexAppServerConnectionClosing {
                closable.disconnect()
            }
            return CodexAppServerHealthStatus(state: .reachable, endpoint: endpoint, checkedAt: clock())
        } catch {
            if let closable = transport as? CodexAppServerConnectionClosing {
                closable.disconnect()
            }
            return CodexAppServerHealthStatus(
                state: .unreachable,
                endpoint: endpoint,
                checkedAt: clock(),
                detail: error.localizedDescription
            )
        }
    }
}

public protocol CodexAppServerConnectionClosing: Sendable {
    func disconnect()
}

public enum CodexAppServerHealthError: LocalizedError, Equatable, Sendable {
    case timeout

    public var errorDescription: String? {
        switch self {
        case .timeout:
            return "Codex app-server health check timed out."
        }
    }
}
