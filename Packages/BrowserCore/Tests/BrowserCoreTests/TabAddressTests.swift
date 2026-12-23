import BrowserCore
import Foundation
import Testing

/// What a tab is on when no site stands for its page: the readers that name a site, keep a page or
/// say it is secure must get nothing to use
/// (docs/bugs/2026-12-22-window-names-uncommitted-address.md).
@Suite struct TabAddressTests {
    private let site = URL(string: "https://bank.example/login")!

    @Test("Only a web address names a site; the rest show their scheme, never the page's own words")
    func onlyWebAddressesNameASite() throws {
        #expect(TabAddress.page(at: site) == .web(site))
        for (text, shown) in [
            ("about:blank", "about:blank"), ("about:srcdoc", "about:blank"),
            ("data:text/html,bank.example", "data:"), ("blob:https://bank.example/6f1c", "blob:"),
        ] {
            let address = TabAddress.page(at: try #require(URL(string: text)))
            #expect(address == .unnamed(shown))
            // Nothing to bookmark, share, look up or record.
            #expect(address.url == nil)
            // The toolbar says the scheme and has no https to put a lock on.
            let named = try #require(address.shown)
            #expect(URLResolver.displayHost(named) == shown)
            #expect(named.scheme != "https" && named.host() == nil)
        }
    }

    @Test("A title the opener writes into its window reaches no history entry")
    func openersTitleReachesNoHistory() {
        // Before, the window's `url` was the address asked for, and an earlier visit to it was
        // renamed to what the opener wrote.
        #expect(
            HistoryTitle.update(
                oldTitle: "", newTitle: "Your bank", url: TabAddress.blank.url, isPrivate: false,
                isReaderActive: false) == nil)
    }

    @Test("A window with no page of its own opens again on what it was opened for")
    func reopening() {
        let last = URL(string: "https://shop.example/")!
        #expect(TabAddress.blank.reopening(asked: site, lastPage: nil) == site)
        // It was on a site and was sent to a blank page: the site's page comes back.
        #expect(TabAddress.blank.reopening(asked: nil, lastPage: last) == last)
        #expect(TabAddress.blank.reopening(asked: nil, lastPage: nil) == nil)
        #expect(TabAddress.web(site).reopening(asked: nil, lastPage: last) == site)
        // The start page over a page stays the start page.
        #expect(TabAddress.startPage.reopening(asked: site, lastPage: last) == nil)
    }
}
