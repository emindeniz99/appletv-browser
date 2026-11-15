import BrowserCore
import Foundation
import Testing

/// Block Automatic Redirects (C55): an ad host a page sends the user to with a timer or a script
/// is stopped, while what the user started, and the sign-in and payment flows that redirect
/// without a click, still go through. The browser's clicks are synthetic, so WebKit's navigation
/// type cannot tell a click from a timer's `click()`; the guard's own record of the user's last
/// action does.
@Suite struct AutomaticRedirectsTests {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let film = URL(string: "https://films.example/watch/1")!
    private let ad = URL(string: "https://ads.example/landing")!

    /// A tab on `film`, opened by the browser at `start`, committed a moment later.
    private func onFilmPage() -> RedirectGuard {
        var guardian = RedirectGuard()
        guardian.userActed(at: start, on: nil)
        _ = guardian.decide(to: film, from: nil, kind: .other, method: "GET", blocking: true, now: start)
        guardian.committed(film)
        return guardian
    }

    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    @Test("A timer that sends the page to an ad host after it loaded is stopped")
    func timerRedirect() {
        var guardian = onFilmPage()
        #expect(
            guardian.decide(to: ad, from: film, kind: .other, method: "GET", blocking: true, now: at(3))
                == .block(target: ad))
    }

    @Test(
        "A script that clicks a link to an ad host by itself is stopped: a link activation is no evidence of the user")
    func scriptedLinkClick() {
        var guardian = onFilmPage()
        #expect(
            guardian.decide(to: ad, from: film, kind: .linkActivated, method: "GET", blocking: true, now: at(1))
                == .block(target: ad))
    }

    @Test("The user's click into the page lets the navigation it causes through, for 5 s and that document only")
    func clickRedirect() {
        var guardian = onFilmPage()
        guardian.userActed(at: at(10), on: film)
        #expect(
            guardian.decide(to: ad, from: film, kind: .other, method: "GET", blocking: true, now: at(12))
                == .allow(.userAction))
        // Past the window, the same script's navigation is the page's own.
        var late = onFilmPage()
        late.userActed(at: at(10), on: film)
        #expect(
            late.decide(
                to: ad, from: film, kind: .other, method: "GET", blocking: true,
                now: at(10 + RedirectGuard.activationWindow + 1))
                == .block(target: ad))
    }

    @Test("A load the user started is marked so, through its server redirects; a page's own load is not")
    func userStartedLoad() {
        // A PDF a page opens by itself arrives with Back focused, one from a click with Open PDF.
        var guardian = onFilmPage()
        _ = guardian.decide(to: ad, from: film, kind: .other, method: "GET", blocking: false, now: at(3))
        #expect(!guardian.loadIsUserStarted)
        guardian.userActed(at: at(10), on: film)
        _ = guardian.decide(to: ad, from: film, kind: .linkActivated, method: "GET", blocking: false, now: at(11))
        #expect(guardian.loadIsUserStarted)
        // The server's redirect, past the activation window, is still that load.
        _ = guardian.decide(
            to: URL(string: "https://cdn.example/a.pdf")!, from: film, kind: .other, method: "GET", blocking: false,
            now: at(10 + RedirectGuard.activationWindow + 2))
        #expect(guardian.loadIsUserStarted)
        // A script's history.back() on a committed page is not the remote's Back.
        guardian.committed(ad)
        _ = guardian.decide(to: film, from: ad, kind: .backForward, method: "GET", blocking: false, now: at(40))
        #expect(!guardian.loadIsUserStarted)
    }

    @Test("A click's activation ends with the page it was given to: the next page's own redirect is stopped")
    func activationEndsWithTheDocument() {
        var guardian = onFilmPage()
        let next = URL(string: "https://mirror.example/watch")!
        guardian.userActed(at: at(10), on: film)
        #expect(
            guardian.decide(to: next, from: film, kind: .linkActivated, method: "GET", blocking: true, now: at(10.2))
                == .allow(.userAction))
        guardian.committed(next)
        #expect(
            guardian.decide(to: ad, from: next, kind: .other, method: "GET", blocking: true, now: at(11))
                == .block(target: ad))
    }

    @Test("A server redirect of a load the user started goes on, however long the server took")
    func serverRedirect() {
        var guardian = onFilmPage()
        let shortLink = URL(string: "https://short.example/x")!
        guardian.userActed(at: at(10), on: film)
        _ = guardian.decide(
            to: shortLink, from: film, kind: .linkActivated, method: "GET", blocking: true, now: at(10.1))
        // The 302 comes 8 s later, past the click's window, before anything committed.
        #expect(
            guardian.decide(to: ad, from: film, kind: .linkActivated, method: "GET", blocking: true, now: at(18))
                == .allow(.continuesLoad))
        // A load that failed leaves nothing open.
        guardian.loadEnded()
        #expect(
            guardian.decide(to: ad, from: film, kind: .other, method: "GET", blocking: true, now: at(19))
                == .block(target: ad))
    }

    @Test("A page that steps onto its own site does not open the door for its server to send it on")
    func sameSiteHop() {
        var guardian = onFilmPage()
        let hop = URL(string: "https://films.example/out?to=ads")!
        #expect(
            guardian.decide(to: hop, from: film, kind: .other, method: "GET", blocking: true, now: at(3))
                == .allow(.sameSite))
        // The server's 302 to the ad host is judged on its own.
        #expect(
            guardian.decide(to: ad, from: film, kind: .other, method: "GET", blocking: true, now: at(3.1))
                == .block(target: ad))
    }

    @Test("A sign-in hands back to the site that sent the user, by script, with no click: allowed")
    func signInChain() {
        var guardian = onFilmPage()
        let provider = URL(string: "https://accounts.example/authorize?client=films")!
        let callback = URL(string: "https://films.example/callback?code=1")!
        guardian.userActed(at: at(10), on: film)
        #expect(
            guardian.decide(
                to: provider, from: film, kind: .linkActivated, method: "GET", blocking: true, now: at(10.1))
                == .allow(.userAction))
        guardian.committed(provider)
        // The provider sees the user is signed in already and sends them back 2 s later.
        #expect(
            guardian.decide(to: callback, from: provider, kind: .other, method: "GET", blocking: true, now: at(12))
                == .allow(.backToChain))
        // The same page sending the user to a third site is still stopped.
        #expect(
            guardian.decide(to: ad, from: provider, kind: .other, method: "GET", blocking: true, now: at(12))
                == .block(target: ad))
    }

    @Test("A form the page posts by itself goes through: SAML, OpenID Connect's form_post and 3-D Secure hand back so")
    func postedForm() {
        var guardian = onFilmPage()
        let bank = URL(string: "https://secure.bank.example/acs")!
        #expect(
            guardian.decide(to: bank, from: film, kind: .formSubmitted, method: "POST", blocking: true, now: at(3))
                == .allow(.postedForm))
        // A form sent with GET is a script's navigation like any other.
        #expect(
            guardian.decide(to: ad, from: film, kind: .formSubmitted, method: "GET", blocking: true, now: at(3))
                == .block(target: ad))
    }

    @Test("Within the page's site, back and forward, reloads, and a site without blocking are never stopped")
    func allowedWithoutAUser() {
        var guardian = onFilmPage()
        let other = URL(string: "https://www.films.example/next")!
        #expect(
            guardian.decide(to: other, from: film, kind: .other, method: "GET", blocking: true, now: at(3))
                == .allow(.sameSite))
        var history = onFilmPage()
        #expect(
            history.decide(to: ad, from: film, kind: .backForward, method: "GET", blocking: true, now: at(3))
                == .allow(.history))
        var off = onFilmPage()
        #expect(
            off.decide(to: ad, from: film, kind: .other, method: "GET", blocking: false, now: at(3))
                == .allow(.notBlocking))
        var app = onFilmPage()
        #expect(
            app.decide(
                to: URL(string: "youtube://watch?v=1")!, from: film, kind: .other, method: "GET", blocking: true,
                now: at(3)) == .allow(.notWeb))
    }

    @Test("A jump within the page leaves no load open behind it")
    func fragmentJump() {
        var guardian = onFilmPage()
        _ = guardian.decide(
            to: URL(string: "https://films.example/watch/1#comments")!, from: film, kind: .other, method: "GET",
            blocking: true, now: at(2))
        #expect(
            guardian.decide(to: ad, from: film, kind: .other, method: "GET", blocking: true, now: at(3))
                == .block(target: ad))
    }

    @Test("A site's own choice beats Settings, both ways")
    func siteChoice() {
        #expect(SiteRedirects.blocks(site: nil, settings: false) == false)
        #expect(SiteRedirects.blocks(site: nil, settings: true))
        #expect(SiteRedirects.blocks(site: .block, settings: false))
        #expect(SiteRedirects.blocks(site: .allow, settings: true) == false)
    }

    @Test("A site's choice is stored, read back and kept off the list when it is Default")
    func storedChoice() throws {
        var record = SitePreferences(site: "films.example")
        #expect(record.isEmpty)
        record.redirects = .block
        #expect(!record.isEmpty)
        let data = try JSONEncoder().encode(record)
        #expect(try JSONDecoder().decode(SitePreferences.self, from: data).redirects == .block)
        let list = SitePreferenceList(entries: [record])
        #expect(list.resolved(for: URL(string: "https://news.films.example/")).redirects == .block)
    }
}
