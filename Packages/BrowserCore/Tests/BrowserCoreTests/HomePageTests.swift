import Foundation
import Testing

@testable import BrowserCore

/// Set Current Page as Home Page writes the address into the settings, which outlive every tab.
/// A private tab's page must never get there, and a button that would store something the home
/// page cannot load must not be offered at all.
@Suite struct HomePageTests {
    @Test("A normal tab's web page is stored as it is, path and query included")
    func webPage() {
        let url = URL(string: "https://news.example.com/world?edition=tr")!
        #expect(HomePage.address(of: url, isPrivate: false) == "https://news.example.com/world?edition=tr")
        #expect(HomePage.address(of: URL(string: "http://example.com/")!, isPrivate: false) == "http://example.com/")
    }

    @Test("A private tab's page is never offered, so its address is never saved")
    func privatePage() {
        #expect(HomePage.address(of: URL(string: "https://example.com/inbox")!, isPrivate: true) == nil)
    }

    @Test("No page, or a page that is not on the web, has nothing to store")
    func nothingToStore() {
        #expect(HomePage.address(of: nil, isPrivate: false) == nil)
        #expect(HomePage.address(of: URL(string: "about:blank")!, isPrivate: false) == nil)
        #expect(HomePage.address(of: URL(string: "file:///tmp/a.html")!, isPrivate: false) == nil)
        #expect(HomePage.address(of: URL(string: "data:text/html,hi")!, isPrivate: false) == nil)
    }
}
