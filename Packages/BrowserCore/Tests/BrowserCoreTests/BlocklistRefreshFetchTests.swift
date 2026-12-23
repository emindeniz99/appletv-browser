import BrowserCore
import Foundation
import Testing

/// A list's trusted scriptlets run as page code, so nobody on the network path may write a list
/// (`CustomBlocklists.isSecure`). The rule was checked on the address asked for only, and the
/// session followed a redirect from https to plain http and read the list from there
/// (docs/bugs/2026-12-17-https-rule-first-address-only.md). Includes go through the same fetch.
@Suite(.serialized) struct BlocklistRefreshFetchTests {
    private func session() -> URLSession {
        let configuration = URLSessionConfiguration.browserEphemeral(resourceTimeout: 120)
        configuration.protocolClasses = [StubServer.self]
        return URLSession(configuration: configuration)
    }

    private func fetch(_ address: String, isCustom: Bool = false) async -> BlocklistRefresh.Response {
        await BlocklistRefresh.fetch(
            URL(string: address)!, session: session(), maxBytes: 1024, isCustom: isCustom)
    }

    private func isOK(_ response: BlocklistRefresh.Response) -> Bool {
        if case .ok = response { true } else { false }
    }

    @Test("A list whose https address redirects to plain http is refused, and the http copy is not read")
    func httpsToHTTP() async {
        StubServer.serve("/list-down", .init(chunks: 1, chunkSize: 10, redirectTo: "http://lists.example/list-plain"))
        StubServer.serve("/list-plain", .init(chunks: 1, chunkSize: 10))
        #expect(!isOK(await fetch("https://lists.example/list-down")))
        #expect(StubServer.sent("/list-plain") == 0)
        // A custom list on https is held to the same rule.
        #expect(!isOK(await fetch("https://lists.example/list-down", isCustom: true)))
        #expect(StubServer.sent("/list-plain") == 0)
    }

    @Test("A list added by address on the loopback may not redirect to plain http elsewhere")
    func loopbackToHTTP() async {
        StubServer.serve("/local-out", .init(chunks: 1, chunkSize: 10, redirectTo: "http://lists.example/local-far"))
        StubServer.serve("/local-far", .init(chunks: 1, chunkSize: 10))
        #expect(!isOK(await fetch("http://127.0.0.1/local-out", isCustom: true)))
        #expect(StubServer.sent("/local-far") == 0)
        // Within the loopback it may.
        StubServer.serve(
            "/local-in", .init(chunks: 1, chunkSize: 10, redirectTo: "http://127.0.0.1/local-near", isFollowed: true))
        StubServer.serve("/local-near", .init(chunks: 1, chunkSize: 10))
        #expect(isOK(await fetch("http://127.0.0.1/local-in", isCustom: true)))
    }

    @Test("A redirect to another https host stays allowed, as for the list itself")
    func httpsToHTTPS() async {
        StubServer.serve(
            "/list-moved",
            .init(chunks: 1, chunkSize: 10, redirectTo: "https://mirror.example/list-new", isFollowed: true))
        StubServer.serve("/list-new", .init(chunks: 1, chunkSize: 10))
        #expect(isOK(await fetch("https://lists.example/list-moved")))
    }

    @Test("A catalog list on plain http is not asked for at all")
    func plainFirstAddress() async {
        StubServer.serve("/list-http", .init(chunks: 1, chunkSize: 10))
        #expect(!isOK(await fetch("http://lists.example/list-http")))
        #expect(StubServer.sent("/list-http") == 0)
    }
}
