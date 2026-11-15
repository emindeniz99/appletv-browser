import BrowserCore
import Foundation
import Testing

/// The page menu presses a site's own Skip Intro, Skip Recap, Skip Ad or Next Episode for the
/// viewer (C23). It must press only a control that names exactly one of them: a heading that
/// mentions the next episode, or an ad's fake "Skip" that opens the ad, must never be pressed.
@Suite struct PageControlTests {
    @Test("Each kind's English and Turkish names, in any case and with or without accents")
    func names() {
        #expect(PageControl.kind(named: "Skip Intro") == .skipIntro)
        #expect(PageControl.kind(named: "SKIP INTRO") == .skipIntro)
        #expect(PageControl.kind(named: "İntroyu Atla") == .skipIntro)
        #expect(PageControl.kind(named: "Intro'yu atla") == .skipIntro)
        #expect(PageControl.kind(named: "Jeneriği Atla") == .skipIntro)
        #expect(PageControl.kind(named: "Skip Recap") == .skipRecap)
        #expect(PageControl.kind(named: "Özeti Atla") == .skipRecap)
        #expect(PageControl.kind(named: "Skip Ad") == .skipAd)
        #expect(PageControl.kind(named: "Skip Ads ›") == .skipAd)
        #expect(PageControl.kind(named: "Reklamı Geç") == .skipAd)
        #expect(PageControl.kind(named: "REKLAMI ATLA") == .skipAd)
        #expect(PageControl.kind(named: "Next Episode") == .nextEpisode)
        #expect(PageControl.kind(named: "Sonraki Bölüm") == .nextEpisode)
        #expect(PageControl.kind(named: "Sonraki bolum") == .nextEpisode)
        #expect(PageControl.kind(named: "Sıradaki Bölüm") == .nextEpisode)
    }

    @Test("A countdown after the name still counts: players show one on the button")
    func countdowns() {
        #expect(PageControl.kind(named: "Skip Ad in 5") == .skipAd)
        #expect(PageControl.kind(named: "Skip ad 5s") == .skipAd)
        #expect(PageControl.kind(named: "Next episode in 10 seconds") == .nextEpisode)
        #expect(PageControl.kind(named: "Sonraki bölüm 5 sn") == .nextEpisode)
        #expect(PageControl.kind(named: "Reklamı atla (3)") == .skipAd)
    }

    @Test("Text that only mentions a kind, a bare Skip, and long labels are not controls")
    func notControls() {
        #expect(PageControl.kind(named: "Skip") == nil)
        #expect(PageControl.kind(named: "Atla") == nil)
        #expect(PageControl.kind(named: "Next") == nil)
        #expect(PageControl.kind(named: "Next episode airs on Friday") == nil)
        #expect(PageControl.kind(named: "Skip ad blockers: how to") == nil)
        #expect(PageControl.kind(named: "Why we skip intro sequences") == nil)
        #expect(PageControl.kind(named: "Next Episode " + String(repeating: "x", count: 40)) == nil)
    }

    @Test("Only the page's frames and frames of its site count: another site's frame is an ad's creative")
    func frames() {
        #expect(PageControl.accepts(frameHost: nil, pageHost: "films.example"))
        #expect(PageControl.accepts(frameHost: "player.films.example", pageHost: "www.films.example"))
        #expect(!PageControl.accepts(frameHost: "ads.example", pageHost: "films.example"))
    }

    @Test("A control that is a link to another site is an ad's click-through and is left alone")
    func links() {
        #expect(PageControl.accepts(link: nil, pageHost: "films.example"))
        #expect(PageControl.accepts(link: URL(string: "https://films.example/watch/2"), pageHost: "films.example"))
        #expect(PageControl.accepts(link: URL(string: "javascript:void(0)"), pageHost: "films.example"))
        #expect(!PageControl.accepts(link: URL(string: "https://ads.example/click"), pageHost: "films.example"))
    }

    @Test("The page's rows come in a fixed order, what lasts seconds first, each once")
    func order() {
        let offers: [PageOffer] = [
            .openInInfuse, .allowRedirect, .pageControl(.nextEpisode), .openInYouTube, .pageControl(.skipIntro),
            .alwaysAllowRedirects, .pageControl(.skipIntro), .allowBlockedSite,
        ]
        #expect(
            PageOffer.ordered(offers) == [
                .pageControl(.skipIntro), .pageControl(.nextEpisode), .allowRedirect, .alwaysAllowRedirects,
                .allowBlockedSite, .openInYouTube, .openInInfuse,
            ])
        // The blocked page's row closes the menu: the address loads under it.
        #expect(BrowserAction.offer(.allowBlockedSite).menuBehavior == .closes)
        #expect(BrowserAction.offer(.pageControl(.skipAd)).identifier == "offer.skipAd")
        #expect(BrowserAction.offer(.allowRedirect).menuBehavior == .closes)
    }
}

/// The scan's answer becomes the points the page menu clicks: main-frame controls at their middle
/// plus the scroll, a frame's controls mapped through its box, and only names that are a kind.
@Suite struct PageControlScanTests {
    @Test("Controls come back in page coordinates, each kind once, ads' links and loose matches left out")
    func controls() throws {
        let json = """
            {"vw": 960, "sx": 0, "sy": 300, "items": [
              {"n": "Skip Intro", "x": 800, "y": 500, "h": ""},
              {"n": "Next episode airs Friday", "x": 10, "y": 10, "h": ""},
              {"n": "Skip Ad", "x": 100, "y": 100, "h": "https://ads.example/click"},
              {"n": "Skip intro", "x": 1, "y": 1, "h": ""}
            ], "frames": [{"path": "0", "l": 100, "t": 50, "w": 480, "h": 270}]}
            """
        let scan = try #require(PageControlScan(json: json))
        #expect(scan.frames.count == 1)
        let controls = scan.controls(pageHost: "films.example", mainScroll: scan.scroll)
        #expect(controls == [PageControl(kind: .skipIntro, point: CGPoint(x: 800, y: 800))])
    }

    @Test("A frame's control is mapped through the frame's box, its zoom included")
    func frameMapping() throws {
        let json = #"{"vw": 960, "sx": 0, "sy": 0, "items": [{"n": "Sonraki Bölüm", "x": 480, "y": 100}]}"#
        let scan = try #require(PageControlScan(json: json))
        let controls = scan.controls(
            pageHost: "films.example", box: CGRect(x: 100, y: 50, width: 480, height: 270),
            mainScroll: CGPoint(x: 0, y: 20))
        #expect(controls == [PageControl(kind: .nextEpisode, point: CGPoint(x: 340, y: 120))])
        #expect(PageControlScan(json: #"{"kind":"wrongFrame"}"#) == nil)
    }
}
