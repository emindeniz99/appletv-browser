//
//  WebSocketFrame.swift
//  BrowserRemote
//
//  The small part of RFC 6455 the remote needs. A client's frames must be masked, final (the panel
//  never fragments), and of a known opcode; anything else closes the connection. The server's own
//  frames are never masked.
//

import CryptoKit
import Foundation

public enum WebSocket {
    public enum Opcode: UInt8, Sendable {
        case text = 1
        case binary = 2
        case close = 8
        case ping = 9
        case pong = 10
    }

    public struct Frame: Sendable, Equatable {
        public var opcode: Opcode
        public var payload: [UInt8]

        public init(opcode: Opcode, payload: [UInt8]) {
            self.opcode = opcode
            self.payload = payload
        }
    }

    public enum Decode: Sendable, Equatable {
        case incomplete
        /// Unmasked, fragmented, reserved bits, an unknown opcode or a control frame over 125 bytes.
        case protocolError
        case tooLarge
        case frame(Frame, consumed: Int)
    }

    /// The largest payload the server reads from a client; the panel's messages are far smaller.
    public static let maxClientPayload = 16 * 1024

    public static func decode(_ buffer: [UInt8], maxPayload: Int = maxClientPayload) -> Decode {
        guard buffer.count >= 2 else { return .incomplete }
        let isFinal = buffer[0] & 0x80 != 0
        let reserved = buffer[0] & 0x70
        let isMasked = buffer[1] & 0x80 != 0
        guard isFinal, reserved == 0, isMasked, let opcode = Opcode(rawValue: buffer[0] & 0x0F) else {
            return .protocolError
        }
        var headerLength = 2
        var length = Int(buffer[1] & 0x7F)
        if length == 126 {
            guard buffer.count >= 4 else { return .incomplete }
            length = Int(buffer[2]) << 8 | Int(buffer[3])
            headerLength = 4
        } else if length == 127 {
            guard buffer.count >= 10 else { return .incomplete }
            var value: UInt64 = 0
            for index in 2..<10 { value = value << 8 | UInt64(buffer[index]) }
            guard value <= UInt64(maxPayload) else { return .tooLarge }
            length = Int(value)
            headerLength = 10
        }
        if opcode.rawValue >= 8, length > 125 { return .protocolError }
        guard length <= maxPayload else { return .tooLarge }
        let total = headerLength + 4 + length
        guard buffer.count >= total else { return .incomplete }
        let mask = Array(buffer[headerLength..<headerLength + 4])
        var payload = [UInt8](repeating: 0, count: length)
        for index in 0..<length { payload[index] = buffer[headerLength + 4 + index] ^ mask[index % 4] }
        return .frame(Frame(opcode: opcode, payload: payload), consumed: total)
    }

    /// A server frame: final and unmasked.
    public static func encode(_ frame: Frame) -> [UInt8] {
        var bytes: [UInt8] = [0x80 | frame.opcode.rawValue]
        let length = frame.payload.count
        if length < 126 {
            bytes.append(UInt8(length))
        } else if length <= 0xFFFF {
            bytes += [126, UInt8(length >> 8), UInt8(length & 0xFF)]
        } else {
            bytes.append(127)
            for shift in stride(from: 56, through: 0, by: -8) {
                bytes.append(UInt8((UInt64(length) >> UInt64(shift)) & 0xFF))
            }
        }
        return bytes + frame.payload
    }

    /// A client frame, masked with `mask`, for tests and the test script's counterpart.
    public static func encodeMasked(_ frame: Frame, mask: [UInt8]) -> [UInt8] {
        var plain = encode(frame)
        let headerLength = plain.count - frame.payload.count
        plain[1] |= 0x80
        let masked = frame.payload.enumerated().map { $0.element ^ mask[$0.offset % 4] }
        return Array(plain[0..<headerLength]) + mask + masked
    }

    /// A close frame with `code`.
    public static func close(code: UInt16) -> [UInt8] {
        encode(Frame(opcode: .close, payload: [UInt8(code >> 8), UInt8(code & 0xFF)]))
    }

    /// The `Sec-WebSocket-Accept` value for the client's `Sec-WebSocket-Key`.
    public static func accept(key: String) -> String {
        let digest = Insecure.SHA1.hash(data: Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8))
        return Data(digest).base64EncodedString()
    }

    /// The 101 response that accepts the upgrade and picks the remote's protocol.
    public static func handshakeResponse(key: String, protocolName: String) -> [UInt8] {
        Array(
            ("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                + "Sec-WebSocket-Accept: \(accept(key: key))\r\nSec-WebSocket-Protocol: \(protocolName)\r\n\r\n").utf8)
    }
}
