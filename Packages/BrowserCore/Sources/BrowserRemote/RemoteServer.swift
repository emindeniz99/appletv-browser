//
//  RemoteServer.swift
//  BrowserRemote
//
//  The phone remote's server, on the Network framework, with two transports for one protocol
//  (docs/remote.md):
//
//  - HTTP and WebSocket: the loader and `nacl.js`, and one WebSocket per phone. `RemoteGate`
//    decides every request, `RemoteChannel` opens every message.
//  - WebTransport over QUIC (`secure`), for the loader on a public HTTPS page: the TV's own
//    certificate, which the phone pins by hash, and sessions only from that page's origin. The
//    phone's first message is the pairing token (`LoaderProtocol`).
//
//  Both carry the same messages: the bundle (the panel the loader runs), the commands and the
//  state. Everything here runs on one serial queue. Commands reach the app through `onCommand`, in
//  order, on the main thread; pointer moves and scrolls that arrive between two hops are added up
//  into one (as Nebula's server does).
//
//  Limits: 8 TCP connections and 4 QUIC connections; 4 WebSockets and 4 secure sessions; 30
//  requests and 5 failed pairings per address, both transports together (refilled at 3 a second
//  and 5 a minute; once the failures are used up, that address is refused until they refill); 240
//  messages per phone, refilled at 120 a second; 10 s to send a request or the token, and a phone
//  is closed after 45 s without a message (the panel sends one every 15 s).
//

import Foundation
import Network
import Synchronization

public final class RemoteServer: @unchecked Sendable {
    /// The ports tried in turn; the first free one is used.
    public static let defaultPorts: [UInt16] = [47_801, 47_802, 47_803]
    public static let maxConnections = 8
    public static let maxSockets = 4
    /// The most secure sessions at once (one per QUIC connection).
    public static let maxSecureSessions = 4
    /// How often the certificate is checked against its schedule while the server runs.
    public static let identityCheckInterval = 600.0
    public static let requestTimeout = 10.0
    public static let socketTimeout = 45.0
    /// The WebSocket close code that tells the panel its pairing was forgotten.
    public static let closeForgotten: UInt16 = 4401

    public enum Event: Sendable, Equatable {
        /// Listening on this port, or nil when no port could be opened.
        case ready(UInt16?)
        case phonesChanged(Int)
        /// A `.local` name that resolves to this device, found after the start; a phone reaches the
        /// TV by it even when the address changes.
        case nameFound(String)
        /// The secure transport listens on this UDP port with these certificate hashes (in use,
        /// next), or could not start (nil). Sent again when the certificates change.
        case secureReady(UInt16?, certificates: [String])
        /// A request or message refused, with why (no secrets, no addresses).
        case refused(String)
        /// Something worth a line in the diagnostics log (no secrets, no addresses).
        case note(String)
    }

    /// The secure transport's settings.
    public struct SecureOptions: Sendable {
        /// The UDP ports tried in turn.
        public var ports: [UInt16]
        /// The loader origins a session may come from (`LoaderOrigin.of`); none turns it off.
        public var origins: Set<String>
        /// The certificate to serve, asked for at the start and every `identityCheckInterval`, on
        /// the server's queue (`RemoteCertificates.current`).
        public var identity: @Sendable () -> RemoteIdentity?

        public init(
            ports: [UInt16] = RemoteServer.defaultPorts, origins: Set<String>,
            identity: @escaping @Sendable () -> RemoteIdentity?
        ) {
            self.ports = ports
            self.origins = origins
            self.identity = identity
        }
    }

    private let queue = DispatchQueue(label: "local.appletvbrowser.remote")
    private let ports: [UInt16]
    private let files: [PanelFile: [UInt8]]
    private let allowedHosts: @Sendable (UInt16) -> Set<String>
    private let deliver: @Sendable (@escaping @Sendable () -> Void) -> Void
    private let onCommand: @Sendable (RemoteCommand, Int) -> Void
    private let onEvent: @Sendable (Event) -> Void
    /// Whether a test agent's requests (`AgentRequest`) are read; off unless the app was launched
    /// for agent testing.
    private let agentAccess: Bool
    private let secure: SecureOptions?
    /// The panel, as the loader asks for it (`LoaderProtocol.bundle`).
    private let bundle: [String: any Sendable]

    // Queue only.
    private var pairing: RemotePairing
    private var listener: NWListener?
    private var portIndex = 0
    private var port: UInt16 = 0
    private var clients: [Int: Client] = [:]
    private var nextID = 1
    private var requests = RateLimiter(capacity: 30, refill: 3)
    private var failures = RateLimiter(capacity: 5, refill: 5.0 / 60)
    private var sweeper: DispatchSourceTimer?
    private var secureListener: QUICListener?
    private var securePortIndex = 0
    private var securePort: UInt16 = 0
    private var identity: RemoteIdentity?
    private var identityCheckedAt = 0.0
    private var secureClients: [Int: SecureClient] = [:]

    /// Commands waiting for the main thread, consecutive moves and scrolls merged.
    private let inbox = Mutex(Inbox())

    private struct Inbox {
        var items: [(RemoteCommand, Int)] = []
        var isScheduled = false
    }

    /// Only touched on the server's queue, which every closure that captures one runs on.
    private final class Client: @unchecked Sendable {
        let id: Int
        let connection: NWConnection
        let address: String
        let opened: Double
        var buffer: [UInt8] = []
        var channel: RemoteChannel?
        var messages = RateLimiter(capacity: 240, refill: 120, maxKeys: 1)
        var lastMessage: Double
        var isClosing = false

        init(id: Int, connection: NWConnection, address: String, now: Double) {
            self.id = id
            self.connection = connection
            self.address = address
            self.opened = now
            self.lastMessage = now
        }
    }

    /// One secure session: a WebTransport session on a QUIC connection, and the stream its
    /// messages travel on. Queue only.
    private final class SecureClient {
        let id: Int
        let connection: QUICConnection
        let sessionID: UInt64
        let opened: Double
        var stream: WebTransportStream?
        var reader = StreamMessages.Reader()
        var isAuthenticated = false
        var messages = RateLimiter(capacity: 240, refill: 120, maxKeys: 1)
        var lastMessage: Double
        var isClosing = false

        init(id: Int, connection: QUICConnection, sessionID: UInt64, now: Double) {
            self.id = id
            self.connection = connection
            self.sessionID = sessionID
            self.opened = now
            self.lastMessage = now
        }

        var address: String { connection.address }
    }

    /// - Parameters:
    ///   - allowedHosts: the `host:port` names a request may carry for a port; by default the
    ///     device's own addresses and `.local` name (`deviceHosts`).
    ///   - secure: the secure transport; nil leaves it off.
    ///   - deliver: runs a block on the main thread (tests can run it elsewhere).
    ///   - onCommand: a phone's command and the id of its connection, on `deliver`'s thread.
    ///   - onEvent: what happened, on the server's queue.
    ///   - agentAccess: read agent requests (`ui`, `press`, `key`); refused as unknown otherwise.
    public init(
        pairing: RemotePairing, ports: [UInt16] = RemoteServer.defaultPorts, agentAccess: Bool = false,
        files: [PanelFile: [UInt8]] = RemoteServer.panelFiles(),
        allowedHosts: @escaping @Sendable (UInt16) -> Set<String> = RemoteServer.deviceHosts,
        secure: SecureOptions? = nil,
        deliver: @escaping @Sendable (@escaping @Sendable () -> Void) -> Void = {
            DispatchQueue.main.async(execute: $0)
        },
        onCommand: @escaping @Sendable (RemoteCommand, Int) -> Void,
        onEvent: @escaping @Sendable (Event) -> Void = { _ in }
    ) {
        self.pairing = pairing
        self.ports = ports
        self.files = files
        self.allowedHosts = allowedHosts
        self.deliver = deliver
        self.onCommand = onCommand
        self.onEvent = onEvent
        self.agentAccess = agentAccess
        self.secure = secure
        bundle = LoaderProtocol.bundle(
            markup: files[.markup] ?? [], style: files[.style] ?? [], script: files[.script] ?? [])
    }

    /// The panel's files from this package's bundle.
    public static func panelFiles() -> [PanelFile: [UInt8]] {
        var files: [PanelFile: [UInt8]] = [:]
        guard let folder = Bundle.module.url(forResource: "Panel", withExtension: nil) else { return files }
        for file in PanelFile.allCases {
            if let data = try? Data(contentsOf: folder.appending(path: file.rawValue)) { files[file] = Array(data) }
        }
        return files
    }

    /// The device's IPv4 addresses and `.local` name, with `port`.
    public static func deviceHosts(port: UInt16) -> Set<String> {
        RemoteGate.hosts(
            addresses: LocalAddresses.ipv4().map(\.address), localNames: cachedLocalNames.withLock { $0 }, port: port)
    }

    /// The `.local` names this device answers to, read when the server starts: `gethostname`'s at
    /// once, `ProcessInfo.hostName`'s a little later (it can block).
    private static let cachedLocalNames = Mutex<[String]>([])

    // MARK: Lifecycle

    public func start() {
        queue.async { [self] in
            guard listener == nil else { return }
            Self.cachedLocalNames.withLock { $0 = LocalAddresses.localName.map { [$0] } ?? [] }
            findNames()
            portIndex = 0
            listen()
            securePortIndex = 0
            startSecure()
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + 2, repeating: 2)
            timer.setEventHandler { [weak self] in self?.sweep() }
            timer.resume()
            sweeper = timer
        }
    }

    /// Looks for the name a phone can use, off the server's queue because the resolver can block:
    /// every name this device goes by is accepted as a Host, the first one that resolves to one of
    /// its own addresses is reported with `.nameFound`.
    private func findNames() {
        DispatchQueue.global(qos: .utility).async { [onEvent] in
            let names = LocalAddresses.candidateNames()
            Self.cachedLocalNames.withLock { cached in
                for name in names where !cached.contains(where: { $0.lowercased() == name.lowercased() }) {
                    cached.append(name)
                }
            }
            let addresses = LocalAddresses.ipv4().map(\.address)
            if let name = names.first(where: { LocalAddresses.resolves($0, to: addresses) }) {
                onEvent(.nameFound(name))
            }
        }
    }

    /// Closes everything. The panel reconnects by itself once the server is back.
    public func stop() {
        queue.async { [self] in
            listener?.cancel()
            listener = nil
            port = 0
            sweeper?.cancel()
            sweeper = nil
            for client in clients.values { close(client, code: 1001) }
            clients = [:]
            for client in secureClients.values { close(client, code: 0) }
            secureClients = [:]
            secureListener?.cancel()
            secureListener = nil
            securePort = 0
            identity = nil
            onEvent(.phonesChanged(0))
        }
    }

    /// Switches to `pairing` and closes every phone's WebSocket with `closeForgotten`, so phones
    /// paired with the old secret must scan the new code.
    public func replacePairing(with pairing: RemotePairing) {
        queue.async { [self] in
            self.pairing = pairing
            for client in clients.values where client.channel != nil { close(client, code: Self.closeForgotten) }
            for client in secureClients.values { close(client, code: Self.closeForgotten) }
        }
    }

    /// Sends `message` (a JSON object) to every phone.
    public func broadcast(_ message: [String: any Sendable]) {
        queue.async { [self] in
            for client in clients.values where client.channel != nil { send(message, to: client) }
            for client in secureClients.values where client.isAuthenticated { send(message, to: client) }
        }
    }

    /// Sends `message` to one phone.
    public func send(_ message: [String: any Sendable], to clientID: Int) {
        queue.async { [self] in
            if let client = clients[clientID], client.channel != nil { send(message, to: client) }
            if let client = secureClients[clientID], client.isAuthenticated { send(message, to: client) }
        }
    }

    // MARK: Listener

    private func listen() {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        let wanted = ports[portIndex]
        let listener: NWListener
        do {
            listener =
                try wanted == 0
                ? NWListener(using: parameters) : NWListener(using: parameters, on: .init(rawValue: wanted)!)
        } catch {
            tryNextPort()
            return
        }
        self.listener = listener
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard let self, let listener, listener === self.listener else { return }
            switch state {
            case .ready:
                self.port = listener.port?.rawValue ?? wanted
                self.onEvent(.ready(self.port))
            case .waiting(let error):
                self.onEvent(.refused("listener waiting: \(error)"))
            case .failed:
                listener.cancel()
                self.listener = nil
                self.tryNextPort()
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        listener.start(queue: queue)
    }

    private func tryNextPort() {
        portIndex += 1
        if portIndex < ports.count {
            listen()
        } else {
            onEvent(.ready(nil))
        }
    }

    // MARK: Connections

    private var now: Double { ProcessInfo.processInfo.systemUptime }

    private func accept(_ connection: NWConnection) {
        guard clients.count < Self.maxConnections else {
            onEvent(.refused("too many connections"))
            connection.cancel()
            return
        }
        var address = "?"
        if case .hostPort(let host, _) = connection.endpoint { address = "\(host)" }
        let client = Client(id: nextID, connection: connection, address: address, now: now)
        nextID += 1
        clients[client.id] = client
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.forget(client)
            default: break
            }
        }
        connection.start(queue: queue)
        receive(client)
    }

    private func receive(_ client: Client) {
        client.connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) {
            [weak self] data, _, isComplete, error in
            guard let self, !client.isClosing else { return }
            if let data { client.buffer += data }
            if client.channel == nil { self.readRequest(client) } else { self.readFrames(client) }
            if !client.isClosing {
                if isComplete || error != nil { self.close(client, code: 1001) } else { self.receive(client) }
            }
        }
    }

    private func forget(_ client: Client) {
        client.isClosing = true
        let wasSocket = client.channel != nil
        if clients.removeValue(forKey: client.id) != nil, wasSocket { onEvent(.phonesChanged(socketCount)) }
    }

    /// Phones connected over either transport.
    private var socketCount: Int {
        clients.values.filter { $0.channel != nil && !$0.isClosing }.count
            + secureClients.values.filter { $0.isAuthenticated && !$0.isClosing }.count
    }

    private var webSocketCount: Int { clients.values.filter { $0.channel != nil && !$0.isClosing }.count }

    /// Closes a WebSocket with `code`, or just the connection of a plain request.
    private func close(_ client: Client, code: UInt16) {
        guard !client.isClosing else { return }
        client.isClosing = true
        if client.channel != nil {
            client.connection.send(
                content: Data(WebSocket.close(code: code)),
                completion: .contentProcessed { _ in client.connection.cancel() })
        } else {
            client.connection.cancel()
        }
        forget(client)
    }

    private func respond(_ client: Client, _ response: HTTPResponse) {
        guard !client.isClosing else { return }
        client.isClosing = true
        client.connection.send(
            content: Data(response.bytes), completion: .contentProcessed { _ in client.connection.cancel() })
        forget(client)
    }

    private func refuse(_ client: Client, _ status: Int, _ reason: String) {
        onEvent(.refused(reason))
        respond(client, .plain(status))
    }

    // MARK: HTTP

    private func readRequest(_ client: Client) {
        switch HTTPRequest.parse(client.buffer) {
        case .incomplete:
            return
        case .invalid:
            refuse(client, 400, "malformed request")
        case .tooLarge:
            refuse(client, 413, "request too large")
        case .complete(let request, let consumed):
            client.buffer.removeFirst(consumed)
            handle(request, from: client)
        }
    }

    private func handle(_ request: HTTPRequest, from client: Client) {
        let time = now
        guard failures.wouldAllow(client.address, at: time) else {
            return refuse(client, 429, "locked out after failed pairings")
        }
        guard requests.allow(client.address, at: time) else { return refuse(client, 429, "too many requests") }
        let gate = RemoteGate(allowedHosts: allowedHosts(port), token: pairing.token)
        switch gate.decide(request) {
        case .serve(let file):
            guard let body = files[file], let host = request[header: "host"] else {
                return refuse(client, 404, "missing panel file")
            }
            let headers = RemoteGate.fileHeaders(for: file, host: host, loader: files[.loader] ?? [])
            respond(client, HTTPResponse(status: 200, headers: headers, body: body))
        case .refuse(let status, let isAuthFailure):
            if isAuthFailure { _ = failures.allow(client.address, at: time) }
            refuse(client, status, "\(status) for \(request.method) \(request.path)")
        case .upgrade(let key):
            guard webSocketCount < Self.maxSockets else { return refuse(client, 503, "too many phones") }
            client.channel = RemoteChannel(key: pairing.key)
            client.lastMessage = time
            client.connection.send(
                content: Data(WebSocket.handshakeResponse(key: key, protocolName: RemotePairing.protocolName)),
                completion: .contentProcessed { _ in })
            if let hello = client.channel?.hello(extra: secureHelloFields) {
                client.connection.send(
                    content: Data(WebSocket.encode(.init(opcode: .binary, payload: hello))),
                    completion: .contentProcessed { _ in })
            }
            onEvent(.phonesChanged(socketCount))
            readFrames(client)
        }
    }

    // MARK: WebSocket

    private func readFrames(_ client: Client) {
        while !client.isClosing {
            switch WebSocket.decode(client.buffer) {
            case .incomplete:
                return
            case .protocolError:
                onEvent(.refused("WebSocket protocol error"))
                return close(client, code: 1002)
            case .tooLarge:
                onEvent(.refused("WebSocket message too large"))
                return close(client, code: 1009)
            case .frame(let frame, let consumed):
                client.buffer.removeFirst(consumed)
                handle(frame, from: client)
            }
        }
    }

    private func handle(_ frame: WebSocket.Frame, from client: Client) {
        switch frame.opcode {
        case .close:
            close(client, code: 1000)
        case .ping:
            client.connection.send(
                content: Data(WebSocket.encode(.init(opcode: .pong, payload: frame.payload))),
                completion: .contentProcessed { _ in })
        case .pong:
            break
        case .text:
            onEvent(.refused("text frame"))
            close(client, code: 1003)
        case .binary:
            let time = now
            guard client.messages.allow("", at: time) else { return onEvent(.refused("message rate")) }
            guard var channel = client.channel else { return }
            let opened = channel.open(frame.payload)
            client.channel = channel
            switch opened {
            case .failure(.unauthentic), .failure(.malformed):
                _ = failures.allow(client.address, at: time)
                onEvent(.refused("message did not open"))
                close(client, code: 1008)
            case .failure(let failure):
                onEvent(.refused("message refused: \(failure)"))
            case .success(let object):
                client.lastMessage = time
                receive(object, from: client.id) { [self] in send($0, to: client) }
            }
        }
    }

    /// A phone's message, over either transport, once it has passed that transport's checks.
    private func receive(
        _ object: [String: Any], from clientID: Int, reply: ([String: any Sendable]) -> Void
    ) {
        if object["t"] as? String == "bundle" { return reply(bundle) }
        guard let command = RemoteCommand(object, agentAccess: agentAccess) else {
            let isAgent = (object["t"] as? String).map(AgentRequest.kinds.contains) ?? false
            return onEvent(.refused(isAgent && !agentAccess ? "agent command without agent access" : "unknown command"))
        }
        if command != .keepAlive { enqueue(command, from: clientID) }
    }

    private func send(_ message: [String: any Sendable], to client: Client) {
        guard !client.isClosing, var channel = client.channel else { return }
        let payload = channel.seal(message)
        client.channel = channel
        client.connection.send(
            content: Data(WebSocket.encode(.init(opcode: .binary, payload: payload))),
            completion: .contentProcessed { _ in })
    }

    /// Closes requests that never finished and phones that went quiet, and keeps the certificate
    /// on its schedule.
    private func sweep() {
        let time = now
        for client in clients.values {
            if client.channel == nil, time - client.opened > Self.requestTimeout {
                close(client, code: 1001)
            } else if client.channel != nil, time - client.lastMessage > Self.socketTimeout {
                close(client, code: 1001)
            }
        }
        for client in secureClients.values {
            if !client.isAuthenticated, time - client.opened > LoaderProtocol.authTimeout {
                onEvent(.refused("no token in time"))
                close(client, code: 0)
            } else if client.isAuthenticated, time - client.lastMessage > Self.socketTimeout {
                close(client, code: 0)
            }
        }
        if secureListener != nil, time - identityCheckedAt > Self.identityCheckInterval { checkIdentity() }
    }

    // MARK: Secure transport

    /// What the WebSocket's hello adds while the secure transport runs, for tools that want to
    /// reach it (the end-to-end script): its port and certificate hashes. Neither is a secret: the
    /// port answers anyone, with the certificate.
    private var secureHelloFields: [String: any Sendable] {
        guard securePort != 0, let identity else { return [:] }
        return ["secure": ["port": Int(securePort), "certs": identity.certificates] as [String: any Sendable]]
    }

    private func startSecure() {
        guard let secure, !secure.origins.isEmpty else { return }
        identityCheckedAt = now
        guard let identity = secure.identity() else {
            onEvent(.note("Secure transport off: no certificate"))
            return onEvent(.secureReady(nil, certificates: []))
        }
        self.identity = identity
        listenSecure()
    }

    private func listenSecure() {
        guard let secure, let identity, let secIdentity = identity.secIdentity else { return }
        guard securePortIndex < secure.ports.count else {
            onEvent(.note("Secure transport off: no UDP port"))
            return onEvent(.secureReady(nil, certificates: []))
        }
        let wanted = secure.ports[securePortIndex]
        guard let listener = try? QUICListener(port: wanted, identity: secIdentity, queue: queue) else {
            securePortIndex += 1
            return listenSecure()
        }
        secureListener = listener
        listener.onReady = { [weak self, weak listener] port in
            guard let self, let listener, listener === self.secureListener else { return }
            guard let port else {
                self.secureListener = nil
                self.securePortIndex += 1
                return self.listenSecure()
            }
            self.securePort = port
            self.onEvent(.note("Secure transport listening on UDP \(port)"))
            self.onEvent(.secureReady(port, certificates: identity.certificates))
        }
        listener.onRefused = { [weak self] reason in self?.onEvent(.refused(reason)) }
        listener.onConnection = { [weak self] connection in self?.accept(connection) }
        listener.start()
    }

    /// Makes or replaces certificates as their schedule says. A new next certificate is announced
    /// to every phone; a new one in use restarts the listener with it, and the phones, which were
    /// told its hash, reconnect to it by themselves.
    private func checkIdentity() {
        identityCheckedAt = now
        guard let secure, let current = identity, let fresh = secure.identity() else { return }
        guard fresh.certificates != current.certificates else { return }
        identity = fresh
        if fresh.certificates.first != current.certificates.first {
            onEvent(.note("Certificate replaced"))
            for client in secureClients.values { close(client, code: 0) }
            secureListener?.cancel()
            secureListener = nil
            // The same port again, once the old listener has let it go: phones keep the port they
            // were given.
            securePortIndex = secure.ports.firstIndex(of: securePort) ?? 0
            queue.asyncAfter(deadline: .now() + 1) { [weak self] in self?.listenSecure() }
        } else {
            for client in secureClients.values where client.isAuthenticated {
                send(LoaderProtocol.certificates(fresh.certificates), to: client)
            }
            onEvent(.secureReady(securePort, certificates: fresh.certificates))
        }
    }

    private func accept(_ connection: QUICConnection) {
        connection.onLog = { [weak self] text in self?.onEvent(.note(text)) }
        connection.h3.onSessionRequest = { [weak self, weak connection] request in
            guard let self, let connection else { return false }
            return self.allowSession(request, on: connection)
        }
        connection.h3.onStream = { [weak self, weak connection] stream in
            guard let self, let connection else { return }
            self.attach(stream, on: connection)
        }
        connection.h3.onSessionClosed = { [weak self, weak connection] sessionID in
            guard let self, let connection else { return }
            if let client = self.secureClients.values.first(where: {
                $0.connection === connection && $0.sessionID == sessionID
            }) {
                self.forget(client)
            }
        }
    }

    /// Whether to accept a WebTransport CONNECT: its address is within its limits, it comes from
    /// a configured loader origin, names this TV, and asks for protocol v1.
    private func allowSession(_ request: WebTransportSessionRequest, on connection: QUICConnection) -> Bool {
        let time = now
        let address = connection.address
        guard failures.wouldAllow(address, at: time) else {
            onEvent(.refused("locked out after failed pairings"))
            return false
        }
        guard requests.allow(address, at: time) else {
            onEvent(.refused("too many requests"))
            return false
        }
        guard let secure, LoaderOrigin.accepts(request.origin, allowed: secure.origins) else {
            onEvent(.refused("secure session from another origin"))
            return false
        }
        let authority = RemoteGate.withoutTrailingDot(request.authority.lowercased())
        guard allowedHosts(securePort).contains(authority) else {
            onEvent(.refused("secure session for another host"))
            return false
        }
        guard request.path == LoaderProtocol.path else {
            onEvent(.refused("secure session for \(request.path.prefix(40))"))
            return false
        }
        guard secureClients.count < Self.maxSecureSessions else {
            onEvent(.refused("too many phones"))
            return false
        }
        let client = SecureClient(id: nextID, connection: connection, sessionID: request.sessionID, now: time)
        nextID += 1
        secureClients[client.id] = client
        return true
    }

    /// The session's first bidirectional stream carries its messages; any other is ignored.
    private func attach(_ stream: WebTransportStream, on connection: QUICConnection) {
        guard stream.isBidirectional,
            let client = secureClients.values.first(where: {
                $0.connection === connection && $0.sessionID == stream.sessionID
            }), client.stream == nil
        else { return }
        client.stream = stream
        stream.onData = { [weak self, weak client] bytes, fin in
            guard let self, let client, !client.isClosing else { return }
            self.read(bytes, from: client)
            if fin, !client.isClosing { self.close(client, code: 0) }
        }
    }

    private func read(_ bytes: [UInt8], from client: SecureClient) {
        let time = now
        switch client.reader.push(bytes) {
        case .failure(let failure):
            onEvent(.refused("secure message refused: \(failure)"))
            close(client, code: 0)
        case .success(let objects):
            for object in objects where !client.isClosing {
                guard client.messages.allow("", at: time) else {
                    onEvent(.refused("message rate"))
                    continue
                }
                guard client.isAuthenticated else {
                    authenticate(client, with: object, at: time)
                    continue
                }
                client.lastMessage = time
                receive(object, from: client.id) { [self] in send($0, to: client) }
            }
        }
    }

    /// The first message must be the pairing token. A wrong one counts as a failed pairing and
    /// ends the session with 4401, so a phone holding a forgotten pairing forgets it too.
    private func authenticate(_ client: SecureClient, with object: [String: Any], at time: Double) {
        guard LoaderProtocol.isAuth(object, token: pairing.token) else {
            _ = failures.allow(client.address, at: time)
            onEvent(.refused("secure session with a wrong token"))
            return close(client, code: Self.closeForgotten)
        }
        client.isAuthenticated = true
        client.lastMessage = time
        send(LoaderProtocol.hello(certificates: identity?.certificates ?? []), to: client)
        onEvent(.phonesChanged(socketCount))
    }

    private func send(_ message: [String: any Sendable], to client: SecureClient) {
        guard !client.isClosing else { return }
        client.stream?.send(StreamMessages.encode(message))
    }

    /// Ends a secure session with `code` (WT_CLOSE_SESSION). For 4401 the loader is first told on
    /// the stream that its pairing is gone, and the session ends half a second later: WebKit drops
    /// a stream's unread bytes when its session closes.
    private func close(_ client: SecureClient, code: UInt16) {
        guard !client.isClosing else { return }
        let connection = client.connection
        let sessionID = client.sessionID
        if code == Self.closeForgotten, let stream = client.stream {
            stream.send(StreamMessages.encode(LoaderProtocol.closing(Int(code))), fin: true)
            queue.asyncAfter(deadline: .now() + 0.5) {
                connection.h3.closeSession(sessionID, code: UInt32(code), reason: "")
            }
        } else {
            connection.h3.closeSession(sessionID, code: UInt32(code), reason: "")
        }
        forget(client)
    }

    private func forget(_ client: SecureClient) {
        client.isClosing = true
        let wasPhone = client.isAuthenticated
        if secureClients.removeValue(forKey: client.id) != nil, wasPhone { onEvent(.phonesChanged(socketCount)) }
    }

    // MARK: Delivery

    private func enqueue(_ command: RemoteCommand, from clientID: Int) {
        let schedule = inbox.withLock { inbox -> Bool in
            if let last = inbox.items.last, last.1 == clientID {
                switch (last.0, command) {
                case (.move(let x, let y), .move(let dx, let dy)):
                    inbox.items[inbox.items.count - 1].0 = .move(dx: x + dx, dy: y + dy)
                case (.scroll(let x, let y), .scroll(let dx, let dy)):
                    inbox.items[inbox.items.count - 1].0 = .scroll(dx: x + dx, dy: y + dy)
                default:
                    inbox.items.append((command, clientID))
                }
            } else {
                inbox.items.append((command, clientID))
            }
            defer { inbox.isScheduled = true }
            return !inbox.isScheduled
        }
        guard schedule else { return }
        deliver { [self] in
            let batch = inbox.withLock { inbox in
                defer {
                    inbox.items = []
                    inbox.isScheduled = false
                }
                return inbox.items
            }
            for (command, client) in batch { onCommand(command, client) }
        }
    }
}
