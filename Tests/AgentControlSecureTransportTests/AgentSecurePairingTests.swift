import AgentControlSecureTransport
import XCTest

final class AgentSecurePairingTests: XCTestCase {
    func testPairingPayloadRejectsExpiredCode() throws {
        let payload = AgentSecurePairingPayload(
            connectionURL: URL(string: "wss://relay.example/relay")!,
            sessionID: "session-1",
            hostDeviceID: "host-1",
            hostIdentityPublicKey: "public-key",
            expiresAt: Date(timeIntervalSince1970: 10)
        )

        XCTAssertThrowsError(try payload.validate(now: Date(timeIntervalSince1970: 11))) { error in
            XCTAssertEqual(error as? AgentSecurePairingValidationError, .expired)
        }
    }

    func testTranscriptIncludesAgentControlLabel() {
        let transcript = AgentSecureTranscript.bytes(
            sessionID: "session-1",
            mode: .firstPairing,
            hostDeviceID: "host-1",
            clientDeviceID: "client-1",
            hostIdentityPublicKey: "host-key",
            clientIdentityPublicKey: "client-key",
            hostEphemeralPublicKey: "host-ephemeral",
            clientEphemeralPublicKey: "client-ephemeral"
        )

        XCTAssertTrue(String(decoding: transcript, as: UTF8.self).contains(AgentSecureTransport.transcriptLabel))
    }
}
