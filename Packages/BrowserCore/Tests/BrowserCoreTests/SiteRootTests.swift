import Foundation
import Testing

@testable import BrowserCore

/// This Site's "Go to" takes the user from a deep page to the site's front page. It must keep the
/// host the user is on (a subdomain is its own site's front page), its scheme and port, and it
/// must not offer itself on the front page already, where it would do nothing.
@Suite struct SiteRootTests {
    @Test("A deep page goes to its host's front page, keeping scheme, subdomain and port")
    func deepPage() {
        #expect(
            SiteRoot.url(of: URL(string: "https://news.example.com/world/2026/story?id=4#c")!)
                == URL(string: "https://news.example.com/"))
        #expect(
            SiteRoot.url(of: URL(string: "http://192.168.1.10:8600/find")!)
                == URL(string: "http://192.168.1.10:8600/"))
    }

    @Test("The front page itself has nothing to go to")
    func atRoot() {
        #expect(SiteRoot.url(of: URL(string: "https://example.com")!) == nil)
        #expect(SiteRoot.url(of: URL(string: "https://example.com/")!) == nil)
        #expect(SiteRoot.url(of: URL(string: "https://example.com/?q=1")!) == URL(string: "https://example.com/"))
    }

    @Test("Addresses without a web host have no root")
    func noHost() {
        #expect(SiteRoot.url(of: URL(string: "about:blank")!) == nil)
        #expect(SiteRoot.url(of: URL(string: "file:///tmp/a.html")!) == nil)
    }
}
