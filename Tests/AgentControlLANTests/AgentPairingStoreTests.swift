import AgentControlCore
import XCTest
@testable import AgentControlLAN

final class AgentPairingStoreTests: XCTestCase {
    func testPairingIssuesBearerTokenAndAuthorizesDevice() async throws {
        let store = AgentPairingStore(clock: { Date(timeIntervalSince1970: 100) })
        let code = await store.startPairingWindow()
        let bridge = AgentBridgeDescriptor.localMacBridge(
            serverName: "Mac",
            baseURL: "http://localhost:41731"
        )

        let response = try await store.pairDevice(
            AgentPairRequest(deviceName: "iPhone", pairingCode: code),
            baseURL: "http://localhost:41731",
            serverName: "Mac",
            bridge: bridge
        )

        XCTAssertEqual(response.deviceName, "iPhone")
        XCTAssertFalse(response.token.isEmpty)
        XCTAssertEqual(response.bridge, bridge)

        let device = await store.authorizedDevice(headers: [
            "Authorization": "Bearer \(response.token)",
        ])

        XCTAssertEqual(device?.id, response.deviceID)
    }

    func testBearerTokenParserIsCaseInsensitive() {
        let policy = AgentAccessPolicy()

        XCTAssertEqual(
            policy.bearerToken(headers: ["authorization": "Bearer abc123"]),
            "abc123"
        )
        XCTAssertEqual(
            policy.bearerToken(headers: ["Authorization": "bearer token-value"]),
            "token-value"
        )
        XCTAssertNil(policy.bearerToken(headers: ["Authorization": "Basic abc123"]))
    }

    func testFileStorageReloadsPairedDeviceAfterRestart() async throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentPairingStoreTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("paired-devices.json", isDirectory: false)
        let storage = FilePairedDeviceStorage(fileURL: fileURL)
        let firstStore = AgentPairingStore(storage: storage, clock: { Date(timeIntervalSince1970: 200) })
        let code = await firstStore.startPairingWindow()

        let response = try await firstStore.pairDevice(
            AgentPairRequest(deviceName: "iPhone", pairingCode: code),
            baseURL: "http://localhost:41731",
            serverName: "Mac"
        )

        let reloadedStore = AgentPairingStore(storage: storage, clock: { Date(timeIntervalSince1970: 300) })
        let devices = await reloadedStore.devices()
        let authorizedDevice = await reloadedStore.authorizedDevice(headers: [
            "Authorization": "Bearer \(response.token)",
        ])

        XCTAssertEqual(devices.count, 1)
        XCTAssertEqual(devices.first?.id, response.deviceID)
        XCTAssertEqual(devices.first?.name, "iPhone")
        XCTAssertEqual(authorizedDevice?.id, response.deviceID)
    }

    func testRevokingDeviceRemovesItAndRejectsBearerToken() async throws {
        let store = AgentPairingStore(clock: { Date(timeIntervalSince1970: 400) })
        let code = await store.startPairingWindow()

        let response = try await store.pairDevice(
            AgentPairRequest(deviceName: "iPhone", pairingCode: code),
            baseURL: "http://localhost:41731",
            serverName: "Mac"
        )

        try await store.revokeDevice(id: response.deviceID)

        let devices = await store.devices()
        let authorizedDevice = await store.authorizedDevice(headers: [
            "Authorization": "Bearer \(response.token)",
        ])

        XCTAssertTrue(devices.isEmpty)
        XCTAssertNil(authorizedDevice)
    }
}
