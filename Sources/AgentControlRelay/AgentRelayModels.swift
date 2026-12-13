import Foundation

public enum AgentRelayRole: String, Codable, Equatable, Sendable {
    case host
    case client
}

public enum AgentRelayConfigurationError: LocalizedError, Equatable, Sendable {
    case missingBaseURL
    case unsupportedScheme
    case missingSessionID

    public var errorDescription: String? {
        switch self {
        case .missingBaseURL:
            return "Relay base URL is required."
        case .unsupportedScheme:
            return "Relay URL must use ws, wss, http, or https."
        case .missingSessionID:
            return "Relay session id is required."
        }
    }
}

public struct AgentRelayConfiguration: Codable, Equatable, Sendable {
    public let baseURL: URL
    public let pushServiceURL: URL?
    public let trustProxyHeaders: Bool

    public init(
        baseURL: URL,
        pushServiceURL: URL? = nil,
        trustProxyHeaders: Bool = false
    ) {
        self.baseURL = baseURL
        self.pushServiceURL = pushServiceURL
        self.trustProxyHeaders = trustProxyHeaders
    }

    public func validate() throws {
        guard baseURL.absoluteString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            throw AgentRelayConfigurationError.missingBaseURL
        }
        guard let scheme = baseURL.scheme?.lowercased(),
              ["ws", "wss", "http", "https"].contains(scheme) else {
            throw AgentRelayConfigurationError.unsupportedScheme
        }
    }

    public func webSocketURL(sessionID: String) throws -> URL {
        try validate()
        let sessionID = sessionID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sessionID.isEmpty else {
            throw AgentRelayConfigurationError.missingSessionID
        }

        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        if components?.scheme == "http" {
            components?.scheme = "ws"
        } else if components?.scheme == "https" {
            components?.scheme = "wss"
        }

        let existingPath = components?.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ?? ""
        let pathPrefix = existingPath.isEmpty ? "relay" : existingPath
        components?.path = "/\(pathPrefix)/\(sessionID)"
        guard let url = components?.url else {
            throw AgentRelayConfigurationError.missingBaseURL
        }
        return url
    }
}

public struct AgentRelaySessionDescriptor: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let role: AgentRelayRole
    public let hostDeviceID: String?
    public let clientDeviceID: String?
    public let createdAt: Date

    public init(
        id: String,
        role: AgentRelayRole,
        hostDeviceID: String? = nil,
        clientDeviceID: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.role = role
        self.hostDeviceID = hostDeviceID
        self.clientDeviceID = clientDeviceID
        self.createdAt = createdAt
    }
}

public struct AgentRelayPairingResolveRequest: Codable, Equatable, Sendable {
    public let pairingCode: String
    public let clientDeviceID: String

    public init(pairingCode: String, clientDeviceID: String) {
        self.pairingCode = pairingCode
        self.clientDeviceID = clientDeviceID
    }
}

public struct AgentRelayPairingResolveResponse: Codable, Equatable, Sendable {
    public let sessionID: String
    public let hostDeviceID: String
    public let hostIdentityPublicKey: String
    public let expiresAt: Date

    public init(
        sessionID: String,
        hostDeviceID: String,
        hostIdentityPublicKey: String,
        expiresAt: Date
    ) {
        self.sessionID = sessionID
        self.hostDeviceID = hostDeviceID
        self.hostIdentityPublicKey = hostIdentityPublicKey
        self.expiresAt = expiresAt
    }
}

public struct AgentPushRegistration: Codable, Equatable, Sendable {
    public let deviceToken: String
    public let alertsEnabled: Bool
    public let environment: String

    public init(deviceToken: String, alertsEnabled: Bool, environment: String) {
        self.deviceToken = deviceToken
        self.alertsEnabled = alertsEnabled
        self.environment = environment
    }
}
