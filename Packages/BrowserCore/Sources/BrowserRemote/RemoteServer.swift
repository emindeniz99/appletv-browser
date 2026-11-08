//
//  RemoteServer.swift
//  BrowserRemote
//
//  The phone remote's HTTP and WebSocket server, on the Network framework. It serves the panel's
//  four files and one WebSocket per phone; `RemoteGate` decides every request, `RemoteChannel`
//  opens every message. Everything here runs on one serial queue. Commands reach the app through
//  `onCommand`, in order, on the main thread; pointer moves and scrolls that arrive between two
//  hops are added up into one (as Nebula's server does).
//
//  Limits: 8 connections, 4 of them WebSockets; 30 requests and 5 failed pairings per address
//  (refilled at 3 a second and 5 a minute; once the failures are used up, that address gets 429
//  until they refill); 240 messages per WebSocket, refilled at 120 a second; 10 s to send a
//  request, and a WebSocket closes after 45 s without a message (the panel sends one every 15 s).
//

import Foundation
import Network
import Synchronization

public final class RemoteServer: @unchecked Sendable {
    /// The ports tried in turn; the first free one is used.
    public static let defaultPorts: [UInt16] = [47_801, 47_802, 47_803]
    public static let maxConnections = 8
    public static let maxSockets = 4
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
        /// A request or message refused, with why (no secrets, no addresses).
        case refused(String)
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

    /// - Parameters:
    ///   - allowedHosts: the `host:port` names a request may carry for a port; by default the
    ///     device's own addresses and `.local` name (`deviceHosts`).
    ///   - deliver: runs a block on the main thread (tests can run it elsewhere).
    ///   - onCommand: a phone's command and the id of its connection, on `deliver`'s thread.
    ///   - onEvent: what happened, on the server's queue.
    ///   - agentAccess: read agent requests (`ui`, `press`, `key`); refused as unknown otherwise.
    public init(
        pairing: RemotePairing, ports: [UInt16] = RemoteServer.defaultPorts, agentAccess: Bool = false,
        files: [PanelFile: [UInt8]] = RemoteServer.panelFiles(),
        allowedHosts: @escaping @Sendable (UInt16) -> Set<String> = RemoteServer.deviceHosts,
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
            onEvent(.phonesChanged(0))
        }
    }

    /// Switches to `pairing` and closes every phone's WebSocket with `closeForgotten`, so phones
    /// paired with the old secret must scan the new code.
    public func replacePairing(with pairing: RemotePairing) {
        queue.async { [self] in
            self.pairing = pairing
            for client in clients.values where client.channel != nil { close(client, code: Self.closeForgotten) }
        }
    }

    /// Sends `message` (a JSON object) to every phone.
    public func broadcast(_ message: [String: any Sendable]) {
        queue.async { [self] in
            for client in clients.values where client.channel != nil { send(message, to: client) }
        }
    }

    /// Sends `message` to one phone.
    public func send(_ message: [String: any Sendable], to clientID: Int) {
        queue.async { [self] in
            if let client = clients[clientID], client.channel != nil { send(message, to: client) }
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

    private var socketCount: Int { clients.values.filter { $0.channel != nil && !$0.isClosing }.count }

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
            respond(
                client, HTTPResponse(status: 200, headers: RemoteGate.fileHeaders(for: file, host: host), body: body))
        case .refuse(let status, let isAuthFailure):
            if isAuthFailure { _ = failures.allow(client.address, at: time) }
            refuse(client, status, "\(status) for \(request.method) \(request.path)")
        case .upgrade(let key):
            guard socketCount < Self.maxSockets else { return refuse(client, 503, "too many phones") }
            client.channel = RemoteChannel(key: pairing.key)
            client.lastMessage = time
            client.connection.send(
                content: Data(WebSocket.handshakeResponse(key: key, protocolName: RemotePairing.protocolName)),
                completion: .contentProcessed { _ in })
            if let hello = client.channel?.hello() {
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
                guard let command = RemoteCommand(object, agentAccess: agentAccess) else {
                    let isAgent = (object["t"] as? String).map(AgentRequest.kinds.contains) ?? false
                    return onEvent(
                        .refused(isAgent && !agentAccess ? "agent command without agent access" : "unknown command"))
                }
                if command != .keepAlive { enqueue(command, from: client.id) }
            }
        }
    }

    private func send(_ message: [String: any Sendable], to client: Client) {
        guard !client.isClosing, var channel = client.channel else { return }
        let payload = channel.seal(message)
        client.channel = channel
        client.connection.send(
            content: Data(WebSocket.encode(.init(opcode: .binary, payload: payload))),
            completion: .contentProcessed { _ in })
    }

    /// Closes requests that never finished and phones that went quiet.
    private func sweep() {
        let time = now
        for client in clients.values {
            if client.channel == nil, time - client.opened > Self.requestTimeout {
                close(client, code: 1001)
            } else if client.channel != nil, time - client.lastMessage > Self.socketTimeout {
                close(client, code: 1001)
            }
        }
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
