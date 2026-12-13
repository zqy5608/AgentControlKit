import AgentControlCore
import Foundation
import Network

enum AgentWebSocketOpcode: UInt8 {
    case continuation = 0x0
    case text = 0x1
    case binary = 0x2
    case close = 0x8
    case ping = 0x9
    case pong = 0xA
}

struct AgentWebSocketIncomingFrame: Equatable {
    let opcode: AgentWebSocketOpcode
    let payload: Data
}

enum AgentWebSocketProtocolError: Error {
    case invalidOpcode(UInt8)
    case unmaskedClientFrame
    case payloadTooLarge
}

final class AgentWebSocketClient: @unchecked Sendable {
    let id: UUID
    var onDisconnect: (@Sendable (UUID) -> Void)?

    private let connection: NWConnection
    private let encoder: JSONEncoder

    init(id: UUID, connection: NWConnection) {
        self.id = id
        self.connection = connection
        self.encoder = JSONEncoder()
        self.encoder.dateEncodingStrategy = .iso8601
        self.encoder.outputFormatting = [.sortedKeys]
        observeState()
        receiveFrames()
    }

    func send(event: AgentGatewayEvent) {
        guard let payload = try? encoder.encode(event) else { return }
        connection.send(content: Self.serverFrame(opcode: .text, payload: payload), completion: .contentProcessed { [weak self] error in
            guard let self, error != nil else { return }
            self.connection.cancel()
        })
    }

    func cancel() {
        connection.cancel()
    }

    private func observeState() {
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .failed, .cancelled:
                self.onDisconnect?(self.id)
            default:
                break
            }
        }
    }

    private func receiveFrames(buffer: Data = Data()) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            guard error == nil, !isComplete else {
                self.connection.cancel()
                return
            }

            var updatedBuffer = buffer
            if let data {
                updatedBuffer.append(data)
            }

            do {
                while let frame = try Self.consumeClientFrame(from: &updatedBuffer) {
                    self.handle(frame)
                }
                self.receiveFrames(buffer: updatedBuffer)
            } catch {
                self.sendClose(code: 1002)
            }
        }
    }

    private func handle(_ frame: AgentWebSocketIncomingFrame) {
        switch frame.opcode {
        case .close:
            sendClose(payload: frame.payload)
        case .ping:
            sendPong(payload: frame.payload)
        case .pong, .text, .binary, .continuation:
            break
        }
    }

    private func sendPong(payload: Data) {
        connection.send(content: Self.serverFrame(opcode: .pong, payload: payload), completion: .contentProcessed { [weak self] error in
            guard let self, error != nil else { return }
            self.connection.cancel()
        })
    }

    private func sendClose(code: UInt16) {
        var payload = Data()
        payload.appendNetworkOrder(code)
        sendClose(payload: payload)
    }

    private func sendClose(payload: Data) {
        connection.send(content: Self.serverFrame(opcode: .close, payload: payload), completion: .contentProcessed { [weak self] _ in
            self?.connection.cancel()
        })
    }

    static func serverFrame(opcode: AgentWebSocketOpcode, payload: Data) -> Data {
        var frame = Data([0x80 | opcode.rawValue])
        let count = payload.count
        if count < 126 {
            frame.append(UInt8(count))
        } else if count <= UInt16.max {
            frame.append(126)
            frame.appendNetworkOrder(UInt16(count))
        } else {
            frame.append(127)
            frame.appendNetworkOrder(UInt64(count))
        }
        frame.append(payload)
        return frame
    }

    static func consumeClientFrame(from buffer: inout Data) throws -> AgentWebSocketIncomingFrame? {
        guard buffer.count >= 2 else { return nil }

        let firstByte = buffer[buffer.startIndex]
        let secondByte = buffer[buffer.index(after: buffer.startIndex)]
        let rawOpcode = firstByte & 0x0F
        guard let opcode = AgentWebSocketOpcode(rawValue: rawOpcode) else {
            throw AgentWebSocketProtocolError.invalidOpcode(rawOpcode)
        }

        guard secondByte & 0x80 != 0 else {
            throw AgentWebSocketProtocolError.unmaskedClientFrame
        }

        var headerLength = 2
        var payloadLength = UInt64(secondByte & 0x7F)

        if payloadLength == 126 {
            guard buffer.count >= 4 else { return nil }
            let firstLengthByte = UInt64(buffer[buffer.index(buffer.startIndex, offsetBy: 2)])
            let secondLengthByte = UInt64(buffer[buffer.index(buffer.startIndex, offsetBy: 3)])
            payloadLength = (firstLengthByte << 8) | secondLengthByte
            headerLength = 4
        } else if payloadLength == 127 {
            guard buffer.count >= 10 else { return nil }
            payloadLength = 0
            for offset in 2..<10 {
                payloadLength = (payloadLength << 8) | UInt64(buffer[buffer.index(buffer.startIndex, offsetBy: offset)])
            }
            headerLength = 10
        }

        guard payloadLength <= UInt64(Int.max) else {
            throw AgentWebSocketProtocolError.payloadTooLarge
        }

        let maskOffset = headerLength
        let payloadOffset = maskOffset + 4
        let payloadCount = Int(payloadLength)
        guard buffer.count >= payloadOffset + payloadCount else { return nil }

        let mask = (0..<4).map { buffer[buffer.index(buffer.startIndex, offsetBy: maskOffset + $0)] }
        let maskedPayload = (0..<payloadCount).map { index in
            buffer[buffer.index(buffer.startIndex, offsetBy: payloadOffset + index)] ^ mask[index % 4]
        }

        let consumedEndIndex = buffer.index(buffer.startIndex, offsetBy: payloadOffset + payloadCount)
        buffer.removeSubrange(buffer.startIndex..<consumedEndIndex)

        return AgentWebSocketIncomingFrame(opcode: opcode, payload: Data(maskedPayload))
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
