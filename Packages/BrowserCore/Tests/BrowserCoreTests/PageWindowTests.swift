import BrowserCore
import Foundation
import Testing

/// A page's window (docs/engine.md, New windows). A sign-in window answers its opener through
/// `window.opener` and then closes itself; until 2026-12-17 every window was a tab that loaded the
/// address on its own, with no opener, and such a sign-in stalled.
@Suite struct PageWindowTests {
    private let site = URL(string: "https://accounts.example/sign-in")!

    @Test("A window.open the rules let through after a click is a real window, a blank one too")
    func scriptedIsAWindow() {
        #expect(PageWindow.opening(site, source: .script, inBackground: false, inNewTab: true) == .window)
        #expect(PageWindow.opening(nil, source: .script, inBackground: false, inNewTab: true) == .window)
        #expect(
            PageWindow.opening(URL(string: "about:blank"), source: .script, inBackground: false, inNewTab: true)
                == .window)
    }

    @Test("A target=_blank link keeps opening as a tab of its own, without an opener")
    func linkIsATab() {
        #expect(
            PageWindow.opening(site, source: .link, inBackground: false, inNewTab: true)
                == .tab(site, inBackground: false))
    }

    /// A tab that loads the form's address itself sends a GET with no body: a payment provider's
    /// cart button posted into a new window and the cart stayed empty (until 2026-12-17).
    @Test("A form posted into a new window after a click is a real window, so WebKit sends its body")
    func formIsAWindow() {
        let checkout = URL(string: "https://pay.example/cart")!
        #expect(PageWindow.opening(checkout, source: .form, inBackground: false, inNewTab: true) == .window)
    }

    @Test("A form's window no click asked for, or with new tabs off, opens as before")
    func formFallsBackAsBefore() {
        let checkout = URL(string: "https://pay.example/cart")!
        #expect(
            PageWindow.opening(checkout, source: .form, inBackground: true, inNewTab: true)
                == .tab(checkout, inBackground: true))
        #expect(PageWindow.opening(checkout, source: .form, inBackground: false, inNewTab: false) == .sameTab(checkout))
    }

    @Test("The source of a window comes from WebKit's navigation type")
    func sourceFromNavigationType() {
        #expect(PageWindow.Source(NavigationKind(webKitValue: -1)) == .script)
        #expect(PageWindow.Source(NavigationKind(webKitValue: 1)) == .form)
        #expect(PageWindow.Source(NavigationKind(webKitValue: 4)) == .form)
        #expect(PageWindow.Source(NavigationKind(webKitValue: 0)) == .link)
        // A value WebKit may add later counts as `other`, so as a script's window: the pop-up
        // rules still decide, and a window is what a script's request gets.
        #expect(PageWindow.Source(NavigationKind(webKitValue: 9)) == .script)
    }

    @Test("A window no click asked for (Pop-ups Allow) stays an address that loads when shown")
    func backgroundStaysAnAddress() {
        #expect(
            PageWindow.opening(site, source: .script, inBackground: true, inNewTab: true)
                == .tab(site, inBackground: true))
        // A blank one has no address to keep.
        #expect(PageWindow.opening(nil, source: .script, inBackground: true, inNewTab: true) == .nothing)
    }

    @Test("Open Pop-ups in New Tabs off loads the address in the tab itself; a blank window opens nothing")
    func sameTab() {
        #expect(PageWindow.opening(site, source: .script, inBackground: false, inNewTab: false) == .sameTab(site))
        #expect(PageWindow.opening(nil, source: .script, inBackground: false, inNewTab: false) == .nothing)
    }

    @Test("Web addresses and blank windows reach the pop-up rules; other schemes never do")
    func openable() {
        #expect(PageWindow.isOpenable(site))
        #expect(PageWindow.isOpenable(nil))
        #expect(PageWindow.isOpenable(URL(string: "about:blank")))
        #expect(!PageWindow.isOpenable(URL(string: "data:text/html,<p>x</p>")))
        #expect(!PageWindow.isOpenable(URL(string: "javascript:alert(1)")))
        #expect(!PageWindow.isOpenable(URL(string: "about:srcdoc")))
    }

    @Test("A blank window is judged as about:blank, which no clicked link is")
    func ruleAddress() {
        #expect(PageWindow.ruleAddress(nil).absoluteString == "about:blank")
        #expect(PageWindow.ruleAddress(site) == site)
        var guardState = PopupGuard()
        let now = Date()
        guardState.clicked(at: now)
        guardState.clickFound(link: URL(string: "https://video.example/watch"))
        let verdict = guardState.window(to: PageWindow.ruleAddress(nil), at: now, site: nil)
        #expect(verdict == .refuse(notice: true, openLink: nil))
    }

    @Test("window.close() closes only a window's tab: the user's own tab stays")
    func closeOnlyWindows() {
        #expect(PageWindow.close(isWindow: false, isShown: true, hasOpener: true) == .ignore)
        #expect(PageWindow.close(isWindow: false, isShown: false, hasOpener: false) == .ignore)
    }

    @Test("A window on screen closes back to its opener, else to the tab used before it")
    func closeShowsOpener() {
        #expect(PageWindow.close(isWindow: true, isShown: true, hasOpener: true) == .closeShowingOpener)
        #expect(PageWindow.close(isWindow: true, isShown: true, hasOpener: false) == .closeShowingPrevious)
    }

    @Test("A window behind another tab closes without taking the screen")
    func closeBehind() {
        #expect(PageWindow.close(isWindow: true, isShown: false, hasOpener: true) == .close)
    }
}
