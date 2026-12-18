import BrowserRemote
import CryptoKit
import Foundation
import Synchronization
import Testing

/// Polls `ready` every 10 ms until it holds, for at most a minute; true when it held. For something
/// that should happen: it returns as soon as it does, and only a hang reaches the minute. The
/// package tests run in parallel, and a starved CI runner held tests for 30 s (2026-12-17), so a
/// budget of a few seconds could fail a test whose code was right. A check that nothing arrives
/// does not use it: `RawClient.arrived(within:)` waits out a short window instead.
private func poll(until ready: () -> Bool) async -> Bool {
    let giveUp = ContinuousClock.now + .seconds(60)
    while !ready() {
        guard ContinuousClock.now < giveUp else { return false }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return true
}

/// A raw TCP client, so a test can send exactly the bytes an attacker would.
///
/// A BSD socket, not an `NWConnection`: Network.framework picks the local port itself, and on a
/// busy Mac it gave a test a port the kernel still held for a connection that had just closed.
/// That connection sat in `.waiting(EADDRINUSE)` and never reached the server, and the test read
/// an empty reply 7 s later (docs/bugs/2026-11-15-remote-tests-port-in-use.md). `connect` lets
/// the kernel choose the port, which skips every port a socket still holds, and a failed connect
/// throws at once.
private final class RawClient: @unchecked Sendable {
    private let socket: Int32
    /// What has arrived, and whether reading has ended. The reader thread closes the socket under
    /// this lock, so `send` never writes to a closed descriptor that may have been reused.
    private let state = Mutex<(buffer: [UInt8], closed: Bool)>(([], false))

    init(port: UInt16) async throws {
        let socket = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard socket >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        var noSignal: Int32 = 1
        setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
        let result = Self.connect(socket, to: port)
        guard result == 0 else {
            Darwin.close(socket)
            throw POSIXError(POSIXErrorCode(rawValue: result) ?? .EIO)
        }
        self.socket = socket
        // It holds the client until the connection ends; every server a test starts stops, which
        // ends them all.
        Thread { [self] in
            var chunk = [UInt8](repeating: 0, count: 65_536)
            while true {
                let count = recv(socket, &chunk, chunk.count, 0)
                if count < 0, errno == EINTR { continue }
                if count <= 0 { break }
                state.withLock { $0.buffer += chunk[0..<count] }
            }
            state.withLock {
                $0.closed = true
                Darwin.close(socket)
            }
        }.start()
    }

    /// Connects `socket` to 127.0.0.1:`port` from the port the kernel chooses: 0, or the errno.
    private static func connect(_ socket: Int32, to port: UInt16) -> Int32 {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(socket, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return result == 0 ? 0 : errno
    }

    func send(_ bytes: [UInt8]) {
        state.withLock {
            guard !$0.closed else { return }
            var sent = 0
            while sent < bytes.count {
                let count = bytes[sent...].withUnsafeBytes { Darwin.send(socket, $0.baseAddress, $0.count, 0) }
                if count < 0, errno == EINTR { continue }
                if count <= 0 { return }
                sent += count
            }
        }
    }
    func send(_ text: String) { send(Array(text.utf8)) }

    /// Waits until `predicate` holds for what has arrived (`poll`: a minute only a hang reaches).
    func wait(_ predicate: ([UInt8], Bool) -> Bool) async -> [UInt8] {
        _ = await poll { state.withLock { predicate($0.buffer, $0.closed) } }
        return state.withLock { $0.buffer }
    }

    /// What arrived within `window`, for a check that nothing does: it waits out the whole window,
    /// so it stays short. A starved run only lengthens the window, which cannot fail the check.
    func arrived(within window: Duration) async -> [UInt8] {
        try? await Task.sleep(for: window)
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

    /// Closes the connection with a FIN, as a browser does; the reader thread then ends and closes
    /// the socket.
    func close() { state.withLock { if !$0.closed { _ = shutdown(socket, SHUT_RDWR) } } }
}

/// A clock a test moves by hand (`RemoteServer`'s `clock`).
private final class SimulatedClock: Sendable {
    private let time: Mutex<Double>
    init(_ start: Double) { time = Mutex(start) }
    var now: Double { time.withLock { $0 } }
    func set(_ value: Double) { time.withLock { $0 = value } }
}

/// What the server handed the app.
private final class Received: Sendable {
    let commands = Mutex<[RemoteCommand]>([])
    /// The session each command came from, in the same order.
    let clients = Mutex<[Int]>([])
    let events = Mutex<[RemoteServer.Event]>([])
}

@Suite(.serialized) struct RemoteServerTests {
    /// An enrolled phone's credential (id "p"), which most tests connect with.
    let pairing = RemotePairing(secret: (1...32).map { UInt8($0) })!
    /// The code's secret, which only enrols.
    let code = RemotePairing(secret: (101...132).map { UInt8($0) })!
    /// The typed code's own secret (C59): the TV shows `ShortCode.of` it.
    let typedCode = RemotePairing(secret: (141...172).map { UInt8($0) })!

    /// Starts a server on a free port; returns it, its port and what it received.
    private func start(
        files: [PanelFile: [UInt8]] = [.loader: Array("<p>loader</p>".utf8)], tables: [String: String] = [:],
        agentPhone: String? = nil, keys: RemoteKeys? = nil, transferLifetime: Double = RemoteKeys.transferLifetime,
        approvalTimeout: Double = RemoteServer.approvalTimeout,
        typedGuessBudget: Double = RemoteServer.typedGuessBudget,
        clock: (@Sendable () -> Double)? = nil,
        // A serial queue of its own, as the app's main queue is. Each delivery takes whatever commands
        // are waiting, so on a concurrent queue two of them could run at once and a later command
        // reach the app first (a busy Mac saw ui, click, press for ui, press, click).
        deliver: @escaping @Sendable (@escaping @Sendable () -> Void) -> Void = {
            [queue = DispatchQueue(label: "RemoteServerTests.deliver")] block in queue.async(execute: block)
        }
    ) async throws -> (RemoteServer, UInt16, Received) {
        let received = Received()
        let server = RemoteServer(
            keys: keys ?? RemoteKeys(code: code, typedCode: typedCode, phones: ["p": pairing]), ports: [0],
            agentPhone: agentPhone,
            files: files, tables: tables,
            allowedHosts: { ["127.0.0.1:\($0)"] },
            deliver: deliver,
            onCommand: { command, client in
                received.commands.withLock { $0.append(command) }
                received.clients.withLock { $0.append(client) }
            },
            onEvent: { event in received.events.withLock { $0.append(event) } }, transferLifetime: transferLifetime,
            approvalTimeout: approvalTimeout, typedGuessBudget: typedGuessBudget,
            clock: clock ?? { ProcessInfo.processInfo.systemUptime })
        server.start()
        var port: UInt16?
        // The server should become ready: `poll`'s minute.
        _ = await poll {
            port = received.events.withLock { events in
                events.compactMap { if case .ready(let port) = $0 { port } else { nil } }.first
            }
            return port != nil
        }
        guard let port else { throw CancellationError() }
        return (server, port, received)
    }

    private func upgradeRequest(
        port: UInt16, token: String?, origin: String? = nil, host: String? = nil, cookie: String? = nil
    ) -> String {
        var text =
            "GET /ws HTTP/1.1\r\nHost: \(host ?? "127.0.0.1:\(port)")\r\nUpgrade: websocket\r\n"
            + "Connection: Upgrade\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n"
        if let token {
            text +=
                "Sec-WebSocket-Protocol: \(RemotePairing.protocolName), \(RemotePairing.tokenProtocolPrefix)\(token)\r\n"
        }
        if let origin { text += "Origin: \(origin)\r\n" }
        if let cookie { text += "Cookie: \(cookie)\r\n" }
        return text + "\r\n"
    }

    /// Opens a WebSocket with `secret`'s token (the phone "p" by default) and reads the hello;
    /// returns the client, the challenge and the hello.
    private func pair(port: UInt16, with secret: RemotePairing? = nil) async throws -> (RawClient, [UInt8]) {
        let (client, challenge, _) = try await connect(port: port, with: secret ?? pairing)
        return (client, challenge)
    }

    private func connect(port: UInt16, with secret: RemotePairing, cookie: String? = nil) async throws
        -> (RawClient, [UInt8], [String: Any])
    {
        let client = try await RawClient(port: port)
        client.send(upgradeRequest(port: port, token: secret.token, origin: "http://127.0.0.1:\(port)", cookie: cookie))
        let head = await client.wait { buffer, _ in String(decoding: buffer, as: UTF8.self).contains("\r\n\r\n") }
        let text = String(decoding: head, as: UTF8.self)
        try #require(text.hasPrefix("HTTP/1.1 101"), "\(text)")
        #expect(text.contains("Sec-WebSocket-Protocol: tvremote.v2"))
        client.take(text.range(of: "\r\n\r\n")!.upperBound.utf16Offset(in: text))
        let frame = try #require(await client.nextFrame())
        let hello = try #require(open(frame.payload, key: secret.key), "no hello: opcode \(frame.opcode)")
        #expect(hello["t"] as? String == "hello")
        let challenge = try #require(Data(base64Encoded: hello["ch"] as? String ?? ""))
        return (client, Array(challenge), hello)
    }

    /// Sends `token` and expects the socket to open and close at once with `code`.
    private func expectClosed(port: UInt16, token: String, code: UInt16, _ comment: Comment) async throws {
        let client = try await RawClient(port: port)
        client.send(upgradeRequest(port: port, token: token, origin: "http://127.0.0.1:\(port)"))
        let head = await client.wait { buffer, _ in String(decoding: buffer, as: UTF8.self).contains("\r\n\r\n") }
        let text = String(decoding: head, as: UTF8.self)
        try #require(text.hasPrefix("HTTP/1.1 101"), comment)
        client.take(text.range(of: "\r\n\r\n")!.upperBound.utf16Offset(in: text))
        let close = try #require(await client.nextFrame(), comment)
        #expect(close.opcode == 8 && close.payload == [UInt8(code >> 8), UInt8(code & 0xff)], comment)
    }

    private func open(_ payload: [UInt8], key: [UInt8]? = nil) -> [String: Any]? {
        guard payload.count >= 24 else { return nil }
        return SecretBox.open(Array(payload[24...]), nonce: Array(payload[0..<24]), key: key ?? pairing.key)
            .flatMap { try? JSONSerialization.jsonObject(with: Data($0)) as? [String: Any] }
    }

    private func frame(_ object: [String: Any], challenge: [UInt8], counter: Int, key: [UInt8]? = nil) -> [UInt8] {
        var message = object
        message["ch"] = Data(challenge).base64EncodedString()
        message["n"] = counter
        let sealed = RemoteChannel.seal(
            Array(try! JSONSerialization.data(withJSONObject: message)), nonce: RemoteChannel.randomBytes(24),
            key: key ?? pairing.key)
        return WebSocket.encodeMasked(.init(opcode: .binary, payload: sealed), mask: [3, 1, 4, 1])
    }

    /// The next message on `client` under `key` that is not `state`, or nil when the socket closed.
    private func nextMessage(_ client: RawClient, key: [UInt8]) async -> [String: Any]? {
        for _ in 0..<10 {
            guard let next = await client.nextFrame(), next.opcode == 2 else { return nil }
            if let message = open(next.payload, key: key), message["t"] as? String != "state" { return message }
        }
        return nil
    }

    /// Enrols a phone with the code's secret over a WebSocket: its credential, and the socket,
    /// which goes on as that phone.
    private func enrol(
        port: UInt16, name: String = "iPhone · Safari", code: RemotePairing? = nil, cookie: String? = nil
    ) async throws
        -> (credential: RemotePairing, client: RawClient, challenge: [UInt8])
    {
        let code = code ?? self.code
        let (client, challenge, hello) = try await connect(port: port, with: code, cookie: cookie)
        #expect(hello["enrol"] as? Bool == true, "the code's secret is told to enrol")
        client.send(frame(["t": "enrol", "name": name], challenge: challenge, counter: 1, key: code.key))
        let answer = try #require(await nextMessage(client, key: code.key))
        #expect(answer["t"] as? String == "enrolled")
        let secret = try #require(Base64URL.decode(answer["secret"] as? String ?? ""))
        return (try #require(RemotePairing(secret: secret)), client, challenge)
    }

    private func enrolledIDs(_ received: Received) -> [String] {
        received.events.withLock { events in
            events.compactMap { if case .enrolled(let id, _, _, _, _) = $0 { id } else { nil } }
        }
    }

    /// The code the TV shows now: the one the last enrolment made, else the first.
    private func latestCode(_ received: Received) -> RemotePairing {
        received.events.withLock { events in
            events.compactMap { if case .codeUsed(_, let code, false) = $0 { code } else { nil } }.last
        } ?? code
    }

    /// The typed code's secret the TV shows now, the same way.
    private func latestTypedCode(_ received: Received) -> RemotePairing {
        received.events.withLock { events in
            events.compactMap { if case .codeUsed(_, let code, true) = $0 { code } else { nil } }.last
        } ?? typedCode
    }

    /// Waits until an event satisfies `predicate` (`poll`: a minute only a hang reaches).
    private func waitForEvent(_ received: Received, _ predicate: (RemoteServer.Event) -> Bool) async -> Bool {
        await poll { received.events.withLock { $0.contains(where: predicate) } }
    }

    private func waitFor(_ received: Received, count: Int) async -> [RemoteCommand] {
        await waitFor(received) { $0.count >= count }
    }

    /// Waits until the commands received so far satisfy `done` (`poll`: a minute only a hang
    /// reaches). The bytes can arrive in any number of TCP reads, so how many hops (and so how many
    /// summed moves) is not fixed.
    private func waitFor(_ received: Received, until done: ([RemoteCommand]) -> Bool) async -> [RemoteCommand] {
        _ = await poll { done(received.commands.withLock { $0 }) }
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
            (upgradeRequest(port: port, token: nil), "401"),
        ]
        for (request, status) in cases {
            let client = try await RawClient(port: port)
            client.send(request)
            let response = await client.response()
            #expect(response.hasPrefix("HTTP/1.1 \(status)"), "\(request.prefix(40)) → \(response.prefix(30))")
        }
    }

    @Test("An unknown token gets a socket that closes at once with 4401, and no hello")
    func unknownToken() async throws {
        let (server, port, received) = try await start()
        defer { server.stop() }
        try await expectClosed(port: port, token: "AAAAAAAAAAAAAAAAAAAAAAAA", code: 4401, "a made-up token")
        #expect(received.events.withLock { $0 }.contains(.refused("WebSocket with an unknown token")))
    }

    @Test("After five failed pairings an address is locked out, even with the right token or the code's")
    func lockout() async throws {
        let (server, port, _) = try await start()
        defer { server.stop() }
        for attempt in 0..<5 {
            try await expectClosed(port: port, token: "AAAAAAAAAAAAAAAAAAAAAAAA", code: 4401, "attempt \(attempt)")
        }
        for token in [pairing.token, code.token] {
            let client = try await RawClient(port: port)
            client.send(upgradeRequest(port: port, token: token))
            #expect(await client.response().hasPrefix("HTTP/1.1 429"))
        }
    }

    /// The next `state` on `client`, or nil after a few frames or when the socket closed.
    private func nextState(_ client: RawClient) async -> [String: Any]? {
        for _ in 0..<10 {
            guard let next = await client.nextFrame(), next.opcode == 2 else { return nil }
            if let message = open(next.payload), message["t"] as? String == "state" { return message }
        }
        return nil
    }

    @Test("A session to a profile with a PIN stays locked until its own PIN; another session stays locked meanwhile")
    func sessionLocks() async throws {
        let (server, port, received) = try await start()
        defer { server.stop() }
        server.setSessionLocks(required: true, relock: true)
        let (first, firstChallenge) = try await pair(port: port)
        let (second, secondChallenge) = try await pair(port: port)

        // Locked: a tab command is refused with `locked` and never reaches the app.
        first.send(frame(["t": "tab", "op": "new"], challenge: firstChallenge, counter: 1))
        let refused = try #require(await nextMessage(first, key: pairing.key))
        #expect(refused["t"] as? String == "notice" && refused["code"] as? String == "locked")
        #expect(received.commands.withLock { $0 }.isEmpty, "a locked session's command reached the app")

        // A PIN key reaches the app as this session's own, never the TV pad's.
        first.send(frame(["t": "pin", "digit": 7], challenge: firstChallenge, counter: 2))
        let keys = await waitFor(received, count: 1)
        #expect(keys == [.sessionPIN(.digit(7))])
        let firstID = try #require(received.clients.withLock { $0.first })

        // The app found the PIN right for the first session only.
        server.unlockSession(firstID)
        first.send(frame(["t": "tab", "op": "new"], challenge: firstChallenge, counter: 3))
        second.send(frame(["t": "tab", "op": "new"], challenge: secondChallenge, counter: 1))
        let after = await waitFor(received, count: 2)
        #expect(after.last == .newTab, "the unlocked session's command reaches the app")
        let secondRefused = try #require(await nextMessage(second, key: pairing.key))
        #expect(secondRefused["code"] as? String == "locked", "the other session stays locked")
        #expect(received.clients.withLock { $0 }.filter { $0 != firstID }.isEmpty, "nothing from the locked session")

        // The state: the profile's to the unlocked session, the locked one to the other.
        server.broadcast(["t": "state", "tabs": ["secret"]], locked: ["t": "state", "phoneLocked": true])
        let full = try #require(await nextState(first))
        let locked = try #require(await nextState(second))
        #expect(full["tabs"] != nil && full["phoneLocked"] == nil)
        #expect(locked["phoneLocked"] as? Bool == true && locked["tabs"] == nil, "a locked session got the profile")
        // A plain broadcast (a notice to all) never reaches a locked session either.
        server.broadcast(["t": "state", "tabs": ["secret"]])
        #expect(await nextState(first) != nil)

        // Send to Phone reaches the unlocked session only, and says which phones it reached.
        let reached = Mutex<Set<String>?>(nil)
        server.sendToPhones(["t": "sent", "url": "https://a.example/"]) { phones in reached.withLock { $0 = phones } }
        let sent = try #require(await nextMessage(first, key: pairing.key))
        #expect(sent["t"] as? String == "sent")
        _ = await poll { reached.withLock { $0 } != nil }  // should be reported: `poll`'s minute
        #expect(reached.withLock { $0 } == ["p"])
        // The locked session's next frame is the locked state that follows, not the page.
        server.broadcast(["t": "state", "tabs": [String]()], locked: ["t": "state", "phoneLocked": true])
        let secondFrame = try #require(await second.nextFrame())
        let secondNext = try #require(open(secondFrame.payload))
        #expect(secondNext["phoneLocked"] as? Bool == true, "the locked session got the page: \(secondNext)")
        _ = await nextState(first)

        // Lock After, the TV's sleep or a switch to another profile with a PIN: locked again.
        server.setSessionLocks(required: true, relock: true)
        first.send(frame(["t": "tab", "op": "new"], challenge: firstChallenge, counter: 4))
        let relocked = try #require(await nextMessage(first, key: pairing.key))
        #expect(relocked["code"] as? String == "locked")

        // A profile without a PIN: every session controls it.
        server.setSessionLocks(required: false, relock: false)
        second.send(frame(["t": "tab", "op": "new"], challenge: secondChallenge, counter: 2))
        let free = await waitFor(received, count: 3)
        #expect(free.count == 3 && free.last == .newTab)
    }

    /// The app runs a command on the main thread some time after the server let it through: a
    /// profile switch or Lock After in between locked the session, and the command must not run
    /// against the profile that now needs the PIN
    /// (docs/bugs/2026-11-15-command-runs-after-session-locked.md).
    @Test("A command that waited for the main thread while its session locked never reaches the app; a PIN key does")
    func commandLockedBeforeItRuns() async throws {
        let held = Mutex<[@Sendable () -> Void]>([])
        let (server, port, received) = try await start(deliver: { block in held.withLock { $0.append(block) } })
        defer { server.stop() }
        let (client, challenge) = try await pair(port: port)
        client.send(frame(["t": "tab", "op": "new"], challenge: challenge, counter: 1))
        _ = await poll { !held.withLock { $0.isEmpty } }  // should wait for the main thread: `poll`'s minute
        try #require(!held.withLock { $0.isEmpty }, "the command never waited for the main thread")
        // The main thread locks every session (a switch to a profile with a PIN) before it gets to
        // the command.
        server.setSessionLocks(required: true, relock: true)
        for block in held.withLock({ blocks in
            defer { blocks = [] }
            return blocks
        }) { block() }
        #expect(received.commands.withLock { $0 }.isEmpty, "the command ran after its session locked")
        let refused = try #require(await nextMessage(client, key: pairing.key))
        #expect(refused["code"] as? String == "locked", "the phone was not told: \(refused)")

        // Its own PIN key still reaches the app, as the session's pad.
        client.send(frame(["t": "pin", "digit": 3], challenge: challenge, counter: 2))
        _ = await poll { !held.withLock { $0.isEmpty } }  // should wait for the main thread: `poll`'s minute
        for block in held.withLock({ blocks in
            defer { blocks = [] }
            return blocks
        }) { block() }
        #expect(received.commands.withLock { $0 } == [.sessionPIN(.digit(3))])
    }

    @Test(
        "A bookmark file sent in parts reaches the app whole, once; a broken one is answered once and never reaches it")
    func bookmarkFile() async throws {
        let (server, port, received) = try await start()
        defer { server.stop() }
        let (client, challenge) = try await pair(port: port)
        var counter = 0
        func send(_ object: [String: Any]) {
            counter += 1
            client.send(frame(object, challenge: challenge, counter: counter))
        }
        send(["t": "import", "id": "f1", "seq": 0, "data": "<DL><p>"])
        send(["t": "import", "id": "f1", "seq": 1, "data": #"<DT><A HREF="https://a.example/">A</A>"#])
        send(["t": "import", "id": "f1", "seq": 2, "data": "</DL>", "last": true])
        let whole = await waitFor(received, count: 1)
        #expect(whole == [.bookmarks(.file(id: "f1", text: #"<DL><p><DT><A HREF="https://a.example/">A</A></DL>"#))])

        send(["t": "import", "id": "f2", "seq": 0, "data": "<DL>"])
        send(["t": "import", "id": "f2", "seq": 2, "data": "lost one"])
        send(["t": "import", "id": "f2", "seq": 3, "data": "</DL>", "last": true])
        let failed = try #require(await nextMessage(client, key: pairing.key))
        #expect(failed["t"] as? String == "import" && failed["op"] as? String == "failed")
        #expect(failed["id"] as? String == "f2" && failed["code"] as? String == BookmarkUploads.Failure.broken)
        send(["t": "export"])
        let after = await waitFor(received, count: 2)
        #expect(after == [whole[0], .bookmarks(.export)], "nothing of the broken file reached the app")
    }

    @Test("A session locked to a profile's PIN can neither send a bookmark file, export nor edit a favourite")
    func bookmarksLocked() async throws {
        let (server, port, received) = try await start()
        defer { server.stop() }
        server.setSessionLocks(required: true, relock: true)
        let (client, challenge) = try await pair(port: port)
        let messages: [[String: Any]] = [
            ["t": "import", "id": "f1", "seq": 0, "data": "<DL></DL>", "last": true], ["t": "export"],
            ["t": "fav", "op": "delete", "id": UUID().uuidString], ["t": "fav", "op": "add"],
        ]
        for (index, message) in messages.enumerated() {
            client.send(frame(message, challenge: challenge, counter: index + 1))
            let refused = try #require(await nextMessage(client, key: pairing.key), "\(message)")
            #expect(refused["code"] as? String == "locked", "\(message)")
        }
        #expect(received.commands.withLock { $0 }.isEmpty, "a locked session's bookmarks reached the app")
    }

    @Test(
        "A backup to restore goes in parts beside a bookmark file and reaches the app whole; a locked session's never")
    func restoreFile() async throws {
        let (server, port, received) = try await start()
        defer { server.stop() }
        let (client, challenge) = try await pair(port: port)
        var counter = 0
        func send(_ object: [String: Any]) {
            counter += 1
            client.send(frame(object, challenge: challenge, counter: counter))
        }
        // Two uploads of two kinds from one session: neither replaces the other.
        send(["t": "restore", "id": "b1", "seq": 0, "data": #"{"format":"#])
        send(["t": "import", "id": "f1", "seq": 0, "data": "<DL></DL>", "last": true])
        send(["t": "restore", "id": "b1", "seq": 1, "data": #""x"}"#, "last": true])
        let whole = await waitFor(received, count: 2)
        #expect(
            whole == [
                .bookmarks(.file(id: "f1", text: "<DL></DL>")), .backup(.file(id: "b1", text: #"{"format":"x"}"#)),
            ])
        send(["t": "restore", "id": "b2", "seq": 1, "data": "out of order"])
        let failed = try #require(await nextMessage(client, key: pairing.key))
        #expect(failed["t"] as? String == "restore" && failed["code"] as? String == BackupNotice.broken)

        server.setSessionLocks(required: true, relock: true)
        send(["t": "restore", "id": "b3", "seq": 0, "data": "{}", "last": true])
        let refused = try #require(await nextMessage(client, key: pairing.key))
        #expect(refused["code"] as? String == "locked")
        send(["t": "backup", "op": "make", "id": "m1", "sections": ["settings"]])
        #expect(try #require(await nextMessage(client, key: pairing.key))["code"] as? String == "locked")
        #expect(received.commands.withLock { $0 }.count == 2, "nothing from the locked session reached the app")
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

    /// C43: the panel shows "Home network · 7 ms", timed with the keepalive it already sends every
    /// 15 s. The server must answer it on the same connection, with the phone's number, and never
    /// pass it to the app or echo anything else.
    @Test("A keepalive with a probe comes back with the same number; a plain one or a bad probe gets nothing")
    func keepAliveRoundTrip() async throws {
        let (server, port, received) = try await start()
        defer { server.stop() }
        let (client, challenge) = try await pair(port: port)
        client.send(frame(["t": "k"], challenge: challenge, counter: 1))
        client.send(frame(["t": "k", "p": "<b>"], challenge: challenge, counter: 2))
        client.send(frame(["t": "k", "p": -1], challenge: challenge, counter: 3))
        client.send(frame(["t": "k", "p": 41], challenge: challenge, counter: 4))
        var echo: [String: Any]?
        for _ in 0..<6 where echo == nil {
            guard let next = await client.nextFrame(), let message = open(next.payload) else { break }
            if message["t"] as? String == "k" { echo = message }
        }
        #expect(echo?["p"] as? Int == 41, "the first answer is the valid probe's: the others got none")
        client.send(frame(["t": "c"], challenge: challenge, counter: 5))
        let commands = await waitFor(received, count: 1)
        #expect(commands == [.click], "no keepalive reached the app")
    }

    @Test("Only a whole probe from 0 to maxProbe is echoed", arguments: [0, 7, RemoteServer.maxProbe])
    func keepAliveEchoValues(probe: Int) {
        let echo = RemoteServer.keepAliveEcho(["t": "k", "p": probe])
        #expect(echo?["t"] as? String == "k" && echo?["p"] as? Int == probe)
        #expect(RemoteServer.keepAliveEcho(["t": "k", "p": RemoteServer.maxProbe + 1]) == nil)
        #expect(RemoteServer.keepAliveEcho(["t": "m", "p": probe]) == nil)
        #expect(RemoteServer.keepAliveEcho(["t": "k", "p": 1.5]) == nil)
    }

    @Test("A shared link reaches the app with the phone that shared it; one the TV would not open gets share-invalid")
    func share() async throws {
        let (server, port, received) = try await start()
        defer { server.stop() }
        let (client, challenge) = try await pair(port: port)
        client.send(
            frame(["t": "open", "share": true, "text": "javascript:alert(1)"], challenge: challenge, counter: 1))
        var notice: [String: Any]?
        for _ in 0..<5 where notice == nil {
            guard let next = await client.nextFrame(), let message = open(next.payload) else { break }
            if message["t"] as? String == "notice" { notice = message }
        }
        #expect(notice?["code"] as? String == "share-invalid" && notice?["warn"] as? Bool == true)
        client.send(
            frame(["t": "open", "share": true, "text": "https://example.com/"], challenge: challenge, counter: 2))
        let commands = await waitFor(received, count: 1)
        let link = try #require(SharedLink("https://example.com/", newTab: true, phone: "p"))
        #expect(commands == [.share(link)], "the refused one never reached the app; the phone is the paired one")
    }

    @Test("A stream address the TV's player would not take gets stream-invalid and never reaches the app")
    func streamAddress() async throws {
        let (server, port, received) = try await start()
        defer { server.stop() }
        let (client, challenge) = try await pair(port: port)
        client.send(
            frame(["t": "media", "op": "play", "url": "javascript:alert(1)"], challenge: challenge, counter: 1))
        var notice: [String: Any]?
        for _ in 0..<5 where notice == nil {
            guard let next = await client.nextFrame(), let message = open(next.payload) else { break }
            if message["t"] as? String == "notice" { notice = message }
        }
        #expect(notice?["code"] as? String == "stream-invalid" && notice?["warn"] as? Bool == true)
        let address = "https://cdn.example/v.m3u8"
        client.send(frame(["t": "media", "op": "play", "url": address], challenge: challenge, counter: 2))
        let commands = await waitFor(received, count: 1)
        #expect(commands == [.media(.play(URL(string: address)!))])
    }

    @Test(
        "The loader asks for the panel in its language over the paired socket and gets the panel's three files and that one table, sealed"
    )
    func bundle() async throws {
        let files: [PanelFile: [UInt8]] = [
            .loader: Array("<p>loader</p>".utf8), .markup: Array("<nav></nav>".utf8), .style: Array("nav{}".utf8),
            .script: Array("run()".utf8),
        ]
        let tables = ["en": #"{"back":"Back"}"#, "ja": #"{"back":"戻る"}"#, "tr": #"{"back":"Geri"}"#]
        let (server, port, received) = try await start(files: files, tables: tables)
        defer { server.stop() }
        let (client, challenge) = try await pair(port: port)
        client.send(frame(["t": "bundle", "lang": "ja"], challenge: challenge, counter: 1))
        var bundle: [String: Any]?
        for _ in 0..<5 where bundle == nil {
            guard let next = await client.nextFrame(), let message = open(next.payload) else { break }
            if message["t"] as? String == "bundle" { bundle = message }
        }
        #expect(bundle?["html"] as? String == "<nav></nav>")
        #expect(bundle?["css"] as? String == "nav{}" && bundle?["js"] as? String == "run()")
        #expect(bundle?["lang"] as? String == "ja" && bundle?["strings"] as? String == tables["ja"])
        #expect(received.commands.withLock { $0 }.isEmpty, "asking for the panel is not a command")
    }

    @Test("An agent's request reaches the app only from the phone a server was started to give agent access")
    func agentGate() async throws {
        for access in [false, true] {
            // With access, it belongs to the phone "p"; another phone ("q") would not have it.
            let (server, port, received) = try await start(agentPhone: access ? "p" : "q")
            defer { server.stop() }
            let (client, challenge) = try await pair(port: port)
            client.send(frame(["t": "ui"], challenge: challenge, counter: 1))
            client.send(frame(["t": "press", "id": "sidebar.settings"], challenge: challenge, counter: 2))
            client.send(frame(["t": "c"], challenge: challenge, counter: 3))
            let commands = await waitFor(received) { $0.last == .click }
            if access {
                #expect(
                    commands == [
                        .agent(.ui(all: false)), .agent(.press(.identifier("sidebar.settings"), index: 0)), .click,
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

    @Test("State reaches a phone sealed; a session opened with the code's secret gets none")
    func broadcastOnlyToPhones() async throws {
        let (server, port, _) = try await start()
        defer { server.stop() }
        let (client, _) = try await pair(port: port)
        let (enrolling, _, _) = try await connect(port: port, with: code)
        server.broadcast(["t": "state", "tabs": [] as [String]])
        let state = try #require(await client.nextFrame())
        #expect(open(state.payload)?["t"] as? String == "state")
        try await Task.sleep(for: .milliseconds(200))
        // Nothing should arrive: a short window, waited out.
        #expect(await enrolling.arrived(within: .seconds(3)).isEmpty, "the code's session got the state")
    }

    @Test(
        "A phone enrols with the code's secret: it gets its own credential, goes on as that phone, and comes back with it"
    )
    func enrolment() async throws {
        let files: [PanelFile: [UInt8]] = [
            .loader: Array("<p>loader</p>".utf8), .markup: Array("<nav></nav>".utf8), .style: [], .script: [],
        ]
        let (server, port, received) = try await start(files: files)
        defer { server.stop() }
        let (enrolling, challenge, hello) = try await connect(port: port, with: code)
        #expect(hello["enrol"] as? Bool == true)
        // Before it enrols, the code's session gets no panel and sends no command.
        enrolling.send(frame(["t": "bundle"], challenge: challenge, counter: 1, key: code.key))
        enrolling.send(frame(["t": "c"], challenge: challenge, counter: 2, key: code.key))
        enrolling.send(
            frame(["t": "enrol", "name": "iPhone\u{7} ·  Safari"], challenge: challenge, counter: 3, key: code.key))
        let answer = try #require(await nextMessage(enrolling, key: code.key))
        #expect(answer["t"] as? String == "enrolled", "the bundle was not sent before enrolment")
        let credential = try #require(
            Base64URL.decode(answer["secret"] as? String ?? "").flatMap { RemotePairing(secret: $0) })
        #expect(credential != code && credential != pairing)
        #expect(received.commands.withLock { $0 }.isEmpty, "a command before enrolment reached the app")
        #expect(received.events.withLock { $0 }.contains(.refused("message before enrolment")))
        let id = try #require(enrolledIDs(received).first)
        let next = latestCode(received)
        #expect(next != code, "the enrolment made a new code")
        #expect(
            received.events.withLock { $0 }.contains(
                .enrolled(
                    id: id, credential: credential, transport: .home, details: PhoneDetails(name: "iPhone · Safari"))))
        #expect(received.events.withLock { $0 }.contains(.codeUsed(usedCode: code, newCode: next, typed: false)))
        #expect(await waitForEvent(received) { $0 == .phonesChanged([id]) })

        // The same socket goes on as the phone: it gets the panel now.
        enrolling.send(frame(["t": "bundle"], challenge: challenge, counter: 4, key: code.key))
        #expect(await nextMessage(enrolling, key: code.key)?["html"] as? String == "<nav></nav>")
        enrolling.close()

        // Next time it connects with its credential: no enrolment, and it is seen.
        let (again, againChallenge, againHello) = try await connect(port: port, with: credential)
        #expect(againHello["enrol"] == nil)
        again.send(frame(["t": "c"], challenge: againChallenge, counter: 1, key: credential.key))
        #expect(await waitFor(received, count: 1) == [.click])
        #expect(await waitForEvent(received) { $0 == .phoneSeen(id: id, transport: .home, address: nil) })
    }

    @Test(
        "The code is one-time: the enrolment that uses it makes a new one, and the old one is refused as used (4410)"
    )
    func oneTimeCode() async throws {
        let (server, port, received) = try await start()
        defer { server.stop() }
        // A second phone holding the same code has a session open before the first one enrols.
        let (waiting, _, waitingHello) = try await connect(port: port, with: code)
        #expect(waitingHello["enrol"] as? Bool == true)
        _ = try await enrol(port: port, name: "First")
        let close = try #require(await waiting.nextFrame())
        #expect(close.opcode == 8 && close.payload == [0x11, 0x3A], "4410 to the session with the used code")
        let next = latestCode(received)
        #expect(next != code)
        // A photo of the old code: refused as used, and that counts as a failed pairing.
        try await expectClosed(port: port, token: code.token, code: 4410, "the used code")
        #expect(received.events.withLock { $0 }.contains(.refused("WebSocket with a used code")))
        // The new code pairs the second phone, and is then used up in turn.
        _ = try await enrol(port: port, name: "Second", code: next)
        #expect(latestCode(received) != next && enrolledIDs(received).count == 2)
        try await expectClosed(port: port, token: next.token, code: 4410, "the second code")
    }

    @Test(
        "A rotated code pairs one phone within its grace, also from a session opened before; then it opens nothing"
    )
    func rotationGrace() async throws {
        let (server, port, received) = try await start()
        defer { server.stop() }
        // A camera read the code just before it changed: its page connects, then the code rotates.
        let (early, earlyChallenge, _) = try await connect(port: port, with: code)
        let second = RemotePairing.generate()
        server.rotateCode(to: second, grace: 30)
        try await Task.sleep(for: .milliseconds(100))
        early.send(frame(["t": "enrol", "name": "Early"], challenge: earlyChallenge, counter: 1, key: code.key))
        #expect(await nextMessage(early, key: code.key)?["t"] as? String == "enrolled")
        #expect(
            await waitForEvent(received) {
                if case .codeUsed(let used, let shown, false) = $0 {
                    used == code && shown == second
                } else {
                    false
                }
            }, "the grace code was used up and the code on screen stayed")
        try await expectClosed(port: port, token: code.token, code: 4410, "the grace code, once used")

        // The code on screen pairs as usual; the next rotation leaves its code a short grace.
        let third = RemotePairing.generate()
        server.rotateCode(to: third, grace: 0.3)
        let (late, _, lateHello) = try await connect(port: port, with: second)
        #expect(lateHello["enrol"] as? Bool == true, "within the grace the old code still enrols")
        try await Task.sleep(for: .seconds(2.5))
        let close = try #require(await late.nextFrame())
        #expect(close.opcode == 8 && close.payload == [0x11, 0x31], "past the grace an open session closes, 4401")
        try await expectClosed(port: port, token: second.token, code: 4401, "past its grace: unknown, not used")
        _ = try await enrol(port: port, code: third)
    }

    /// The short code typed for a typed code's secret, as a secret.
    private func typed(_ code: RemotePairing) -> RemotePairing { ShortCode.pairing(ShortCode.of(code)) }

    /// Opens a session with the typed short code and asks to enrol; returns the socket, its key,
    /// the TV's `pending` answer and the request's id.
    private func requestWithTypedCode(
        port: UInt16, _ received: Received, phoneKey: String? = nil
    ) async throws -> (RawClient, RemotePairing, [String: Any], String) {
        let short = typed(latestTypedCode(received))
        let (client, challenge, hello) = try await connect(port: port, with: short)
        #expect(hello["enrol"] as? Bool == true, "a typed code is told to enrol")
        var message: [String: Any] = ["t": "enrol", "name": "Phone · Typed"]
        if let phoneKey { message["pk"] = phoneKey }
        client.send(frame(message, challenge: challenge, counter: 1, key: short.key))
        let answer = try #require(await nextMessage(client, key: short.key))
        #expect(answer["t"] as? String == "pending")
        let match = answer["match"] as? String ?? ""
        #expect(match.count == 2 && match.allSatisfy(\.isNumber), "a two-digit number for the TV and the phone")
        var request: String?
        // The TV should be asked to approve: `poll`'s minute.
        _ = await poll {
            request = received.events.withLock { events in
                events.compactMap {
                    if case .approvalRequested(let id, "Phone · Typed", match) = $0 { id } else { nil }
                }.last
            }
            return request != nil
        }
        return (client, short, answer, try #require(request))
    }

    @Test("A typed code waits for Allow on the TV, and is used up as soon as it asks; then the phone is paired")
    func typedCodeAllowed() async throws {
        let (server, port, received) = try await start()
        defer { server.stop() }
        let (client, short, _, request) = try await requestWithTypedCode(port: port, received)
        #expect(enrolledIDs(received).isEmpty, "no credential before the TV allows it")
        // The typed code was used by the request: nobody else can ask with it. The QR code is its
        // own and still pairs (C59).
        try await expectClosed(port: port, token: short.token, code: 4410, "the typed code again")
        let (_, _, qrHello) = try await connect(port: port, with: code)
        #expect(qrHello["enrol"] as? Bool == true, "the typed code used up the QR code")
        server.approve(request, allow: true)
        let answer = try #require(await nextMessage(client, key: short.key))
        let credential = try #require(
            Base64URL.decode(answer["secret"] as? String ?? "").flatMap { RemotePairing(secret: $0) })
        let id = try #require(enrolledIDs(received).first)
        #expect(received.events.withLock { $0 }.contains(.approvalEnded(id: request)))
        #expect(
            received.events.withLock { $0 }.contains(
                .enrolled(
                    id: id, credential: credential, transport: .home, details: PhoneDetails(name: "Phone · Typed"))))
        _ = try await pair(port: port, with: credential)
    }

    @Test("Deny, or no answer in time, ends a typed-code request with 4403 and pairs nobody")
    func typedCodeDenied() async throws {
        let (server, port, received) = try await start(approvalTimeout: 0.5)
        defer { server.stop() }
        let (client, _, _, request) = try await requestWithTypedCode(port: port, received)
        server.approve(request, allow: false)
        let close = try #require(await client.nextFrame())
        #expect(close.opcode == 8 && close.payload == [0x11, 0x33], "4403 after Deny")
        // The next code, typed, and nobody answers: after the timeout (0.5 s here) the same.
        let (late, _, _, lateRequest) = try await requestWithTypedCode(port: port, received)
        try await Task.sleep(for: .seconds(2.5))
        let timeout = try #require(await late.nextFrame())
        #expect(timeout.opcode == 8 && timeout.payload == [0x11, 0x33], "4403 after the timeout")
        #expect(received.events.withLock { $0 }.contains(.approvalEnded(id: lateRequest)))
        #expect(enrolledIDs(received).isEmpty)
    }

    @Test(
        "A typed rotation keeps the old typed code for its grace and moves its open sessions to it; the QR code stays"
    )
    func typedRotationGrace() async throws {
        let (server, port, received) = try await start()
        defer { server.stop() }
        let old = typed(typedCode)
        let (early, _, _) = try await connect(port: port, with: old)
        let next = RemotePairing.generate()
        server.rotateTypedCode(to: next, grace: 0.3)
        // Within the grace the old typed code still asks the TV; the new one does too.
        let (late, _, lateHello) = try await connect(port: port, with: old)
        #expect(lateHello["enrol"] as? Bool == true, "within the grace the old typed code still enrols")
        let (_, _, newHello) = try await connect(port: port, with: typed(next))
        #expect(newHello["enrol"] as? Bool == true)
        let (_, _, qrHello) = try await connect(port: port, with: code)
        #expect(qrHello["enrol"] as? Bool == true, "a typed rotation moved the QR code")
        // Past it (0.3 s here) both sessions on the old typed code close, 4401, and it opens nothing.
        try await Task.sleep(for: .seconds(2.5))
        for socket in [early, late] {
            let close = try #require(await socket.nextFrame())
            #expect(close.opcode == 8 && close.payload == [0x11, 0x31])
        }
        try await expectClosed(port: port, token: old.token, code: 4401, "past its grace: unknown, not used")
        #expect(latestTypedCode(received) == typedCode, "a rotation is not a use")
    }

    @Test("A grace or a transfer that ends closes only its own sessions; one opened with a code on screen pairs")
    func endingGraceKeepsCodesOnScreen() async throws {
        // A simulated clock: a grace and a transfer end when the test says, not after a sleep. It
        // stays under 45 s from the sessions' start, or the sweep would close them as silent.
        let clock = SimulatedClock(1000)
        let (server, port, received) = try await start(transferLifetime: 5, clock: { clock.now })
        defer { server.stop() }
        let (phone, challenge) = try await pair(port: port)
        phone.send(frame(["t": "transfer"], challenge: challenge, counter: 1))
        let answer = try #require(await nextMessage(phone, key: pairing.key))
        let transfer = try #require(
            Base64URL.decode(answer["secret"] as? String ?? "").flatMap { RemotePairing(secret: $0) })
        let second = RemotePairing.generate()
        let nextTyped = RemotePairing.generate()
        server.rotateCode(to: second, grace: 30)
        server.rotateTypedCode(to: nextTyped, grace: 40)
        // A phone scans the new QR code, another types the new typed code; neither has enrolled yet.
        let (scanned, scannedChallenge, scannedHello) = try await connect(port: port, with: second)
        #expect(scannedHello["enrol"] as? Bool == true)
        let short = typed(nextTyped)
        let (typing, typingChallenge, typingHello) = try await connect(port: port, with: short)
        #expect(typingHello["enrol"] as? Bool == true)

        // The transfer ends (5 s), then the QR code's grace (30 s), then the typed code's (40 s).
        // Each is noticed by the next request, which here names what ended: 4401 for each.
        clock.set(1010)
        try await expectClosed(port: port, token: transfer.token, code: 4401, "the transfer past its lifetime")
        clock.set(1031)
        try await expectClosed(port: port, token: code.token, code: 4401, "the old QR code past its grace")
        clock.set(1041)
        try await expectClosed(port: port, token: typed(typedCode).token, code: 4401, "the old typed code, past it")

        // The sessions opened with the codes on screen were not part of any of it: both still enrol.
        scanned.send(frame(["t": "enrol", "name": "Scan"], challenge: scannedChallenge, counter: 1, key: second.key))
        #expect(await nextMessage(scanned, key: second.key)?["t"] as? String == "enrolled", "the QR code on screen")
        typing.send(frame(["t": "enrol", "name": "Typed"], challenge: typingChallenge, counter: 1, key: short.key))
        #expect(await nextMessage(typing, key: short.key)?["t"] as? String == "pending", "the typed code on screen")
        #expect(enrolledIDs(received).count == 1)
    }

    @Test("Only one typed-code request waits at a time")
    func oneRequestAtATime() async throws {
        let (server, port, received) = try await start()
        defer { server.stop() }
        _ = try await requestWithTypedCode(port: port, received)
        // A second phone with the new code typed: refused while the first waits.
        let short = typed(latestTypedCode(received))
        let (client, challenge, _) = try await connect(port: port, with: short)
        client.send(frame(["t": "enrol", "name": "Second"], challenge: challenge, counter: 1, key: short.key))
        let close = try #require(await client.nextFrame())
        #expect(close.opcode == 8 && close.payload == [0x11, 0x33])
    }

    @Test("With the phone's public key the credential comes back sealed to it, and the socket closes")
    func sealedEnrolment() async throws {
        let (server, port, received) = try await start()
        defer { server.stop() }
        let phone = Curve25519.KeyAgreement.PrivateKey()
        let (client, short, _, request) = try await requestWithTypedCode(
            port: port, received, phoneKey: Base64URL.encode(Array(phone.publicKey.rawRepresentation)))
        server.approve(request, allow: true)
        let answer = try #require(await nextMessage(client, key: short.key))
        #expect(answer["secret"] == nil, "the credential never travels under the typed code's key")
        let tvKey = try Curve25519.KeyAgreement.PublicKey(
            rawRepresentation: try #require(Base64URL.decode(answer["pk"] as? String ?? "")))
        let shared = try phone.sharedSecretFromKeyAgreement(with: tvKey).withUnsafeBytes { Array($0) }
        let box = try #require(Base64URL.decode(answer["box"] as? String ?? ""))
        let credential = try #require(
            SecretBox.open(Array(box[24...]), nonce: Array(box[0..<24]), key: LoaderProtocol.enrolKey(shared))
                .flatMap { RemotePairing(secret: $0) })
        let id = try #require(enrolledIDs(received).first)
        #expect(
            received.events.withLock { $0 }.contains(
                .enrolled(
                    id: id, credential: credential, transport: .home, details: PhoneDetails(name: "Phone · Typed"))))
        let close = try #require(await client.nextFrame())
        #expect(close.opcode == 8 && close.payload == [0x03, 0xE8], "1000: reconnect with the credential")
        _ = try await pair(port: port, with: credential)
    }

    @Test("Once the TV-wide budget of failed pairings is used up, even the right typed code is refused")
    func typedGuessBudget() async throws {
        let (server, port, _) = try await start(typedGuessBudget: 3)
        defer { server.stop() }
        for attempt in 0..<3 {
            try await expectClosed(port: port, token: "AAAAAAAAAAAAAAAAAAAAAAAA", code: 4401, "guess \(attempt)")
        }
        try await expectClosed(port: port, token: typed(typedCode).token, code: 4401, "the right typed code")
        // The QR code does not depend on it.
        let (_, _, hello) = try await connect(port: port, with: code)
        #expect(hello["enrol"] as? Bool == true)
    }

    @Test("A paired phone can name itself; a session that has not enrolled cannot")
    func phoneNamesItself() async throws {
        let (server, port, received) = try await start()
        defer { server.stop() }
        let (client, challenge) = try await pair(port: port)
        client.send(frame(["t": "name", "name": " Kitchen\u{0}iPhone "], challenge: challenge, counter: 1))
        #expect(await waitForEvent(received) { $0 == .phoneNamed(id: "p", name: "Kitchen iPhone") })
        let (enrolling, codeChallenge, _) = try await connect(port: port, with: code)
        enrolling.send(frame(["t": "name", "name": "Intruder"], challenge: codeChallenge, counter: 1, key: code.key))
        try await Task.sleep(for: .milliseconds(300))
        #expect(
            !received.events.withLock { $0 }.contains {
                if case .phoneNamed(_, "Intruder") = $0 { true } else { false }
            })
    }

    @Test("A paired phone gets a one-time transfer secret: it pairs one more phone, once, and expires")
    func transfer() async throws {
        let (server, port, received) = try await start(transferLifetime: 0.5)
        defer { server.stop() }
        let (client, challenge) = try await pair(port: port)
        client.send(frame(["t": "transfer"], challenge: challenge, counter: 1))
        let answer = try #require(await nextMessage(client, key: pairing.key))
        #expect(answer["t"] as? String == "transfer" && answer["ttl"] as? Int == 0)
        let secret = try #require(
            Base64URL.decode(answer["secret"] as? String ?? "").flatMap { RemotePairing(secret: $0) })
        let (homeScreen, _, _) = try await enrol(port: port, name: "iPhone · Home Screen", code: secret)
        #expect(enrolledIDs(received).count == 1, "paired at once, no approval")
        #expect(latestCode(received) == code, "the code on screen stays")
        try await expectClosed(port: port, token: secret.token, code: 4410, "the transfer secret again")
        _ = try await pair(port: port, with: homeScreen)
        // Another one, left unused past its lifetime (0.5 s here): it opens nothing.
        client.send(frame(["t": "transfer"], challenge: challenge, counter: 2))
        let second = try #require(await nextMessage(client, key: pairing.key))
        let expired = try #require(
            Base64URL.decode(second["secret"] as? String ?? "").flatMap { RemotePairing(secret: $0) })
        try await Task.sleep(for: .seconds(2.5))
        try await expectClosed(port: port, token: expired.token, code: 4401, "an expired transfer secret")
    }

    @Test("A session opened with a typed code or a transfer secret gets no transfer secret, nor a panel")
    func transferOnlyForPhones() async throws {
        let (server, port, _) = try await start()
        defer { server.stop() }
        let (client, challenge, _) = try await connect(port: port, with: code)
        client.send(frame(["t": "transfer"], challenge: challenge, counter: 1, key: code.key))
        try await Task.sleep(for: .milliseconds(300))
        // Nothing should arrive: a short window, waited out.
        #expect(await client.arrived(within: .seconds(3)).isEmpty)
    }

    @Test("An unused code that expires is replaced: it then opens nothing, and phones stay paired")
    func expiredCode() async throws {
        let (server, port, _) = try await start()
        defer { server.stop() }
        let (enrolling, _, _) = try await connect(port: port, with: code)
        let fresh = RemotePairing.generate()
        server.replaceCode(with: fresh)
        let close = try #require(await enrolling.nextFrame())
        #expect(close.opcode == 8 && close.payload == [0x11, 0x31], "4401: the code was replaced, not used")
        try await expectClosed(port: port, token: code.token, code: 4401, "the expired code")
        _ = try await pair(port: port)
        _ = try await enrol(port: port, code: fresh)
    }

    /// Enrols with the code the TV shows now; also returns that code, which keys the socket.
    private func enrolWithLatest(port: UInt16, _ received: Received, name: String) async throws
        -> (credential: RemotePairing, client: RawClient, code: RemotePairing)
    {
        let used = latestCode(received)
        let (credential, client, _) = try await enrol(port: port, name: name, code: used)
        return (credential, client, used)
    }

    @Test("Removing one phone closes it with 4401 and revokes its credential and the old code; the other stays")
    func removeOne() async throws {
        let (server, port, received) = try await start()
        defer { server.stop() }
        let (first, firstSocket, _) = try await enrolWithLatest(port: port, received, name: "First")
        let (second, secondSocket, secondCode) = try await enrolWithLatest(port: port, received, name: "Second")
        let ids = enrolledIDs(received)
        try #require(ids.count == 2)
        let shown = latestCode(received)
        let newCode = RemotePairing.generate()
        let shownTyped = typed(latestTypedCode(received))
        server.removePhone(ids[0], newCode: newCode, newTypedCode: RemotePairing.generate())
        let close = try #require(await firstSocket.nextFrame())
        #expect(close.opcode == 8 && close.payload == [0x11, 0x31], "4401 to the removed phone")
        #expect(await waitForEvent(received) { $0 == .phonesChanged([ids[1]]) })
        server.broadcast(["t": "state"])
        let state = try #require(await secondSocket.nextFrame())
        #expect(state.opcode == 2 && open(state.payload, key: secondCode.key)?["t"] as? String == "state")
        try await expectClosed(port: port, token: first.token, code: 4401, "the removed phone's credential")
        try await expectClosed(port: port, token: shown.token, code: 4401, "the code on screen, which it may have seen")
        try await expectClosed(port: port, token: shownTyped.token, code: 4401, "the typed code on screen")
        try await expectClosed(port: port, token: code.token, code: 4410, "the code it used")
        _ = try await pair(port: port, with: second)
        _ = try await pair(port: port, with: pairing)
        // The new code enrols.
        _ = try await enrol(port: port, name: "Third", code: newCode)
    }

    @Test("Forget All closes every phone with 4401 and revokes every credential and the old code")
    func forgetAll() async throws {
        let (server, port, received) = try await start()
        defer { server.stop() }
        let (enrolled, socket, _) = try await enrol(port: port)
        let (testPhone, _) = try await pair(port: port)
        let shown = latestCode(received)
        let newCode = RemotePairing.generate()
        server.forgetAll(newCode: newCode, newTypedCode: RemotePairing.generate(), keeping: [])
        for client in [socket, testPhone] {
            let close = try #require(await client.nextFrame())
            #expect(close.opcode == 8 && close.payload == [0x11, 0x31])
        }
        #expect(await waitForEvent(received) { $0 == .phonesChanged([]) })
        // Four failed pairings: a fifth would lock this address out before the new code enrols.
        // Remove checks the old typed code (removeOne).
        for (token, what) in [(enrolled.token, "an enrolled phone"), (pairing.token, "p"), (shown.token, "old code")] {
            try await expectClosed(port: port, token: token, code: 4401, "\(what)")
        }
        try await expectClosed(port: port, token: code.token, code: 4410, "a used code stays used")
        _ = try await enrol(port: port, code: newCode)
    }

    @Test("Forget All can keep this launch's test phone")
    func forgetAllKeeping() async throws {
        let (server, port, _) = try await start()
        defer { server.stop() }
        let (enrolled, _, _) = try await enrol(port: port)
        server.forgetAll(newCode: RemotePairing.generate(), newTypedCode: RemotePairing.generate(), keeping: ["p"])
        try await Task.sleep(for: .milliseconds(100))
        try await expectClosed(port: port, token: enrolled.token, code: 4401, "the enrolled phone")
        _ = try await pair(port: port)
    }

    @Test("With every place taken, an enrolment ends with 4429 and adds nobody")
    func full() async throws {
        var phones: [String: RemotePairing] = [:]
        for index in 0..<RemoteKeys.maxPhones { phones["\(index)"] = RemotePairing.generate() }
        let (server, port, received) = try await start(keys: RemoteKeys(code: code, phones: phones))
        defer { server.stop() }
        let (client, challenge, _) = try await connect(port: port, with: code)
        client.send(frame(["t": "enrol", "name": "Ninth"], challenge: challenge, counter: 1, key: code.key))
        let close = try #require(await client.nextFrame())
        #expect(close.opcode == 8 && close.payload == [0x11, 0x4D], "4429")
        #expect(enrolledIDs(received).isEmpty)
        #expect(received.events.withLock { $0 }.contains(.refused("enrolment with every place taken")))
    }

    // MARK: The browser's mark (docs/bugs/2026-11-08-safari-drops-pairing.md)

    /// The `Cookie` a browser sends back after loading the TV's page: the `name=value` part of the
    /// page's `Set-Cookie`.
    private func loadPage(port: UInt16, cookie: String? = nil) async throws -> (cookie: String, header: String) {
        let page = try await RawClient(port: port)
        page.send(
            "GET / HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\n" + (cookie.map { "Cookie: \($0)\r\n" } ?? "") + "\r\n")
        let response = await page.response()
        let header = try #require(
            response.components(separatedBy: "\r\n").first { $0.hasPrefix("Set-Cookie: ") }, "no cookie: \(response)")
        let value = String(header.dropFirst("Set-Cookie: ".count))
        return (String(value.prefix { $0 != ";" }), value)
    }

    /// Each replacing enrolment: the phone that went, and the one that took its place.
    private func replacements(_ received: Received) -> [[String]] {
        received.events.withLock {
            $0.compactMap { if case .enrolled(let id, _, _, _, let old?) = $0 { [old, id] } else { nil } }
        }
    }

    /// Safari may delete the loader's `localStorage` but keeps cookies a server set. Without the
    /// mark, the browser that lost its pairing and scanned again was a second phone, and the TV
    /// listed it twice (and the old credential kept a place of the eight).
    @Test("A browser that lost its storage and pairs again replaces its old entry: the old credential opens nothing")
    func samePhonePairsAgain() async throws {
        let (server, port, received) = try await start(keys: RemoteKeys(code: code, typedCode: typedCode))
        defer { server.stop() }
        let (cookie, header) = try await loadPage(port: port)
        #expect(header.contains("HttpOnly") && header.contains("Path=/") && header.contains("Max-Age=34560000"))
        #expect(!header.contains("Domain"), "host-only: the TV's own name or address, no other host")
        let first = try await enrol(port: port, cookie: cookie)
        first.client.close()
        #expect(await waitForEvent(received) { $0 == .phonesChanged([]) })

        // Storage gone, the cookie kept: the page loads again (the same mark comes back) and enrols
        // with the code now on screen.
        let (again, _) = try await loadPage(port: port, cookie: cookie)
        #expect(again == cookie, "the page keeps the browser's mark, for 400 days more")
        let second = try await enrol(port: port, code: latestCode(received), cookie: cookie)
        let ids = enrolledIDs(received)
        try #require(ids.count == 2)
        #expect(replacements(received) == [[ids[0], ids[1]]])
        #expect(
            received.events.withLock { $0 }.contains {
                if case .enrolled(_, _, _, let details, _) = $0 {
                    details.mark == BrowserMark.digest(in: cookie)
                } else {
                    false
                }
            }, "the app keeps the mark with the new phone")
        try await expectClosed(port: port, token: first.credential.token, code: 4401, "the old entry was replaced")
        second.client.close()
        _ = try await pair(port: port, with: second.credential)
    }

    @Test("Another browser, or none, pairs as another phone; so does the same browser while its phone is connected")
    func otherBrowsersAddPhones() async throws {
        let (server, port, received) = try await start(keys: RemoteKeys(code: code, typedCode: typedCode))
        defer { server.stop() }
        let (cookie, _) = try await loadPage(port: port)
        let (other, _) = try await loadPage(port: port)
        #expect(other != cookie, "each browser gets a mark of its own")
        let first = try await enrol(port: port, cookie: cookie)
        first.client.close()
        #expect(await waitForEvent(received) { $0 == .phonesChanged([]) })
        let second = try await enrol(port: port, code: latestCode(received), cookie: other)
        let third = try await enrol(port: port, code: latestCode(received))
        // The first phone is connected now: an enrolment from its browser is not that phone losing
        // its pairing, so it replaces nothing (and a copied cookie cannot push a phone in use out).
        let (live, _) = try await pair(port: port, with: first.credential)
        #expect(await waitForEvent(received) { if case .phonesChanged(let ids) = $0 { ids.count == 3 } else { false } })
        let fourth = try await enrol(port: port, code: latestCode(received), cookie: cookie)
        #expect(replacements(received).isEmpty)
        #expect(enrolledIDs(received).count == 4)
        for client in [live, second.client, third.client, fourth.client] { client.close() }
        _ = try await pair(port: port, with: first.credential)
    }

    @Test("With every place taken, the same browser pairing again still pairs, in its old entry's place")
    func fullButSameBrowser() async throws {
        var phones: [String: RemotePairing] = [:]
        for index in 0..<RemoteKeys.maxPhones { phones["\(index)"] = RemotePairing.generate() }
        let cookie = "\(BrowserMark.name)=\(BrowserMark.generate())"
        let mark = try #require(BrowserMark.digest(in: cookie))
        let (server, port, received) = try await start(
            keys: RemoteKeys(code: code, typedCode: typedCode, phones: phones, marks: ["3": mark]))
        defer { server.stop() }
        let enrolled = try await enrol(port: port, cookie: cookie)
        let id = try #require(enrolledIDs(received).first)
        #expect(replacements(received) == [["3", id]])
        try await expectClosed(port: port, token: try #require(phones["3"]).token, code: 4401, "phone 3 was replaced")
        enrolled.client.close()
    }

    @Test("A phone paired before marks gets its browser's mark when it connects, and is replaced by it later")
    func markLearnedOnConnect() async throws {
        let (server, port, received) = try await start()
        defer { server.stop() }
        let (cookie, _) = try await loadPage(port: port)
        let mark = try #require(BrowserMark.digest(in: cookie))
        let (client, _, _) = try await connect(port: port, with: pairing, cookie: cookie)
        #expect(await waitForEvent(received) { $0 == .phoneMarked(id: "p", mark: mark) })
        client.close()
        #expect(await waitForEvent(received) { $0 == .phonesChanged([]) })
        let (again, _, _) = try await connect(port: port, with: pairing, cookie: cookie)
        again.close()
        #expect(await waitForEvent(received) { $0 == .phonesChanged([]) })
        let marked = received.events.withLock { $0.filter { if case .phoneMarked = $0 { true } else { false } } }
        #expect(marked.count == 1, "a mark the TV already has is not news")
        _ = try await enrol(port: port, cookie: cookie)
        let id = try #require(enrolledIDs(received).first)
        #expect(replacements(received) == [["p", id]])
    }

    @Test("A page load without a valid mark gets a new one; the WebSocket and other files set none")
    func markOnlyFromThePage() async throws {
        let (server, port, _) = try await start(
            files: [.loader: Array("<p>loader</p>".utf8), .nacl: Array("nacl".utf8)])
        defer { server.stop() }
        let (fresh, _) = try await loadPage(port: port, cookie: "\(BrowserMark.name)=short; other=1")
        #expect(BrowserMark.value(in: fresh) != nil && !fresh.hasSuffix("=short"))
        let nacl = try await RawClient(port: port)
        nacl.send("GET /nacl.js HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\n\r\n")
        #expect(!(await nacl.response()).contains("Set-Cookie"))
        let socket = try await RawClient(port: port)
        socket.send(upgradeRequest(port: port, token: pairing.token, origin: "http://127.0.0.1:\(port)"))
        let head = await socket.wait { buffer, _ in String(decoding: buffer, as: UTF8.self).contains("\r\n\r\n") }
        #expect(!String(decoding: head, as: UTF8.self).contains("Set-Cookie"))
        socket.close()
    }

    @Test("A phone's session open and closed tells the app when it was seen, and which phones are connected")
    func seen() async throws {
        let (server, port, received) = try await start()
        defer { server.stop() }
        let (client, _) = try await pair(port: port)
        #expect(await waitForEvent(received) { $0 == .phonesChanged(["p"]) })
        let opened = received.events.withLock {
            $0.filter { $0 == .phoneSeen(id: "p", transport: .home, address: nil) }.count
        }
        #expect(opened == 1)
        client.close()
        #expect(await waitForEvent(received) { $0 == .phonesChanged([]) })
        #expect(
            received.events.withLock { $0.filter { $0 == .phoneSeen(id: "p", transport: .home, address: nil) }.count }
                == 2)
    }

    /// The app keeps a previewed backup per session until Restore; it learns that a session ended
    /// only from this event, and drops what the session left (`PendingPreviews`).
    @Test("A session that ends tells the app its id, the one its commands came with")
    func sessionEnded() async throws {
        let (server, port, received) = try await start()
        defer { server.stop() }
        let (client, challenge) = try await pair(port: port)
        client.send(frame(["t": "c"], challenge: challenge, counter: 1, key: pairing.key))
        #expect(await waitFor(received, count: 1) == [.click])
        let session = try #require(received.clients.withLock { $0.first })
        client.close()
        #expect(await waitForEvent(received) { $0 == .sessionEnded(session) })
    }

    @Test("The bundled panel files are all there, and the panel's script holds no language's table")
    func bundledFiles() throws {
        let files = RemoteServer.panelFiles()
        #expect(Set(files.keys) == Set(PanelFile.allCases))
        #expect(files[.nacl]?.count == 32_657, "tweetnacl-js 1.0.3 nacl.js, unmodified")
        #expect(
            String(decoding: files[.loader] ?? [], as: UTF8.self).contains(
                "<meta name=\"tvremote-loader\" content=\"v2\">"))
        // Each phone gets its own language's table beside the panel, so the script the TV sends every
        // phone carries none: a sentence of each table is not in it.
        let script = String(decoding: files[.script] ?? [], as: UTF8.self)
        let tables = RemoteServer.panelTables()
        #expect(tables.count >= 12 && tables["en"] != nil)
        for (language, text) in tables {
            let table = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
            let sentence = try #require(table["homeNetworkText"] as? String)
            #expect(sentence.count > 40 && !script.contains(sentence), "app.js holds \(language)'s table")
        }
    }
}
