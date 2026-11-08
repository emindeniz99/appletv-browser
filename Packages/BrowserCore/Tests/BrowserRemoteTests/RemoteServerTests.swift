import BrowserRemote
import Foundation
import Network
import Synchronization
import Testing

/// A raw TCP client, so a test can send exactly the bytes an attacker would.
private final class RawClient: @unchecked Sendable {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "test.client")
    private let state = Mutex<(buffer: [UInt8], closed: Bool)>(([], false))

    init(port: UInt16) async throws {
        connection = NWConnection(host: "127.0.0.1", port: .init(rawValue: port)!, using: .tcp)
        let ready = Mutex(false)
        connection.stateUpdateHandler = { if case .ready = $0 { ready.withLock { $0 = true } } }
        connection.start(queue: queue)
        receive()
        for _ in 0..<200 where !ready.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(10)) }
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, done, error in
            guard let self else { return }
            self.state.withLock {
                if let data { $0.buffer += data }
                if done || error != nil { $0.closed = true }
            }
            if !done && error == nil { self.receive() }
        }
    }

    func send(_ bytes: [UInt8]) { connection.send(content: Data(bytes), completion: .contentProcessed { _ in }) }
    func send(_ text: String) { send(Array(text.utf8)) }

    /// Waits until `predicate` holds for what has arrived, or 3 s.
    func wait(_ predicate: ([UInt8], Bool) -> Bool) async -> [UInt8] {
        for _ in 0..<300 {
            let (buffer, closed) = state.withLock { ($0.buffer, $0.closed) }
            if predicate(buffer, closed) { return buffer }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return state.withLock { $0.buffer }
    }

    /// The whole response to one request (the server closes after it).
    func response() async -> String {
        String(decoding: await wait { _, closed in closed }, as: UTF8.self)
    }

    func take(_ count: Int) { state.withLock { $0.buffer.removeFirst(min(count, $0.buffer.count)) } }
    var isClosed: Bool { state.withLock { $0.closed } }

    /// The next server frame (unmasked), removed from the buffer.
    func nextFrame() async -> (opcode: UInt8, payload: [UInt8])? {
        let buffer = await wait { buffer, closed in Self.frameLength(buffer) != nil || closed }
        guard let length = Self.frameLength(buffer) else { return nil }
        let header = buffer[1] & 0x7F == 126 ? 4 : buffer[1] & 0x7F == 127 ? 10 : 2
        take(length)
        return (buffer[0] & 0x0F, Array(buffer[header..<length]))
    }

    private static func frameLength(_ b: [UInt8]) -> Int? {
        guard b.count >= 2 else { return nil }
        var length = Int(b[1] & 0x7F)
        var header = 2
        if length == 126 {
            guard b.count >= 4 else { return nil }
            length = Int(b[2]) << 8 | Int(b[3])
            header = 4
        } else if length == 127 {
            guard b.count >= 10 else { return nil }
            length = b[2..<10].reduce(0) { $0 << 8 | Int($1) }
            header = 10
        }
        return b.count >= header + length ? header + length : nil
    }

    func close() { connection.cancel() }
}

/// What the server handed the app.
private final class Received: Sendable {
    let commands = Mutex<[RemoteCommand]>([])
    let events = Mutex<[RemoteServer.Event]>([])
}

@Suite(.serialized) struct RemoteServerTests {
    let pairing = RemotePairing(secret: (1...32).map { UInt8($0) })!

    /// Starts a server on a free port; returns it, its port and what it received.
    private func start(
        files: [PanelFile: [UInt8]] = [.loader: Array("<p>loader</p>".utf8)], agentAccess: Bool = false
    ) async throws -> (RemoteServer, UInt16, Received) {
        let received = Received()
        let server = RemoteServer(
            pairing: pairing, ports: [0], agentAccess: agentAccess, files: files,
            allowedHosts: { ["127.0.0.1:\($0)"] },
            deliver: { block in DispatchQueue.global().async(execute: block) },
            onCommand: { command, _ in received.commands.withLock { $0.append(command) } },
            onEvent: { event in received.events.withLock { $0.append(event) } })
        server.start()
        for _ in 0..<300 {
            let port = received.events.withLock { events in
                events.compactMap { if case .ready(let port) = $0 { port } else { nil } }.first
            }
            if let port { return (server, port, received) }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw CancellationError()
    }

    private func upgradeRequest(port: UInt16, token: String?, origin: String? = nil, host: String? = nil) -> String {
        var text =
            "GET /ws HTTP/1.1\r\nHost: \(host ?? "127.0.0.1:\(port)")\r\nUpgrade: websocket\r\n"
            + "Connection: Upgrade\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n"
        if let token {
            text +=
                "Sec-WebSocket-Protocol: \(RemotePairing.protocolName), \(RemotePairing.tokenProtocolPrefix)\(token)\r\n"
        }
        if let origin { text += "Origin: \(origin)\r\n" }
        return text + "\r\n"
    }

    /// Opens a paired WebSocket and reads the hello; returns the client and the challenge.
    private func pair(port: UInt16) async throws -> (RawClient, [UInt8]) {
        let client = try await RawClient(port: port)
        client.send(upgradeRequest(port: port, token: pairing.token, origin: "http://127.0.0.1:\(port)"))
        let head = await client.wait { buffer, _ in String(decoding: buffer, as: UTF8.self).contains("\r\n\r\n") }
        let text = String(decoding: head, as: UTF8.self)
        try #require(text.hasPrefix("HTTP/1.1 101"), "\(text)")
        #expect(text.contains("Sec-WebSocket-Protocol: tvremote.v1"))
        client.take(text.range(of: "\r\n\r\n")!.upperBound.utf16Offset(in: text))
        let frame = try #require(await client.nextFrame())
        let hello = try #require(open(frame.payload))
        #expect(hello["t"] as? String == "hello")
        let challenge = try #require(Data(base64Encoded: hello["ch"] as? String ?? ""))
        return (client, Array(challenge))
    }

    private func open(_ payload: [UInt8]) -> [String: Any]? {
        SecretBox.open(Array(payload[24...]), nonce: Array(payload[0..<24]), key: pairing.key)
            .flatMap { try? JSONSerialization.jsonObject(with: Data($0)) as? [String: Any] }
    }

    private func frame(_ object: [String: Any], challenge: [UInt8], counter: Int) -> [UInt8] {
        var message = object
        message["ch"] = Data(challenge).base64EncodedString()
        message["n"] = counter
        let sealed = RemoteChannel.seal(
            Array(try! JSONSerialization.data(withJSONObject: message)), nonce: RemoteChannel.randomBytes(24),
            key: pairing.key)
        return WebSocket.encodeMasked(.init(opcode: .binary, payload: sealed), mask: [3, 1, 4, 1])
    }

    private func waitFor(_ received: Received, count: Int) async -> [RemoteCommand] {
        await waitFor(received) { $0.count >= count }
    }

    /// Waits until the commands received so far satisfy `done`, or 3 s. The bytes can arrive in
    /// any number of TCP reads, so how many hops (and so how many summed moves) is not fixed.
    private func waitFor(_ received: Received, until done: ([RemoteCommand]) -> Bool) async -> [RemoteCommand] {
        for _ in 0..<300 {
            let commands = received.commands.withLock { $0 }
            if done(commands) { return commands }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return received.commands.withLock { $0 }
    }

    @Test("The loader is served with its security headers, and the panel's own files are not served")
    func servesLoader() async throws {
        let (server, port, _) = try await start(files: [
            .loader: Array("<p>loader</p>".utf8), .script: Array("panel()".utf8), .markup: Array("<nav>".utf8),
        ])
        defer { server.stop() }
        let client = try await RawClient(port: port)
        client.send("GET / HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\n\r\n")
        let response = await client.response()
        #expect(response.hasPrefix("HTTP/1.1 200"))
        #expect(response.contains("Content-Security-Policy: default-src 'none'"))
        #expect(response.hasSuffix("<p>loader</p>"))
        // The panel reaches a phone only inside a paired session (the bundle).
        for path in ["/app.js", "/panel.html", "/app.css", "/index.html", "/loader.html"] {
            let other = try await RawClient(port: port)
            other.send("GET \(path) HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\n\r\n")
            #expect(await other.response().hasPrefix("HTTP/1.1 404"), "\(path)")
        }
    }

    @Test("Refused over the wire: a wrong Host, a GET that tries to act, a POST, another origin, a bad token")
    func refusals() async throws {
        let (server, port, _) = try await start()
        defer { server.stop() }
        let cases: [(String, String)] = [
            ("GET / HTTP/1.1\r\nHost: attacker.example:\(port)\r\n\r\n", "421"),
            ("GET /api/open?url=https://evil.example HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\n\r\n", "404"),
            ("POST /ws HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\nContent-Length: 0\r\n\r\n", "405"),
            (upgradeRequest(port: port, token: pairing.token, origin: "http://attacker.example"), "403"),
            (upgradeRequest(port: port, token: "AAAAAAAAAAAAAAAAAAAAAAAA"), "401"),
            (upgradeRequest(port: port, token: nil), "401"),
        ]
        for (request, status) in cases {
            let client = try await RawClient(port: port)
            client.send(request)
            let response = await client.response()
            #expect(response.hasPrefix("HTTP/1.1 \(status)"), "\(request.prefix(40)) → \(response.prefix(30))")
        }
    }

    @Test("After five failed pairings an address is locked out, even with the right token")
    func lockout() async throws {
        let (server, port, _) = try await start()
        defer { server.stop() }
        for _ in 0..<5 {
            let client = try await RawClient(port: port)
            client.send(upgradeRequest(port: port, token: "AAAAAAAAAAAAAAAAAAAAAAAA"))
            #expect(await client.response().hasPrefix("HTTP/1.1 401"))
        }
        let client = try await RawClient(port: port)
        client.send(upgradeRequest(port: port, token: pairing.token))
        #expect(await client.response().hasPrefix("HTTP/1.1 429"))
    }

    @Test("Sealed commands arrive in order; moves between hops are added up; replays are dropped")
    func commands() async throws {
        let (server, port, received) = try await start()
        defer { server.stop() }
        let (client, challenge) = try await pair(port: port)
        var bytes: [UInt8] = []
        for counter in 1...10 {
            bytes += frame(["t": "m", "dx": 1.5, "dy": -1], challenge: challenge, counter: counter)
        }
        let click = frame(["t": "c"], challenge: challenge, counter: 11)
        bytes += click
        bytes += frame(["t": "open", "text": "example.com", "newTab": true], challenge: challenge, counter: 12)
        client.send(bytes)
        let commands = await waitFor(received) { $0.last == .open(text: "example.com", newTab: true) }
        var moved = (0.0, 0.0)
        for case .move(let dx, let dy) in commands { moved = (moved.0 + dx, moved.1 + dy) }
        #expect(moved == (15, -10), "every move arrives, summed")
        #expect(Array(commands.suffix(2)) == [.click, .open(text: "example.com", newTab: true)])
        #expect(commands.count <= 12)

        // The click again, byte for byte: refused, and the connection stays open.
        client.send(click)
        client.send(frame(["t": "d"], challenge: challenge, counter: 13))
        let after = await waitFor(received) { $0.last == .doubleClick }
        #expect(Array(after.dropFirst(commands.count)) == [.doubleClick])
        #expect(received.events.withLock { $0 }.contains(.refused("message refused: replay")))
    }

    @Test("The loader asks for the panel over the paired socket and gets the panel's three files, sealed")
    func bundle() async throws {
        let files: [PanelFile: [UInt8]] = [
            .loader: Array("<p>loader</p>".utf8), .markup: Array("<nav></nav>".utf8), .style: Array("nav{}".utf8),
            .script: Array("run()".utf8),
        ]
        let (server, port, received) = try await start(files: files)
        defer { server.stop() }
        let (client, challenge) = try await pair(port: port)
        client.send(frame(["t": "bundle"], challenge: challenge, counter: 1))
        var bundle: [String: Any]?
        for _ in 0..<5 where bundle == nil {
            guard let next = await client.nextFrame(), let message = open(next.payload) else { break }
            if message["t"] as? String == "bundle" { bundle = message }
        }
        #expect(bundle?["html"] as? String == "<nav></nav>")
        #expect(bundle?["css"] as? String == "nav{}" && bundle?["js"] as? String == "run()")
        #expect(received.commands.withLock { $0 }.isEmpty, "asking for the panel is not a command")
    }

    @Test("An agent's request reaches the app only from a server started with agent access")
    func agentGate() async throws {
        for access in [false, true] {
            let (server, port, received) = try await start(agentAccess: access)
            defer { server.stop() }
            let (client, challenge) = try await pair(port: port)
            client.send(frame(["t": "ui"], challenge: challenge, counter: 1))
            client.send(frame(["t": "press", "id": "menu.settings"], challenge: challenge, counter: 2))
            client.send(frame(["t": "c"], challenge: challenge, counter: 3))
            let commands = await waitFor(received) { $0.last == .click }
            if access {
                #expect(
                    commands == [
                        .agent(.ui(all: false)), .agent(.press(.identifier("menu.settings"), index: 0)), .click,
                    ])
            } else {
                #expect(commands == [.click], "an ordinary pairing gets nothing but its own commands")
                #expect(received.events.withLock { $0 }.contains(.refused("agent command without agent access")))
            }
            client.close()
        }
    }

    @Test("A message recorded on one connection is refused on the next")
    func crossConnectionReplay() async throws {
        let (server, port, received) = try await start()
        defer { server.stop() }
        let (first, challenge) = try await pair(port: port)
        let recorded = frame(["t": "c"], challenge: challenge, counter: 1)
        first.send(recorded)
        _ = await waitFor(received, count: 1)
        first.close()
        let (second, _) = try await pair(port: port)
        second.send(recorded)
        try await Task.sleep(for: .milliseconds(300))
        #expect(received.commands.withLock { $0 } == [.click])
        #expect(received.events.withLock { $0 }.contains(.refused("message refused: wrongChallenge")))
    }

    @Test("A message under the wrong key closes the socket")
    func wrongKey() async throws {
        let (server, port, _) = try await start()
        defer { server.stop() }
        let (client, challenge) = try await pair(port: port)
        var message: [String: Any] = ["t": "c", "n": 1]
        message["ch"] = Data(challenge).base64EncodedString()
        let sealed = RemoteChannel.seal(
            Array(try JSONSerialization.data(withJSONObject: message)), nonce: RemoteChannel.randomBytes(24),
            key: Array(repeating: 9, count: 32))
        client.send(WebSocket.encodeMasked(.init(opcode: .binary, payload: sealed), mask: [1, 2, 3, 4]))
        let close = try #require(await client.nextFrame())
        #expect(close.opcode == 8)
        #expect(close.payload == [0x03, 0xF0], "1008, policy violation")
    }

    @Test("State reaches the phone sealed, and forgetting phones closes them with 4401")
    func broadcastAndRevoke() async throws {
        let (server, port, _) = try await start()
        defer { server.stop() }
        let (client, _) = try await pair(port: port)
        server.broadcast(["t": "state", "tabs": [] as [String]])
        let state = try #require(await client.nextFrame())
        #expect(open(state.payload)?["t"] as? String == "state")
        server.replacePairing(with: RemotePairing.generate())
        let close = try #require(await client.nextFrame())
        #expect(close.opcode == 8)
        #expect(close.payload == [0x11, 0x31])
        // The old token no longer opens a socket.
        let again = try await RawClient(port: port)
        again.send(upgradeRequest(port: port, token: pairing.token))
        #expect(await again.response().hasPrefix("HTTP/1.1 401"))
    }

    @Test("The bundled panel files are all there")
    func bundledFiles() {
        let files = RemoteServer.panelFiles()
        #expect(Set(files.keys) == Set(PanelFile.allCases))
        #expect(files[.nacl]?.count == 32_657, "tweetnacl-js 1.0.3 nacl.js, unmodified")
        #expect(
            String(decoding: files[.loader] ?? [], as: UTF8.self).contains(
                "<meta name=\"tvremote-loader\" content=\"v1\">"))
    }
}
