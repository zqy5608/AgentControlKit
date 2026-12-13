#if os(iOS)
import Foundation
import Security

final class CompanionCredentialStore {
    private let service = "com.agentcontrolkit.companion"
    private let account = "mac-connection"

    func loadConnections() -> [CompanionConnection] {
        loadPayload().connections
    }

    func load() -> CompanionConnection? {
        loadPayload().activeConnection
    }

    func save(_ connection: CompanionConnection) {
        var payload = loadPayload()
        payload.connections.removeAll {
            $0.deviceID == connection.deviceID || $0.baseURL == connection.baseURL
        }
        payload.connections.append(connection)
        payload.activeDeviceID = connection.deviceID
        write(payload)
    }

    @discardableResult
    func setActive(deviceID: UUID) -> CompanionConnection? {
        var payload = loadPayload()
        guard payload.connections.contains(where: { $0.deviceID == deviceID }) else { return nil }
        payload.activeDeviceID = deviceID
        write(payload)
        return payload.activeConnection
    }

    @discardableResult
    func remove(deviceID: UUID) -> CompanionConnection? {
        var payload = loadPayload()
        payload.connections.removeAll { $0.deviceID == deviceID }

        if payload.activeDeviceID == deviceID {
            payload.activeDeviceID = payload.connections.first?.deviceID
        }

        if payload.connections.isEmpty {
            clear()
            return nil
        }

        write(payload)
        return payload.activeConnection
    }

    func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    private func loadPayload() -> CompanionConnectionStorePayload {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data else {
            return CompanionConnectionStorePayload()
        }

        if let payload = try? JSONDecoder().decode(CompanionConnectionStorePayload.self, from: data) {
            return payload
        }

        if let legacyConnection = try? JSONDecoder().decode(CompanionConnection.self, from: data) {
            return CompanionConnectionStorePayload(
                connections: [legacyConnection],
                activeDeviceID: legacyConnection.deviceID
            )
        }

        return CompanionConnectionStorePayload()
    }

    private func write(_ payload: CompanionConnectionStorePayload) {
        guard let data = try? JSONEncoder().encode(payload) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [kSecValueData as String: data]

        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            SecItemAdd(addQuery as CFDictionary, nil)
        }
    }
}

private struct CompanionConnectionStorePayload: Codable {
    var connections: [CompanionConnection] = []
    var activeDeviceID: UUID?

    var activeConnection: CompanionConnection? {
        guard let activeDeviceID else { return connections.first }
        return connections.first { $0.deviceID == activeDeviceID } ?? connections.first
    }
}
#endif
