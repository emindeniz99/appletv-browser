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

    /// The user clicks a result on `results`; the engine's bounce page `bounce` commits 7 s later,
    /// past the click's window (a slow network), and its script then sends the tab on.
    private func clickedThrough(_ bounce: URL, from results: URL) -> RedirectGuard {
        var guardian = RedirectGuard()
        guardian.userActed(at: start, on: nil)
        _ = guardian.decide(to: results, from: nil, kind: .other, method: "GET", blocking: true, now: start)
        guardian.committed(results)
        guardian.userActed(at: at(10), on: results)
        _ = guardian.decide(
            to: bounce, from: results, kind: .linkActivated, method: "GET", blocking: true, now: at(10.1))
        guardian.committed(bounce)
        return guardian
    }

    @Test(
        "A search result the user clicked reaches its site through the engine's bounce page: Bing's /ck/a, Brave Search's /go/, DuckDuckGo's /l/",
        arguments: [
            ("https://www.bing.com/search?q=films", "https://www.bing.com/ck/a?!&&p=abc&u=a1aHR0cHM"),
            ("https://search.brave.com/search?q=films", "https://search.brave.com/go/v1#token"),
            ("https://duckduckgo.com/?q=films", "https://duckduckgo.com/l/?uddg=https%3A%2F%2Ffilms.example"),
            ("https://html.duckduckgo.com/html/?q=films", "https://html.duckduckgo.com/l/?uddg=x"),
            // X sends every outside link through t.co, whose page forwards by script.
            ("https://x.com/someone/status/1", "https://t.co/AbCdEf1234"),
        ])
    func searchBounce(results: String, bounce: String) {
        let results = URL(string: results)!
        let bounce = URL(string: bounce)!
        var guardian = clickedThrough(bounce, from: results)
        // The bounce page's script runs once the page is up, after the click's activation ended.
        #expect(
            guardian.decide(to: film, from: bounce, kind: .other, method: "GET", blocking: true, now: at(17))
                == .allow(.searchBounce))
        // The result's own server redirects go on, as for any load the user started.
        let filmHome = URL(string: "https://www.films.example/watch/1")!
        #expect(
            guardian.decide(to: filmHome, from: bounce, kind: .other, method: "GET", blocking: true, now: at(18))
                == .allow(.continuesLoad))
        // The site the result led to gets no pass: its own timer is judged as any page's.
        guardian.committed(filmHome)
        #expect(
            guardian.decide(to: ad, from: filmHome, kind: .other, method: "GET", blocking: true, now: at(20))
                == .block(target: ad))
    }

    @Test("A bounce page the user never clicked into is no way round the guard")
    func searchBounceWithoutAClick() {
        // The results page's own timer steps onto its bounce page (same site, allowed) …
        var guardian = RedirectGuard()
        let results = URL(string: "https://www.bing.com/search?q=films")!
        let bounce = URL(string: "https://www.bing.com/ck/a?u=ads")!
        guardian.userActed(at: start, on: nil)
        _ = guardian.decide(to: results, from: nil, kind: .other, method: "GET", blocking: true, now: start)
        guardian.committed(results)
        #expect(
            guardian.decide(to: bounce, from: results, kind: .other, method: "GET", blocking: true, now: at(10))
                == .allow(.sameSite))
        guardian.committed(bounce)
        // … and the bounce page sending the tab on is stopped: nobody chose that result.
        #expect(
            guardian.decide(to: ad, from: bounce, kind: .other, method: "GET", blocking: true, now: at(11))
                == .block(target: ad))
    }

    @Test(
        "Only the engines' own bounce paths count: a look-alike path or host is a page like any other",
        arguments: [
            "https://www.bing.com/search?q=films", "https://www.bing.com/ck/ab", "https://search.brave.com/goal/x",
            "https://duckduckgo.com/lite/", "https://bounce.example/ck/a", "https://brave.com/go/x",
            "http://evil-duckduckgo.example/l/", "https://t.co/", "https://not-t.co/AbCdEf1234",
        ])
    func notABounce(page: String) {
        let page = URL(string: page)!
        var guardian = clickedThrough(page, from: URL(string: "https://www.bing.com/search?q=films")!)
        #expect(
            guardian.decide(to: ad, from: page, kind: .other, method: "GET", blocking: true, now: at(17))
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
