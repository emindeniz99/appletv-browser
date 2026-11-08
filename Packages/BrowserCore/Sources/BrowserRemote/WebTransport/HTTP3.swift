//
//  HTTP3.swift
//  BrowserRemote
//
//  Wire constants and frames of HTTP/3 (RFC 9114), extended CONNECT (RFC 9220), HTTP datagrams
//  and capsules (RFC 9297), and WebTransport over HTTP/3 (draft-ietf-webtrans-http3), as far as
//  the secure phone remote needs them. Which settings each browser needs was measured on
//  2026-11-08 (docs/research/2026-11-08-webtransport-remote.md).
//

enum H3StreamType {
    static let control: UInt64 = 0x00
    static let push: UInt64 = 0x01
    static let qpackEncoder: UInt64 = 0x02
    static let qpackDecoder: UInt64 = 0x03
    /// A WebTransport unidirectional stream: this type, the session ID, then the payload.
    static let webTransportUni: UInt64 = 0x54
}

enum H3FrameType {
    static let data: UInt64 = 0x00
    static let headers: UInt64 = 0x01
    static let settings: UInt64 = 0x04
    static let pushPromise: UInt64 = 0x05
    static let goaway: UInt64 = 0x07
    /// Not a frame: on a client's bidirectional stream this value, then a session ID, starts a
    /// WebTransport stream whose bytes run unframed to the end.
    static let webTransportStream: UInt64 = 0x41

    static func name(_ type: UInt64) -> String {
        switch type {
        case data: "DATA"
        case headers: "HEADERS"
        case settings: "SETTINGS"
        case pushPromise: "PUSH_PROMISE"
        case goaway: "GOAWAY"
        default: hex(type)
        }
    }
}

enum H3Setting {
    static let qpackMaxTableCapacity: UInt64 = 0x01
    static let qpackBlockedStreams: UInt64 = 0x07
    /// RFC 9220: extended CONNECT. WebKit refuses a server without it.
    static let enableConnectProtocol: UInt64 = 0x08
    /// RFC 9297.
    static let h3Datagram: UInt64 = 0x33
    /// draft-02, the only WebTransport setting Chrome 157 offers.
    static let enableWebTransportDraft02: UInt64 = 0x2b60_3742
    /// draft-07's SETTINGS_WEBTRANSPORT_MAX_SESSIONS, which WebKit 27.2 needs.
    static let webTransportMaxSessionsDraft07: UInt64 = 0xc671_706a
    /// draft-17's WT_ENABLED.
    static let wtEnabled: UInt64 = 0x20b8_933b
}

enum Capsule {
    static let wtCloseSession: UInt64 = 0x2843
}

enum H3Error {
    static let noError: UInt64 = 0x100
    static let generalProtocolError: UInt64 = 0x101
    static let excessiveLoad: UInt64 = 0x107
    static let frameUnexpected: UInt64 = 0x105
    static let frameError: UInt64 = 0x106
    static let missingSettings: UInt64 = 0x10a
    static let qpackDecompressionFailed: UInt64 = 0x200
}

enum H3Frame {
    static func encode(type: UInt64, payload: [UInt8]) -> [UInt8] {
        VarInt.encode(type) + VarInt.encode(UInt64(payload.count)) + payload
    }

    static func settings(_ pairs: [(UInt64, UInt64)]) -> [UInt8] {
        encode(type: H3FrameType.settings, payload: pairs.flatMap { VarInt.encode($0.0) + VarInt.encode($0.1) })
    }

    static func parseSettings(_ payload: [UInt8]) -> [(UInt64, UInt64)]? {
        var reader = ByteReader(payload)
        var pairs: [(UInt64, UInt64)] = []
        while !reader.isAtEnd {
            guard let id = reader.varint(), let value = reader.varint() else { return nil }
            pairs.append((id, value))
        }
        return pairs
    }

    enum Next: Equatable {
        case incomplete
        /// The frame's length is over the limit: the stream must be closed.
        case tooLarge
        case frame(type: UInt64, payload: [UInt8])
    }

    /// Removes one whole frame from the front of `buffer`. A frame longer than `maxPayload` is
    /// refused as soon as its length is read, before its bytes arrive.
    static func next(from buffer: inout [UInt8], maxPayload: Int) -> Next {
        var reader = ByteReader(buffer)
        guard let type = reader.varint(), let length = reader.varint() else { return .incomplete }
        guard length <= UInt64(maxPayload) else { return .tooLarge }
        guard let payload = reader.take(length) else { return .incomplete }
        buffer.removeFirst(reader.position)
        return .frame(type: type, payload: payload)
    }
}
