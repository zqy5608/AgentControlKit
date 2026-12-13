import Foundation

public enum AgentBridgeTransport: String, Codable, Equatable, Sendable {
    case localNetwork
    case relay
}

public enum AgentBridgeSecurityMode: String, Codable, Equatable, Sendable {
    case pairingCodeBearerToken
    case secureEnvelopeV1
}

public enum AgentBridgeCapability: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case codexAppServer
    case sessionStreaming
    case trustedReconnect
    case gitWorkspaceActions
    case localNotifications
    case telegramSubscriptions
}

public struct AgentBridgeDescriptor: Codable, Equatable, Sendable {
    public let productName: String
    public let protocolVersion: Int
    public let serverName: String
    public let baseURL: String
    public let transport: AgentBridgeTransport
    public let securityMode: AgentBridgeSecurityMode
    public let capabilities: [AgentBridgeCapability]

    public init(
        productName: String = "Agent Control",
        protocolVersion: Int = 1,
        serverName: String,
        baseURL: String,
        transport: AgentBridgeTransport,
        securityMode: AgentBridgeSecurityMode,
        capabilities: [AgentBridgeCapability]
    ) {
        self.productName = productName
        self.protocolVersion = protocolVersion
        self.serverName = serverName
        self.baseURL = baseURL
        self.transport = transport
        self.securityMode = securityMode
        self.capabilities = Array(Set(capabilities)).sorted { $0.rawValue < $1.rawValue }
    }

    public static func localMacBridge(
        serverName: String,
        baseURL: String,
        includesGitWorkspaceActions: Bool = true,
        includesTelegramSubscriptions: Bool = true
    ) -> AgentBridgeDescriptor {
        var capabilities: [AgentBridgeCapability] = [
            .codexAppServer,
            .localNotifications,
            .sessionStreaming,
            .trustedReconnect,
        ]
        if includesGitWorkspaceActions {
            capabilities.append(.gitWorkspaceActions)
        }
        if includesTelegramSubscriptions {
            capabilities.append(.telegramSubscriptions)
        }
        return AgentBridgeDescriptor(
            serverName: serverName,
            baseURL: baseURL,
            transport: .localNetwork,
            securityMode: .pairingCodeBearerToken,
            capabilities: capabilities
        )
    }
}
