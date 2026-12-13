import AgentControlCore
import XCTest

final class AgentBridgeModelsTests: XCTestCase {
    func testLocalMacBridgeDescriptorUsesStableCleanRoomCapabilities() {
        let descriptor = AgentBridgeDescriptor.localMacBridge(
            serverName: "MacBook",
            baseURL: "http://192.168.1.44:41731",
            includesGitWorkspaceActions: true,
            includesTelegramSubscriptions: true
        )

        XCTAssertEqual(descriptor.productName, "Agent Control")
        XCTAssertEqual(descriptor.protocolVersion, 1)
        XCTAssertEqual(descriptor.transport, .localNetwork)
        XCTAssertEqual(descriptor.securityMode, .pairingCodeBearerToken)
        XCTAssertEqual(
            Set(descriptor.capabilities),
            [.codexAppServer, .gitWorkspaceActions, .localNotifications, .sessionStreaming, .telegramSubscriptions, .trustedReconnect]
        )
    }

    func testLocalMacBridgeDescriptorCanOmitOptionalCapabilities() {
        let descriptor = AgentBridgeDescriptor.localMacBridge(
            serverName: "MacBook",
            baseURL: "http://192.168.1.44:41731",
            includesGitWorkspaceActions: false,
            includesTelegramSubscriptions: false
        )

        XCTAssertFalse(descriptor.capabilities.contains(.gitWorkspaceActions))
        XCTAssertFalse(descriptor.capabilities.contains(.telegramSubscriptions))
        XCTAssertTrue(descriptor.capabilities.contains(.sessionStreaming))
        XCTAssertTrue(descriptor.capabilities.contains(.trustedReconnect))
    }
}
