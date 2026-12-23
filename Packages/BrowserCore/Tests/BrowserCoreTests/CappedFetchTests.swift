import BrowserCore
import Foundation
import Synchronization
import Testing

/// The app's own requests (site icons on every normal page load, the Now Playing image, subtitles,
/// installs, a userscript's GM_xmlhttpRequest) must not hold more than their cap, nor wait for ever:
/// before CappedFetch each read the whole body, then looked at its size. A stub protocol plays the
/// server and counts how much of its body it got to send, so a test can tell "stopped at the cap"
/// from "read it all, then refused".
@Suite(.serialized) struct CappedFetchTests {
    private let chunk = 16 * 1024

    /// Two minutes, for a machine with no time to spare: on a busy CI runner a stubbed answer took
    /// longer than 30 s (2026-12-23). Only `resourceTimeout()` tests a timeout, with one of its own.
    private func session(resourceTimeout: TimeInterval = 120) -> URLSession {
        let configuration = URLSessionConfiguration.browserEphemeral(resourceTimeout: resourceTimeout)
        configuration.protocolClasses = [StubServer.self]
        return URLSession(configuration: configuration)
    }

    private func request(_ path: String) -> URLRequest {
        URLRequest(url: URL(string: "https://stub.example\(path)")!)
    }

    @Test("A body under the cap comes whole, with its response")
    func underCap() async throws {
        StubServer.serve("/small", .init(chunks: 3, chunkSize: chunk))
        let (data, response) = try await CappedFetch.data(
            for: request("/small"), session: session(), maxBytes: 4 * chunk)
        #expect(data.count == 3 * chunk)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
    }

    @Test("A body without a length is stopped once it passes the cap, long before its end")
    func stoppedAtCap() async throws {
        StubServer.serve("/endless", .init(chunks: 200, chunkSize: chunk, delay: 0.01))
        await #expect(throws: CappedFetch.Failure.tooLarge) {
            _ = try await CappedFetch.data(for: request("/endless"), session: session(), maxBytes: 4 * chunk)
        }
        // The server got to send little more than the cap: the body was not read to its end.
        try await Task.sleep(for: .milliseconds(200))
        #expect(StubServer.sent("/endless") < 20)
    }

    @Test("A declared length over the cap is refused before the body is read")
    func declaredLength() async throws {
        StubServer.serve("/declared", .init(chunks: 200, chunkSize: chunk, delay: 0.01, declaresLength: true))
        await #expect(throws: CappedFetch.Failure.tooLarge) {
            _ = try await CappedFetch.data(for: request("/declared"), session: session(), maxBytes: 4 * chunk)
        }
        try await Task.sleep(for: .milliseconds(200))
        #expect(StubServer.sent("/declared") < 4)
    }

    @Test("keepPrefix answers with the first bytes and reads no further: a sniff from a server that ignores Range")
    func prefix() async throws {
        StubServer.serve("/video", .init(chunks: 200, chunkSize: chunk, delay: 0.01, declaresLength: true))
        let (data, _) = try await CappedFetch.data(
            for: request("/video"), session: session(), maxBytes: 1024, overflow: .keepPrefix)
        #expect(data.count == 1024)
        try await Task.sleep(for: .milliseconds(200))
        #expect(StubServer.sent("/video") < 20)
    }

    @Test("A server that trickles its body is cut off by the resource timeout, not only by silence")
    func resourceTimeout() async throws {
        // One small chunk every 0.2 s never trips the request's own 60 s timeout for silence.
        // The whole body takes 200 s and fits the cap, so only a timeout fails it, and only one that cuts
        // in before the end. Counted by the server, not timed: a starved run stretches the time either way.
        StubServer.serve("/trickle", .init(chunks: 1000, chunkSize: 10, delay: 0.2))
        await #expect(throws: URLError.self) {
            _ = try await CappedFetch.data(
                for: request("/trickle"), session: session(resourceTimeout: 1), maxBytes: 1024 * 1024)
        }
        #expect(StubServer.sent("/trickle") < 1000)
    }

    @Test("The redirect rule the caller gives decides each hop")
    func redirects() async throws {
        StubServer.serve("/moved", .init(chunks: 1, chunkSize: 10, redirectTo: "https://other.example/x"))
        let (_, response) = try await CappedFetch.data(
            for: request("/moved"), session: session(), maxBytes: 1024, redirects: RefuseRedirects())
        #expect((response as? HTTPURLResponse)?.statusCode == 302)
        #expect(response.url?.host() == "stub.example")
    }

    @Test("With no rule of the caller's, a hop from https to plain http is not followed")
    func noDowngrade() async throws {
        // An https-only fetch checked its first address and then read whatever the redirects
        // reached: a list's trusted scriptlets or a `@require` from plain http
        // (docs/bugs/2026-12-17-https-rule-first-address-only.md).
        StubServer.serve("/down", .init(chunks: 1, chunkSize: 10, redirectTo: "http://stub.example/plain"))
        StubServer.serve("/plain", .init(chunks: 1, chunkSize: 10))
        await #expect(throws: CappedFetch.Failure.refused(URL(string: "http://stub.example/plain"))) {
            _ = try await CappedFetch.data(for: request("/down"), session: session(), maxBytes: 1024)
        }
        #expect(StubServer.sent("/plain") == 0, "the plain-http hop was read")
        // A hop that stays https is followed.
        StubServer.serve(
            "/up", .init(chunks: 1, chunkSize: 10, redirectTo: "https://other.example/secure", isFollowed: true))
        StubServer.serve("/secure", .init(chunks: 1, chunkSize: 10))
        let (data, _) = try await CappedFetch.data(for: request("/up"), session: session(), maxBytes: 1024)
        #expect(data.count == 10)
    }

    @Test("A rule on the addresses is applied to the first one and to every redirect")
    func onlyTo() async throws {
        let rule: @Sendable (URL) -> Bool = { $0.host() != "refused.example" }
        // The first address: nothing is asked.
        StubServer.serve("/first", .init(chunks: 1, chunkSize: 10))
        await #expect(throws: CappedFetch.Failure.refused(URL(string: "https://refused.example/first"))) {
            _ = try await CappedFetch.data(
                for: URLRequest(url: URL(string: "https://refused.example/first")!), session: session(),
                maxBytes: 1024, onlyTo: rule)
        }
        #expect(StubServer.sent("/first") == 0)
        // A redirect, plain http to plain http: no downgrade, but the rule refuses the host.
        StubServer.serve("/hop", .init(chunks: 1, chunkSize: 10, redirectTo: "http://refused.example/target"))
        StubServer.serve("/target", .init(chunks: 1, chunkSize: 10))
        await #expect(throws: CappedFetch.Failure.refused(URL(string: "http://refused.example/target"))) {
            _ = try await CappedFetch.data(
                for: URLRequest(url: URL(string: "http://allowed.example/hop")!), session: session(), maxBytes: 1024,
                onlyTo: rule)
        }
        #expect(StubServer.sent("/target") == 0)
    }

    @Test("The configuration keeps nothing and bounds the whole request")
    func configuration() {
        let configuration = URLSessionConfiguration.browserEphemeral(resourceTimeout: 15)
        #expect(configuration.timeoutIntervalForResource == 15)
        #expect(configuration.httpCookieStorage == nil)
        #expect(configuration.urlCache == nil)
        #expect(configuration.urlCredentialStorage == nil)
        #expect(!configuration.httpShouldSetCookies)
    }
}

private final class RefuseRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

/// A server for one path at a time: its body in chunks, with a delay between them, and how many it
/// sent before the client stopped it. Paths are shared by every host and scheme; other suites use
/// it too, so each test serves its own paths.
final class StubServer: URLProtocol, @unchecked Sendable {
    struct Plan: Sendable {
        var chunks: Int
        var chunkSize: Int
        var delay: TimeInterval = 0
        var declaresLength = false
        var redirectTo: String?
        /// The client is to follow `redirectTo`. The redirect's own answer is then left out, which a
        /// client that refuses the hop needs: sent as well, it could end the request with an empty
        /// body before the hop was taken (a busy Mac, 2026-12-23).
        var isFollowed = false
    }

    private static let plans = Mutex<[String: Plan]>([:])
    private static let counts = Mutex<[String: Int]>([:])
    private let stopped = Mutex(false)

    static func serve(_ path: String, _ plan: Plan) {
        plans.withLock { $0[path] = plan }
        counts.withLock { $0[path] = 0 }
    }

    static func sent(_ path: String) -> Int { counts.withLock { $0[path] ?? 0 } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let plan = Self.plans.withLock({ $0[url.path] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.fileDoesNotExist))
            return
        }
        if let target = plan.redirectTo, let to = URL(string: target) {
            let response = HTTPURLResponse(
                url: url, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: ["Location": target])!
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: to), redirectResponse: response)
            guard !plan.isFollowed else { return }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        var headers = ["Content-Type": "application/octet-stream"]
        if plan.declaresLength { headers["Content-Length"] = "\(plan.chunks * plan.chunkSize)" }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        send(plan, path: url.path, remaining: plan.chunks)
    }

    private func send(_ plan: Plan, path: String, remaining: Int) {
        guard !stopped.withLock({ $0 }) else { return }
        guard remaining > 0 else {
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        client?.urlProtocol(self, didLoad: Data(repeating: 0x41, count: plan.chunkSize))
        Self.counts.withLock { $0[path, default: 0] += 1 }
        DispatchQueue.global().asyncAfter(deadline: .now() + plan.delay) { [self] in
            send(plan, path: path, remaining: remaining - 1)
        }
    }

    override func stopLoading() {
        stopped.withLock { $0 = true }
    }
}
