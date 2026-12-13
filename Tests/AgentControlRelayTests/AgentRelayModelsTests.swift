import AgentControlRelay
import XCTest

final class AgentRelayModelsTests: XCTestCase {
    func testHTTPBaseURLBuildsWebSocketSessionURL() throws {
        let config = AgentRelayConfiguration(baseURL: URL(string: "https://relay.example/custom")!)

        let url = try config.webSocketURL(sessionID: "abc")

        XCTAssertEqual(url.absoluteString, "wss://relay.example/custom/abc")
    }

    func testMissingSessionIDIsRejected() {
        let config = AgentRelayConfiguration(baseURL: URL(string: "wss://relay.example/relay")!)

        XCTAssertThrowsError(try config.webSocketURL(sessionID: " ")) { error in
            XCTAssertEqual(error as? AgentRelayConfigurationError, .missingSessionID)
        }
    }
}
