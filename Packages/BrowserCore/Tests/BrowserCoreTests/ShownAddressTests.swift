import BrowserCore
import Foundation
import Testing

/// While a main-frame load waits, WebKit's `url` already names it and the old page stays on screen.
/// A page that sent itself to a host that never answers sat under that host's name and lock
/// (docs/bugs/2026-12-07-toolbar-names-pending-load.md). The toolbar names the address being loaded
/// only for the browser's own load; the page's load leaves the page on screen named.
@Suite struct ShownAddressTests {
    private let pageA = URL(string: "http://a.example/start")!
    private let bank = URL(string: "https://bank.example/")!
    private let typed = URL(string: "http://b.example/")!

    @Test("A page's own load of another site leaves the page on screen named until it commits")
    func pagesLoadKeepsThePageOnScreen() {
        var shown = ShownAddress()
        // The bug: the tab took WebKit's address, bank.example, at once.
        #expect(!shown.isBrowsers(bank, kind: .other, isRedirect: false))
        shown.started(byBrowser: false, isRedirect: false)
        #expect(shown.address(committed: pageA, loading: bank) == pageA)
        // Its server redirects stay the page's.
        #expect(!shown.isBrowsers(URL(string: "https://www.bank.example/")!, kind: .other, isRedirect: true))
        shown.committed()
        #expect(shown.address(committed: bank, loading: bank) == bank)
    }

    @Test("A link click is the page's: the browser's click is a script's, as a page's timer's is")
    func linkClickIsThePages() {
        var shown = ShownAddress()
        #expect(!shown.isBrowsers(bank, kind: .linkActivated, isRedirect: false))
        shown.started(byBrowser: false, isRedirect: false)
        #expect(shown.address(committed: pageA, loading: bank) == pageA)
    }

    @Test("The browser's own load is named at once, through its server redirects")
    func browsersLoadIsNamed() {
        var shown = ShownAddress()
        shown.browserStarts(.address(typed))
        // WebKit may add the slash, or the https upgrade may change the scheme.
        #expect(shown.isBrowsers(URL(string: "https://b.example")!, kind: .other, isRedirect: false))
        shown.started(byBrowser: true, isRedirect: false)
        #expect(shown.address(committed: pageA, loading: typed) == typed)
        let moved = URL(string: "https://www.b.example/home")!
        #expect(shown.isBrowsers(moved, kind: .other, isRedirect: true))
        shown.started(byBrowser: true, isRedirect: true)
        #expect(shown.address(committed: pageA, loading: moved) == moved)
    }

    @Test("A page's load that replaces the browser's takes the name away again")
    func pageReplacesTheBrowsersLoad() {
        var shown = ShownAddress()
        shown.browserStarts(.address(typed))
        shown.started(byBrowser: true, isRedirect: false)
        // The old page, still running, sets `location` while the typed address waits.
        #expect(!shown.isBrowsers(bank, kind: .other, isRedirect: false))
        shown.started(byBrowser: false, isRedirect: false)
        #expect(shown.address(committed: pageA, loading: bank) == pageA)
        // And the browser's expectation was used once: the same address later is the page's.
        #expect(!shown.isBrowsers(typed, kind: .other, isRedirect: false))
    }

    @Test("Back, Forward and Reload the browser asked for are its own; the page's history.back() is not")
    func historyMoves() {
        var shown = ShownAddress()
        #expect(!shown.isBrowsers(pageA, kind: .backForward, isRedirect: false))
        shown.browserStarts(.history)
        #expect(shown.isBrowsers(pageA, kind: .backForward, isRedirect: false))
        #expect(shown.isBrowsers(pageA, kind: .reload, isRedirect: false))
        // A link the page follows before WebKit gets to the browser's step is still the page's.
        #expect(!shown.isBrowsers(bank, kind: .linkActivated, isRedirect: false))
    }

    @Test("A tab that has committed nothing names what it loads; a settled page names itself")
    func nothingWaiting() {
        var shown = ShownAddress()
        shown.started(byBrowser: false, isRedirect: false)
        #expect(shown.address(committed: nil, loading: bank) == bank)
        var settled = ShownAddress()
        // `pushState` moves both WebKit addresses; nothing waits.
        let pushed = URL(string: "http://a.example/next")!
        #expect(settled.address(committed: pushed, loading: pushed) == pushed)
        settled.committed()
        #expect(settled.address(committed: pageA, loading: nil) == pageA)
    }
}
