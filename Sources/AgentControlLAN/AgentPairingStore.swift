import AgentControlCore
import CryptoKit
import Foundation

#if canImport(Security)
import Security
#endif

public protocol PairedDeviceStorage: Sendable {
    func loadDevices() throws -> [AgentPairedDeviceRecord]
    func saveDevices(_ devices: [AgentPairedDeviceRecord]) throws
}

public final class InMemoryPairedDeviceStorage: PairedDeviceStorage, @unchecked Sendable {
    private var devices: [AgentPairedDeviceRecord]
    private let lock = NSLock()

    public init(devices: [AgentPairedDeviceRecord] = []) {
        self.devices = devices
    }

    public func loadDevices() throws -> [AgentPairedDeviceRecord] {
        lock.lock()
        defer { lock.unlock() }
        return devices
    }

    public func saveDevices(_ devices: [AgentPairedDeviceRecord]) throws {
        lock.lock()
        defer { lock.unlock() }
        self.devices = devices
    }
}

public final class FilePairedDeviceStorage: PairedDeviceStorage, @unchecked Sendable {
    private let fileURL: URL
    private let fileManager: FileManager

    public init(fileURL: URL, fileManager: FileManager = .default) {
        self.fileURL = fileURL
        self.fileManager = fileManager
    }

    public func loadDevices() throws -> [AgentPairedDeviceRecord] {
        guard fileManager.fileExists(atPath: fileURL.path) else { return [] }
        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([AgentPairedDeviceRecord].self, from: data)
    }

    public func saveDevices(_ devices: [AgentPairedDeviceRecord]) throws {
        let directory = fileURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(devices)
        try data.write(to: fileURL, options: .atomic)
    }
}

public actor AgentPairingStore {
    private(set) var pairingCode: String?
    private(set) var pairingExpiresAt: Date?
    private var pairedDevices: [AgentPairedDeviceRecord]

    private let storage: PairedDeviceStorage
    private let clock: @Sendable () -> Date

    public init(
        storage: PairedDeviceStorage = InMemoryPairedDeviceStorage(),
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.storage = storage
        self.clock = clock
        self.pairedDevices = (try? storage.loadDevices()) ?? []
    }

    public func activePairingCode() -> String? {
        guard isPairingActive else { return nil }
        return pairingCode
    }

    public var isPairingActive: Bool {
        guard let pairingCode, let pairingExpiresAt else { return false }
        return !pairingCode.isEmpty && pairingExpiresAt > clock()
    }

    @discardableResult
    public func startPairingWindow(duration: TimeInterval = 600) -> String {
        let code = Self.generatePairingCode()
        pairingCode = code
        pairingExpiresAt = clock().addingTimeInterval(duration)
        return code
    }

    public func cancelPairing() {
        pairingCode = nil
        pairingExpiresAt = nil
    }

    public func pairDevice(
        _ request: AgentPairRequest,
        baseURL: String,
        serverName: String,
        bridge: AgentBridgeDescriptor? = nil
    ) throws -> AgentPairResponse {
        let trimmedName = request.deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { throw AgentPairingError.deviceNameMissing }
        guard let expectedCode = pairingCode, let expiresAt = pairingExpiresAt else {
            throw AgentPairingError.codeMissing
        }
        guard expiresAt > clock() else {
            cancelPairing()
            throw AgentPairingError.codeExpired
        }
        guard request.pairingCode.trimmingCharacters(in: .whitespacesAndNewlines) == expectedCode else {
            throw AgentPairingError.codeMismatch
        }

        let token = Self.generateToken()
        let device = AgentPairedDeviceRecord(
            id: UUID(),
            name: trimmedName,
            tokenHash: Self.hashToken(token),
            createdAt: clock()
        )
        pairedDevices.append(device)
        try saveDevices()
        cancelPairing()

        return AgentPairResponse(
            deviceID: device.id,
            deviceName: device.name,
            token: token,
            serverName: serverName,
            baseURL: baseURL,
            bridge: bridge
        )
    }

    public func authorizedDevice(headers: [String: String]) -> AgentPairedDeviceRecord? {
        guard let token = AgentAccessPolicy().bearerToken(headers: headers) else { return nil }
        let tokenHash = Self.hashToken(token)
        guard let index = pairedDevices.firstIndex(where: { $0.tokenHash == tokenHash }) else {
            return nil
        }

        pairedDevices[index].lastSeenAt = clock()
        let device = pairedDevices[index]
        try? saveDevices()
        return device
    }

    public func revokeDevice(id: UUID) throws {
        pairedDevices.removeAll { $0.id == id }
        try saveDevices()
    }

    public func devices() -> [AgentPairedDevice] {
        pairedDevices
            .sorted { lhs, rhs in
                if lhs.lastSeenAt == rhs.lastSeenAt {
                    return lhs.createdAt > rhs.createdAt
                }
                return (lhs.lastSeenAt ?? lhs.createdAt) > (rhs.lastSeenAt ?? rhs.createdAt)
            }
            .map(AgentPairedDevice.init(record:))
    }

    private func saveDevices() throws {
        try storage.saveDevices(pairedDevices)
    }

    private static func generatePairingCode() -> String {
        String(format: "%06d", Int.random(in: 0...999_999))
    }

    private static func generateToken(byteCount: Int = 32) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)

        #if canImport(Security)
        let status = bytes.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, byteCount, buffer.baseAddress!)
        }
        if status != errSecSuccess {
            return UUID().uuidString.replacingOccurrences(of: "-", with: "")
        }
        #else
        for index in bytes.indices {
            bytes[index] = UInt8.random(in: 0...UInt8.max)
        }
        #endif

        return Data(bytes)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func hashToken(_ token: String) -> String {
        let digest = SHA256.hash(data: Data(token.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
