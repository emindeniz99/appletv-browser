import BrowserCore
import Foundation
import Testing

/// A sign-in prompt fills a password into whatever page is showing. The user must be able to see which site
/// that is, and the password manager must be told the same site and nothing more.
@Suite struct AutoFillSiteTests {
    @Test("AutoFill is told the page's origin only, never the path or query, which can hold tokens")
    func originOnly() throws {
        let page = try #require(URL(string: "https://user:pw@Accounts.Example.com:8443/signin?token=abc#x"))
        #expect(AutoFillSite.origin(of: page)?.absoluteString == "https://accounts.example.com:8443")
    }

    @Test(
        "Pages that are not web pages bind to no site at all",
        arguments: ["about:blank", "data:text/html,<input type=password>", "file:///tmp/a.html"])
    func nonWebPagesAreUnbound(string: String) throws {
        let page = try #require(URL(string: string))
        #expect(AutoFillSite.origin(of: page) == nil)
        #expect(AutoFillSite.displayHost(of: page) == nil)
    }

    @Test("The prompt shows the whole host, so a look-alike domain cannot hide behind a familiar start")
    func lookalikeShowsInFull() throws {
        let page = try #require(URL(string: "https://www.accounts.example.com.evil.test/login"))
        #expect(AutoFillSite.displayHost(of: page) == "accounts.example.com.evil.test")
    }

    @Test("Plain http is flagged, because the password would travel unencrypted")
    func httpIsNotSecure() throws {
        #expect(AutoFillSite.isSecure(URL(string: "https://example.com/login")))
        #expect(!AutoFillSite.isSecure(URL(string: "http://192.168.1.1/login")))
        #expect(!AutoFillSite.isSecure(nil))
    }

    @Test("The origin a page reports names its site, port included")
    func reportedOrigin() {
        #expect(AutoFillSite.site(reportedOrigin: "https://Bank.Example")?.absoluteString == "https://bank.example")
        #expect(AutoFillSite.site(reportedOrigin: "http://127.0.0.1:8000")?.absoluteString == "http://127.0.0.1:8000")
    }

    @Test(
        "An opaque origin, or anything but a bare web origin, names no site",
        arguments: [
            "null", "", "https://bank.example/login", "https://bank.example?x=1", "javascript:alert(1)", "data:,x",
        ])
    func reportedOriginRejected(string: String) {
        #expect(AutoFillSite.site(reportedOrigin: string) == nil)
    }
}
