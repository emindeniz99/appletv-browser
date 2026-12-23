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
        #expect(shown.named(committed: pageA, loading: bank) == .web(pageA))
        // Its server redirects stay the page's.
        #expect(!shown.isBrowsers(URL(string: "https://www.bank.example/")!, kind: .other, isRedirect: true))
        shown.committed()
        #expect(shown.named(committed: bank, loading: bank) == .web(bank))
    }

    @Test("A link click is the page's: the browser's click is a script's, as a page's timer's is")
    func linkClickIsThePages() {
        var shown = ShownAddress()
        #expect(!shown.isBrowsers(bank, kind: .linkActivated, isRedirect: false))
        shown.started(byBrowser: false, isRedirect: false)
        #expect(shown.named(committed: pageA, loading: bank) == .web(pageA))
    }

    @Test("The browser's own load is named at once, through its server redirects")
    func browsersLoadIsNamed() {
        var shown = ShownAddress()
        shown.browserStarts(.address(typed))
        // WebKit may add the slash, or the https upgrade may change the scheme.
        #expect(shown.isBrowsers(URL(string: "https://b.example")!, kind: .other, isRedirect: false))
        shown.started(byBrowser: true, isRedirect: false)
        #expect(shown.named(committed: pageA, loading: typed) == .web(typed))
        let moved = URL(string: "https://www.b.example/home")!
        #expect(shown.isBrowsers(moved, kind: .other, isRedirect: true))
        shown.started(byBrowser: true, isRedirect: true)
        #expect(shown.named(committed: pageA, loading: moved) == .web(moved))
    }

    @Test("A page's load that replaces the browser's takes the name away again")
    func pageReplacesTheBrowsersLoad() {
        var shown = ShownAddress()
        shown.browserStarts(.address(typed))
        shown.started(byBrowser: true, isRedirect: false)
        // The old page, still running, sets `location` while the typed address waits.
        #expect(!shown.isBrowsers(bank, kind: .other, isRedirect: false))
        shown.started(byBrowser: false, isRedirect: false)
        #expect(shown.named(committed: pageA, loading: bank) == .web(pageA))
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

    @Test("A new tab names the browser's load at once and keeps it when it is stopped; a settled page names itself")
    func nothingWaiting() {
        var shown = ShownAddress()
        shown.started(byBrowser: true, isRedirect: false)
        #expect(shown.named(committed: nil, loading: bank) == .web(bank))
        // Stopped: WebKit has no address any more, and the tab stays on the one it was asked for.
        #expect(shown.named(committed: nil, loading: nil) == nil)
        var settled = ShownAddress()
        // `pushState` moves both WebKit addresses; nothing waits.
        let pushed = URL(string: "http://a.example/next")!
        #expect(settled.named(committed: pushed, loading: pushed) == .web(pushed))
        settled.committed()
        #expect(settled.named(committed: pageA, loading: nil) == .web(pageA))
    }

    // MARK: A page's window (docs/bugs/2026-12-22-window-names-uncommitted-address.md)

    @Test("A window is not named for the address it was opened for until that page commits")
    func windowIsBlankUntilItsPageCommits() {
        var shown = ShownAddress(isWindow: true)
        // Before WebKit has decided the load, and while it waits: the opener can write there.
        #expect(shown.named(committed: nil, loading: bank) == .blank)
        shown.started(byBrowser: false, isRedirect: false)
        #expect(shown.named(committed: nil, loading: bank) == .blank)
        // The bug: `w.stop()` left WebKit without an address, and the tab with the one asked for.
        #expect(shown.named(committed: nil, loading: nil) == .blank)
        shown.committed()
        #expect(shown.named(committed: bank, loading: bank) == .web(bank))
    }

    @Test("Reload, or an address typed into a window its opener can still write into, names nothing yet")
    func browsersLoadInAnUncommittedWindow() {
        var shown = ShownAddress(isWindow: true)
        #expect(shown.asked(for: typed, committed: nil) == .blank)
        shown.browserStarts(.address(typed))
        shown.started(byBrowser: true, isRedirect: false)
        #expect(shown.named(committed: nil, loading: typed) == .blank)
        shown.committed()
        #expect(shown.named(committed: typed, loading: typed) == .web(typed))
        // From here on it is a tab like any other.
        #expect(shown.asked(for: bank, committed: typed) == .web(bank))
        shown.started(byBrowser: true, isRedirect: false)
        #expect(shown.named(committed: typed, loading: bank) == .web(bank))
    }

    @Test("A page with no site takes the name of the site before it away")
    func pageWithoutASite() throws {
        let blank = try #require(URL(string: "about:blank"))
        // The opener sent its window from bank.example to about:blank and wrote its own page there.
        var shown = ShownAddress(isWindow: true)
        shown.started(byBrowser: false, isRedirect: false)
        shown.committed()
        #expect(shown.named(committed: bank, loading: bank) == .web(bank))
        shown.started(byBrowser: false, isRedirect: false)
        shown.committed()
        #expect(shown.named(committed: blank, loading: blank) == .blank)
        let blob = try #require(URL(string: "blob:https://bank.example/6f1c"))
        #expect(shown.named(committed: blob, loading: blob) == .unnamed("blob:"))
    }
}
