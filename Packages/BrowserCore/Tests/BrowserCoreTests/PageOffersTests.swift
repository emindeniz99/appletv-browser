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
            .allowRedirect, .pageControl(.nextEpisode), .allowBlockedSite, .pageControl(.skipIntro),
            .alwaysAllowRedirects, .pageControl(.skipIntro), .chooseStream, .undoSkip,
        ]
        #expect(
            PageOffer.ordered(offers) == [
                .undoSkip, .pageControl(.skipIntro), .pageControl(.nextEpisode), .chooseStream, .allowRedirect,
                .alwaysAllowRedirects, .allowBlockedSite,
            ])
        // The blocked page's row closes the menu: the address loads under it.
        #expect(BrowserAction.offer(.allowBlockedSite).menuBehavior == .closes)
        #expect(BrowserAction.offer(.pageControl(.skipAd)).identifier == "offer.skipAd")
        #expect(BrowserAction.offer(.allowRedirect).menuBehavior == .closes)
    }
}

/// A German site says "Intro überspringen" whatever language the app is in, so every language's
/// names count at once (`PageWords`). Each must still be the whole name: a skip link to the page's
/// content ("Saltar al contenido"), a bare Skip (Shaka Player's German and Russian Skip Ad) or a
/// sentence that starts with the name is never pressed.
@Suite struct PageControlLanguageTests {
    struct Name: Sendable, CustomTestStringConvertible {
        let language: String
        let text: String
        let kind: PageControl.Kind?
        var testDescription: String { "\(language): \(text)" }
        init(_ language: String, _ text: String, _ kind: PageControl.Kind?) {
            self.language = language
            self.text = text
            self.kind = kind
        }
    }

    @Test(
        "Each language's names, in any case, with a countdown in its own units",
        arguments: [
            Name("tr", "Açılışı Geç", .skipIntro), Name("tr", "Atla: Özet", .skipRecap),
            Name("de", "Intro überspringen", .skipIntro), Name("de", "VORSPANN ÜBERSPRINGEN", .skipIntro),
            Name("de", "Rückblick überspringen", .skipRecap), Name("de", "Werbung überspringen 5 Sek.", .skipAd),
            Name("de", "Nächste Folge 10 Sekunden", .nextEpisode),
            Name("fr", "Passer l'intro", .skipIntro), Name("fr", "Passer récapitulatif", .skipRecap),
            Name("fr", "Ignorer l’annonce 5 s", .skipAd),
            Name("fr", "Épisode suivant", .nextEpisode),
            Name("es", "Saltar introducción", .skipIntro), Name("es", "Saltar recapitulación", .skipRecap),
            Name("es", "Saltar anuncio 5 segundos", .skipAd), Name("es", "Siguiente episodio", .nextEpisode),
            Name("it", "Salta intro", .skipIntro), Name("it", "Salta riassunto", .skipRecap),
            Name("it", "Salta annuncio", .skipAd), Name("it", "Prossimo episodio 10 secondi", .nextEpisode),
            Name("pt-BR", "Pular abertura", .skipIntro), Name("pt-BR", "Pular resumo", .skipRecap),
            Name("pt-BR", "Pular anúncio", .skipAd), Name("pt-BR", "Próximo episódio", .nextEpisode),
            Name("nl", "Intro overslaan", .skipIntro), Name("nl", "Terugblik overslaan", .skipRecap),
            Name("nl", "Advertentie overslaan", .skipAd), Name("nl", "Volgende aflevering 5 seconden", .nextEpisode),
            Name("ru", "Пропустить заставку", .skipIntro), Name("ru", "Пропустить в предыдущих сериях", .skipRecap),
            Name("ru", "Следующая серия 5 с", .nextEpisode),
            Name("ja", "イントロをスキップ", .skipIntro), Name("ja", "広告をスキップ 5秒", .skipAd),
            Name("ja", "次のエピソード", .nextEpisode),
            Name("ko", "오프닝 건너뛰기", .skipIntro), Name("ko", "요약 건너뛰기", .skipRecap),
            Name("ko", "광고 건너뛰기 5초", .skipAd), Name("ko", "다음 에피소드", .nextEpisode),
            Name("zh-Hans", "跳过片头", .skipIntro), Name("zh-Hans", "跳过 剧情回顾", .skipRecap),
            Name("zh-Hans", "跳过广告 5秒", .skipAd), Name("zh-Hans", "下一集", .nextEpisode),
        ])
    func names(name: Name) {
        #expect(PageControl.kind(named: name.text) == name.kind)
    }

    @Test(
        "A bare Skip or Next, a skip link and a sentence that starts with a name are not controls",
        arguments: [
            Name("tr", "Atla: Açılış videosu", nil),
            Name("de", "Überspringen", nil), Name("de", "Intro überspringen und weiterschauen", nil),
            Name("de", "Nächste", nil),
            Name("fr", "Passer", nil), Name("fr", "Épisode suivant : la fin", nil), Name("fr", "Suivante", nil),
            Name("es", "Saltar", nil), Name("es", "Saltar al contenido", nil), Name("es", "Siguiente", nil),
            Name("it", "Salta", nil), Name("it", "Salta al contenuto", nil), Name("it", "Successivo", nil),
            Name("pt-BR", "Pular", nil), Name("pt-BR", "Pular para o conteúdo", nil), Name("pt-BR", "Próximo", nil),
            Name("nl", "Overslaan", nil), Name("nl", "Volgende", nil), Name("nl", "Intro overslaan? Lees verder", nil),
            Name("ru", "Пропустить", nil), Name("ru", "Пропустить рекламу и подписаться", nil),
            Name("ru", "Следующее", nil),
            Name("ja", "スキップ", nil), Name("ja", "次へ", nil), Name("ja", "イントロをスキップする方法", nil),
            Name("ko", "건너뛰기", nil), Name("ko", "다음", nil), Name("ko", "광고 건너뛰기 방법", nil),
            Name("zh-Hans", "跳过", nil), Name("zh-Hans", "下一个", nil), Name("zh-Hans", "跳过广告的方法", nil),
        ])
    func notNames(name: Name) {
        #expect(PageControl.kind(named: name.text) == nil)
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

    /// A film site embeds its player from another site, and its Skip Intro and Next Episode live
    /// in that frame (C23, 2026-12-18). The frame counts when it holds the page's player; an ad's
    /// frame from another site, with or without a video of its own, still does not.
    @Test("Another site's frame is asked only when it holds the player, and then never for Skip Ad")
    func playerFrame() throws {
        let player = CGSize(width: 960, height: 540)
        func access(_ host: String, _ page: String?, _ holds: Bool, _ size: CGSize = player) -> PageControl.FrameAccess
        {
            PageControl.access(frameHost: host, pageHost: page, holdsPlayer: holds, frameSize: size)
        }
        #expect(access("player.example", "films.example", true) == .player)
        #expect(access("ads.example", "films.example", false) == .none)
        // An ad's creative that fills its own 300 by 250 frame with its video.
        #expect(access("ads.example", "films.example", true, CGSize(width: 300, height: 250)) == .none)
        #expect(access("cdn.films.example", "films.example", false, .zero) == .all)
        #expect(access("player.example", nil, true) == .none)
        let json = """
            {"vw": 960, "sx": 0, "sy": 0, "player": true, "items": [
              {"n": "Skip Ad", "x": 100, "y": 100, "h": ""},
              {"n": "Next Episode", "x": 300, "y": 500, "h": "https://ads.example/click"},
              {"n": "Sonraki Bölüm", "x": 400, "y": 500, "h": "https://player.example/watch/2"},
              {"n": "Skip Intro", "x": 800, "y": 500, "h": ""}
            ]}
            """
        let scan = try #require(PageControlScan(json: json))
        #expect(scan.holdsPlayer)
        let box = CGRect(x: 0, y: 0, width: 960, height: 540)
        let controls = scan.controls(
            pageHost: "films.example", box: box, mainScroll: .zero, playerFrameHost: "player.example")
        #expect(controls.map(\.kind) == [.nextEpisode, .skipIntro])
        #expect(controls.first?.point == CGPoint(x: 400, y: 500))
        #expect(PageControlScan(json: #"{"vw": 960, "items": []}"#)?.holdsPlayer == false)
    }

    /// A frame checks "on screen" in its own viewport only. A player frame running below the main
    /// viewport reported a Skip Intro there, and the press clicked nothing (2026-12-18): the main
    /// frame keeps the controls in its own viewport, scrolled or not.
    @Test("A frame's control below the main viewport is not offered")
    func belowTheViewport() throws {
        let top = try #require(PageControlScan(json: #"{"vw": 1100, "vh": 620, "sx": 0, "sy": 300, "items": []}"#))
        #expect(top.shows(PageControl(kind: .skipIntro, point: CGPoint(x: 900, y: 880))))
        #expect(!top.shows(PageControl(kind: .skipIntro, point: CGPoint(x: 900, y: 1016))))
        #expect(!top.shows(PageControl(kind: .skipIntro, point: CGPoint(x: 900, y: 250))))
        #expect(!top.shows(PageControl(kind: .skipIntro, point: CGPoint(x: 1200, y: 400))))
        let unknown = try #require(PageControlScan(json: #"{"vw": 1100, "items": []}"#))
        #expect(unknown.shows(PageControl(kind: .skipIntro, point: CGPoint(x: 900, y: 5000))))
    }
}
