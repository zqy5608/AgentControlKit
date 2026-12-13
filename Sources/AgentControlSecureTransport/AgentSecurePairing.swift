import CryptoKit
import Foundation

public enum AgentSecureTransport {
    public static let protocolVersion = 1
    public static let transcriptLabel = "agentcontrol-secure-channel-v1"
    public static let maximumPairingAge: TimeInterval = 10 * 60
}

public enum AgentSecureHandshakeMode: String, Codable, Equatable, Sendable {
    case firstPairing = "first_pairing"
    case trustedReconnect = "trusted_reconnect"
}

public enum AgentSecurePairingValidationError: LocalizedError, Equatable, Sendable {
    case unsupportedVersion(Int)
    case missingConnectionURL
    case unsupportedConnectionURL
    case missingSessionID
    case missingHostIdentity
    case expired

    public var errorDescription: String? {
        switch self {
        case .unsupportedVersion(let version):
            return "Unsupported secure pairing version \(version)."
        case .missingConnectionURL:
            return "Secure pairing payload is missing a connection URL."
        case .unsupportedConnectionURL:
            return "Secure pairing URL must use ws, wss, http, or https."
        case .missingSessionID:
            return "Secure pairing payload is missing a session id."
        case .missingHostIdentity:
            return "Secure pairing payload is missing a host identity."
        case .expired:
            return "Secure pairing payload has expired."
        }
    }
}

public struct AgentSecurePairingPayload: Codable, Equatable, Sendable {
    public let version: Int
    public let connectionURL: URL
    public let sessionID: String
    public let hostDeviceID: String
    public let hostIdentityPublicKey: String
    public let expiresAt: Date

    public init(
        version: Int = AgentSecureTransport.protocolVersion,
        connectionURL: URL,
        sessionID: String,
        hostDeviceID: String,
        hostIdentityPublicKey: String,
        expiresAt: Date
    ) {
        self.version = version
        self.connectionURL = connectionURL
        self.sessionID = sessionID
        self.hostDeviceID = hostDeviceID
        self.hostIdentityPublicKey = hostIdentityPublicKey
        self.expiresAt = expiresAt
    }

    public func validate(now: Date = Date()) throws {
        guard version == AgentSecureTransport.protocolVersion else {
            throw AgentSecurePairingValidationError.unsupportedVersion(version)
        }
        guard connectionURL.absoluteString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            throw AgentSecurePairingValidationError.missingConnectionURL
        }
        guard let scheme = connectionURL.scheme?.lowercased(),
              ["ws", "wss", "http", "https"].contains(scheme) else {
            throw AgentSecurePairingValidationError.unsupportedConnectionURL
        }
        guard sessionID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            throw AgentSecurePairingValidationError.missingSessionID
        }
        guard hostDeviceID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
              hostIdentityPublicKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            throw AgentSecurePairingValidationError.missingHostIdentity
        }
        guard expiresAt > now else {
            throw AgentSecurePairingValidationError.expired
        }
    }

    public var hostIdentityFingerprint: String {
        AgentSecureFingerprint.sha256Base64URL(of: hostIdentityPublicKey)
    }
}

public struct AgentTrustedDeviceRecord: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let hostIdentityPublicKey: String
    public var displayName: String?
    public var lastConnectionURL: URL?
    public var pairedAt: Date
    public var lastUsedAt: Date?

    public init(
        id: String,
        hostIdentityPublicKey: String,
        displayName: String? = nil,
        lastConnectionURL: URL? = nil,
        pairedAt: Date = Date(),
        lastUsedAt: Date? = nil
    ) {
        self.id = id
        self.hostIdentityPublicKey = hostIdentityPublicKey
        self.displayName = displayName
        self.lastConnectionURL = lastConnectionURL
        self.pairedAt = pairedAt
        self.lastUsedAt = lastUsedAt
    }

    public var fingerprint: String {
        AgentSecureFingerprint.sha256Base64URL(of: hostIdentityPublicKey)
    }
}

public struct AgentSecureEnvelope: Codable, Equatable, Sendable {
    public let version: Int
    public let sessionID: String
    public let sender: String
    public let counter: Int
    public let payloadCiphertext: String
    public let authenticationTag: String

    public init(
        version: Int = AgentSecureTransport.protocolVersion,
        sessionID: String,
        sender: String,
        counter: Int,
        payloadCiphertext: String,
        authenticationTag: String
    ) {
        self.version = version
        self.sessionID = sessionID
        self.sender = sender
        self.counter = counter
        self.payloadCiphertext = payloadCiphertext
        self.authenticationTag = authenticationTag
    }
}

public enum AgentSecureTranscript {
    public static func bytes(
        sessionID: String,
        mode: AgentSecureHandshakeMode,
        hostDeviceID: String,
        clientDeviceID: String,
        hostIdentityPublicKey: String,
        clientIdentityPublicKey: String,
        hostEphemeralPublicKey: String,
        clientEphemeralPublicKey: String
    ) -> Data {
        var data = Data()
        [
            AgentSecureTransport.transcriptLabel,
            "\(AgentSecureTransport.protocolVersion)",
            sessionID,
            mode.rawValue,
            hostDeviceID,
            clientDeviceID,
            hostIdentityPublicKey,
            clientIdentityPublicKey,
            hostEphemeralPublicKey,
            clientEphemeralPublicKey,
        ].forEach { data.appendLengthPrefixedUTF8($0) }
        return data
    }
}

public enum AgentSecureFingerprint {
    public static func sha256Base64URL(of value: String) -> String {
        let digest = SHA256.hash(data: Data(value.utf8))
        return Data(digest)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

private extension Data {
    mutating func appendLengthPrefixedUTF8(_ value: String) {
        let payload = Data(value.utf8)
        var length = UInt32(payload.count).bigEndian
        Swift.withUnsafeBytes(of: &length) { append(contentsOf: $0) }
        append(payload)
    }
}
