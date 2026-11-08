//
//  QUICListener.swift
//  BrowserRemote
//
//  The Network framework side of the secure phone remote: a QUIC listener (ALPN h3) with the TV's
//  certificate. Each QUIC connection arrives as an NWConnectionGroup whose streams are
//  NWConnections; `QUICConnection` hands them to a `WebTransportServerConnection`. Public API
//  only: Network.framework's own WebTransport stack has none, so HTTP/3 and WebTransport are
//  ours (WebTransportConnection.swift).
//
//  Everything runs on the queue the owner gives, which must be serial (RemoteServer's).
//

import Foundation
import Network
import Security

/// Only touched on its queue, which every closure it gives the Network framework runs on.
final class QUICListener: @unchecked Sendable {
    /// The most QUIC connections at once; more are cancelled as they arrive.
    static let maxConnections = 4

    private let queue: DispatchQueue
    private let listener: NWListener
    private let wanted: UInt16
    private var connections: [ObjectIdentifier: QUICConnection] = [:]
    private var isCancelled = false

    /// Listening on this port, or nil when it could not open.
    var onReady: ((UInt16?) -> Void)?
    /// A new QUIC connection, before it starts: set its `h3` callbacks here.
    var onConnection: ((QUICConnection) -> Void)?
    var onRefused: ((String) -> Void)?

    init(port: UInt16, identity: sec_identity_t, queue: DispatchQueue) throws {
        self.queue = queue
        self.wanted = port
        let quic = NWProtocolQUIC.Options(alpn: ["h3"])
        quic.idleTimeout = 60_000  // ms
        // H3_DATAGRAM = 1 (which WebTransport needs) requires the max_datagram_frame_size
        // transport parameter (RFC 9297, section 2.1.1). The remote sends no datagrams.
        quic.maxDatagramFrameSize = 1_200
        quic.initialMaxStreamsBidirectional = 8
        quic.initialMaxStreamsUnidirectional = 8
        quic.initialMaxData = 1 << 20
        quic.initialMaxStreamDataBidirectionalLocal = 256 << 10
        quic.initialMaxStreamDataBidirectionalRemote = 256 << 10
        quic.initialMaxStreamDataUnidirectional = 64 << 10
        sec_protocol_options_set_local_identity(quic.securityProtocolOptions, identity)
        let parameters = NWParameters(quic: quic)
        parameters.allowLocalEndpointReuse = true
        guard let endpointPort = NWEndpoint.Port(rawValue: port) else { throw NWError.posix(.EINVAL) }
        listener = try NWListener(using: parameters, on: endpointPort)
    }

    func start() {
        listener.stateUpdateHandler = { [weak self] state in
            guard let self, !self.isCancelled else { return }
            switch state {
            case .ready:
                self.onReady?(self.listener.port?.rawValue ?? self.wanted)
            case .failed:
                self.onReady?(nil)
                self.cancel()
            default:
                break
            }
        }
        listener.newConnectionGroupHandler = { [weak self] group in self?.accept(group) }
        listener.start(queue: queue)
    }

    /// Stops listening and closes every connection.
    func cancel() {
        guard !isCancelled else { return }
        isCancelled = true
        listener.cancel()
        for connection in connections.values { connection.close() }
        connections = [:]
    }

    private func accept(_ group: NWConnectionGroup) {
        guard !isCancelled, connections.count < Self.maxConnections else {
            onRefused?("too many QUIC connections")
            group.cancel()
            return
        }
        let connection = QUICConnection(group: group, queue: queue) { [weak self] closed in
            self?.connections[ObjectIdentifier(closed)] = nil
        }
        connections[ObjectIdentifier(connection)] = connection
        onConnection?(connection)
        connection.start()
    }
}

/// One QUIC connection: its streams in, the server's streams out. Queue only.
final class QUICConnection: H3Transport, @unchecked Sendable {
    private let group: NWConnectionGroup
    private let queue: DispatchQueue
    private var streams: [NWConnection] = []
    private let onClosed: (QUICConnection) -> Void
    private var isClosed = false
    /// The peer's address without the port, once known (for the per-address limits).
    private(set) var address = "?"

    lazy var h3 = WebTransportServerConnection(transport: self) { [weak self] text in self?.onLog?(text) }
    var onLog: ((String) -> Void)?

    init(group: NWConnectionGroup, queue: DispatchQueue, onClosed: @escaping (QUICConnection) -> Void) {
        self.group = group
        self.queue = queue
        self.onClosed = onClosed
        if let remote = (group.descriptor as? NWMultiplexGroup)?.members.first,
            case .hostPort(let host, _) = remote
        {
            address = "\(host)"
        }
    }

    func start() {
        group.stateUpdateHandler = { [weak self] state in self?.stateChanged(state) }
        group.newConnectionHandler = { [weak self] stream in self?.accept(stream) }
        group.start(queue: queue)
    }

    func close() {
        guard !isClosed else { return }
        group.cancel()
        finish()
    }

    private func stateChanged(_ state: NWConnectionGroup.State) {
        switch state {
        case .ready:
            h3.start()
        case .failed, .cancelled:
            finish()
        default:
            break
        }
    }

    private func finish() {
        guard !isClosed else { return }
        isClosed = true
        for stream in streams { stream.cancel() }
        streams = []
        onClosed(self)
    }

    private func accept(_ stream: NWConnection) {
        guard !isClosed else { return stream.cancel() }
        streams.append(stream)
        if address == "?", case .hostPort(let host, _) = stream.endpoint { address = "\(host)" }
        stream.stateUpdateHandler = { [weak self, weak stream] state in
            guard let self, let stream else { return }
            switch state {
            case .ready:
                guard let quic = stream.metadata(definition: NWProtocolQUIC.definition) as? NWProtocolQUIC.Metadata
                else { return stream.cancel() }
                let id = quic.streamIdentifier
                let isBidirectional = id & 0x2 == 0
                self.h3.streamOpened(id: id, sender: isBidirectional ? NWSendStream(stream) : nil)
                self.receive(stream, id: id)
            case .failed, .cancelled:
                self.streams.removeAll { $0 === stream }
            default:
                break
            }
        }
        stream.start(queue: queue)
    }

    private func receive(_ stream: NWConnection, id: UInt64) {
        stream.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self, !self.isClosed else { return }
            if error != nil { return self.h3.streamFailed(id: id) }
            let bytes = data.map { [UInt8]($0) } ?? []
            if !bytes.isEmpty || isComplete { self.h3.streamReceived(id: id, bytes: bytes, fin: isComplete) }
            if !isComplete { self.receive(stream, id: id) }
        }
    }

    // MARK: H3Transport

    func openUnidirectionalStream() -> H3SendStream? {
        let options = NWProtocolQUIC.Options()
        options.direction = .unidirectional
        guard let stream = NWConnection(from: group, using: options) else { return nil }
        streams.append(stream)
        stream.start(queue: queue)
        return NWSendStream(stream)
    }

    func sendDatagram(_ bytes: [UInt8]) {}

    func closeConnection(errorCode: UInt64, reason: String) {
        if let quic = group.metadata(definition: NWProtocolQUIC.definition) as? NWProtocolQUIC.Metadata {
            quic.applicationError = NWProtocolQUIC.ApplicationError(code: errorCode, reason: reason)
        }
        close()
    }
}

/// The write half of one QUIC stream.
final class NWSendStream: H3SendStream {
    private let connection: NWConnection

    init(_ connection: NWConnection) {
        self.connection = connection
    }

    func send(_ bytes: [UInt8], fin: Bool) {
        connection.send(
            content: bytes.isEmpty ? nil : Data(bytes), contentContext: fin ? .finalMessage : .defaultStream,
            isComplete: fin, completion: .contentProcessed { _ in })
    }
}
