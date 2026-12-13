import AgentControlCore
import AgentControlLAN
import XCTest

final class AgentPairingInviteTests: XCTestCase {
    func testInviteRoundTripsURLPayload() throws {
        let invite = AgentPairingInvite(
            serverName: "Qingyi Mac",
            baseURL: try XCTUnwrap(URL(string: "http://192.168.0.18:41731")),
            pairingCode: "123456"
        )

        let decoded = try XCTUnwrap(AgentPairingInvite(url: invite.url))

        XCTAssertEqual(decoded.serverName, "Qingyi Mac")
        XCTAssertEqual(decoded.baseURL.absoluteString, "http://192.168.0.18:41731")
        XCTAssertEqual(decoded.pairingCode, "123456")
        XCTAssertEqual(decoded.transport, .localNetwork)
    }

    func testInviteRejectsUnsupportedScheme() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/pair?baseURL=http://192.168.0.18:41731&code=123456"))
        XCTAssertNil(AgentPairingInvite(url: url))
    }

    func testInviteNormalizesBaseURL() throws {
        let url = try XCTUnwrap(URL(string: "agentcontrol://pair?name=Mac&baseURL=http%3A%2F%2F192.168.0.18%3A41731%2Fv1%2Fpair&code=123456"))
        let invite = try XCTUnwrap(AgentPairingInvite(url: url))

        XCTAssertEqual(invite.baseURL.absoluteString, "http://192.168.0.18:41731")
    }

    func testLegacyInviteWithoutTransportDefaultsToLocalNetwork() throws {
        let url = try XCTUnwrap(URL(string: "agentcontrol://pair?name=Mac&baseURL=http%3A%2F%2F192.168.0.18%3A41731&code=123456"))
        let invite = try XCTUnwrap(AgentPairingInvite(url: url))

        XCTAssertEqual(invite.transport, .localNetwork)
    }
}
