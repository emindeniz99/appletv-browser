import Foundation
import Testing

@testable import BrowserRemote

/// What the server wrote on one stream.
private final class FakeStream: H3SendStream {
    var bytes: [UInt8] = []
    var finished = false

    func send(_ bytes: [UInt8], fin: Bool) {
        self.bytes += bytes
        if fin { finished = true }
    }
}

/// A QUIC connection in memory: records the server's streams, datagrams and the error it closed with.
private final class FakeTransport: H3Transport {
    var unidirectional: [FakeStream] = []
    var datagrams: [[UInt8]] = []
    var closedWith: UInt64?

    func openUnidirectionalStream() -> H3SendStream? {
        let stream = FakeStream()
        unidirectional.append(stream)
        return stream
    }

    func sendDatagram(_ bytes: [UInt8]) { datagrams.append(bytes) }
    func closeConnection(errorCode: UInt64, reason: String) { closedWith = errorCode }
}

/// One server connection with a client's side to drive it, as WebKit 27.2 drove the prototype
/// (docs/research/2026-11-08-webtransport-remote.md): its control stream with SETTINGS on stream 2,
/// the extended CONNECT on stream 0, then its WebTransport streams.
private final class Harness {
    let transport = FakeTransport()
    let connection: WebTransportServerConnection
    var requests: [WebTransportSessionRequest] = []
    var accept = true
    var streams: [(WebTransportStream, [UInt8], Bool)] = []
    var datagrams: [(UInt64, [UInt8])] = []
    var closedSessions: [UInt64] = []
    var responses: [UInt64: FakeStream] = [:]

    init() {
        connection = WebTransportServerConnection(transport: transport)
        connection.onSessionRequest = { [unowned self] in
            requests.append($0)
            return accept
        }
        connection.onStream = { [unowned self] stream in
            let index = streams.count
            streams.append((stream, [], false))
            stream.onData = { [unowned self] bytes, fin in
                streams[index].1 += bytes
                streams[index].2 = streams[index].2 || fin
            }
        }
        connection.onDatagram = { [unowned self] in datagrams.append(($0, $1)) }
        connection.onSessionClosed = { [unowned self] in closedSessions.append($0) }
        connection.start()
    }

    func open(_ id: UInt64) {
        let isBidirectional = id & 0x2 == 0
        let stream = FakeStream()
        if isBidirectional { responses[id] = stream }
        connection.streamOpened(id: id, sender: isBidirectional ? stream : nil)
    }

    func clientSettings() {
        open(2)
        connection.streamReceived(
            id: 2, bytes: VarInt.encode(H3StreamType.control) + H3Frame.settings([(0x33, 1), (0xc671_706a, 1)]),
            fin: false)
    }

    /// The CONNECT WebKit sends, with `extra` fields.
    func connect(
        id: UInt64 = 0, method: String = "CONNECT", path: String = "/tvremote/v1", extra: [HeaderField] = []
    ) {
        open(id)
        let fields: [HeaderField] =
            [
                (":method", method), (":scheme", "https"), (":authority", "127.0.0.1:47801"), (":path", path),
                (":protocol", "webtransport"), ("origin", "https://loader.example"),
            ] + extra
        connection.streamReceived(
            id: id, bytes: H3Frame.encode(type: H3FrameType.headers, payload: QPACK.encodeFieldSection(fields)),
            fin: false)
    }

    /// The `:status` of the response on stream `id`.
    func status(_ id: UInt64) -> String? { headers(id)?.first { $0.name == ":status" }?.value }

    func headers(_ id: UInt64) -> [HeaderField]? {
        guard var bytes = responses[id]?.bytes,
            case .frame(let type, let payload) = H3Frame.next(from: &bytes, maxPayload: 1 << 16),
            type == H3FrameType.headers
        else { return nil }
        return try? QPACK.decodeFieldSection(payload)
    }
}

@Suite struct VarIntTests {
    @Test("Variable-length integers read and write as RFC 9000's examples, at every length")
    func examples() {
        let examples: [([UInt8], UInt64)] = [
            ([0xc2, 0x19, 0x7c, 0x5e, 0xff, 0x14, 0xe8, 0x8c], 151_288_809_941_952_652),
            ([0x9d, 0x7f, 0x3e, 0x7d], 494_878_333), ([0x7b, 0xbd], 15_293), ([0x25], 37),
        ]
        for (bytes, value) in examples {
            var reader = ByteReader(bytes)
            #expect(reader.varint() == value)
            #expect(VarInt.encode(value) == bytes)
        }
        for value: UInt64 in [0, 63, 64, 16_383, 16_384, (1 << 30) - 1, 1 << 30, VarInt.max] {
            var reader = ByteReader(VarInt.encode(value))
            #expect(reader.varint() == value && reader.isAtEnd, "\(value)")
        }
    }

    @Test("A short read leaves the position, so the stream can wait for more bytes")
    func shortRead() {
        var reader = ByteReader([0x9d, 0x7f])
        #expect(reader.varint() == nil && reader.position == 0)
        #expect(reader.take(3) == nil && reader.position == 0)
        #expect(reader.take(UInt64.max) == nil)
    }
}

@Suite struct QPACKTests {
    @Test("The generated tables are RFC 9204's static table and RFC 7541's Huffman code")
    func tables() throws {
        #expect(QPACKTables.staticTable.count == 99)
        #expect(QPACKTables.staticTable[0] == (":authority", ""))
        #expect(QPACKTables.staticTable[15] == (":method", "CONNECT"))
        #expect(QPACKTables.staticTable[98] == ("x-frame-options", "sameorigin"))
        #expect(QPACKTables.huffmanCodes.count == 257)
        // RFC 7541, C.4.1: "www.example.com" Huffman-coded.
        let coded: [UInt8] = [0xf1, 0xe3, 0xc2, 0xe5, 0xf2, 0x3a, 0x6b, 0xa0, 0xab, 0x90, 0xf4, 0xff]
        #expect(String(decoding: try Huffman.decode(coded), as: UTF8.self) == "www.example.com")
    }

    @Test("A CONNECT field section round-trips, and Huffman-coded values decode")
    func roundTrip() throws {
        let fields: [HeaderField] = [
            (":method", "CONNECT"), (":protocol", "webtransport"), (":authority", "tv.local:47801"),
            ("origin", "https://loader.example"), ("wt-available-protocols", ""),
        ]
        let decoded = try QPACK.decodeFieldSection(QPACK.encodeFieldSection(fields))
        #expect(decoded.map { "\($0.name)=\($0.value)" } == fields.map { "\($0.name)=\($0.value)" })
        // A literal with the name reference :authority (index 0) and a Huffman-coded value.
        let block: [UInt8] = [0, 0, 0x50, 0x8c, 0xf1, 0xe3, 0xc2, 0xe5, 0xf2, 0x3a, 0x6b, 0xa0, 0xab, 0x90, 0xf4, 0xff]
        #expect(try QPACK.decodeFieldSection(block).first?.value == "www.example.com")
    }

    @Test("References to a dynamic table are refused: this server's capacity is 0")
    func noDynamicTable() {
        #expect(throws: QPACKError.dynamicTableReference) { try QPACK.decodeFieldSection([0x01, 0x00]) }
        #expect(throws: QPACKError.dynamicTableReference) { try QPACK.decodeFieldSection([0, 0, 0x80]) }
        #expect(throws: QPACKError.dynamicTableReference) { try QPACK.decodeFieldSection([0, 0, 0x10]) }
        #expect(throws: QPACKError.badStaticIndex(99)) { try QPACK.decodeFieldSection([0, 0, 0xff, 0x24]) }
    }

    @Test("A field section larger than 8 KB is refused")
    func tooLarge() {
        let fields = (0..<40).map { ("x-\($0)", String(repeating: "a", count: 300)) as HeaderField }
        #expect(throws: QPACKError.tooLarge) { try QPACK.decodeFieldSection(QPACK.encodeFieldSection(fields)) }
    }
}

@Suite struct WebTransportConnectionTests {
    @Test("SETTINGS offer extended CONNECT, HTTP datagrams and both WebTransport drafts browsers need")
    func settings() throws {
        let harness = Harness()
        var bytes = try #require(harness.transport.unidirectional.first).bytes
        var reader = ByteReader(bytes)
        #expect(reader.varint() == H3StreamType.control)
        bytes.removeFirst(reader.position)
        guard case .frame(let type, let payload) = H3Frame.next(from: &bytes, maxPayload: 4096) else {
            Issue.record("no SETTINGS frame")
            return
        }
        #expect(type == H3FrameType.settings)
        let settings = Dictionary(try #require(H3Frame.parseSettings(payload)), uniquingKeysWith: { $1 })
        // WebKit 27.2 fails without ENABLE_CONNECT_PROTOCOL or the draft-07 setting; Chrome 157
        // offers only draft-02 (measured 2026-11-08).
        #expect(settings[0x08] == 1)
        #expect(settings[0x33] == 1)
        #expect(settings[0x2b60_3742] == 1, "draft-02, for Chrome")
        #expect(settings[0xc671_706a] == 1, "draft-07, for WebKit")
        #expect(settings[0x01] == 0 && settings[0x07] == 0, "no QPACK dynamic table")
    }

    @Test("An extended CONNECT for webtransport opens a session the application accepted")
    func connect() {
        let harness = Harness()
        harness.clientSettings()
        harness.connect()
        #expect(harness.status(0) == "200")
        #expect(harness.connection.sessions == [0])
        let request = harness.requests.first
        #expect(request?.path == "/tvremote/v1")
        #expect(request?.authority == "127.0.0.1:47801")
        #expect(request?.origin == "https://loader.example")
        #expect(harness.headers(0)?.contains { $0.name == "sec-webtransport-http3-draft" } == false)
    }

    @Test("Chrome's draft-02 CONNECT gets the draft echo it checks")
    func draft02() {
        let harness = Harness()
        harness.connect(extra: [("sec-webtransport-http3-draft02", "1")])
        #expect(harness.headers(0)?.contains { $0 == ("sec-webtransport-http3-draft", "draft02") } == true)
    }

    @Test("A refused session, a plain request and a second session get 404")
    func refused() {
        let harness = Harness()
        harness.accept = false
        harness.connect()
        #expect(harness.status(0) == "404" && harness.responses[0]?.finished == true)
        #expect(harness.connection.sessions.isEmpty)
        harness.accept = true
        harness.connect(id: 4, method: "GET")
        #expect(harness.status(4) == "404")
        harness.connect(id: 8)
        harness.connect(id: 12)
        #expect(harness.status(8) == "200" && harness.status(12) == "404", "one session per connection")
    }

    @Test("A bidirectional stream that starts with 0x41 and the session ID is the session's, read byte by byte")
    func webTransportStream() throws {
        let harness = Harness()
        harness.connect()
        harness.open(4)
        for byte in [0x40, 0x41, 0x00] + Array("hello".utf8) {
            harness.connection.streamReceived(id: 4, bytes: [byte], fin: false)
        }
        harness.connection.streamReceived(id: 4, bytes: [], fin: true)
        let (stream, bytes, fin) = try #require(harness.streams.first)
        #expect(stream.sessionID == 0 && stream.isBidirectional && stream.streamID == 4)
        #expect(String(decoding: bytes, as: UTF8.self) == "hello" && fin)
        // The answer goes out on the same stream, unframed.
        stream.send(Array("hi".utf8))
        #expect(harness.responses[4]?.bytes == Array("hi".utf8))
    }

    @Test("A stream for a session that does not exist is read away; a unidirectional one (0x54) is the session's")
    func otherStreams() {
        let harness = Harness()
        harness.connect()
        harness.open(8)
        harness.connection.streamReceived(id: 8, bytes: [0x40, 0x41, 0x04] + Array("x".utf8), fin: true)
        #expect(harness.streams.isEmpty)
        harness.open(6)
        harness.connection.streamReceived(id: 6, bytes: [0x40, 0x54, 0x00, 0x61], fin: true)
        #expect(harness.streams.count == 1 && harness.streams.first?.0.isBidirectional == false)
        #expect(harness.streams.first?.1 == [0x61])
    }

    @Test("Datagrams carry the quarter stream ID; one for an unknown session is dropped")
    func datagrams() {
        let harness = Harness()
        harness.connect(id: 4)
        harness.connection.datagramReceived([0x01] + Array("ping".utf8))
        harness.connection.datagramReceived([0x02] + Array("lost".utf8))
        #expect(harness.datagrams.count == 1 && harness.datagrams.first?.0 == 4)
        #expect(harness.datagrams.first?.1 == Array("ping".utf8))
        harness.connection.sendDatagram(sessionID: 4, payload: [9])
        #expect(harness.transport.datagrams == [[0x01, 9]])
    }

    @Test("The server ends a session with WT_CLOSE_SESSION and its code; the client can end it too")
    func closeSession() {
        let harness = Harness()
        harness.connect()
        harness.connection.closeSession(0, code: 4401, reason: "")
        #expect(harness.closedSessions == [0] && harness.connection.sessions.isEmpty)
        var bytes = harness.responses[0]?.bytes ?? []
        _ = H3Frame.next(from: &bytes, maxPayload: 4096)  // the 200
        guard case .frame(let type, let capsule) = H3Frame.next(from: &bytes, maxPayload: 4096) else {
            Issue.record("no capsule")
            return
        }
        #expect(type == H3FrameType.data)
        #expect(capsule == VarInt.encode(Capsule.wtCloseSession) + [4, 0, 0, 0x11, 0x31])
        #expect(harness.responses[0]?.finished == true)

        let other = Harness()
        other.connect()
        let close = VarInt.encode(Capsule.wtCloseSession) + [4, 0, 0, 0, 0]
        other.connection.streamReceived(
            id: 0, bytes: H3Frame.encode(type: H3FrameType.data, payload: close), fin: false)
        #expect(other.closedSessions == [0])
        let third = Harness()
        third.connect()
        third.connection.streamReceived(id: 0, bytes: [], fin: true)
        #expect(third.closedSessions == [0], "FIN on the CONNECT stream ends the session")
    }

    @Test(
        "Limits close the connection: header frames over 8 KB, more than 32 streams, a control stream without SETTINGS")
    func limits() {
        let large = Harness()
        large.open(0)
        large.connection.streamReceived(
            id: 0, bytes: VarInt.encode(H3FrameType.headers) + VarInt.encode(9_000), fin: false)
        #expect(large.transport.closedWith == H3Error.excessiveLoad, "refused from the length alone")

        let many = Harness()
        for index in 0..<33 { many.open(UInt64(index * 4)) }
        #expect(many.transport.closedWith == H3Error.excessiveLoad)

        let noSettings = Harness()
        noSettings.open(2)
        noSettings.connection.streamReceived(
            id: 2, bytes: VarInt.encode(H3StreamType.control) + H3Frame.encode(type: H3FrameType.goaway, payload: [0]),
            fin: false)
        #expect(noSettings.transport.closedWith == H3Error.missingSettings)

        let closedSession = Harness()
        closedSession.connect()
        closedSession.open(2)
        closedSession.connection.streamReceived(id: 2, bytes: [0x00], fin: true)
        #expect(closedSession.transport.closedWith == H3Error.generalProtocolError, "a control stream must stay open")
        #expect(closedSession.closedSessions == [0])
    }
}
