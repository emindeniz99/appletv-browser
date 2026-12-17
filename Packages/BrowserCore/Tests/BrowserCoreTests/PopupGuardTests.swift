import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// Ad sites rode on the one-window-per-click rule: a press on a video thumbnail (a link) let the
/// page's handler open an ad on top (a pop-under), or open the real page in a new tab and send the
/// user's own tab to an ad (a tab-under). After a click on a link, a window may go only to that
/// link's address, and right after a window the opener may not be sent to another site
/// (owner, 2026-12-05).
@Suite struct PopupGuardTests {
    private let click = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let page = URL(string: "https://films.example/list")!
    private let link = URL(string: "https://films.example/watch/42")!
    private let ad = URL(string: "https://ads.example/pop")!

    private func clickedLink(_ address: URL? = nil) -> PopupGuard {
        var guardian = PopupGuard()
        guardian.clicked(at: click)
        guardian.clickFound(link: address)
        return guardian
    }

    private func at(_ seconds: TimeInterval) -> Date { click.addingTimeInterval(seconds) }

    /// The rule smart focus also uses to tell whether the page changed under the ring: a new
    /// fragment (YouTube's #searching, a script writing the reading place) keeps the page; a new
    /// path or query is another page.
    @Test("The same address, the fragment aside: a new fragment is the same page, a new path or query is not")
    func sameAddressIgnoresOnlyTheFragment() {
        let searching = URL(string: "https://films.example/list#searching")!
        #expect(PopupGuard.sameAddress(page, searching))
        #expect(PopupGuard.sameAddress(searching, URL(string: "https://films.example/list#place-2")!))
        #expect(!PopupGuard.sameAddress(page, URL(string: "https://films.example/list/two")!))
        #expect(!PopupGuard.sameAddress(page, URL(string: "https://films.example/list?page=2")!))
        #expect(!PopupGuard.sameAddress(page, nil))
    }

    // MARK: Windows

    @Test("After a press on a thumbnail link, the page's ad window is refused, with the toast")
    func adWindowAfterLinkIsRefused() {
        var guardian = clickedLink(link)
        let verdict1 = guardian.window(to: ad, at: at(0.1), site: nil)
        #expect(verdict1 == .refuse(notice: true, openLink: nil))
    }

    @Test("A window to the link's own address opens in front: a target=_blank link, or a handler that opens it")
    func windowToTheLinkOpens() {
        var guardian = clickedLink(link)
        let verdict2 = guardian.window(to: link, at: at(0.1), site: nil)
        #expect(verdict2 == .open(inBackground: false))
        // A fragment is the same document.
        var other = clickedLink(link)
        let verdict3 = other.window(to: URL(string: "https://films.example/watch/42#t=10")!, at: at(0.1), site: nil)
        #expect(verdict3 == .open(inBackground: false))
    }

    @Test("Another page of the link's own site is still not the link: the owner's rule is the address")
    func sameSiteOtherPageIsRefused() {
        var guardian = clickedLink(link)
        let elsewhere = URL(string: "https://films.example/promo")!
        let verdict4 = guardian.window(to: elsewhere, at: at(0.1), site: nil)
        #expect(verdict4 == .refuse(notice: true, openLink: nil))
    }

    @Test("A refused ad window leaves the click for the link's own window that follows it")
    func refusalDoesNotUseTheClick() {
        var guardian = clickedLink(link)
        _ = guardian.window(to: ad, at: at(0.05), site: nil)
        let verdict5 = guardian.window(to: link, at: at(0.1), site: nil)
        #expect(verdict5 == .open(inBackground: false))
        // One window per click: the rest of the burst is dropped quietly.
        let verdict6 = guardian.window(to: link, at: at(0.2), site: nil)
        #expect(verdict6 == .refuse(notice: false, openLink: nil))
    }

    @Test("A click on a button or anything else keeps one window within 2 s, wherever it goes: sign-in, share")
    func buttonKeepsTodaysRule() {
        var guardian = clickedLink(nil)
        let verdict7 = guardian.window(to: ad, at: at(1.5), site: nil)
        #expect(verdict7 == .open(inBackground: false))
        let verdict8 = guardian.window(to: ad, at: at(1.6), site: nil)
        #expect(verdict8 == .refuse(notice: false, openLink: nil))
        var late = clickedLink(nil)
        let verdict9 = late.window(to: ad, at: at(PopupPolicy.userActivationWindow + 0.1), site: nil)
        #expect(verdict9 == .refuse(notice: true, openLink: nil))
        var none = PopupGuard()
        let verdict10 = none.window(to: ad, at: click, site: nil)
        #expect(verdict10 == .refuse(notice: true, openLink: nil))
    }

    @Test("When the page cancelled the link and opened an ad, the browser opens the link itself, once")
    func cancelledLinkOpensTheLink() {
        // The window comes during the click, before the browser knows the link was cancelled.
        var guardian = clickedLink(link)
        let verdict11 = guardian.window(to: ad, at: at(0.05), site: nil)
        #expect(verdict11 == .refuse(notice: true, openLink: nil))
        let opened12 = guardian.clickLanded(cancelled: true)
        #expect(opened12 == link)
        // A second ad window from a timer does not open the link again.
        let verdict13 = guardian.window(to: ad, at: at(0.5), site: nil)
        #expect(verdict13 == .refuse(notice: true, openLink: nil))

        // The window comes after the click landed (a handler that waits a moment).
        var later = clickedLink(link)
        let opened14 = later.clickLanded(cancelled: true)
        #expect(opened14 == nil)
        let verdict15 = later.window(to: ad, at: at(0.4), site: nil)
        #expect(verdict15 == .refuse(notice: true, openLink: link))
    }

    @Test("A link the page did not cancel opens by itself; the browser loads nothing")
    func uncancelledLinkIsLeftAlone() {
        var guardian = clickedLink(link)
        _ = guardian.window(to: ad, at: at(0.05), site: nil)
        let opened16 = guardian.clickLanded(cancelled: false)
        #expect(opened16 == nil)
        // Trusted Clicks: the browser cannot tell, so it does not load the link a second time.
        var trusted = clickedLink(link)
        _ = trusted.window(to: ad, at: at(0.05), site: nil)
        let opened17 = trusted.clickLanded(cancelled: nil)
        #expect(opened17 == nil)
        // A cancelled click with no window refused is a page's own router at work.
        var router = clickedLink(link)
        let opened18 = router.clickLanded(cancelled: true)
        #expect(opened18 == nil)
    }

    @Test("This Site's Block refuses every window, even the link's own; nothing opens the link")
    func blockUnchanged() {
        var guardian = clickedLink(link)
        let verdict19 = guardian.window(to: link, at: at(0.1), site: .block)
        #expect(verdict19 == .refuse(notice: true, openLink: nil))
        let verdict20 = guardian.window(to: ad, at: at(0.2), site: .block)
        #expect(verdict20 == .refuse(notice: true, openLink: nil))
        let opened21 = guardian.clickLanded(cancelled: true)
        #expect(opened21 == nil)
        #expect(!guardian.isArmed(at: at(0.3)))
    }

    @Test("This Site's Allow takes every window: the clicked one in front, the rest in the background")
    func allowUnchanged() {
        var guardian = clickedLink(link)
        let verdict22 = guardian.window(to: ad, at: at(0.1), site: .allow)
        #expect(verdict22 == .open(inBackground: false))
        let verdict23 = guardian.window(to: ad, at: at(0.2), site: .allow)
        #expect(verdict23 == .open(inBackground: true))
        var none = PopupGuard()
        let verdict24 = none.window(to: ad, at: click, site: .allow)
        #expect(verdict24 == .open(inBackground: true))
    }

    @Test("A userscript's tab keeps its rule: one right after a click, wherever the click landed")
    func scriptTabUnchanged() {
        var guardian = clickedLink(link)
        let opens25 = guardian.scriptTab(at: at(0.1), site: nil)
        #expect(opens25)
        let opens26 = guardian.scriptTab(at: at(0.2), site: nil)
        #expect(!opens26)
        var blocked = clickedLink(nil)
        let opens27 = blocked.scriptTab(at: at(0.1), site: .block)
        #expect(!opens27)
        #expect(!PopupGuard().isArmed(at: click))
    }

    @Test("The page on screen and the load waiting both decide: Block wins, Allow needs both")
    func strictest() {
        #expect(PopupGuard.strictest([.allow]) == .allow)
        #expect(PopupGuard.strictest([.allow, nil]) == nil)
        #expect(PopupGuard.strictest([nil, .allow]) == nil)
        #expect(PopupGuard.strictest([.allow, .block]) == .block)
        #expect(PopupGuard.strictest([nil]) == nil)
    }

    // MARK: Tab-unders

    private let adSite = URL(string: "https://ads.example/landing")!

    @Test("Right after the page opened the link's window, sending its own tab to another site is refused")
    func tabUnderIsRefused() {
        var guardian = clickedLink(link)
        _ = guardian.window(to: link, at: at(0.1), site: nil)
        let goes28 = guardian.allowsNavigation(to: adSite, from: page, kind: .other, at: at(0.2))
        #expect(!goes28)
        let goes29 = guardian.allowsNavigation(to: adSite, from: page, kind: .linkActivated, at: at(5))
        #expect(!goes29)
        // The time is up: an ordinary navigation again.
        let goes30 = guardian.allowsNavigation(
            to: adSite, from: page, kind: .other, at: at(PopupGuard.tabUnderWindow + 0.2))
        #expect(goes30)
    }

    @Test("After a button's window too: a download button that opens a window and sends the tab away")
    func tabUnderAfterButton() {
        var guardian = clickedLink(nil)
        _ = guardian.window(to: ad, at: at(0.1), site: nil)
        let goes31 = guardian.allowsNavigation(to: adSite, from: page, kind: .other, at: at(0.3))
        #expect(!goes31)
    }

    @Test("After a refused ad window too: the page that falls back to sending the tab to the ad")
    func tabUnderAfterRefusedWindow() {
        var guardian = clickedLink(link)
        _ = guardian.window(to: ad, at: at(0.1), site: nil)
        let goes32 = guardian.allowsNavigation(to: adSite, from: page, kind: .other, at: at(0.2))
        #expect(!goes32)
        // The link the user pressed still opens.
        let goes33 = guardian.allowsNavigation(to: link, from: page, kind: .linkActivated, at: at(0.2))
        #expect(goes33)
    }

    @Test("The opener may move within its own site, go back, reload, or follow the clicked link and its redirects")
    func userNavigationsPass() {
        var guardian = clickedLink(URL(string: "https://elsewhere.example/story")!)
        _ = guardian.window(to: URL(string: "https://elsewhere.example/story")!, at: at(0.1), site: nil)
        let goes34 = guardian.allowsNavigation(
            to: URL(string: "https://films.example/next")!, from: page, kind: .other, at: at(0.2))
        #expect(goes34)
        let goes35 = guardian.allowsNavigation(to: adSite, from: page, kind: .backForward, at: at(0.3))
        #expect(goes35)
        var linked = clickedLink(URL(string: "https://elsewhere.example/story")!)
        _ = linked.window(to: ad, at: at(0.1), site: nil)
        let goes36 = linked.allowsNavigation(
            to: URL(string: "https://elsewhere.example/story")!, from: page, kind: .linkActivated, at: at(0.2))
        #expect(goes36)
        // Its server redirect, before it commits.
        let goes37 = linked.allowsNavigation(
            to: URL(string: "https://cdn.example/story")!, from: page, kind: .other, at: at(0.4))
        #expect(goes37)
    }

    @Test("The browser's own load passes, and its commit ends the guard")
    func browserLoadEndsTheGuard() {
        var guardian = clickedLink(nil)
        _ = guardian.window(to: ad, at: at(0.1), site: nil)
        let typed = URL(string: "https://news.example/")!
        guardian.browserLoads(typed)
        let goes38 = guardian.allowsNavigation(to: typed, from: page, kind: .other, at: at(1))
        #expect(goes38)
        guardian.committed()
        #expect(!guardian.isArmed(at: at(1.1)))
        let goes39 = guardian.allowsNavigation(to: adSite, from: typed, kind: .other, at: at(1.2))
        #expect(goes39)
    }

    @Test("A same-site page that commits keeps the guard: the ad site's own page must not send the tab on")
    func sameSiteCommitKeepsGuard() {
        var guardian = clickedLink(nil)
        _ = guardian.window(to: ad, at: at(0.1), site: nil)
        let goes40 = guardian.allowsNavigation(
            to: URL(string: "https://films.example/hop")!, from: page, kind: .other, at: at(0.2))
        #expect(goes40)
        guardian.committed()
        let goes41 = guardian.allowsNavigation(to: adSite, from: page, kind: .other, at: at(0.5))
        #expect(!goes41)
    }

    @Test("The user's next click into the page ends the guard, as Chrome's ended at the next gesture")
    func nextClickEndsGuard() {
        var guardian = clickedLink(nil)
        _ = guardian.window(to: ad, at: at(0.1), site: nil)
        guardian.clicked(at: at(3))
        let goes42 = guardian.allowsNavigation(to: adSite, from: page, kind: .linkActivated, at: at(3.1))
        #expect(goes42)
    }

    @Test("This Site's Allow turns the tab-under guard off: the user trusts that site's windows")
    func allowTurnsGuardOff() {
        var guardian = clickedLink(nil)
        _ = guardian.window(to: ad, at: at(0.1), site: .allow)
        let goes43 = guardian.allowsNavigation(to: adSite, from: page, kind: .other, at: at(0.2))
        #expect(goes43)
    }

    @Test("Without a window there is no guard: a click that only moves the tab is not a tab-under")
    func noWindowNoGuard() {
        var guardian = clickedLink(link)
        let goes44 = guardian.allowsNavigation(to: adSite, from: page, kind: .other, at: at(0.2))
        #expect(goes44)
        // A refused window with no click (a timer's) arms nothing: a sign-in that falls back to a
        // redirect when its pop-up is blocked still works.
        var timer = PopupGuard()
        _ = timer.window(to: ad, at: click, site: nil)
        let goes45 = timer.allowsNavigation(to: adSite, from: page, kind: .other, at: at(0.2))
        #expect(goes45)
    }

    // MARK: The clicked link

    @Test("Only a web address that leaves the document is a link; # and javascript: links are buttons")
    func clickedLinkAddress() {
        let doc = "https://films.example/list"
        #expect(ClickedLink.address(href: "https://films.example/watch/42", document: doc) == link)
        #expect(ClickedLink.address(href: "https://films.example/list#", document: doc) == nil)
        #expect(ClickedLink.address(href: "https://films.example/list#top", document: doc) == nil)
        #expect(ClickedLink.address(href: "javascript:void(0)", document: doc) == nil)
        #expect(ClickedLink.address(href: "mailto:a@b.example", document: doc) == nil)
        #expect(ClickedLink.address(href: nil, document: doc) == nil)
        #expect(
            ClickedLink.address(
                inClickResult: #"{"kind":"click","link":"https://films.example/watch/42","doc":"\#(doc)"}"#)
                == link)
        #expect(ClickedLink.address(inClickResult: #"{"kind":"click"}"#) == nil)
        #expect(ClickedLink.cancelled(inClickResult: #"{"kind":"click","cancelled":true}"#) == true)
        #expect(ClickedLink.cancelled(inClickResult: #"{"kind":"click"}"#) == nil)
        // A click WebKit sent: the watch saw it cancelled, saw it go through, or saw nothing.
        #expect(ClickedLink.cancelled(inWatchAnswer: "true") == true)
        #expect(ClickedLink.cancelled(inWatchAnswer: "false") == false)
        #expect(ClickedLink.cancelled(inWatchAnswer: "") == nil)
        #expect(ClickedLink.cancelled(inWatchAnswer: nil) == nil)
    }

    /// Runs `PageFunctions.clickedLink` on a small tree: `setup` builds it and names the clicked
    /// element `hit`.
    private func linkScript(_ setup: String) throws -> String {
        try runPointerScript(
            """
            (function(){
              function node(tag, parent, attrs) {
                var n = {nodeType: 1, localName: tag, parentNode: parent || null, attrs: attrs || {},
                         hasAttribute: function(k) { return k in this.attrs; }};
                if ('href' in n.attrs) { n.href = n.attrs.href; }
                n.ownerDocument = {URL: 'https://films.example/list'};
                return n;
              }
              \(setup)
              var found = (\(PageFunctions.clickedLink))(hit);
              return found ? found.href + ' in ' + found.doc : 'none';
            })()
            """
        ).toString() ?? ""
    }

    @Test("The picture inside a thumbnail link finds the link around it")
    func pictureInsideLink() throws {
        let found = try linkScript(
            """
            var a = node('a', null, {href: 'https://films.example/watch/42'});
            var hit = node('img', node('div', a));
            """)
        #expect(found == "https://films.example/watch/42 in https://films.example/list")
    }

    @Test("A link inside a shadow root, or a slotted picture, is found through the root's host and the slot")
    func throughShadowAndSlot() throws {
        let shadow = try linkScript(
            """
            var a = node('a', null, {href: 'https://films.example/watch/7'});
            var root = {nodeType: 11, parentNode: null, host: node('film-card', a)};
            var hit = node('img', root);
            """)
        #expect(shadow.hasPrefix("https://films.example/watch/7"))
        let slotted = try linkScript(
            """
            var a = node('a', null, {href: 'https://films.example/watch/8'});
            var slot = node('slot', a);
            var hit = node('img', node('film-card', null));
            hit.assignedSlot = slot;
            """)
        #expect(slotted.hasPrefix("https://films.example/watch/8"))
    }

    @Test("The click says when the page cancelled it, so the browser knows the link went nowhere")
    func mouseClickReportsCancel() throws {
        let answer = try runPointerScript(
            """
            (function(){
              function Mouse(type, init) { this.type = type; }
              var view = {MouseEvent: Mouse};
              var stopped = element('A', {});
              stopped.dispatchEvent = function(e) { return e.type !== 'click'; };
              var went = element('A', {});
              return (\(PageFunctions.mouseClick))(stopped, view, 1, 1, 1) + ','
                + (\(PageFunctions.mouseClick))(went, view, 1, 1, 1);
            })()
            """
        ).toString()
        #expect(answer == "true,false")
    }

    @Test("An anchor without href, or a button, is no link")
    func noLink() throws {
        #expect(try linkScript("var hit = node('span', node('a', node('div')));") == "none")
        #expect(try linkScript("var hit = node('button', node('div'));") == "none")
    }
}
