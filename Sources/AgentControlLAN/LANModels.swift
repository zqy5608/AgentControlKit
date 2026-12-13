import AgentControlCore
import Foundation

public struct AgentEndpoint: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let baseURL: URL

    public init(id: String, name: String, baseURL: URL) {
        self.id = id
        self.name = name
        self.baseURL = baseURL
    }
}

public struct AgentConnection: Codable, Equatable, Identifiable, Sendable {
    public let deviceID: UUID
    public let deviceName: String
    public let serverName: String
    public let baseURL: URL
    public let token: String
    public let bridge: AgentBridgeDescriptor?

    public var id: UUID { deviceID }

    public init(
        deviceID: UUID,
        deviceName: String,
        serverName: String,
        baseURL: URL,
        token: String,
        bridge: AgentBridgeDescriptor? = nil
    ) {
        self.deviceID = deviceID
        self.deviceName = deviceName
        self.serverName = serverName
        self.baseURL = baseURL
        self.token = token
        self.bridge = bridge
    }
}

public struct AgentPairRequest: Codable, Equatable, Sendable {
    public let deviceName: String
    public let pairingCode: String

    public init(deviceName: String, pairingCode: String) {
        self.deviceName = deviceName
        self.pairingCode = pairingCode
    }
}

public struct AgentPairResponse: Codable, Equatable, Sendable {
    public let deviceID: UUID
    public let deviceName: String
    public let token: String
    public let serverName: String
    public let baseURL: String
    public let bridge: AgentBridgeDescriptor?

    public init(
        deviceID: UUID,
        deviceName: String,
        token: String,
        serverName: String,
        baseURL: String,
        bridge: AgentBridgeDescriptor? = nil
    ) {
        self.deviceID = deviceID
        self.deviceName = deviceName
        self.token = token
        self.serverName = serverName
        self.baseURL = baseURL
        self.bridge = bridge
    }
}

public struct AgentPairedDevice: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public let createdAt: Date
    public let lastSeenAt: Date?

    public init(record: AgentPairedDeviceRecord) {
        self.id = record.id
        self.name = record.name
        self.createdAt = record.createdAt
        self.lastSeenAt = record.lastSeenAt
    }
}

public struct AgentPairedDeviceRecord: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var tokenHash: String
    public var createdAt: Date
    public var lastSeenAt: Date?

    public init(id: UUID, name: String, tokenHash: String, createdAt: Date, lastSeenAt: Date? = nil) {
        self.id = id
        self.name = name
        self.tokenHash = tokenHash
        self.createdAt = createdAt
        self.lastSeenAt = lastSeenAt
    }
}

public enum AgentPairingError: LocalizedError, Equatable, Sendable {
    case codeMissing
    case codeExpired
    case codeMismatch
    case deviceNameMissing
    case invalidBaseURL

    public var errorDescription: String? {
        switch self {
        case .codeMissing:
            return "Pairing is not active"
        case .codeExpired:
            return "Pairing code expired"
        case .codeMismatch:
            return "Pairing code is incorrect"
        case .deviceNameMissing:
            return "Device name is required"
        case .invalidBaseURL:
            return "Pairing response base URL is invalid"
        }
    }
}

public struct AgentAccessPolicy: Equatable, Sendable {
    public init() {}

    public func isAuthorized(headers: [String: String], expectedToken: String) -> Bool {
        let trimmedExpectedToken = expectedToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedExpectedToken.isEmpty else { return false }
        return bearerToken(headers: headers) == trimmedExpectedToken
    }

    public func bearerToken(headers: [String: String]) -> String? {
        guard let authorization = headerValue("authorization", in: headers)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !authorization.isEmpty else {
            return nil
        }

        let parts = authorization.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        guard parts.count == 2,
              parts[0].caseInsensitiveCompare("Bearer") == .orderedSame else {
            return nil
        }

        return String(parts[1])
    }

    private func headerValue(_ name: String, in headers: [String: String]) -> String? {
        let lowercasedName = name.lowercased()
        if let value = headers[lowercasedName] {
            return value
        }
        return headers.first { key, _ in key.lowercased() == lowercasedName }?.value
    }
}
