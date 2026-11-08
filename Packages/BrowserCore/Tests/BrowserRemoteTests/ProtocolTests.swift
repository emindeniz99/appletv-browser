import BrowserRemote
import CryptoKit
import Foundation
import Testing

@Suite struct HTTPRequestTests {
    private func parse(_ text: String) -> HTTPRequest.Parse { HTTPRequest.parse(Array(text.utf8)) }

    @Test("A plain GET is read with lower-case header names")
    func readsGet() throws {
        let text = "GET /app.js?x=1 HTTP/1.1\r\nHost: 1.2.3.4:5\r\nX-A: b\r\n\r\n"
        guard case .complete(let request, let consumed) = parse(text + "next") else {
            Issue.record("not complete")
            return
        }
        #expect(request.method == "GET")
        #expect(request.path == "/app.js")
        #expect(request[header: "HOST"] == "1.2.3.4:5")
        #expect(consumed == text.utf8.count, "the bytes after the blank line are left for the WebSocket")
    }

    @Test("Headers that have not all arrived wait for more")
    func incomplete() {
        #expect(parse("GET / HTTP/1.1\r\nHost: a") == .incomplete)
    }

    @Test("A header block over 8 KB is refused, so a slow sender cannot grow the buffer")
    func tooLarge() {
        #expect(parse("GET / HTTP/1.1\r\nX: " + String(repeating: "a", count: 9_000)) == .tooLarge)
    }

    @Test("What could be read two ways is refused: folded lines, two Hosts, bodies, odd request lines")
    func refusesAmbiguity() {
        #expect(parse("GET / HTTP/1.1\r\nHost: a\r\n b\r\n\r\n") == .invalid)
        #expect(parse("GET / HTTP/1.1\r\nHost: a\r\nHost: b\r\n\r\n") == .invalid)
        #expect(parse("POST / HTTP/1.1\r\nHost: a\r\nContent-Length: 3\r\n\r\nabc") == .invalid)
        #expect(parse("POST / HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked\r\n\r\n") == .invalid)
        #expect(parse("GET http://evil/ HTTP/1.1\r\nHost: a\r\n\r\n") == .invalid)
        #expect(parse("GET / HTTP/2\r\nHost: a\r\n\r\n") == .invalid)
        #expect(parse("get / HTTP/1.1\r\nHost: a\r\n\r\n") == .invalid)
        #expect(parse("GET  / HTTP/1.1\r\nHost: a\r\n\r\n") == .invalid)
    }
}

@Suite struct WebSocketFrameTests {
    @Test("The accept value matches RFC 6455's example")
    func acceptKey() {
        #expect(WebSocket.accept(key: "dGhlIHNhbXBsZSBub25jZQ==") == "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=")
    }

    @Test("A masked client frame decodes, at 7-bit and 16-bit lengths")
    func decodesMasked() {
        for length in [0, 5, 125, 126, 300, 16 * 1024] {
            let payload = (0..<length).map { UInt8($0 & 0xFF) }
            let bytes = WebSocket.encodeMasked(.init(opcode: .binary, payload: payload), mask: [1, 2, 3, 4])
            #expect(WebSocket.decode(bytes) == .frame(.init(opcode: .binary, payload: payload), consumed: bytes.count))
            #expect(WebSocket.decode(Array(bytes.dropLast())) == (length == 0 ? .incomplete : .incomplete))
        }
    }

    @Test("Unmasked, fragmented, reserved-bit and unknown frames are protocol errors")
    func refusesBadFrames() {
        let good = WebSocket.encodeMasked(.init(opcode: .binary, payload: [1, 2]), mask: [9, 9, 9, 9])
        var unmasked = good
        unmasked[1] &= 0x7F
        #expect(WebSocket.decode(unmasked) == .protocolError)
        var fragment = good
        fragment[0] &= 0x7F
        #expect(WebSocket.decode(fragment) == .protocolError)
        var reserved = good
        reserved[0] |= 0x40
        #expect(WebSocket.decode(reserved) == .protocolError)
        var unknown = good
        unknown[0] = 0x80 | 0x3
        #expect(WebSocket.decode(unknown) == .protocolError)
        let bigPing = WebSocket.encodeMasked(
            .init(opcode: .ping, payload: Array(repeating: 0, count: 126)), mask: [1, 1, 1, 1])
        #expect(WebSocket.decode(bigPing) == .protocolError)
    }

    @Test("A payload over the limit is refused before it is buffered")
    func tooLarge() {
        let header: [UInt8] = [0x82, 0x80 | 127, 0, 0, 0, 0, 0, 1, 0, 0]
        #expect(WebSocket.decode(header) == .tooLarge)
    }

    @Test("Server frames carry 7-, 16- and 64-bit lengths unmasked")
    func encodesLengths() {
        #expect(WebSocket.encode(.init(opcode: .binary, payload: [7]))[0...1] == [0x82, 1])
        #expect(
            WebSocket.encode(.init(opcode: .binary, payload: Array(repeating: 0, count: 300)))[0...3] == [
                0x82, 126, 1, 44,
            ])
        let big = WebSocket.encode(.init(opcode: .binary, payload: Array(repeating: 0, count: 70_000)))
        #expect(big[0...1] == [0x82, 127])
        #expect(big.count == 70_010)
    }
}

@Suite struct RemoteGateTests {
    let code = RemotePairing(secret: Array(repeating: 1, count: 32))!
    let phone = RemotePairing(secret: Array(repeating: 2, count: 32))!
    /// A phone's token, the one a paired phone opens its socket with.
    var token: String { phone.token }
    var gate: RemoteGate {
        RemoteGate(
            allowedHosts: RemoteGate.hosts(
                addresses: ["192.168.1.20", "127.0.0.1"], localNames: ["AppleTV.local", "Other-Name.local"],
                port: 47_801),
            keys: RemoteKeys(code: code, phones: ["p1": phone]))
    }

    private func request(
        _ method: String = "GET", _ target: String = "/", host: String? = "192.168.1.20:47801",
        _ headers: [String: String] = [:]
    ) -> HTTPRequest {
        var all = headers
        if let host { all["Host"] = host }
        return HTTPRequest(method: method, target: target, headers: all)
    }

    private func upgrade(
        protocols: String?, origin: String? = "http://192.168.1.20:47801", host: String? = "192.168.1.20:47801"
    ) -> HTTPRequest {
        var headers = [
            "Upgrade": "websocket", "Connection": "keep-alive, Upgrade", "Sec-WebSocket-Version": "13",
            "Sec-WebSocket-Key": "dGhlIHNhbXBsZSBub25jZQ==",
        ]
        if let protocols { headers["Sec-WebSocket-Protocol"] = protocols }
        if let origin { headers["Origin"] = origin }
        return request("GET", "/ws", host: host, headers)
    }

    @Test("The panel's files are served on the TV's own address and .local name")
    func servesFiles() {
        #expect(gate.decide(request()) == .serve(.loader))
        #expect(gate.decide(request("GET", "/nacl.js")) == .serve(.nacl))
        #expect(gate.decide(request("GET", "/nacl.js", host: "appletv.local:47801")) == .serve(.nacl))
        #expect(gate.decide(request("GET", "/?anything")) == .serve(.loader))
        // The panel's own files travel only in the bundle, inside a paired session.
        for path in ["/app.js", "/app.css", "/panel.html", "/index.html", "/loader.html"] {
            #expect(gate.decide(request("GET", path)) == .refuse(status: 404, authFailure: false), "\(path)")
        }
    }

    @Test("A wrong Host is refused: another name (DNS rebinding), another port, or none")
    func refusesWrongHost() {
        for host in [
            "evil.example:47801", "192.168.1.20", "192.168.1.20:80", "192.168.1.21:47801", "localhost:47801",
        ] {
            #expect(gate.decide(request(host: host)) == .refuse(status: 421, authFailure: false), "\(host)")
        }
        #expect(gate.decide(request(host: nil)) == .refuse(status: 421, authFailure: false))
    }

    @Test("The TV's own .local name passes in any case, with or without the final dot")
    func acceptsOwnName() {
        for host in [
            "appletv.local:47801", "AppleTV.local:47801", "APPLETV.LOCAL:47801", "appletv.local.:47801",
            "other-name.local:47801",
        ] {
            #expect(gate.decide(request(host: host)) == .serve(.loader), "\(host)")
        }
        // The Origin check still compares with the Host the browser sent: the same name, nothing else.
        let right = "\(RemotePairing.protocolName), \(RemotePairing.tokenProtocolPrefix)\(token)"
        let name = "appletv.local:47801"
        #expect(
            gate.decide(upgrade(protocols: right, origin: "http://\(name)", host: name))
                == .upgrade(key: "dGhlIHNhbXBsZSBub25jZQ==", holder: .phone("p1")))
        #expect(
            gate.decide(upgrade(protocols: right, origin: "http://192.168.1.20:47801", host: name))
                == .refuse(status: 403, authFailure: false))
    }

    @Test("Any other .local name, a look-alike of ours, a public name or the wrong port is refused")
    func refusesOtherNames() {
        for host in [
            "printer.local:47801", "evil-appletv.local:47801", "x.appletv.local:47801",
            "appletv.local.evil.example:47801",
            "appletv.example:47801", "appletv.local:47802", "appletv.local", "appletv.local..:47801", ".local:47801",
            "appletv:47801",
        ] {
            #expect(gate.decide(request(host: host)) == .refuse(status: 421, authFailure: false), "\(host)")
        }
    }

    @Test("A .local name is made from what the device reports; other domains are not names of ours")
    func bonjourNames() {
        #expect(LocalAddresses.bonjourName("Living-Room") == "Living-Room.local")
        #expect(LocalAddresses.bonjourName("Living-Room.local") == "Living-Room.local")
        #expect(LocalAddresses.bonjourName("Living-Room.local.") == "Living-Room.local")
        #expect(LocalAddresses.bonjourName("localhost") == nil)
        #expect(LocalAddresses.bonjourName("") == nil)
        #expect(LocalAddresses.bonjourName("tv.example.com") == nil)
    }

    @Test("A request from another origin is refused, even with the right token")
    func refusesOtherOrigins() {
        let right = "\(RemotePairing.protocolName), \(RemotePairing.tokenProtocolPrefix)\(token)"
        #expect(
            gate.decide(upgrade(protocols: right, origin: "http://evil.example"))
                == .refuse(status: 403, authFailure: false))
        #expect(gate.decide(upgrade(protocols: right, origin: "null")) == .refuse(status: 403, authFailure: false))
        #expect(
            gate.decide(request("GET", "/", ["Sec-Fetch-Site": "cross-site"]))
                == .refuse(status: 403, authFailure: false))
        #expect(
            gate.decide(request("GET", "/", ["Sec-Fetch-Site": "same-site"]))
                == .refuse(status: 403, authFailure: false))
        #expect(gate.decide(request("GET", "/", ["Sec-Fetch-Site": "none"])) == .serve(.loader))
    }

    @Test("No GET acts: action-like paths are unknown, and only GET is answered at all")
    func noActingRequests() {
        for target in ["/api/open?url=http://evil", "/open?text=x", "/ws/open", "/../etc/passwd", "/nacl.LICENSE"] {
            #expect(gate.decide(request("GET", target)) == .refuse(status: 404, authFailure: false), "\(target)")
        }
        for method in ["POST", "PUT", "DELETE", "OPTIONS", "HEAD"] {
            #expect(gate.decide(request(method, "/ws")) == .refuse(status: 405, authFailure: false), "\(method)")
        }
        #expect(
            gate.decide(request("GET", "/ws")) == .refuse(status: 400, authFailure: false),
            "a GET of /ws that is not an upgrade")
    }

    @Test(
        "The WebSocket opens for a phone's token or the code's, knowing which; an unknown token gets the 4401 socket"
    )
    func tokenCheck() {
        let key = "dGhlIHNhbXBsZSBub25jZQ=="
        let offer = { (token: String) in "\(RemotePairing.protocolName), \(RemotePairing.tokenProtocolPrefix)\(token)" }
        #expect(gate.decide(upgrade(protocols: offer(token))) == .upgrade(key: key, holder: .phone("p1")))
        // The code's secret opens a socket that may only enrol.
        #expect(gate.decide(upgrade(protocols: offer(code.token))) == .upgrade(key: key, holder: .code))
        // A removed phone's token: a socket that closes with 4401, so its loader forgets it.
        #expect(gate.decide(upgrade(protocols: offer("AAAAAAAAAAAAAAAAAAAAAAAA"))) == .forgotten(key: key))
        // A code a phone already enrolled with: a socket that closes with 4410.
        var used = RemoteKeys(code: code)
        _ = used.enrol()
        let usedGate = RemoteGate(allowedHosts: gate.allowedHosts, keys: used)
        #expect(usedGate.decide(upgrade(protocols: offer(code.token))) == .used(key: key))
        #expect(gate.decide(upgrade(protocols: nil)) == .refuse(status: 401, authFailure: true))
        #expect(gate.decide(upgrade(protocols: RemotePairing.protocolName)) == .refuse(status: 401, authFailure: true))
        // A v1 loader: a protocol this TV no longer speaks.
        #expect(
            gate.decide(upgrade(protocols: "tvremote.v1, \(RemotePairing.tokenProtocolPrefix)\(token)"))
                == .refuse(status: 401, authFailure: true))
        #expect(
            gate.decide(upgrade(protocols: "\(RemotePairing.tokenProtocolPrefix)\(token)"))
                == .refuse(status: 401, authFailure: true))
        #expect(
            gate.decide(
                upgrade(
                    protocols:
                        "\(RemotePairing.protocolName), \(RemotePairing.tokenProtocolPrefix)\(token), \(RemotePairing.tokenProtocolPrefix)x"
                ))
                == .refuse(status: 401, authFailure: true))
    }

    @Test("The loader carries a CSP that allows only its own inline code, the panel it builds and this TV")
    func headers() throws {
        let loader = try #require(RemoteServer.panelFiles()[.loader])
        let csp = try #require(
            RemoteGate.fileHeaders(for: .loader, host: "1.2.3.4:5", loader: loader).first {
                $0.0 == "Content-Security-Policy"
            }?.1)
        #expect(csp.contains("connect-src 'self' ws://1.2.3.4:5;"))
        #expect(csp.contains("frame-ancestors 'none'"))
        #expect(!csp.contains("unsafe"))
        // The hashes are those of the loader's one inline script and one inline style: a CSP that
        // missed them would stop the page, one with any other would let other code run.
        let html = String(decoding: loader, as: UTF8.self)
        let script = try #require(LoaderPage.inline("script", in: html).first)
        let style = try #require(LoaderPage.inline("style", in: html).first)
        #expect(LoaderPage.inline("script", in: html).count == 1 && LoaderPage.inline("style", in: html).count == 1)
        let hash = { (text: String) in "'sha256-\(Data(SHA256.hash(data: Data(text.utf8))).base64EncodedString())'" }
        #expect(csp.contains("script-src \(hash(script)) blob:;"))
        #expect(csp.contains("style-src \(hash(style)) blob:;"))
        // The page's own meta CSP, which the public copy has alone, allows the same two.
        #expect(html.contains("script-src \(hash(script)) blob:;") && html.contains("style-src \(hash(style)) blob:;"))
        #expect(RemoteGate.fileHeaders(for: .nacl, host: "1.2.3.4:5").allSatisfy { $0.0 != "Content-Security-Policy" })
    }
}

@Suite struct RateLimiterTests {
    @Test("A bucket allows its capacity at once, then only what refills")
    func bucket() {
        var limiter = RateLimiter(capacity: 3, refill: 1)
        for _ in 0..<3 {
            let allowed = limiter.allow("a", at: 0)
            #expect(allowed)
        }
        let allowed1 = limiter.allow("a", at: 0.5)
        #expect(!allowed1)
        let allowed2 = limiter.allow("a", at: 1.6)
        #expect(allowed2)
        let allowed3 = limiter.allow("a", at: 1.7)
        #expect(!allowed3)
        let allowed4 = limiter.allow("b", at: 1.7)
        #expect(allowed4, "another sender has its own bucket")
    }

    @Test("Checking a bucket takes nothing from it")
    func wouldAllow() {
        var limiter = RateLimiter(capacity: 1, refill: 0)
        #expect(limiter.wouldAllow("a", at: 0))
        #expect(limiter.wouldAllow("a", at: 0))
        let allowed5 = limiter.allow("a", at: 0)
        #expect(allowed5)
        #expect(!limiter.wouldAllow("a", at: 100))
    }

    @Test("Forgotten keys are capped, so many senders cannot grow the table")
    func capped() {
        var limiter = RateLimiter(capacity: 1, refill: 0, maxKeys: 4)
        for index in 0..<100 { _ = limiter.allow("\(index)", at: Double(index)) }
        #expect(limiter.wouldAllow("0", at: 200), "the oldest key was forgotten")
        #expect(!limiter.wouldAllow("99", at: 200))
    }
}

/// The failure in `result`, or nil when the message opened.
func failure(_ result: Result<[String: Any], RemoteChannel.Failure>) -> RemoteChannel.Failure? {
    if case .failure(let failure) = result { return failure }
    return nil
}

@Suite struct RemoteChannelTests {
    let key = (0..<32).map { UInt8($0) }

    /// What the panel does: echo the challenge, count up, seal with a fresh nonce.
    private func panelMessage(_ object: [String: Any], challenge: [UInt8], counter: Int, key: [UInt8]? = nil) -> [UInt8]
    {
        var message = object
        message["ch"] = Data(challenge).base64EncodedString()
        message["n"] = counter
        let json = try! JSONSerialization.data(withJSONObject: message)
        return RemoteChannel.seal(Array(json), nonce: RemoteChannel.randomBytes(24), key: key ?? self.key)
    }

    private func open(_ payload: [UInt8], key: [UInt8]) -> [String: Any]? {
        let nonce = Array(payload[0..<24])
        return SecretBox.open(Array(payload[24...]), nonce: nonce, key: key)
            .flatMap { try? JSONSerialization.jsonObject(with: Data($0)) as? [String: Any] }
    }

    @Test("The hello carries this connection's challenge, sealed")
    func hello() throws {
        var channel = RemoteChannel(key: key)
        let hello = try #require(open(channel.hello(), key: key))
        #expect(hello["t"] as? String == "hello")
        #expect(hello["ch"] as? String == Data(channel.challenge).base64EncodedString())
    }

    @Test("A message with the challenge and a rising counter opens")
    func opens() throws {
        var channel = RemoteChannel(key: key)
        let first = channel.open(panelMessage(["t": "c"], challenge: channel.challenge, counter: 1))
        #expect((try first.get())["t"] as? String == "c")
        let result1 = channel.open(panelMessage(["t": "c"], challenge: channel.challenge, counter: 5))
        #expect(failure(result1) == nil)
    }

    @Test("Replays are refused: the same message again, an older counter, or one from another connection")
    func refusesReplays() {
        var channel = RemoteChannel(key: key)
        let message = panelMessage(["t": "open", "text": "x"], challenge: channel.challenge, counter: 3)
        let result2 = channel.open(message)
        #expect(failure(result2) == nil)
        let result3 = channel.open(message)
        #expect(failure(result3) == .replay)
        let result4 = channel.open(panelMessage(["t": "c"], challenge: channel.challenge, counter: 2))
        #expect(failure(result4) == .replay)
        let result5 = channel.open(panelMessage(["t": "c"], challenge: channel.challenge, counter: 3))
        #expect(failure(result5) == .replay)

        var other = RemoteChannel(key: key)
        let recorded = panelMessage(["t": "c"], challenge: other.challenge, counter: 1)
        let result6 = other.open(recorded)
        #expect(failure(result6) == nil)
        var next = RemoteChannel(key: key)
        let result7 = next.open(recorded)
        #expect(failure(result7) == .wrongChallenge)
    }

    @Test("A missing, fractional or boolean counter is refused")
    func counterType() {
        var channel = RemoteChannel(key: key)
        for counter in [true as Any, 1.5 as Any, "2" as Any] {
            var message: [String: Any] = ["t": "c", "ch": Data(channel.challenge).base64EncodedString()]
            message["n"] = counter
            let json = try! JSONSerialization.data(withJSONObject: message)
            let result8 = channel.open(RemoteChannel.seal(Array(json), nonce: RemoteChannel.randomBytes(24), key: key))
            #expect(failure(result8) == .replay)
        }
    }

    @Test("A message under another key, or cut short, is unauthentic")
    func wrongKey() {
        var channel = RemoteChannel(key: key)
        let otherKey = Array(repeating: UInt8(7), count: 32)
        let result9 = channel.open(panelMessage(["t": "c"], challenge: channel.challenge, counter: 1, key: otherKey))
        #expect(failure(result9) == .unauthentic)
        let result10 = channel.open([1, 2, 3])
        #expect(failure(result10) == .malformed)
    }

    @Test("Each sealed message uses a new nonce and counter")
    func seals() throws {
        var channel = RemoteChannel(key: key)
        let a = channel.seal(["t": "x"])
        let b = channel.seal(["t": "x"])
        #expect(a[0..<24] != b[0..<24])
        #expect(try #require(open(b, key: key))["n"] as? Int == 2)
    }
}
