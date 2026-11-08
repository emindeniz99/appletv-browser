//
//  WebTransportConnection.swift
//  BrowserRemote
//
//  The server side of one HTTP/3 connection that accepts WebTransport sessions. It knows nothing
//  of sockets: its owner feeds it the QUIC connection's streams and datagrams and gives it an
//  `H3Transport` to open streams on. Not thread-safe: call it from one serial queue
//  (`QUICListener` uses the remote server's).
//
//  Limits, each closing the connection when exceeded: 32 open streams, one session, 4 KB control
//  frames, 8 KB header frames, 4 KB of capsules on the session's stream. A stream that names no
//  open session is read and dropped.
//

protocol H3SendStream: AnyObject {
    func send(_ bytes: [UInt8], fin: Bool)
}

protocol H3Transport: AnyObject {
    func openUnidirectionalStream() -> H3SendStream?
    func sendDatagram(_ bytes: [UInt8])
    func closeConnection(errorCode: UInt64, reason: String)
}

struct WebTransportSessionRequest {
    let sessionID: UInt64
    let authority: String
    let path: String
    let origin: String?
}

final class WebTransportStream {
    let streamID: UInt64
    let sessionID: UInt64
    let isBidirectional: Bool
    /// The stream's bytes (the WebTransport header already read); `fin` marks the end.
    var onData: ((_ bytes: [UInt8], _ fin: Bool) -> Void)?
    private let sender: H3SendStream?

    init(streamID: UInt64, sessionID: UInt64, isBidirectional: Bool, sender: H3SendStream?) {
        self.streamID = streamID
        self.sessionID = sessionID
        self.isBidirectional = isBidirectional
        self.sender = sender
    }

    /// Writes on the server's half of a bidirectional stream; nothing on a unidirectional one.
    func send(_ bytes: [UInt8], fin: Bool = false) {
        sender?.send(bytes, fin: fin)
    }
}

final class WebTransportServerConnection {
    /// What this server sends. Every WebTransport generation that shares one wire format for
    /// streams and datagrams is offered: draft-02 (all Chrome 157 offers), draft-07 (which WebKit
    /// 27.2 needs) and draft-17's WT_ENABLED. No WT_INITIAL_* settings, so draft-17's session flow
    /// control stays off. Measured on 2026-11-08 by dropping one at a time
    /// (docs/research/2026-11-08-webtransport-remote.md).
    static let settings: [(UInt64, UInt64)] = [
        (H3Setting.qpackMaxTableCapacity, 0),
        (H3Setting.qpackBlockedStreams, 0),
        (H3Setting.enableConnectProtocol, 1),
        (H3Setting.h3Datagram, 1),
        (H3Setting.enableWebTransportDraft02, 1),
        (H3Setting.webTransportMaxSessionsDraft07, 1),
        (H3Setting.wtEnabled, 1),
    ]

    static let maxStreams = 32
    static let maxSessions = 1
    static let maxControlFrame = 4 * 1024
    static let maxHeadersFrame = 8 * 1024
    static let maxCapsuleBytes = 4 * 1024

    /// A CONNECT for a session: return whether to accept it (200) or not (404).
    var onSessionRequest: ((WebTransportSessionRequest) -> Bool)?
    var onSessionClosed: ((_ sessionID: UInt64) -> Void)?
    /// A WebTransport stream of an open session.
    var onStream: ((WebTransportStream) -> Void)?
    var onDatagram: ((_ sessionID: UInt64, _ payload: [UInt8]) -> Void)?

    private(set) var peerSettings: [(UInt64, UInt64)]?
    private(set) var sessions: Set<UInt64> = []
    /// Weak: the transport owns this connection.
    private weak var transport: H3Transport?
    private let log: (String) -> Void
    private var controlStream: H3SendStream?
    private var streams: [UInt64: StreamState] = [:]
    private var isClosed = false

    init(transport: H3Transport, log: @escaping (String) -> Void = { _ in }) {
        self.transport = transport
        self.log = log
    }

    /// Opens the control stream and sends SETTINGS. Call once the QUIC connection is ready.
    func start() {
        guard let control = transport?.openUnidirectionalStream() else {
            return fail(H3Error.generalProtocolError, "cannot open the control stream")
        }
        controlStream = control
        control.send(VarInt.encode(H3StreamType.control) + H3Frame.settings(Self.settings), fin: false)
    }

    // MARK: Transport events

    /// `sender` is the write half of a bidirectional stream, nil for the peer's unidirectional ones.
    func streamOpened(id: UInt64, sender: H3SendStream?) {
        guard !isClosed else { return }
        guard streams.count < Self.maxStreams else {
            return fail(H3Error.excessiveLoad, "more than \(Self.maxStreams) streams")
        }
        let isBidirectional = id & 0x2 == 0
        streams[id] = StreamState(kind: isBidirectional ? .pendingBidi : .pendingUni, sender: sender)
    }

    func streamReceived(id: UInt64, bytes: [UInt8], fin: Bool) {
        guard !isClosed, let state = streams[id] else { return }
        state.buffer += bytes
        process(id: id, state: state, fin: fin)
        if fin { streams[id] = nil }
    }

    func streamFailed(id: UInt64) {
        if case .session(let sessionID)? = streams[id]?.kind { endSession(sessionID) }
        streams[id] = nil
    }

    func datagramReceived(_ bytes: [UInt8]) {
        var reader = ByteReader(bytes)
        guard let quarterStreamID = reader.varint() else { return }
        let sessionID = quarterStreamID &* 4
        guard sessions.contains(sessionID) else { return }
        onDatagram?(sessionID, reader.rest())
    }

    /// A datagram for `sessionID`: its quarter stream ID, then the payload.
    func sendDatagram(sessionID: UInt64, payload: [UInt8]) {
        transport?.sendDatagram(VarInt.encode(sessionID / 4) + payload)
    }

    /// Ends a session from the server: WT_CLOSE_SESSION with `code` and `reason` on its CONNECT
    /// stream, then FIN.
    func closeSession(_ sessionID: UInt64, code: UInt32, reason: String) {
        guard sessions.contains(sessionID), let state = streams[sessionID] else { return }
        let value =
            [UInt8(code >> 24), UInt8(code >> 16 & 0xff), UInt8(code >> 8 & 0xff), UInt8(code & 0xff)]
            + Array(reason.utf8.prefix(256))
        let capsule = VarInt.encode(Capsule.wtCloseSession) + VarInt.encode(UInt64(value.count)) + value
        state.sender?.send(H3Frame.encode(type: H3FrameType.data, payload: capsule), fin: true)
        state.kind = .finished
        endSession(sessionID)
    }

    // MARK: Streams

    private enum Kind {
        case pendingUni
        case pendingBidi
        case control(sawSettings: Bool)
        case ignored
        case webTransportHeader(isBidirectional: Bool)
        case request
        case session(UInt64)
        case webTransport(WebTransportStream)
        case finished
    }

    private final class StreamState {
        var kind: Kind
        var buffer: [UInt8] = []
        var capsules: [UInt8] = []
        let sender: H3SendStream?

        init(kind: Kind, sender: H3SendStream?) {
            self.kind = kind
            self.sender = sender
        }
    }

    private func process(id: UInt64, state: StreamState, fin: Bool) {
        while !isClosed {
            switch state.kind {
            case .pendingUni:
                var reader = ByteReader(state.buffer)
                guard let type = reader.varint() else { return }
                state.buffer.removeFirst(reader.position)
                switch type {
                case H3StreamType.control: state.kind = .control(sawSettings: false)
                case H3StreamType.webTransportUni: state.kind = .webTransportHeader(isBidirectional: false)
                // QPACK streams carry nothing at capacity 0; push, grease and unknown types are read away.
                default: state.kind = .ignored
                }

            case .pendingBidi:
                var reader = ByteReader(state.buffer)
                guard let first = reader.varint() else { return }
                if first == H3FrameType.webTransportStream {
                    state.buffer.removeFirst(reader.position)
                    state.kind = .webTransportHeader(isBidirectional: true)
                } else {
                    state.kind = .request
                }

            case .webTransportHeader(let isBidirectional):
                var reader = ByteReader(state.buffer)
                guard let sessionID = reader.varint() else { return }
                state.buffer.removeFirst(reader.position)
                guard sessions.contains(sessionID) else {
                    state.kind = .ignored
                    continue
                }
                let stream = WebTransportStream(
                    streamID: id, sessionID: sessionID, isBidirectional: isBidirectional,
                    sender: isBidirectional ? state.sender : nil)
                state.kind = .webTransport(stream)
                onStream?(stream)

            case .webTransport(let stream):
                if !state.buffer.isEmpty || fin {
                    let bytes = state.buffer
                    state.buffer.removeAll()
                    stream.onData?(bytes, fin)
                }
                return

            case .control(let sawSettings):
                switch H3Frame.next(from: &state.buffer, maxPayload: Self.maxControlFrame) {
                case .incomplete:
                    if fin { fail(H3Error.generalProtocolError, "the peer closed its control stream") }
                    return
                case .tooLarge:
                    return fail(H3Error.excessiveLoad, "control frame over \(Self.maxControlFrame) bytes")
                case .frame(let type, let payload):
                    if !sawSettings {
                        guard type == H3FrameType.settings, let pairs = H3Frame.parseSettings(payload) else {
                            return fail(H3Error.missingSettings, "the first control frame is not SETTINGS")
                        }
                        peerSettings = pairs
                        state.kind = .control(sawSettings: true)
                    } else if type == H3FrameType.data || type == H3FrameType.headers
                        || type == H3FrameType.settings
                    {
                        return fail(H3Error.frameUnexpected, "\(H3FrameType.name(type)) on the control stream")
                    }
                }

            case .request:
                switch H3Frame.next(from: &state.buffer, maxPayload: Self.maxHeadersFrame) {
                case .incomplete:
                    return
                case .tooLarge:
                    return fail(H3Error.excessiveLoad, "request frame over \(Self.maxHeadersFrame) bytes")
                case .frame(let type, let payload):
                    if type == H3FrameType.headers {
                        handleRequestHeaders(id: id, state: state, block: payload)
                    } else if type == H3FrameType.data {
                        return fail(H3Error.frameUnexpected, "DATA before HEADERS")
                    }
                }

            case .session(let sessionID):
                switch H3Frame.next(from: &state.buffer, maxPayload: Self.maxCapsuleBytes) {
                case .incomplete:
                    if fin {
                        endSession(sessionID)
                        state.sender?.send([], fin: true)
                        state.kind = .finished
                    }
                    return
                case .tooLarge:
                    return fail(H3Error.excessiveLoad, "session stream frame over \(Self.maxCapsuleBytes) bytes")
                case .frame(let type, let payload):
                    guard type == H3FrameType.data else { continue }
                    state.capsules += payload
                    guard state.capsules.count <= Self.maxCapsuleBytes else {
                        return fail(H3Error.excessiveLoad, "capsules over \(Self.maxCapsuleBytes) bytes")
                    }
                    readCapsules(sessionID: sessionID, state: state)
                }

            case .ignored, .finished:
                state.buffer.removeAll()
                return
            }
        }
    }

    private func handleRequestHeaders(id: UInt64, state: StreamState, block: [UInt8]) {
        let fields: [HeaderField]
        do {
            fields = try QPACK.decodeFieldSection(block)
        } catch {
            return fail(H3Error.qpackDecompressionFailed, "\(error)")
        }
        func field(_ name: String) -> String? { fields.first { $0.name == name }?.value }

        let method = field(":method") ?? ""
        let token = field(":protocol") ?? ""
        let request = WebTransportSessionRequest(
            sessionID: id, authority: field(":authority") ?? "", path: field(":path") ?? "", origin: field("origin"))
        guard method == "CONNECT", token == "webtransport" || token == "webtransport-h3",
            sessions.count < Self.maxSessions, onSessionRequest?(request) ?? false
        else {
            state.sender?.send(responseHeaders([(":status", "404")]), fin: true)
            state.kind = .finished
            return
        }
        var response: [HeaderField] = [(":status", "200")]
        // Chrome's draft-02 client checks this answer; later drafts ignore it.
        if field("sec-webtransport-http3-draft02") != nil {
            response.append(("sec-webtransport-http3-draft", "draft02"))
        }
        state.sender?.send(responseHeaders(response), fin: false)
        sessions.insert(id)
        state.kind = .session(id)
    }

    private func responseHeaders(_ fields: [HeaderField]) -> [UInt8] {
        H3Frame.encode(type: H3FrameType.headers, payload: QPACK.encodeFieldSection(fields))
    }

    private func readCapsules(sessionID: UInt64, state: StreamState) {
        while true {
            var reader = ByteReader(state.capsules)
            guard let type = reader.varint(), let length = reader.varint(), reader.take(length) != nil else {
                return
            }
            state.capsules.removeFirst(reader.position)
            // WT_DRAIN_SESSION and unknown capsules need nothing.
            if type == Capsule.wtCloseSession {
                endSession(sessionID)
                state.sender?.send([], fin: true)
                state.kind = .finished
                return
            }
        }
    }

    private func endSession(_ sessionID: UInt64) {
        guard sessions.remove(sessionID) != nil else { return }
        onSessionClosed?(sessionID)
    }

    private func fail(_ code: UInt64, _ reason: String) {
        guard !isClosed else { return }
        isClosed = true
        log("HTTP/3 error \(hex(code)): \(reason)")
        for sessionID in sessions { endSession(sessionID) }
        streams.removeAll()
        transport?.closeConnection(errorCode: code, reason: reason)
    }
}
