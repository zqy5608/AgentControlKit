import XCTest
@testable import AgentControlLAN

final class AgentWebSocketClientTests: XCTestCase {
    func testConsumesMaskedClientPingFrame() throws {
        var buffer = maskedClientFrame(opcode: .ping, payload: Data("ok".utf8))

        let frame = try AgentWebSocketClient.consumeClientFrame(from: &buffer)

        XCTAssertEqual(frame, AgentWebSocketIncomingFrame(opcode: .ping, payload: Data("ok".utf8)))
        XCTAssertTrue(buffer.isEmpty)
    }

    func testLeavesIncompleteClientFrameBuffered() throws {
        let frame = maskedClientFrame(opcode: .close, payload: Data([0x03, 0xE8]))
        var buffer = Data(frame.prefix(3))

        XCTAssertNil(try AgentWebSocketClient.consumeClientFrame(from: &buffer))
        XCTAssertEqual(buffer, Data(frame.prefix(3)))
    }

    func testRejectsUnmaskedClientFrame() {
        var buffer = AgentWebSocketClient.serverFrame(opcode: .ping, payload: Data("bad".utf8))

        XCTAssertThrowsError(try AgentWebSocketClient.consumeClientFrame(from: &buffer))
    }

    func testServerFramesAreUnmasked() {
        let frame = AgentWebSocketClient.serverFrame(opcode: .text, payload: Data("hello".utf8))

        XCTAssertEqual(frame.first, 0x81)
        XCTAssertEqual(frame.dropFirst().first, 5)
        XCTAssertEqual(Data(frame.dropFirst(2)), Data("hello".utf8))
    }

    private func maskedClientFrame(
        opcode: AgentWebSocketOpcode,
        payload: Data,
        mask: [UInt8] = [0x01, 0x02, 0x03, 0x04]
    ) -> Data {
        var frame = Data([0x80 | opcode.rawValue])
        let count = payload.count
        if count < 126 {
            frame.append(0x80 | UInt8(count))
        } else if count <= UInt16.max {
            frame.append(0x80 | 126)
            frame.appendNetworkOrder(UInt16(count))
        } else {
            frame.append(0x80 | 127)
            frame.appendNetworkOrder(UInt64(count))
        }
        frame.append(contentsOf: mask)
        frame.append(contentsOf: payload.enumerated().map { index, byte in
            byte ^ mask[index % 4]
        })
        return frame
    }
}

private extension Data {
    mutating func appendNetworkOrder<T: FixedWidthInteger>(_ value: T) {
        var bigEndianValue = value.bigEndian
        Swift.withUnsafeBytes(of: &bigEndianValue) { bytes in
            append(contentsOf: bytes)
        }
    }
}
