//
//  PlaybackHardening.swift
//  BrowserUITests
//
//  Playback ideas from the comparison with other TV browsers (docs/research/2026-11-08-comparison.md,
//  C13, C16, C17, C25, C27, and the subtitle and visibility checks): the page's video coming back
//  after the native player closes, the native player's headers on a redirect, invisible layers that
//  catch clicks, subtitles a page made in script, the subtitle delay, and the blocked page's screen. Each test reads what the page or the server saw
//  from the test server (`/test-state`), because nothing of the page shows while the player covers
//  it.
//
//  Needs the test server: `/usr/bin/python3 scripts/test-server.py --port 8200`
//  (TEST_RUNNER_WB_SERVER overrides the address). Simulator only, like PlayerAndSignIn.
//

import BrowserRemote
import XCTest

nonisolated final class PlaybackHardening: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Hand-back (C16)

    /// A player that tears its paused stream down when the page goes hidden (it does under the
    /// native player) and sets the source again while its host refuses it left a black box with a
    /// load error after the player closed: the browser moved the time of a video with nothing
    /// loaded. The hand-back ladder loads it again and shows it at the player's position.
    @MainActor
    func testBrokenVideoComesBackAfterTheNativePlayer() throws {
        resetState()
        let app = launch(page: "/reattach?kind=reset")
        XCTAssertNotNil(waitForReport("reattach") { $0["paused"] == "false" }, "the page's video does not play")
        openNativePlayer(app)
        // Hidden under the player, the page sets its video's source again, and the load fails.
        let broken = waitForReport("reattach", timeout: 10) { $0["resets"] == "1" && $0["err"] != "0" }
        XCTAssertNotNil(broken, "the test page's video did not break under the player")
        // The host answers again 4 s after it refused.
        Thread.sleep(forTimeInterval: 5)
        pressMenu(app, until: [Self.surface])
        let back = waitForReport("reattach", timeout: 15) { Int($0["ready"] ?? "") ?? 0 >= 2 && $0["err"] == "0" }
        let report = try XCTUnwrap(back, "the page's video did not come back: \(state()?["reattach"] ?? "nothing")")
        XCTAssertGreaterThan(Double(report["t"] ?? "") ?? 0, 3, "the video is not at the player's position")
        XCTAssertEqual(report["paused"], "true", "a video handed back stays paused, as before")
    }

    /// A live stream is useless paused at the moment the player opened: after the player closes,
    /// the page's video plays again at the live edge.
    @MainActor
    func testLiveStreamPlaysAgainAfterTheNativePlayer() throws {
        resetState()
        let app = launch(page: "/reattach?kind=live")
        XCTAssertNotNil(
            waitForReport("reattach", timeout: 20) { $0["paused"] == "false" && $0["live"] == "true" },
            "the live stream does not play in the page")
        openNativePlayer(app)
        Thread.sleep(forTimeInterval: 8)
        let under = try XCTUnwrap(report("reattach"), "the page stopped reporting")
        XCTAssertEqual(under["paused"], "true", "the page's live video plays under the native player")
        pressMenu(app, until: [Self.surface])
        let back = waitForReport("reattach", timeout: 15) { $0["paused"] == "false" }
        XCTAssertNotNil(back, "the live stream stayed paused: \(state()?["reattach"] ?? "nothing")")
    }

    /// Play Video reaches a video in a same-origin frame, and the hand-back reaches it there: after
    /// Menu, the framed video is paused at the player's time. The main frame's video bridge finds the
    /// frame's videos through the frame's own bridge (`child.__wbVideo`), which lives in the
    /// browser's world, not the page's, since docs/bugs/2026-11-21-video-bridge-names-identify-browser.md.
    @MainActor
    func testPlayVideoReachesAVideoInASameOriginFrame() throws {
        resetState()
        let app = launch(page: "/frame-video?report=1")
        XCTAssertNotNil(waitForReport("frame-video") { $0["paused"] == "true" }, "the framed video does not report")
        openNativePlayer(app)
        Thread.sleep(forTimeInterval: 4)
        pressMenu(app, until: [Self.surface])
        let back = waitForReport("frame-video", timeout: 15) { (Double($0["t"] ?? "") ?? 0) >= 3 }
        let report = try XCTUnwrap(
            back, "the framed video is not at the player's time: \(state()?["frame-video"] ?? "nothing")")
        XCTAssertEqual(report["paused"], "true", "a video handed back stays paused, as before")
    }

    // MARK: When You Start a Video

    /// On a site set to Open the Native Player (owner, 2026-11-15: film sites), a player that
    /// gets its film's address only from the click: the page gets the click, and the film opens
    /// in the native player once it starts. Closing the player leaves the page's film paused at
    /// the player's time, and the film does not open again by itself: the click that opened it is
    /// used up, so the page's own start after the hand-back stays in the page.
    @MainActor
    func testStartedVideoOpensTheNativePlayerOnItsSite() throws {
        resetState()
        let app = launch(page: playNativePage(kind: "lazy"), arguments: siteChoosesNativePlayer())
        let pressed = Date()
        XCUIRemote.shared.press(.select)
        expectFocus(app, notOn: Self.surface, "the native player for the film the click started", timeout: 10)
        print(
            "WB-MEASURE Select to the native player, waiting for the start: \(Int(Date().timeIntervalSince(pressed) * 1000)) ms"
        )
        let under = try XCTUnwrap(
            waitForReport("play-native") { $0["paused"] == "true" && $0["plays"] == "1" },
            "the page's film plays on under the native player: \(state()?["play-native"] ?? "nothing")")
        XCTAssertEqual(under["clicks"], "1", "a film with no address yet needs the page's click")
        try expectHandBack(app)
    }

    /// The film has its address before the click: Select on it opens the native player at once,
    /// without waiting for the page to start it, and the page gets no click (it would play its
    /// own copy under the player). The time from Select to the player goes to the test log.
    @MainActor
    func testReadyVideoOpensAtOnceOnSelect() throws {
        resetState()
        let app = launch(page: playNativePage(), arguments: siteChoosesNativePlayer())
        XCTAssertNotNil(waitForReport("play-native") { $0["clicks"] == "0" }, "the page does not report")
        let pressed = Date()
        XCUIRemote.shared.press(.select)
        expectFocus(app, notOn: Self.surface, "the native player at once for the ready film", timeout: 10)
        print(
            "WB-MEASURE Select to the native player (focus left the page): \(Int(Date().timeIntervalSince(pressed) * 1000)) ms"
        )
        let under = try XCTUnwrap(
            waitForReport("play-native") { $0["paused"] == "true" }, "the page stopped reporting under the player")
        XCTAssertEqual(under["clicks"], "0", "the page got the click the native player took")
        XCTAssertEqual(under["plays"], "0", "the page played its own copy under the native player")
        try expectHandBack(app, plays: "0")
    }

    /// A pre-roll ad, named by its player (video.js's `vjs-ad-playing`), plays in the page after
    /// the click; the film that follows it in the same player, 6 s later and past the click's
    /// window, opens in the native player.
    @MainActor
    func testFilmAfterANamedPrerollOpensTheNativePlayer() throws {
        try filmAfterPreroll(named: true)
    }

    /// The same with an ad its player does not name: its 6-second length gives it away.
    @MainActor
    func testFilmAfterAnUnnamedPrerollOpensTheNativePlayer() throws {
        try filmAfterPreroll(named: false)
    }

    @MainActor
    private func filmAfterPreroll(named: Bool) throws {
        resetState()
        let page = playNativePage(kind: "preroll") + (named ? "" : "&named=0")
        let app = launch(page: page, arguments: siteChoosesNativePlayer())
        XCUIRemote.shared.press(.select)
        XCTAssertNotNil(
            waitForReport("play-native") { $0["which"] == "ad" && $0["paused"] == "false" },
            "the ad did not play in the page: \(state()?["play-native"] ?? "nothing")")
        expectFocus(app, on: Self.surface, "the page while the ad plays: the ad never opens the native player")
        let adStarted = Date()
        expectFocus(app, notOn: Self.surface, "the native player for the film after the ad", timeout: 15)
        print(
            "WB-MEASURE Ad start seen to the native player for the film: \(Int(Date().timeIntervalSince(adStarted) * 1000)) ms"
        )
        let under = try XCTUnwrap(
            waitForReport("play-native") { $0["paused"] == "true" }, "the page stopped reporting under the player")
        XCTAssertEqual(under["which"], "film", "the native player opened before the film started")
        Thread.sleep(forTimeInterval: 2)
        pressMenu(app, until: [Self.surface])
    }

    /// After the player closes: the page's film is paused at the player's time (the player ran
    /// about four seconds), and nothing opens the player again past the click's window (5 s).
    @MainActor
    private func expectHandBack(_ app: XCUIApplication, plays: String = "1") throws {
        Thread.sleep(forTimeInterval: 4)
        pressMenu(app, until: [Self.surface])
        let back = try XCTUnwrap(
            waitForReport("play-native") { (Double($0["t"] ?? "") ?? 0) >= 3 },
            "the page's film is not at the player's time: \(state()?["play-native"] ?? "nothing")")
        XCTAssertEqual(back["paused"], "true", "a film handed back stays paused, as Play Video leaves it")
        Thread.sleep(forTimeInterval: 6)
        expectFocus(app, on: Self.surface, "the page, without the native player opening again")
        let later = try XCTUnwrap(report("play-native"), "the page stopped reporting")
        XCTAssertEqual(later["paused"], "true", "the film started again after the hand-back")
        XCTAssertEqual(later["plays"], plays, "the film started again after the hand-back")
    }

    /// Play in the Page, the default: the same click plays the film in the page, and focus stays
    /// on the page.
    @MainActor
    func testStartedVideoPlaysInThePageByDefault() throws {
        resetState()
        let app = launch(page: playNativePage())
        XCUIRemote.shared.press(.select)
        XCTAssertNotNil(
            waitForReport("play-native") { $0["paused"] == "false" && (Double($0["t"] ?? "") ?? 0) >= 1 },
            "the film did not play in the page: \(state()?["play-native"] ?? "nothing")")
        expectFocus(app, on: Self.surface, "the page playing its film, with no native player")
    }

    /// A muted looping preview never opens the native player, with Open the Native Player as
    /// Settings' default: not as it starts by itself at load, and not when a click restarts it.
    @MainActor
    func testMutedPreviewNeverOpensTheNativePlayer() throws {
        resetState()
        let app = launch(page: playNativePage(kind: "preview"), arguments: ["-settings.videoStart", "native"])
        XCTAssertNotNil(
            waitForReport("play-native") { $0["paused"] == "false" }, "the preview does not play by itself")
        XCUIRemote.shared.press(.select)
        XCTAssertNotNil(
            waitForReport("play-native") { $0["paused"] == "false" && (Int($0["plays"] ?? "") ?? 0) >= 2 },
            "the click did not restart the preview: \(state()?["play-native"] ?? "nothing")")
        Thread.sleep(forTimeInterval: 2)
        expectFocus(app, on: Self.surface, "the page with its preview, with no native player")
    }

    /// Smart focus: Select on the ring (the film's Play button or the player) opens the ready film
    /// at once, so on such a site the film goes ring, Select, native player, and the page gets no
    /// click.
    @MainActor
    func testSelectOnThePlayerInSmartFocusOpensTheNativePlayer() throws {
        resetState()
        let app = launch(
            page: playNativePage(), arguments: siteChoosesNativePlayer() + ["-settings.pointerMode", "smartFocus"])
        let ring = app.descendants(matching: .any)["browser.linkRing"]
        XCTAssertTrue(ring.waitForExistence(timeout: 5), "the page opened without smart focus's highlight")
        let pressed = Date()
        XCUIRemote.shared.press(.select)
        expectFocus(app, notOn: Self.surface, "the native player for the film Select started", timeout: 10)
        print("WB-MEASURE Smart focus Select to the native player: \(Int(Date().timeIntervalSince(pressed) * 1000)) ms")
        let under = try XCTUnwrap(
            waitForReport("play-native") { $0["paused"] == "true" }, "the page stopped reporting under the player")
        XCTAssertEqual(under["clicks"], "0", "the page got the Select the native player took")
        Thread.sleep(forTimeInterval: 1)
        pressMenu(app, until: [Self.surface])
    }

    // MARK: A video without a source until its play button

    /// JW Player draws its play icon inside an icon container, and only the icon listens. Play
    /// Video clicked the container, so the film site's player never started, its video had no
    /// address and Play Video said there was no source
    /// (docs/bugs/2026-12-18-play-video-clicks-the-icon-container.md). It now clicks the inner
    /// icon, and the native player opens on the video the click gave a source.
    @MainActor
    func testPlayVideoClicksThePlayIconInsideItsContainer() throws {
        resetState()
        let app = launch(page: "/lazy-video?kind=nested")
        openNativePlayer(app)
        XCTAssertNotNil(
            waitForReport("lazy-video") { $0["clicked"] == "inner" },
            "Play Video did not click the icon inside its container: \(state()?["lazy-video"] ?? "nothing")")
        Thread.sleep(forTimeInterval: 1)
        pressMenu(app, until: [Self.surface])
    }

    // MARK: Videos in shadow roots

    // A player built as a web component keeps its video in its shadow root, where the document's
    // `querySelectorAll` does not look and its media events (not composed) do not reach: on the
    // Internet Archive, Play Video found no video and a started film never opened
    // (docs/bugs/2026-12-06-play-video-misses-internet-archive-player.md). `/shadow-video` holds
    // the film in an open root, a closed one, a component nested in another, a frame, and one the
    // click makes. Each test reads the film's state from the server, since the player covers it.

    /// Play Video reaches a film in an open shadow root, and the hand-back finds it there again.
    @MainActor
    func testPlayVideoReachesAVideoInAnOpenShadowRoot() throws {
        try playVideoReachesTheShadowFilm(kind: "open")
    }

    /// The video bridge's world reads closed shadow roots on tvOS 27, so a closed root is no hiding
    /// place either.
    @MainActor
    func testPlayVideoReachesAVideoInAClosedShadowRoot() throws {
        try playVideoReachesTheShadowFilm(kind: "closed")
    }

    /// A film whose component sits in another component's shadow root (a Lit app's player).
    @MainActor
    func testPlayVideoReachesAVideoInANestedWebComponent() throws {
        try playVideoReachesTheShadowFilm(kind: "nested")
    }

    /// A film in a component in a same-origin frame: the frame's bridge walks its own shadow roots.
    @MainActor
    func testPlayVideoReachesAShadowRootVideoInASameOriginFrame() throws {
        try playVideoReachesTheShadowFilm(kind: "frame")
    }

    /// On a site set to Open the Native Player, a film in an open shadow root that the click starts
    /// opens in the native player: its `play` never reaches the document, so the shadow root
    /// itself is listened to.
    @MainActor
    func testStartInAnOpenShadowRootOpensTheNativePlayer() throws {
        try startOpensTheShadowFilm(kind: "open")
    }

    @MainActor
    func testStartInAClosedShadowRootOpensTheNativePlayer() throws {
        try startOpensTheShadowFilm(kind: "closed")
    }

    @MainActor
    func testStartInANestedWebComponentOpensTheNativePlayer() throws {
        try startOpensTheShadowFilm(kind: "nested")
    }

    @MainActor
    func testStartInAShadowRootInASameOriginFrameOpensTheNativePlayer() throws {
        try startOpensTheShadowFilm(kind: "frame")
    }

    /// A player that builds its component only when clicked: the shadow root did not exist at load,
    /// so only the look after the click finds it before the film starts.
    @MainActor
    func testStartInAPlayerBuiltOnTheClickOpensTheNativePlayer() throws {
        try startOpensTheShadowFilm(kind: "late", lazy: false)
    }

    /// A film from a slow host: its `play` comes at the click, before it knows its length, and its
    /// `playing` about 7 s later, past the click's 5 s window. On the Internet Archive in the
    /// simulator the film the viewer started stayed in the page so; its awaited `playing` now opens
    /// it (`AwaitedStart`).
    @MainActor
    func testSlowFilmStartedInAShadowRootOpensTheNativePlayer() throws {
        try startOpensTheShadowFilm(kind: "open", extra: "&slow=7", timeout: 25)
    }

    @MainActor
    private func playVideoReachesTheShadowFilm(kind: String) throws {
        resetState()
        let app = launch(page: "/shadow-video?kind=\(kind)&run=\(UUID().uuidString.prefix(8))")
        XCTAssertNotNil(
            waitForReport("shadow-video") { $0["paused"] == "true" && $0["kind"] == kind },
            "the film in the web component does not report")
        openNativePlayer(app)
        let under = try XCTUnwrap(
            waitForReport("shadow-video") { $0["paused"] == "true" }, "the page stopped reporting under the player")
        XCTAssertEqual(under["plays"], "0", "the page played its own copy under the native player")
        Thread.sleep(forTimeInterval: 4)
        pressMenu(app, until: [Self.surface])
        let back = try XCTUnwrap(
            waitForReport("shadow-video", timeout: 15) { (Double($0["t"] ?? "") ?? 0) >= 3 },
            "the film in the shadow root is not at the player's time: \(state()?["shadow-video"] ?? "nothing")")
        XCTAssertEqual(back["paused"], "true", "a video handed back stays paused, as before")
    }

    @MainActor
    private func startOpensTheShadowFilm(
        kind: String, lazy: Bool = true, extra: String = "", timeout: TimeInterval = 10
    ) throws {
        resetState()
        let page = "/shadow-video?kind=\(kind)\(lazy ? "&lazy=1" : "")\(extra)&run=\(UUID().uuidString.prefix(8))"
        let app = launch(page: page, arguments: siteChoosesNativePlayer())
        XCUIRemote.shared.press(.select)
        expectFocus(app, notOn: Self.surface, "the native player for the film the click started", timeout: timeout)
        let under = try XCTUnwrap(
            waitForReport("shadow-video") { $0["paused"] == "true" && $0["plays"] == "1" },
            "the page's film plays on under the native player: \(state()?["shadow-video"] ?? "nothing")")
        XCTAssertEqual(under["clicks"], "1", "a film with no address yet needs the page's click")
        XCTAssertEqual(under["kind"], kind)
        Thread.sleep(forTimeInterval: 2)
        pressMenu(app, until: [Self.surface])
    }

    /// `/play-native` at an address no earlier run saved a resume position for.
    private func playNativePage(kind: String = "film") -> String {
        "/play-native?kind=\(kind)&run=\(UUID().uuidString.prefix(8))"
    }

    /// The test server's site set to Open the Native Player in Website Settings, Settings left at
    /// Play in the Page: the stored list, as a launch argument (`<hex>` is plist data).
    private func siteChoosesNativePlayer() -> [String] {
        let site = URL(string: server)?.host() ?? "127.0.0.1"
        let json = #"{"entries":[{"n":"native","s":"\#(site)"}]}"#
        return ["-settings.sitePreferences", "<" + json.utf8.map { String(format: "%02x", $0) }.joined() + ">"]
    }

    // MARK: Redirects (C17)

    /// A redirect to another host: the native player's requests there carry no Referer and no
    /// Origin. Some media hosts behind a redirector refuse any request that carries either.
    @MainActor
    func testRedirectToAnotherHostDropsTheReferer() throws {
        let app = launch(page: "/redirect-video?to=other")
        resetState()
        openNativePlayer(app)
        let requests = try waitForMedia { $0.contains { ($0["path"] ?? "").hasPrefix("/redirected/") } }
        pressMenu(app, until: [Self.surface])
        let first = try XCTUnwrap(requests.first { $0["path"] == "/redirect-media/test.mp4" }, "\(requests)")
        XCTAssertEqual(first["referer"], server + "/redirect-video?to=other", "the first request lost the page")
        let moved = requests.filter { ($0["path"] ?? "").hasPrefix("/redirected/") }
        XCTAssertFalse(moved.isEmpty)
        for request in moved {
            XCTAssertNotEqual(request["host"], URL(string: server)?.host.map { "\($0):\(port)" })
            XCTAssertEqual(request["referer"], "", "a Referer went to the other host: \(request)")
        }
        for request in requests { XCTAssertEqual(request["origin"], "", "an Origin was sent: \(request)") }
    }

    /// A redirect within the host keeps the Referer, as before: hotlink protection on the same host
    /// still sees the page.
    @MainActor
    func testRedirectWithinTheHostKeepsTheReferer() throws {
        let app = launch(page: "/redirect-video?to=same&kind=hls")
        resetState()
        openNativePlayer(app)
        let requests = try waitForMedia { $0.contains { ($0["path"] ?? "").hasSuffix(".ts") } }
        pressMenu(app, until: [Self.surface])
        let moved = requests.filter { ($0["path"] ?? "").hasPrefix("/redirected/") }
        XCTAssertFalse(moved.isEmpty)
        for request in moved {
            XCTAssertEqual(request["referer"], server + "/redirect-video?to=same&kind=hls", "\(request)")
        }
        for request in requests { XCTAssertEqual(request["origin"], "", "an Origin was sent: \(request)") }
    }

    // MARK: Addresses inside a playlist

    /// A page's playlist decides which addresses the native player loads after the first one. One
    /// whose variant and subtitle playlists are `file:` addresses must not make the player read
    /// local files (docs/bugs/2026-12-04-playlist-file-addresses.md). The server marks the
    /// addresses listed inside those files, so a request carrying the mark means the player read
    /// the file. The browser loads the playlists itself and refuses any address but http(s).
    @MainActor
    func testPlaylistFileAddressesAreNotRead() throws {
        let app = launch(page: "/playlist-schemes", arguments: Self.englishStreamSubtitles)
        resetState()
        openNativePlayer(app)
        _ = try waitForMedia { $0.contains { $0["path"] == "/schemes/master.m3u8?kind=files" } }
        // The player asks for the variant and the subtitles within a second or two of the master.
        let seen = mediaAfter(seconds: 8) { $0.contains { ($0["path"] ?? "").contains("via=file-") } }
        let read = seen.filter { ($0["path"] ?? "").contains("via=file-") }
        XCTAssertTrue(read.isEmpty, "the native player read a file: playlist: \(seen)")
    }

    /// The same with only the subtitle playlist a `file:` address, its variant on the server: the
    /// video plays and the file is still not read, with English subtitles chosen.
    @MainActor
    func testFileSubtitlePlaylistIsNotRead() throws {
        let app = launch(page: "/playlist-schemes?kind=subtitles", arguments: Self.englishStreamSubtitles)
        resetState()
        openNativePlayer(app)
        _ = try waitForMedia { $0.contains { ($0["path"] ?? "").hasPrefix("/schemes/seg") } }
        let seen = mediaAfter(seconds: 8) { $0.contains { ($0["path"] ?? "").contains("via=file-") } }
        XCTAssertFalse(
            seen.contains { ($0["path"] ?? "").contains("via=file-subtitles") },
            "the native player read a file: subtitle playlist: \(seen)")
    }

    /// A playlist behind an address that names a file (`.mp4`) is read as a playlist too, and its
    /// `file:` addresses are refused all the same: the browser decides by what the server sends.
    @MainActor
    func testDisguisedPlaylistIsChecked() throws {
        let app = launch(page: "/playlist-schemes?kind=disguised")
        resetState()
        openNativePlayer(app)
        _ = try waitForMedia { $0.contains { $0["path"] == "/schemes/master.mp4" } }
        let seen = mediaAfter(seconds: 8) { $0.contains { ($0["path"] ?? "").contains("via=file-") } }
        XCTAssertFalse(
            seen.contains { ($0["path"] ?? "").contains("via=file-") }, "the player read a file: playlist: \(seen)")
    }

    /// A film site's stream whose playlists are all named `.txt` (the master with a token in its
    /// query, served with the HLS type), with two audio playlists and `.jpg`-named segments on
    /// another host, plays through the browser's loader. AVFoundation decides how to read the
    /// video's own address from its name before it asks the loader anything, so unless the browser
    /// tells it the address holds a playlist it reads the master as a file's bytes and fails
    /// (AVFoundationErrorDomain -11828) without asking for a variant
    /// (docs/bugs/2026-12-05-playlist-named-as-a-file.md).
    @MainActor
    func testPlaylistNamedAsATextFilePlays() throws {
        try expectNamedStreamPlays("txt")
    }

    /// The same stream with Check Video Streams off, the way back when a site breaks: AVFoundation
    /// loads it itself, told the type by the browser's first look (`PlaylistSniff`).
    @MainActor
    func testPlaylistNamedAsATextFilePlaysWithTheSettingOff() throws {
        try expectNamedStreamPlays("txt", arguments: ["-settings.checkVideoStreams", "NO"])
    }

    /// The class: a playlist under any name but `.m3u8` plays through the loader, whether it has no
    /// extension, a script's with a query, or a film's.
    @MainActor
    func testPlaylistUnderAnyNamePlays() throws {
        for name in ["none", "php", "mp4"] { try expectNamedStreamPlays(name) }
    }

    /// Plays `/playlist-schemes?kind=named-<name>`: both the picture's and the sound's segments are
    /// requested, and the time handed back to the page has moved on.
    @MainActor
    private func expectNamedStreamPlays(_ name: String, arguments: [String] = []) throws {
        let app = launch(page: "/playlist-schemes?kind=named-\(name)", arguments: arguments)
        resetState()
        openNativePlayer(app)
        let seen = try waitForMedia { requests in
            requests.contains { ($0["path"] ?? "").hasPrefix("/schemes/named/seg/v_") }
                && requests.contains { ($0["path"] ?? "").hasPrefix("/schemes/named/seg/a_") }
        }
        Thread.sleep(forTimeInterval: 4)
        pressMenu(app, until: [Self.surface])
        let back = waitForReport("playlist-schemes") { (Double($0["t"] ?? "") ?? 0) >= 2 }
        XCTAssertNotNil(back, "the \(name) stream did not play: \(state()?["playlist-schemes"] ?? "nothing"), \(seen)")
    }

    /// A key named by a `data:` address is refused, so the encrypted video does not play: the time
    /// the player hands back to the page stays at the start. A key, like everything a playlist
    /// names, must be an http(s) address. (AVFoundation stalls without the key rather than fail, so
    /// there is no alert to wait for.)
    @MainActor
    func testDataKeyIsRefused() throws {
        let app = launch(page: "/playlist-schemes?kind=data-key")
        resetState()
        openNativePlayer(app)
        _ = try waitForMedia { $0.contains { $0["path"] == "/schemes/key.m3u8" && $0["range"] == "" } }
        Thread.sleep(forTimeInterval: 8)
        pressMenu(app, until: [Self.surface])
        Thread.sleep(forTimeInterval: 2)
        let report = try XCTUnwrap(self.report("playlist-schemes"), "the page stopped reporting")
        XCTAssertLessThan(
            Double(report["t"] ?? "") ?? 0, 1,
            "the player played a video whose key is a data: address: \(state()?["media"] ?? "nothing")")
    }

    /// A variant address that answers 302 to a `file:` address is not followed.
    @MainActor
    func testRedirectToAFileIsNotFollowed() throws {
        let app = launch(page: "/playlist-schemes?kind=redirect-file")
        resetState()
        openNativePlayer(app)
        _ = try waitForMedia { $0.contains { ($0["path"] ?? "").hasPrefix("/schemes/hop.m3u8") } }
        let seen = mediaAfter(seconds: 8) { $0.contains { ($0["path"] ?? "").contains("via=file-") } }
        XCTAssertFalse(
            seen.contains { ($0["path"] ?? "").contains("via=file-redirect") },
            "the player followed a redirect to a file: \(seen)")
    }

    /// A stream's own subtitles still load: an http subtitle playlist is read through the browser
    /// (no AVFoundation session header on it) and its WebVTT file is fetched.
    @MainActor
    func testStreamSubtitlesLoadThroughTheBrowser() throws {
        let app = launch(page: "/playlist-schemes?kind=stream-subtitles", arguments: Self.englishStreamSubtitles)
        resetState()
        openNativePlayer(app)
        let seen = try waitForMedia { $0.contains { ($0["path"] ?? "").contains("via=http-subtitles") } }
        pressMenu(app, until: [Self.surface])
        let playlist = try XCTUnwrap(seen.first { $0["path"] == "/schemes/subtitles.m3u8" }, "\(seen)")
        XCTAssertEqual(playlist["session"], "", "AVFoundation loaded the subtitle playlist itself: \(playlist)")
    }

    /// A stream laid out as a DASH on-demand packager stores it, one fMP4 file per track whose
    /// segments are byte ranges (`#EXT-X-BYTERANGE`, `#EXT-X-MAP` with `BYTERANGE`), plays
    /// through the loader with every range intact. AVFoundation takes a segment from the loader
    /// only as a redirect; if the redirect lost the segment's range, AVFoundation would fetch the
    /// whole file for each segment, and a DASH-to-HLS converter could not name segments as ranges
    /// of one file (docs/research/2026-12-18-videos-the-native-player-cannot-take.md).
    @MainActor
    func testByteRangeSegmentsKeepTheirRangesThroughTheRedirect() throws {
        var maps: [String: String] = [:]
        var segments: [String: [String]] = [:]
        for (track, file) in [("v", "/schemes/br/v.mp4"), ("a", "/schemes/br/a.mp4")] {
            let url = try XCTUnwrap(URL(string: server + "/schemes/br/\(track).m3u8"))
            let playlist = try String(contentsOf: url, encoding: .utf8)
            maps[file] = Self.rangeHeader(playlist.firstMatch(of: /BYTERANGE="(\d+)@(\d+)"/)?.output)
            segments[file] = playlist.matches(of: /#EXT-X-BYTERANGE:(\d+)@(\d+)/).map { Self.rangeHeader($0.output) }
            XCTAssertGreaterThan(segments[file]?.count ?? 0, 1, "\(track).m3u8 has no byte-range segments: \(playlist)")
        }
        let app = launch(page: "/playlist-schemes?kind=byterange")
        resetState()
        openNativePlayer(app)
        // AVFoundation's own requests carry its session header; the loader's do not.
        let seen = try waitForMedia(timeout: 30) { requests in
            segments.allSatisfy { file, ranges in
                ranges.allSatisfy { range in
                    requests.contains { $0["path"] == file && $0["range"] == range && $0["session"] != "" }
                }
            }
        }
        Thread.sleep(forTimeInterval: 4)
        pressMenu(app, until: [Self.surface])
        for (file, map) in maps {
            XCTAssertTrue(
                seen.contains { $0["path"] == file && $0["range"] == map && $0["session"] == "" },
                "the loader did not fetch \(file)'s initialization range \(map): \(seen)")
        }
        let whole = seen.filter { request in
            let path = request["path"] ?? ""
            return path.hasPrefix("/schemes/br/") && path.hasSuffix(".mp4") && request["range"] == ""
        }
        XCTAssertEqual(whole, [], "a segment was fetched without its range")
        let back = waitForReport("playlist-schemes") { (Double($0["t"] ?? "") ?? 0) >= 2 }
        XCTAssertNotNil(back, "the byte-range stream did not play: \(state()?["playlist-schemes"] ?? "nothing")")
    }

    // MARK: DASH (docs/research/2026-12-18-videos-the-native-player-cannot-take.md)

    /// AVFoundation cannot read a DASH manifest, so the browser writes it as HLS. Each way a
    /// manifest names its segments plays, seeks and ends: 20 of the film's 30 seconds are skipped,
    /// so the player closing by itself well before 30 s says that the seek landed and the length is
    /// right.
    @MainActor
    func testDashFilmsPlaySeekAndEnd() throws {
        for kind in ["number", "time", "list", "base", "bare"] {
            let app = launch(page: "/dash?kind=\(kind)")
            let container = clearAppLog()
            resetState()
            openNativePlayer(app)
            let log = waitForAppLog(container, containing: "first picture after", timeout: 30)
            XCTAssertTrue(log.contains("first picture after"), "\(kind): no picture: \(log)")
            XCTAssertFalse(app.alerts.firstMatch.exists, "\(kind): Can't Play This Video")
            let started = Date()
            for _ in 0..<2 {
                XCUIRemote.shared.press(.right)
                Thread.sleep(forTimeInterval: 0.7)
            }
            FocusLook.wait(app, "\(kind): the browser after the film's end", timeout: 24) {
                $0 == Self.surface || $0.hasPrefix("toolbar.")
            }
            XCTAssertLessThan(Date().timeIntervalSince(started), 24, "\(kind): the seek did not land")
            let seen = try waitForMedia { !$0.isEmpty }
            let manifests = seen.filter { ($0["path"] ?? "").hasSuffix(".mpd") }
            XCTAssertFalse(manifests.isEmpty)
            XCTAssertTrue(
                manifests.allSatisfy { $0["session"] == "" },
                "\(kind): AVFoundation asked for the manifest: \(manifests)")
            XCTAssertTrue(
                seen.contains { ($0["path"] ?? "").contains("/dash/v") && $0["session"] != "" },
                "\(kind): the picture's segments did not come from AVFoundation: \(seen)")
            app.terminate()
        }
    }

    /// A film that has ended plays again from its start, as an MP4 does. The page's own video cannot
    /// open a manifest and so has no length: the film's last second, handed back to it, did not read
    /// as an end, and Play Video opened the player there, which closed at once
    /// (docs/bugs/2026-12-23-dash-film-ends-at-once-when-played-again.md).
    @MainActor
    func testADashFilmPlaysAgainAfterItsEnd() {
        for via in ["video", "source"] {
            let app = launch(page: "/dash?kind=number&via=\(via)")
            let container = clearAppLog()
            openNativePlayer(app)
            let first = waitForAppLog(container, containing: "first picture after", timeout: 30)
            XCTAssertTrue(first.contains("first picture after"), "\(via): no picture")
            for _ in 0..<2 {
                XCUIRemote.shared.press(.right)
                Thread.sleep(forTimeInterval: 0.7)
            }
            XCTAssertTrue(
                waitForAppLog(container, containing: "playedToEnd", timeout: 30).contains("playedToEnd"),
                "\(via): the film did not end")
            FocusLook.wait(app, "\(via): the browser after the film's end", timeout: 10) {
                $0 == Self.surface || $0.hasPrefix("toolbar.")
            }
            // Before the page's video is loaded again (1.5 s) and after its last try (12 s).
            for wait in [0.0, 13] {
                Thread.sleep(forTimeInterval: wait)
                let again = clearAppLog()
                openNativePlayer(app)
                XCTAssertTrue(
                    waitForAppLog(again, containing: "first picture after", timeout: 30)
                        .contains("first picture after"), "\(via): no picture the second time")
                Thread.sleep(forTimeInterval: 6)
                XCTAssertFalse(appLog(again).contains("playedToEnd"), "\(via): the film ended at once")
                pressMenu(app, until: [Self.surface])
                if wait == 0 {
                    // Left in the middle, it goes on there; the next round plays it to its end again.
                    openNativePlayer(app)
                    for _ in 0..<2 {
                        XCUIRemote.shared.press(.right)
                        Thread.sleep(forTimeInterval: 0.7)
                    }
                    XCTAssertTrue(
                        waitForAppLog(again, containing: "playedToEnd", timeout: 30).contains("playedToEnd"),
                        "\(via): the film did not end the second time")
                    FocusLook.wait(app, "\(via): the browser after the second end", timeout: 10) {
                        $0 == Self.surface || $0.hasPrefix("toolbar.")
                    }
                }
            }
            app.terminate()
        }
    }

    /// WebKit crosses out the play sign of a video whose address is a DASH manifest, and nothing said
    /// that Play Video plays it: Select on it opens the native player
    /// (docs/bugs/2026-12-24-select-on-a-dash-video-does-nothing.md). A second press meanwhile opens
    /// nothing twice, and Select plays it again after the player closed.
    @MainActor
    func testSelectOnADashVideoThePageCannotPlay() {
        for via in ["video", "source"] {
            let app = launch(page: "/dash?via=\(via)", arguments: ["-settings.pointerMode", "smartFocus"])
            for round in 1...2 {
                let container = clearAppLog()
                XCUIRemote.shared.press(.select)
                Thread.sleep(forTimeInterval: 0.6)
                XCUIRemote.shared.press(.select)
                let log = waitForAppLog(container, containing: "first picture after", timeout: 30)
                XCTAssertTrue(log.contains("first picture after"), "\(via), \(round): Select played nothing")
                XCTAssertEqual(
                    log.components(separatedBy: "Native player asked").count, 2, "\(via), \(round): asked twice")
                pressMenu(app, until: [Self.surface])
            }
            app.terminate()
        }
    }

    /// A page that plays DASH itself has the same video until its script answers the click: it gets the
    /// click and keeps the video.
    @MainActor
    func testSelectLeavesAPagesOwnDashPlayerAlone() {
        resetState()
        let app = launch(page: "/dash?via=own", arguments: ["-settings.pointerMode", "smartFocus"])
        let container = clearAppLog()
        XCUIRemote.shared.press(.select)
        XCTAssertNotNil(
            waitForReport("dash") { $0["src"] == "blob:" && (Double($0["t"] ?? "") ?? 0) > 3 },
            "the page's own player did not play: \(state()?["dash"] ?? "nothing")")
        XCTAssertFalse(appLog(container).contains("Native player asked"), "the native player opened over the page's")
        app.terminate()
    }

    /// Select on a video with the system's controls plays and pauses it, also when the video runs past
    /// the screen's foot. The play button is in the video's middle, and Select went to the middle of the
    /// part on screen: it only hid the controls, and a paused video stayed paused
    /// (docs/bugs/2026-12-24-select-misses-a-videos-play-button.md). Page 59's video starts by itself
    /// and reports its state.
    @MainActor
    func testSelectPausesAndPlaysAVideoThatRunsPastTheScreen() {
        let app = launch(page: "/sponsorblock-page?v=none", arguments: ["-settings.pointerMode", "smartFocus"])
        let page = "sponsorblock-page"
        XCTAssertNotNil(waitForReport(page) { (Double($0["t"] ?? "") ?? 0) > 1 }, "the video did not start")
        let ring = app.descendants(matching: .any)["browser.linkRing"].firstMatch
        XCTAssertTrue(ring.waitForExistence(timeout: 5), "the highlight is not on the video")
        XCTAssertGreaterThan(ring.frame.maxY, 1080, "the whole video is on screen, so this proves nothing")
        // The first press on a playing video may only bring its controls up.
        for _ in 0..<3 where report(page)?["paused"] != "1" {
            XCUIRemote.shared.press(.select)
            Thread.sleep(forTimeInterval: 1.5)
        }
        XCTAssertEqual(report(page)?["paused"], "1", "Select never paused the video")
        XCUIRemote.shared.press(.select)
        XCTAssertNotNil(waitForReport(page, timeout: 4) { $0["paused"] == "0" }, "Select did not play it again")
    }

    /// A DASH film opened by its own address: WebKit draws the manifest as a run of file names, so the
    /// toolbar offers Play Video, as over the page it gives an HLS address
    /// (docs/bugs/2026-12-24-typed-dash-address-shows-file-names.md).
    @MainActor
    func testADashAddressOpenedByItselfOffersPlayVideo() throws {
        let app = launch(page: "/schemes/dash/number.mpd")
        let container = clearAppLog()
        openNativePlayer(app)
        let log = waitForAppLog(container, containing: "first picture after", timeout: 30)
        XCTAssertTrue(log.contains("first picture after"), "no picture: \(log)")
        pressMenu(app, until: [Self.surface])
    }

    /// A stream a phone sends has nothing to do with the page on screen, so it plays under its own
    /// name, not the page's (docs/bugs/2026-12-24-sent-stream-named-after-the-page.md).
    @MainActor
    func testAStreamFromThePhoneGoesByItsOwnName() async throws {
        let pairing = RemotePairing.generate()
        let app = launch(
            page: "/dash?via=none",
            arguments: ["-WBPhoneRemoteSecret", Base64URL.encode(pairing.secret)] + PhoneClient.portArguments)
        let phone = try await connectedPhone(pairing)
        await phone.send(["t": "media", "op": "play", "url": server + "/schemes/dash/number.mpd"])
        var media: [String: Any]?
        for _ in 0..<40 where media?["native"] as? Bool != true {
            media = await phone.next("state", timeout: 15)?["media"] as? [String: Any]
        }
        XCTAssertEqual(media?["native"] as? Bool, true, "the stream did not open")
        XCTAssertEqual(media?["title"] as? String, "number.mpd", "the stream took the page's title")
        phone.close()
        pressMenu(app, until: [Self.surface])
    }

    /// A sent address the server refuses ends in the alert. The player used to ask the page on screen
    /// for a fresh one, as for a video of that page: the page loaded again and its own film played under
    /// the sent name (docs/bugs/2027-01-02-dead-sent-address-plays-the-pages-film.md).
    @MainActor
    func testADeadAddressFromThePhoneDoesNotPlayThePagesFilm() async throws {
        let pairing = RemotePairing.generate()
        let app = launch(
            page: "/video",
            arguments: ["-WBPhoneRemoteSecret", Base64URL.encode(pairing.secret)] + PhoneClient.portArguments)
        let phone = try await connectedPhone(pairing)
        await phone.send(["t": "media", "op": "play", "url": server + "/evening-film.mp4"])
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 30), "no Can't Play This Video")
        phone.close()
        app.terminate()
    }

    @MainActor
    private func connectedPhone(_ pairing: RemotePairing) async throws -> PhoneClient {
        for _ in 0..<20 {
            if let phone = await PhoneClient.connect(pairing) { return phone }
            try await Task.sleep(for: .milliseconds(500))
        }
        return try XCTUnwrap(nil as PhoneClient?, "no phone could connect")
    }

    /// What the browser cannot convert stays with the site, with the reason on screen and no player
    /// that opens to fail.
    @MainActor
    func testDashTheBrowserCannotConvertSaysWhy() throws {
        for (kind, reason) in [
            ("live", "Apple TV can't play this live stream's format."),
            ("periods", "This video comes in several parts, which the player can't join."),
            ("protected", "This video is protected, so only the site's player can play it."),
        ] {
            let app = launch(page: "/dash?kind=\(kind)&via=source")
            ToolbarPath.raise(app)
            let offer = app.buttons["toolbar.pageOffer"].firstMatch
            XCTAssertTrue(offer.waitForExistence(timeout: 5), "\(kind): no Play Video in the toolbar")
            moveFocus(app, to: offer)
            XCUIRemote.shared.press(.select)
            let line = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", reason))
                .firstMatch
            XCTAssertTrue(line.waitForExistence(timeout: 8), "\(kind): the reason is not on screen")
            XCTAssertFalse(app.alerts.firstMatch.exists, "\(kind): a player opened to fail")
            app.terminate()
        }
    }

    /// TTML subtitles have no form in the player yet: the film plays and a line says they are
    /// missing, so the viewer does not look for them.
    @MainActor
    func testDashSubtitlesThatCannotShowAreTold() throws {
        let app = launch(page: "/dash?kind=ttml&via=fetch")
        openNativePlayer(app)
        let badge = app.staticTexts["player.skipBadge"]
        XCTAssertTrue(badge.waitForExistence(timeout: 20), "no line over the film")
        XCTAssertEqual(badge.label, "This video's subtitles are in a format Apple TV can't show.")
        pressMenu(app, until: [Self.surface])
    }

    /// That film ends like any other. The end waits for Undo Skip, and the line about the subtitles
    /// was taken for it: the last second played at 0.01 times the speed, a minute and a half of a
    /// still picture (docs/bugs/2026-12-23-film-stands-still-before-its-end.md).
    @MainActor
    func testAFilmWithSubtitlesThatCannotShowEnds() throws {
        let app = launch(page: "/dash?kind=ttml&via=fetch")
        let container = clearAppLog()
        openNativePlayer(app)
        let badge = app.staticTexts["player.skipBadge"]
        XCTAssertTrue(badge.waitForExistence(timeout: 20), "no line over the film")
        XCTAssertTrue(badge.waitForNonExistence(timeout: 12), "the line stayed")
        // From about 9 s to well before the 30 s end, which it then plays to.
        XCUIRemote.shared.press(.right)
        let log = waitForAppLog(container, containing: "playedToEnd", timeout: 25)
        XCTAssertTrue(log.contains("playedToEnd"), "the film did not end")
        XCTAssertFalse(log.contains("the end waits"), "the end waited, with no Undo Skip to wait for")
        FocusLook.wait(app, "the browser after the film's end", timeout: 10) {
            $0 == Self.surface || $0.hasPrefix("toolbar.")
        }
    }

    /// A manifest's `file:` and `data:` addresses reach AVFoundation no more than a playlist's do
    /// (docs/bugs/2026-12-04-playlist-file-addresses.md): the film fails, and the log says why.
    @MainActor
    func testDashFileAddressesAreRefused() throws {
        let app = launch(page: "/dash?kind=hostile")
        let container = clearAppLog()
        openNativePlayer(app)
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 45), "no Can't Play This Video")
        let log = appLog(container)
        XCTAssertTrue(log.contains("addresses the browser does not load (data, file)"), "nothing was refused")
        XCTAssertFalse(log.contains("playing without the browser's loader"), "the manifest was played unchecked")
        XCUIRemote.shared.press(.select)
    }

    /// Video Streams lists a DASH film beside the page's other video, with its length and size from
    /// the manifest.
    @MainActor
    func testVideoStreamsListsADashFilm() throws {
        let app = launch(page: "/dash?kind=long&via=fetch&film=1")
        openPageMenu(app)
        let offer = app.buttons["page.offer.chooseStream"].firstMatch
        XCTAssertTrue(offer.waitForExistence(timeout: 4), "the page menu does not offer Video Streams")
        moveFocus(app, to: offer)
        XCUIRemote.shared.press(.select)
        let film = streamRow(app, "1:35")
        XCTAssertTrue(film.waitForExistence(timeout: 8), "the DASH film is not listed: \(sheetRows(app))")
        XCTAssertTrue(film.label.contains("720p"), "its size is missing: \(film.label)")
        XCTAssertTrue(streamRow(app, "3:00").exists, "the page's other video is not listed: \(sheetRows(app))")
    }

    /// `bytes=<first>-<last>` for an HLS byte range's length and offset.
    private static func rangeHeader(_ match: (Substring, Substring, Substring)?) -> String {
        guard let match, let length = Int(match.1), let offset = Int(match.2) else { return "" }
        return "bytes=\(offset)-\(offset + length - 1)"
    }

    /// A live playlist grows: the player loads it again and again, each time through the browser,
    /// and moves on to newer segments.
    @MainActor
    func testLivePlaylistReloadsThroughTheBrowser() throws {
        let app = launch(page: "/playlist-schemes?kind=live")
        resetState()
        openNativePlayer(app)
        let seen = try waitForMedia(timeout: 40) { requests in
            requests.filter { $0["path"] == "/schemes/live/index.m3u8" }.count >= 4
        }
        pressMenu(app, until: [Self.surface])
        let playlists = seen.filter { $0["path"] == "/schemes/live/index.m3u8" }
        for request in playlists {
            XCTAssertEqual(request["session"], "", "AVFoundation loaded the live playlist itself: \(request)")
        }
        let segments = seen.compactMap {
            Int(
                ($0["path"] ?? "").replacingOccurrences(of: "/schemes/live/", with: "").replacingOccurrences(
                    of: ".ts", with: ""))
        }
        XCTAssertGreaterThan(Set(segments).count, 1, "the player stayed on one segment: \(seen)")
    }

    /// A progressive file through the browser's loader starts in its middle (the page's position):
    /// AVFoundation asks the loader for a byte range past the start, the loader fetches that range,
    /// and the time handed back is past the page's 90 s. Where that range starts is AVFoundation's
    /// choice and varies from run to run (245 KB to 1.6 MB of the 4.3 MB film, the same with the
    /// setting off), so only the hand-back says where playback started
    /// (docs/bugs/2026-12-05-progressive-middle-test-flake.md).
    @MainActor
    func testProgressiveVideoStartsInItsMiddle() throws {
        let app = launch(page: "/playlist-schemes?kind=mp4")
        XCTAssertNotNil(
            waitForReport("playlist-schemes") { (Double($0["t"] ?? "") ?? 0) >= 89 }, "the page did not move to 90 s")
        resetState()
        openNativePlayer(app)
        // Past the redirect probe's first byte and the loader's first kilobyte.
        let seen = try waitForMedia { requests in
            requests.contains { ($0["range"] ?? "").hasPrefix("bytes=") && Self.rangeStart($0["range"]) > 1024 }
        }
        Thread.sleep(forTimeInterval: 4)
        pressMenu(app, until: [Self.surface])
        // Played from the start it would hand back a few seconds; from the middle, past 92 s.
        let back = waitForReport("playlist-schemes") { (Double($0["t"] ?? "") ?? 0) >= 92 }
        XCTAssertNotNil(
            back, "the player did not play from the middle: \(state()?["playlist-schemes"] ?? "nothing"), \(seen)")
    }

    /// With Check Video Streams off the player loads as before, by itself: the switch is the way
    /// back if a site's video breaks, so it must really turn the loader off.
    @MainActor
    func testCheckVideoStreamsOffLeavesThePlaylistToAVFoundation() throws {
        let app = launch(
            page: "/playlist-schemes?kind=stream-subtitles", arguments: ["-settings.checkVideoStreams", "NO"])
        resetState()
        openNativePlayer(app)
        // The redirect probe asks for the first byte (a Range), with the setting on or off; the
        // player's own request for the master has no Range.
        let isMaster: ([String: String]) -> Bool = {
            $0["path"] == "/schemes/master.m3u8?kind=stream-subtitles" && $0["range"] == ""
        }
        let seen = try waitForMedia { $0.contains(where: isMaster) }
        pressMenu(app, until: [Self.surface])
        let master = try XCTUnwrap(seen.first(where: isMaster))
        XCTAssertNotEqual(master["session"], "", "the master did not come from AVFoundation: \(master)")
    }

    // MARK: Segments on several hosts

    /// A film site's stream spread its segments over hosts holding the same files, and one host
    /// answered 429 to everything: the native player stopped at the first such segment with
    /// `-1008`, and at a 404 with `-1100` (docs/bugs/2026-12-13-segment-mirror-rate-limited.md).
    /// `/mirrors` alternates the segments between the server's two names, the other name refusing.
    /// The film must play past the refused segment (seg001, 8.3 s to 16.7 s) with no alert.
    @MainActor
    func testSegmentOnARefusingHostPlaysFromAnother() throws {
        for refusal in ["429", "404"] { try expectMirrorsPlay("/mirrors?bad=\(refusal)", past: 18) }
    }

    /// A host that serves at first and refuses later (a rate limit reached midway): the player
    /// fails on its segment, then plays on from there with the stream's other host.
    @MainActor
    func testHostThatStartsRefusingMidwayPlaysOn() throws {
        try expectMirrorsPlay("/mirrors?bad=later", past: 26)
    }

    /// The seek the owner made: the player starts at 17 s, in the middle, where its first segment
    /// (seg003) is on the refusing host.
    @MainActor
    func testSeekIntoASegmentOnARefusingHostPlays() throws {
        try expectMirrorsPlay("/mirrors?bad=429&start=17", past: 26, waitForPage: 16.5)
    }

    /// With no other host, Can't Play This Video says what the server answered, rather than a
    /// bare "resource unavailable" under the video's host.
    @MainActor
    func testCantPlayThisVideoSaysWhatTheServerAnswered() throws {
        let app = launch(page: "/mirrors?bad=single")
        resetState()
        openNativePlayer(app)
        let ok = app.buttons["OK"].firstMatch
        XCTAssertTrue(ok.waitForExistence(timeout: 30), "no Can't Play This Video for a refused segment")
        let texts = app.alerts.firstMatch.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
        XCTAssertTrue(texts.contains("429"), "the alert does not say the server answered 429: \(texts)")
        moveFocus(app, to: ok)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(ok.waitForNonExistence(timeout: 10), "OK did not close Can't Play This Video")
    }

    /// A stream on one host has no other host to move to: when it says "later" (429 or 503) for a
    /// moment, with Retry-After, the player waits that long and plays on from where it stopped. The
    /// host refuses seg002 for two seconds from the native player's first request for it, so the
    /// first request fails and the one after the wait is served; both a start at 0 and a seek into
    /// the refused segment play on. The picture waits on the refused segment, from 16.7 s; run dry
    /// there, AVFoundation can go back to the start of the segment before it by itself and play
    /// those 8.3 s again (its log, 2026-12-23), so the time handed back may be that much less.
    @MainActor
    func testOneHostThatSaysLaterPlaysOnAfterItsWait() throws {
        for mode in ["429-once", "503-once"] {
            for start in [nil, 17.0] {
                let page = "/mirrors?bad=\(mode)" + (start.map { "&start=\(Int($0))" } ?? "")
                try expectMirrorsPlay(page, past: 26, replaying: 8.4, waitForPage: start.map { $0 - 0.5 })
                let media = state()?["media"] as? [[String: Any]] ?? []
                let asked = media.filter { ($0["path"] as? String ?? "").hasPrefix("/mirrors/seg/seg002.ts") }
                XCTAssertGreaterThanOrEqual(
                    asked.count, 2, "\(page): seg002 was not refused and asked again: \(asked)")
            }
        }
    }

    /// Five seeks in the native player, Right and Left in an order drawn from a fixed seed (set
    /// WB_SEEK_SEED to replay another), each followed by two seconds of playback: no seek may end
    /// in Can't Play This Video. Over a stream with a refusing segment host, and over a file whose
    /// server answers every range short.
    @MainActor
    func testSeekFuzzNeverEndsInAnAlert() throws {
        let seed = UInt64(ProcessInfo.processInfo.environment["WB_SEEK_SEED"] ?? "") ?? 20_261_213
        print("WB-SEEK-SEED \(seed)")
        for (page, report) in [("/mirrors?bad=429", "mirrors"), ("/hostile-range?mode=cap", "hostile-range")] {
            var generator = SeekGenerator(state: seed)
            let app = launch(page: page)
            resetState()
            openNativePlayer(app)
            Thread.sleep(forTimeInterval: 2)
            for step in 1...5 {
                // Forward twice as often as back, one or two skips of 10 s at a time.
                let forward = generator.below(3) != 0
                for _ in 0...generator.below(2) {
                    XCUIRemote.shared.press(forward ? .right : .left)
                    Thread.sleep(forTimeInterval: 0.4)
                }
                Thread.sleep(forTimeInterval: 2)
                XCTAssertFalse(
                    app.buttons["OK"].exists, "Can't Play This Video on \(page) after seek \(step), seed \(seed)")
                if app.buttons["OK"].exists { break }
            }
            pressMenu(app, until: [Self.surface])
            let back = waitForReport(report) { (Double($0["t"] ?? "") ?? 0) > 2 }
            XCTAssertNotNil(back, "\(page) handed back no time past 2 s after the seeks, seed \(seed)")
        }
    }

    // MARK: Recovery (docs/research/2026-12-13-player-error-recovery.md)

    /// A segment whose server sends its headers and then nothing: AVFoundation waits forever with
    /// no error, and the source B film froze so after a seek until the player was closed
    /// (docs/bugs/2026-12-05-film-source-stalls-after-seek.md). The stall watchdog finds the
    /// frozen clock and the ladder makes a new item at the position; the hung segment (16.7 s to
    /// 25 s) answers the new item, and the film plays on past it.
    @MainActor
    func testStallWithoutAnErrorPlaysOn() throws {
        let log = try expectFaultPlays("/faults?mode=hang", past: 20, within: 48)
        XCTAssertTrue(appLog(log).contains("Native player: stalled at"), "the watchdog did not find the stall")
    }

    /// The same stall on a page whose script moved its empty video to 1e300 s, which WebKit gives
    /// back: the film starts at its beginning, meets the stall and plays on past it. The player used
    /// to take the number and never met the stall, and a log line for a new item at that position
    /// stops the app
    /// (docs/bugs/2026-12-22-numbers-from-outside-stop-native-player.md).
    @MainActor
    func testAPositionNoVideoHasStartsAtTheBeginning() throws {
        let log = try expectFaultPlays("/faults?mode=hang&far=1", past: 20, within: 48)
        XCTAssertNotNil(
            waitForReport("faults") { (20...60).contains(Double($0["t"] ?? "") ?? 0) },
            "the film's own position did not come back: \(state()?["faults"] ?? "nothing")")
        XCTAssertTrue(appLog(log).contains("Native player: playing on from"), "no new item was made")
    }

    /// The network gone for 45 s, playlists and segments alike. AVFoundation alone gives up after
    /// about 30 s and never asks again (the research note's probe); the player finds the stall,
    /// sees the host silent, waits for it to answer and plays on from where it stopped.
    @MainActor
    func testPlaysOnAfterTheNetworkComesBack() throws {
        let log = try expectFaultPlays("/faults?mode=outage&for=45", past: 20, within: 80)
        XCTAssertTrue(appLog(log).contains("after the network came back"), "the player did not wait for the network")
    }

    /// Signed segment addresses that expire 12 s after the playlist was made (403): the player
    /// reads every playlist again from the video's own address, which signs them afresh, and
    /// plays on.
    @MainActor
    func testExpiredSegmentAddressesAreSignedAgain() throws {
        let log = try expectFaultPlays("/faults?mode=expire&after=12", past: 26, within: 45)
        XCTAssertTrue(appLog(log).contains("with every playlist fetched again"), "the playlists were not read again")
    }

    /// The page's own address expires too (403 for the playlists and segments 20 s after the page
    /// loaded): reading the playlists again fails, so the player asks the page, which loads again
    /// and gives a new address. The log has how long the page took.
    @MainActor
    func testAnExpiredPageAddressIsAskedForAgain() throws {
        let app = launch(page: "/faults?mode=expire-all&after=20")
        let container = clearAppLog()
        resetState()
        openNativePlayer(app)
        let deadline = Date().addingTimeInterval(60)
        var text = ""
        while Date() < deadline, !app.buttons["OK"].exists {
            text = appLog(container)
            if text.contains("with the page's fresh address") { break }
            Thread.sleep(forTimeInterval: 2)
        }
        XCTAssertTrue(text.contains("with the page's fresh address"), "the page gave no fresh address")
        // It plays on to the end without the alert.
        Thread.sleep(forTimeInterval: 8)
        XCTAssertFalse(app.buttons["OK"].exists, "Can't Play This Video after the fresh address")
        let measured = text.split(separator: "\n").filter { $0.contains("fresh address from the page") }
        print("WB-FRESH-LINK \(measured.joined(separator: " | "))")
    }

    /// Select held in the native player plays at double speed until it is let go, then the speed
    /// from before comes back (docs/remote-controls.md, In the native player). The hold is the
    /// player's alone: the browser's held-Select menu does not open under it, and the player stays
    /// up. A short press after it is still AVKit's own, with no hold of ours.
    @MainActor
    func testHeldSelectPlaysTheNativePlayerAtDoubleSpeed() throws {
        let app = launch(page: "/video")
        let container = clearAppLog()
        openNativePlayer(app)
        // Past the transport bar the player shows when it opens: with it up, Select is its control's.
        Thread.sleep(forTimeInterval: 6)
        XCUIRemote.shared.press(.select, forDuration: 2.5)
        Thread.sleep(forTimeInterval: 1)
        var text = appLog(container)
        XCTAssertTrue(text.contains("Native player: 2× while Select is held"), "the hold did not play at 2×")
        XCTAssertTrue(text.contains("Native player: Select let go, back to 1×"), "the release did not go back to 1×")
        expectFocus(app, notOn: Self.surface, "the native player after the hold")
        XCTAssertFalse(app.alerts.firstMatch.exists, "the hold opened a menu under the player")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1.5)
        text = appLog(container)
        XCTAssertEqual(
            text.components(separatedBy: "while Select is held").count - 1, 1, "a short press started a hold")
        expectFocus(app, notOn: Self.surface, "the native player after a short press")
        pressMenu(app, until: [Self.surface])
    }

    /// A media playlist that answers 503 once: the loader asks it again a second later itself,
    /// so the item never fails and the ladder never starts over.
    @MainActor
    func testAPlaylistThatFailsOnceIsAskedAgain() throws {
        let log = try expectFaultPlays("/faults?mode=playlist-503-once", past: 10, within: 20)
        let text = appLog(log)
        XCTAssertTrue(text.contains("answered 503; asking again in 1 s"), "the loader did not ask again")
        XCTAssertFalse(text.contains("Native player: playing on from"), "the item failed and was made again")
    }

    /// The same for an AES-128 stream's key.
    @MainActor
    func testAKeyThatFailsOnceIsAskedAgain() throws {
        let log = try expectFaultPlays("/faults?mode=key-503-once", past: 10, within: 20)
        let text = appLog(log)
        XCTAssertTrue(text.contains("answered 503; asking again in 1 s"), "the loader did not ask again")
        XCTAssertFalse(text.contains("Native player: playing on from"), "the item failed and was made again")
    }

    /// A live stream with a 25 s window paused for 40 s: the window has moved on past the
    /// position, and AVFoundation alone would play on from what it held, behind live for good
    /// (the research note's probe resumed 23 s behind). When it plays again the player goes to
    /// the live edge.
    @MainActor
    func testALiveStreamResumesAtItsLiveEdge() throws {
        // The simulator's remote does not pause a live stream in AVKit's player: the player pauses
        // itself for 40 s (`-WBPlayerPause`).
        let app = launch(page: "/faults?mode=live", arguments: ["-WBPlayerPause", "40"])
        let container = clearAppLog()
        resetState()
        openNativePlayer(app)
        Thread.sleep(forTimeInterval: 58)
        XCTAssertFalse(app.buttons["OK"].exists, "Can't Play This Video on the live stream")
        XCTAssertTrue(appLog(container).contains("to the live edge"), "the player stayed behind the window")
    }

    /// A stream whose playlist names a FairPlay key: only WebKit's player, with the page's key
    /// server, can open it. The player closes without an alert and hands the video back to the
    /// page.
    @MainActor
    func testAFairPlayStreamGoesBackToThePage() throws {
        let app = launch(page: "/faults?mode=drm")
        let container = clearAppLog()
        openNativePlayer(app)
        var text = ""
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline, !text.contains("handed back to the page's own player") {
            Thread.sleep(forTimeInterval: 1)
            text = appLog(container)
        }
        XCTAssertTrue(text.contains("uses FairPlay"), "the loader did not see the FairPlay key")
        XCTAssertTrue(text.contains("handed back to the page's own player"), "the player did not hand the video back")
        XCTAssertFalse(app.buttons["OK"].exists, "Can't Play This Video for a protected stream")
        // Closed: focus is back on Play Video, where it was.
        expectFocus(app, on: "toolbar.pageOffer", "the browser after the protected stream", timeout: 10)
    }

    /// A page that set up EME for its video: Play Video never opens the native player, which has
    /// no keys, and the page's own video is enlarged instead.
    @MainActor
    func testAnEMEVideoStaysInThePage() throws {
        let app = launch(page: "/faults?mode=eme")
        let container = clearAppLog()
        Thread.sleep(forTimeInterval: 2)
        ToolbarPath.raise(app)
        let offer = app.buttons["toolbar.pageOffer"].firstMatch
        XCTAssertTrue(offer.waitForExistence(timeout: 5), "no Play Video in the toolbar")
        moveFocus(app, to: offer)
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 3)
        let text = appLog(container)
        XCTAssertTrue(text.contains("protected (EME)"), "the browser did not see the page's protected video")
        XCTAssertFalse(text.contains("Native player: first picture"), "the native player opened a protected video")
    }

    /// A Matroska file, a container AVFoundation does not open: Can't Play This Video says so in
    /// plain words, not AVFoundation's "Cannot Open", and offers the page's own player.
    @MainActor
    func testAFormatAppleTVCannotPlaySaysSo() throws {
        let app = launch(page: "/faults?mode=codec")
        openNativePlayer(app)
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 30), "no Can't Play This Video for a Matroska file")
        let texts = alert.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
        XCTAssertTrue(texts.contains("Apple TV can't play this video's format."), "the alert said: \(texts)")
        let page = alert.buttons["Play in the Page"].firstMatch
        XCTAssertTrue(page.exists, "no Play in the Page")
        moveFocus(app, to: page)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(alert.waitForNonExistence(timeout: 10), "the alert stayed")
    }

    /// Plays `page` (a `/faults` mode) in the native player for `within` seconds or until the page's
    /// time, read after Menu, can pass `seconds`: no alert may come, and the time handed back must
    /// be past `seconds`. Returns the app's container, its log emptied at launch (`appLog`).
    @MainActor @discardableResult
    private func expectFaultPlays(
        _ page: String, past seconds: Double, within: TimeInterval, waitForPage start: Double? = nil,
        while act: ((XCUIApplication) -> Void)? = nil
    ) throws -> URL? {
        let app = launch(page: page)
        let container = clearAppLog()
        if let start {
            XCTAssertNotNil(
                waitForReport("faults", timeout: 20) { (Double($0["t"] ?? "") ?? 0) >= start },
                "the page did not move to \(start) s")
        }
        resetState()
        openNativePlayer(app)
        let opened = Date()
        act?(app)
        let deadline = opened.addingTimeInterval(within)
        while Date() < deadline {
            if app.buttons["OK"].exists { break }
            Thread.sleep(forTimeInterval: 1)
        }
        let texts = app.alerts.firstMatch.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
        XCTAssertFalse(app.buttons["OK"].exists, "Can't Play This Video for \(page): \(texts)")
        pressMenu(app, until: [Self.surface])
        let back = waitForReport("faults") { (Double($0["t"] ?? "") ?? 0) >= seconds }
        XCTAssertNotNil(
            back,
            "\(page) did not play past \(seconds) s: \(state()?["faults"] ?? "nothing"), \(state()?["media"] ?? "")")
        return container
    }

    // MARK: Skip Sponsored Segments (test page 57)

    /// A sponsor read the SponsorBlock community marked is skipped in the native player, the
    /// lookup sends only the hash prefix (never the video's id), and the notice's Undo plays the
    /// read: a viewer who wanted it must get it back with one press. The stub marks 8 s to 16 s.
    @MainActor
    func testSponsorSegmentIsSkippedAndCanBeUndone() throws {
        let app = launch(page: "/sponsorblock?v=dQw4w9WgXcQ", arguments: ["-WBTestSponsorBlock", server])
        resetState()
        let container = clearAppLog()
        openNativePlayer(app)
        let skipped = "SponsorBlock: skipped sponsor from 8 s to 16 s"
        var text = waitForAppLog(container, containing: skipped, timeout: 20)
        XCTAssertTrue(text.contains(skipped), "the sponsor read was not skipped")
        let asked = (state()?["sponsorblock"] as? [[String: Any]] ?? []).map { $0.compactMapValues { $0 as? String } }
        XCTAssertEqual(asked.map { $0["path"] ?? "" }, ["/api/skipSegments/5f6b"], "not one lookup by the prefix")
        XCTAssertFalse(
            asked.contains {
                ($0["query"] ?? "").contains("dQw4w9WgXcQ") || ($0["path"] ?? "").contains("dQw4w9WgXcQ")
            },
            "the video's id reached the server")
        // AVKit cuts a long action title, so the kind skipped is named in the badge, not in Undo Skip.
        let badge = app.staticTexts["player.skipBadge"]
        XCTAssertTrue(badge.waitForExistence(timeout: 3), "no badge names what was skipped")
        XCTAssertEqual(badge.label, "Skipped: Sponsor")
        // Undo Skip is the player's contextual action, which takes focus as it shows (seen in a
        // screenshot; XCUI does not list AVKit's contextual actions), so Select chooses it.
        Thread.sleep(forTimeInterval: 1)
        XCUIRemote.shared.press(.select)
        text = waitForAppLog(container, containing: "SponsorBlock: undone, back to 8 s", timeout: 5)
        XCTAssertTrue(text.contains("SponsorBlock: undone, back to 8 s"), "Undo did not play the read")
        XCTAssertFalse(badge.exists, "the badge outlived Undo Skip")
        // Played again from 8 s, the read is not skipped a second time.
        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(appLog(container).components(separatedBy: "SponsorBlock: skipped").count - 1, 1)
        pressMenu(app, until: [Self.surface])
    }

    /// With Skip Sponsored Segments off nothing is asked and nothing skipped: the switch is the
    /// viewer's way to keep every request to a third party away.
    @MainActor
    func testSponsorSegmentsOffAsksNothing() throws {
        let app = launch(
            page: "/sponsorblock?v=dQw4w9WgXcQ",
            arguments: ["-WBTestSponsorBlock", server, "-settings.sponsorBlock", "NO"])
        resetState()
        let container = clearAppLog()
        openNativePlayer(app)
        let text = waitForAppLog(container, containing: "SponsorBlock: skipped", timeout: 15)
        XCTAssertFalse(text.contains("SponsorBlock: skipped"), "a segment was skipped with the switch off")
        XCTAssertNil(state()?["sponsorblock"], "the switch was off, yet SponsorBlock was asked")
        pressMenu(app, until: [Self.surface])
    }

    /// The page's own player (YouTube's site plays inline) skips the read too. An ad that plays
    /// first in the same element, over the marked times, is left alone and shifts nothing; the page
    /// sees no name and no request; the notice takes no focus, so the next press is still the
    /// page's; and Undo Skip, in the toolbar, plays the read and keeps it.
    @MainActor
    func testSponsorSegmentIsSkippedInThePagesPlayer() throws {
        resetState()
        let app = launch(
            page: "/sponsorblock-page?v=dQw4w9WgXcQ&ad=1", arguments: ["-WBTestSponsorBlock", server])
        let report = waitForReport("sponsorblock-page", timeout: 40) {
            (Double($0["adEnd"] ?? "") ?? 0) > 0 && !($0["seeks"] ?? "").isEmpty
        }
        XCTAssertEqual(report?["adSeeks"], "0>6", "something was skipped in the ad")
        XCTAssertEqual(report?["seeks"], "8>16", "the read was not skipped once, from its start")
        XCTAssertEqual(report?["names"], "0", "the page sees a name of the browser's")
        XCTAssertEqual(report?["asked"], "0", "the page sees the lookup")
        expectOneLookup()
        let notice = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Skipped: Sponsor'")).firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 3), "no notice names what was skipped")
        XCTAssertEqual(FocusLook.focused(app)?.identifier, Self.surface, "the notice took the page's focus")

        let container = clearAppLog()
        undoSkipInToolbar(app)
        let text = waitForAppLog(container, containing: "SponsorBlock: undone in the page, back to 8 s", timeout: 5)
        XCTAssertTrue(text.contains("SponsorBlock: undone in the page, back to 8 s"), "Undo Skip did nothing")
        expectFocus(app, on: Self.surface, "the page after Undo Skip")
        // Played from 8 s to past its end, the read is not skipped a second time.
        let played = waitForReport("sponsorblock-page", timeout: 20) { (Double($0["t"] ?? "") ?? 0) > 17 }
        let seeks = (played?["seeks"] ?? "").split(separator: " ")
        XCTAssertEqual(seeks.count, 2, "\(seeks)")
        XCTAssertTrue(seeks.last?.hasSuffix(">8") == true, "\(seeks)")
    }

    /// The same in a private tab: the read is skipped and Undo Skip works, and the log keeps no word of
    /// it. Only YouTube has segments, and their times name the video
    /// (docs/bugs/2026-12-23-log-names-a-private-tabs-video.md).
    @MainActor
    func testASponsorSkipInAPrivateTabIsNotInTheLog() throws {
        resetState()
        let app = launch(
            page: "/sponsorblock-page?v=dQw4w9WgXcQ",
            arguments: ["-WBTestSponsorBlock", server, "-WBTestPrivate", "YES"])
        let report = waitForReport("sponsorblock-page", timeout: 40) { !($0["seeks"] ?? "").isEmpty }
        XCTAssertEqual(report?["seeks"], "8>16", "the read was not skipped once, from its start")
        undoSkipInToolbar(app)
        let back = waitForReport("sponsorblock-page", timeout: 10) { ($0["seeks"] ?? "").hasSuffix(">8") }
        XCTAssertNotNil(back, "Undo Skip did nothing in a private tab")
        Thread.sleep(forTimeInterval: 1)
        let page = appLog(appContainer())
        XCTAssertTrue(page.contains("Launch "), "the app's log was not found")
        XCTAssertFalse(page.contains("SponsorBlock"), "the log tells what the private tab played")
        app.terminate()

        // The native player, over a private tab's YouTube page.
        let player = launch(
            page: "/sponsorblock?v=dQw4w9WgXcQ",
            arguments: ["-WBTestSponsorBlock", server, "-WBTestPrivate", "YES"])
        openNativePlayer(player)
        XCTAssertTrue(player.staticTexts["player.skipBadge"].waitForExistence(timeout: 20), "nothing was skipped")
        Thread.sleep(forTimeInterval: 1)
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(appLog(appContainer()).contains("SponsorBlock"), "the log tells what the private tab played")
        pressMenu(player, until: [Self.surface])
    }

    /// A YouTube embed in another site's page, a frame from another origin: the read is skipped and
    /// can be undone there too, and the site around it gets no message, name or request.
    @MainActor
    func testSponsorSegmentIsSkippedInAnEmbed() throws {
        resetState()
        // The page is on the server's own name and its frame on the other one, the only one that
        // counts as YouTube here.
        let frameServer = server.replacingOccurrences(of: "127.0.0.1", with: "localhost")
        XCTAssertNotEqual(frameServer, server, "the test server must be named 127.0.0.1")
        let app = launch(
            page: "/sponsorblock-page?v=dQw4w9WgXcQ&framed=1", arguments: ["-WBTestSponsorBlock", frameServer])
        let report = waitForReport("sponsorblock-page", timeout: 30) { !($0["seeks"] ?? "").isEmpty }
        XCTAssertEqual(report?["seeks"], "8>16", "the embed's read was not skipped once, from its start")
        expectOneLookup()
        let top = waitForReport("sponsorblock-top") { _ in true }
        XCTAssertEqual(
            [top?["messages"], top?["names"], top?["asked"]], ["0", "0", "0"], "the site around the embed learned of it"
        )
        let container = clearAppLog()
        undoSkipInToolbar(app)
        let text = waitForAppLog(container, containing: "SponsorBlock: undone in the page, back to 8 s", timeout: 5)
        XCTAssertTrue(text.contains("SponsorBlock: undone in the page, back to 8 s"), "Undo Skip did nothing")
    }

    /// The switch off keeps the page's player and its embeds from asking or skipping, as it does the
    /// native player.
    @MainActor
    func testSponsorSegmentsOffAsksNothingForThePagesPlayer() throws {
        resetState()
        _ = launch(
            page: "/sponsorblock-page?v=dQw4w9WgXcQ",
            arguments: ["-WBTestSponsorBlock", server, "-settings.sponsorBlock", "NO"])
        let report = waitForReport("sponsorblock-page", timeout: 30) { (Double($0["t"] ?? "") ?? 0) > 17 }
        XCTAssertNotNil(report, "the video did not play on")
        // The server leaves out an empty value.
        XCTAssertNil(report?["seeks"], "a segment was skipped with the switch off")
        XCTAssertNil(state()?["sponsorblock"], "the switch was off, yet SponsorBlock was asked")
    }

    /// A read that runs to the video's end: the player used to close in the second of the skip, so
    /// nobody saw Undo Skip (docs/bugs/2026-12-22-sponsor-skip-to-the-end-has-no-undo.md). It waits
    /// for the notice now, and then closes as at any end. Parts marked in a longer cut play.
    @MainActor
    func testSponsorSegmentAtTheEndCanBeUndone() throws {
        // From 12 s: the transport bar the player opens with has gone by 24 s.
        let app = launch(page: "/sponsorblock?v=aqz-KE-bpKQ&t=12", arguments: ["-WBTestSponsorBlock", server])
        let container = clearAppLog()
        openNativePlayer(app)
        let skip = "SponsorBlock: skipped sponsor from "
        var text = waitForAppLog(container, containing: skip, timeout: 35)
        XCTAssertTrue(text.contains(skip + "24 s to 29 s"), "a part of another cut was skipped, or the read was not")
        XCTAssertTrue(app.staticTexts["player.skipBadge"].waitForExistence(timeout: 3), "no badge at the end")
        Thread.sleep(forTimeInterval: 1)
        XCUIRemote.shared.press(.select)
        text = waitForAppLog(container, containing: "SponsorBlock: undone, back to 24 s", timeout: 5)
        XCTAssertTrue(text.contains("SponsorBlock: undone, back to 24 s"), "Undo Skip did not come in time")
        XCTAssertFalse(text.contains("playedToEnd"), "the player closed under the notice")
        // The read plays, and its end closes the player, with no notice to wait for.
        text = waitForAppLog(container, containing: "playedToEnd", timeout: 15)
        XCTAssertTrue(text.contains("playedToEnd"), "the player did not close at the end")
        XCTAssertEqual(text.components(separatedBy: skip).count - 1, 1)
        // Back on the browser: the toolbar the player was opened from, or the page.
        FocusLook.wait(app, "the browser after the end", timeout: 10) {
            $0 == Self.surface || $0.hasPrefix("toolbar.")
        }
    }

    /// Without Undo the player closes by itself once the notice has gone.
    @MainActor
    func testPlayerClosesAfterTheNoticeOfASkipToTheEnd() throws {
        let app = launch(page: "/sponsorblock?v=aqz-KE-bpKQ&t=12", arguments: ["-WBTestSponsorBlock", server])
        let container = clearAppLog()
        openNativePlayer(app)
        XCTAssertTrue(app.staticTexts["player.skipBadge"].waitForExistence(timeout: 35), "no badge at the end")
        let text = waitForAppLog(container, containing: "playedToEnd", timeout: 15)
        XCTAssertTrue(text.contains("playedToEnd"), "the player stayed open after the notice")
        // Back on the browser: the toolbar the player was opened from, or the page.
        FocusLook.wait(app, "the browser after the end", timeout: 10) {
            $0 == Self.surface || $0.hasPrefix("toolbar.")
        }
    }

    /// In the page's player the site plays its next video the moment this one ends, and Undo Skip
    /// goes with it. The video waits just before its end while the notice shows; Undo Skip plays the
    /// read, and the next video starts after it.
    @MainActor
    func testSponsorSegmentAtTheEndCanBeUndoneInThePagesPlayer() throws {
        resetState()
        let app = launch(page: "/sponsorblock-page?v=aqz-KE-bpKQ&t=18", arguments: ["-WBTestSponsorBlock", server])
        let held = waitForReport("sponsorblock-page", timeout: 30) { ($0["seeks"] ?? "").contains("24>") }
        XCTAssertEqual(held?["seeks"]?.hasSuffix("24>29"), true, "\(held ?? [:])")
        let container = clearAppLog()
        undoSkipInToolbar(app)
        let text = waitForAppLog(container, containing: "SponsorBlock: undone in the page, back to 24 s", timeout: 5)
        XCTAssertTrue(text.contains("SponsorBlock: undone in the page, back to 24 s"), "Undo Skip did nothing")
        let next = waitForReport("sponsorblock-page", timeout: 20) { $0["ended"] == "1" }
        XCTAssertEqual(next?["seeks"]?.hasSuffix("24>29 29>24 ended"), true, "\(next ?? [:])")
    }

    /// Without Undo the page's video plays on to its end after the notice, so the site's next video
    /// starts by itself, as it would have.
    @MainActor
    func testThePagesNextVideoStartsAfterASkipToTheEnd() throws {
        resetState()
        _ = launch(page: "/sponsorblock-page?v=aqz-KE-bpKQ&t=18", arguments: ["-WBTestSponsorBlock", server])
        let held = waitForReport("sponsorblock-page", timeout: 30) { ($0["seeks"] ?? "").contains("24>29") }
        XCTAssertEqual(held?["ended"], "0", "the video ended with the skip")
        let next = waitForReport("sponsorblock-page", timeout: 20) {
            $0["ended"] == "1" && (Double($0["t"] ?? "") ?? 0) > 1 && $0["paused"] == "0"
        }
        XCTAssertNotNil(next, "the site's next video did not start: \(state()?["sponsorblock-page"] ?? "")")
    }

    /// One lookup reached the stub, by the hash prefix, with no video id in it.
    private func expectOneLookup() {
        let asked = (state()?["sponsorblock"] as? [[String: Any]] ?? []).map { $0.compactMapValues { $0 as? String } }
        XCTAssertEqual(asked.map { $0["path"] ?? "" }, ["/api/skipSegments/5f6b"], "not one lookup by the prefix")
        XCTAssertFalse(asked.contains { ($0["query"] ?? "").contains("dQw4w9WgXcQ") }, "the video's id left the TV")
    }

    @MainActor
    private func undoSkipInToolbar(_ app: XCUIApplication) {
        ToolbarPath.raise(app)
        let offer = app.buttons["toolbar.pageOffer"].firstMatch
        XCTAssertTrue(offer.waitForExistence(timeout: 5), "nothing offered in the toolbar")
        XCTAssertEqual(offer.label, "Undo Skip")
        moveFocus(app, to: offer)
        XCUIRemote.shared.press(.select)
    }

    /// The app's log once it holds `text`, or after `timeout`.
    private func waitForAppLog(_ container: URL?, containing text: String, timeout: TimeInterval) -> String {
        let deadline = Date().addingTimeInterval(timeout)
        var log = ""
        repeat {
            Thread.sleep(forTimeInterval: 0.5)
            log = logFiles(container).compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined()
        } while !log.contains(text) && Date() < deadline
        return log
    }

    // MARK: The app's diagnostics log, as ClosedPagesTests reads it

    /// The app's data container, found from the test runner's own; nil before its first launch.
    private func appContainer() -> URL? {
        let bundle = (Bundle(for: Self.self).bundleIdentifier ?? "").replacingOccurrences(of: ".uitests", with: "")
        let applications = URL(fileURLWithPath: NSHomeDirectory()).deletingLastPathComponent()
        let folders =
            (try? FileManager.default.contentsOfDirectory(at: applications, includingPropertiesForKeys: nil)) ?? []
        return folders.first { folder in
            let metadata = folder.appending(path: ".com.apple.mobile_container_manager.metadata.plist")
            return NSDictionary(contentsOf: metadata)?["MCMMetadataIdentifier"] as? String == bundle
        }
    }

    /// The app's data container, its log emptied.
    private func clearAppLog() -> URL? {
        let container = appContainer()
        for file in logFiles(container) { try? FileManager.default.removeItem(at: file) }
        return container
    }

    private func logFiles(_ container: URL?) -> [URL] {
        guard let folder = container?.appending(path: "Library/Caches/Diagnostics") else { return [] }
        return [folder.appending(path: "wb.1.log"), folder.appending(path: "wb.log")]
    }

    /// The app's diagnostics log; printed whole when a test needs to see it.
    private func appLog(_ container: URL?) -> String {
        let text = logFiles(container).compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined()
        print(
            "WB-LOG-BEGIN\n\(text.split(separator: "\n").filter { $0.contains("Native player") }.joined(separator: "\n"))\nWB-LOG-END"
        )
        return text
    }

    // MARK: Silent launches

    /// Checks on an Apple TV in someone's home run with `-WBMuteMedia YES` (docs/testing.md, Silent by
    /// default). The page is muted before its audio starts, WebKit confirms it (state 1), and the
    /// native player is muted too, while both play on. That a muted page's player makes no sound is
    /// WebKit's part: its own log shows it (docs/testing.md has the command).
    @MainActor
    func testMuteFlagMutesThePageAndTheNativePlayer() throws {
        let text = try soundLog(["-WBMuteMedia", "YES"])
        let muted = try XCTUnwrap(text.range(of: "Mute flag: muted a tab (WebKit's state 1)"), text)
        let playing = try XCTUnwrap(text.range(of: "Page media playing"), text)
        XCTAssertLessThan(muted.lowerBound, playing.lowerBound, "the page played before it was muted: \(text)")
        XCTAssertTrue(text.contains("Mute flag: muted the native player"), text)
    }

    /// Without the flag nothing is muted: a mute left on would silence the browser for its owner.
    @MainActor
    func testWithoutTheMuteFlagNothingIsMuted() throws {
        let text = try soundLog([])
        XCTAssertTrue(text.contains("Page media playing"), text)
        XCTAssertFalse(text.contains("Mute flag"), text)
    }

    /// The log's lines on media after a page's audio played for some seconds, then a page's video in
    /// the native player.
    @MainActor
    private func soundLog(_ arguments: [String]) throws -> String {
        // The log's lines carry the time in whole seconds; a fresh install has no container to
        // clear a log in before the first launch.
        let start = ISO8601DateFormatter().string(from: Date())
        resetState()
        let audio = launch(page: "/audio?autoplay=1&report=mute", arguments: arguments)
        XCTAssertNotNil(
            waitForReport("audio", timeout: 20) { Double($0["t"] ?? "") ?? 0 > 4 }, "the page's audio does not play")
        audio.terminate()
        let video = launch(page: "/video", arguments: arguments)
        openNativePlayer(video)
        Thread.sleep(forTimeInterval: 2)
        pressMenu(video, until: [Self.surface])
        return logFiles(appContainer()).compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined()
            .split(separator: "\n").filter {
                $0.prefix(start.count) >= start && ($0.contains("Mute flag") || $0.contains("Page media"))
            }
            .joined(separator: "\n")
    }

    // MARK: The hand-off's own requests

    /// A counted token works a few times, then answers 404, so the browser must not spend it before
    /// AVFoundation asks. Before the fix it spent two, a first-hop check and the sniff. With Check
    /// Video Streams on, the loader follows the redirects itself and the sniff is the browser's only
    /// request (docs/research/2026-12-13-native-player-loading.md, gap 2). The test reads that from
    /// the server's list and leaves the address working: how many requests AVFoundation opens a film
    /// with varies with timing (docs/bugs/2027-01-02-counted-address-test-counts-the-player.md).
    @MainActor
    func testCountedAddressIsNotSpentBeforePlayback() throws {
        let app = launch(page: "/hostile-range?mode=token&uses=100")
        resetState()
        openNativePlayer(app)
        Thread.sleep(forTimeInterval: 12)
        // The loader answers AVFoundation's own first bytes from the sniff, so a range from the
        // file's start with an end is the browser's.
        let ranges = (state()?["media"] as? [[String: Any]] ?? []).map { $0["range"] as? String ?? "" }
        XCTAssertEqual(
            ranges.filter { $0.hasPrefix("bytes=0-") }, ["bytes=0-1023"],
            "the browser asked for more than the sniff: \(ranges)")
        XCTAssertFalse(
            app.buttons["OK"].exists, "Can't Play This Video for a counted address: \(state()?["media"] ?? "")")
        pressMenu(app, until: [Self.surface])
        let back = waitForReport("hostile-range") { (Double($0["t"] ?? "") ?? 0) >= 8 }
        XCTAssertNotNil(back, "a counted address did not play: \(state()?["media"] ?? "")")
    }

    /// A redirector whose target is signed for five seconds and serves slowly, so the player still
    /// asks for ranges after the signature expired. The loader follows the redirector on every
    /// range, so each range gets a fresh target; a kept target is refused (403) midway. Both a start
    /// at 0 and a seek past the middle (100 s of 180 s) play on past the signature's life.
    @MainActor
    func testShortLivedRedirectTargetIsFetchedAfresh() throws {
        for start in [nil, 100.0] {
            let page = "/hostile-range?mode=redirect&ttl=5" + (start.map { "&start=\(Int($0))" } ?? "")
            let app = launch(page: page)
            if let start {
                XCTAssertNotNil(
                    waitForReport("hostile-range", timeout: 20) { (Double($0["t"] ?? "") ?? 0) >= start },
                    "the page did not move to \(start) s")
            }
            resetState()
            openNativePlayer(app)
            Thread.sleep(forTimeInterval: 14)
            XCTAssertFalse(app.buttons["OK"].exists, "Can't Play This Video after the signature expired: \(page)")
            pressMenu(app, until: [Self.surface])
            let past = (start ?? 0) + 9
            let back = waitForReport("hostile-range") { (Double($0["t"] ?? "") ?? 0) >= past }
            XCTAssertNotNil(back, "\(page) did not play past \(past) s: \(state()?["hostile-range"] ?? "nothing")")
        }
    }

    // MARK: Byte ranges answered short

    /// A server may answer part of a range, or drop the connection midway; AVFoundation takes a
    /// request finished early as the end of the file. The loader asks for the rest from the next
    /// byte (docs/research/2026-12-13-native-player-loading.md, gap 3). `cap` answers at most
    /// 64 KB per request and plays from the start and from 100 s of the 180 s film; `drop`
    /// promises each range over 64 KB whole, closes halfway, and plays from the start.
    @MainActor
    func testRangeAnsweredShortPlaysOn() throws {
        try expectHostileRangePlays("cap")
        // WebKit's own player does not get past a dropped range to 100 s, so the page has no later
        // start to hand over; the loader still reads past the middle as it buffers.
        try expectHostileRangePlays("drop", starts: [nil])
    }

    /// A server that closes a connection after the headers and before any byte, as a keep-alive
    /// connection the server timed out does: the loader asks for that range once more itself, so
    /// AVFoundation never sees the drop and the player needs no new item
    /// (docs/research/2026-12-13-player-error-recovery.md, gap 8).
    @MainActor
    func testARangeDroppedBeforeItsFirstByteIsAskedAgain() throws {
        let app = launch(page: "/hostile-range?mode=nobytes")
        // After the launch: a freshly installed app has no container before its first one.
        let container = clearAppLog()
        resetState()
        openNativePlayer(app)
        Thread.sleep(forTimeInterval: 12)
        XCTAssertFalse(app.buttons["OK"].exists, "Can't Play This Video")
        pressMenu(app, until: [Self.surface])
        let back = waitForReport("hostile-range") { (Double($0["t"] ?? "") ?? 0) >= 8 }
        XCTAssertNotNil(back, "the film did not play past 8 s: \(state()?["hostile-range"] ?? "nothing")")
        let text = appLog(container)
        XCTAssertTrue(text.contains("dropped before its first byte; asking once more"), "the loader did not ask again")
        XCTAssertFalse(text.contains("Native player: playing on from"), "the player needed a new item")
    }

    /// The length and the range flag the loader tells AVFoundation. `gzip` compresses the whole
    /// file when offered, which the loader offered; `ignore` answers 200 to every range, after
    /// which the loader told AVFoundation the film had no byte ranges at all
    /// (docs/research/2026-12-13-native-player-loading.md, gap 4). Both play. `star` gives no
    /// total in Content-Range, which the loader once read as the part's length: the loader cannot
    /// give AVFoundation a file of unknown length, so the player plays it once with AVFoundation's
    /// own loading (owner, 2026-12-13: no Play Without Checking to press), not a film that stops
    /// after its first 64 KB.
    @MainActor
    func testLengthAndRangesStayRightOnOddAnswers() throws {
        for mode in ["gzip", "ignore"] { try expectHostileRangePlays(mode) }
        let app = launch(page: "/hostile-range?mode=star")
        let container = clearAppLog()
        resetState()
        openNativePlayer(app)
        let deadline = Date().addingTimeInterval(30)
        var text = ""
        while Date() < deadline, !text.contains("without the browser's loader") {
            Thread.sleep(forTimeInterval: 1)
            text = appLog(container)
        }
        XCTAssertTrue(text.contains("without the browser's loader"), "a file of unknown length was not played directly")
        XCTAssertFalse(app.buttons["Play Without Checking"].exists, "the alert still offers Play Without Checking")
    }

    /// A server that answers 410 Gone says the file is not coming back; 404 may be temporary. The
    /// loader kept the two apart from 2026-12-13 on, and Can't Play This Video says which one the
    /// server answered. The address's token is used up from the native player's first request.
    @MainActor
    func testGoneAndNotFoundStayApart() throws {
        for (query, status) in [("", "404"), ("&gone=1", "410")] {
            let app = launch(page: "/hostile-range?mode=token&uses=0" + query)
            resetState()
            openNativePlayer(app)
            let ok = app.buttons["OK"].firstMatch
            XCTAssertTrue(ok.waitForExistence(timeout: 30), "no Can't Play This Video for a used-up token")
            let texts = app.alerts.firstMatch.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
            XCTAssertTrue(texts.contains(status), "the alert does not say the server answered \(status): \(texts)")
        }
    }

    /// A file whose second half answers with another length (another copy, replaced while it
    /// plays) must not be handed to AVFoundation as one file: the loader stops at the first answer
    /// with another length, and the player says it can't play rather than playing bytes of two
    /// files.
    @MainActor
    func testFileThatChangesWhilePlayingStops() throws {
        let app = launch(page: "/hostile-range?mode=swap")
        resetState()
        openNativePlayer(app)
        XCTAssertTrue(
            app.buttons["OK"].firstMatch.waitForExistence(timeout: 40),
            "no Can't Play This Video for a file that changed: \(state()?["hostile-range"] ?? "nothing")")
    }

    /// AVFoundation asks for several ranges at once while it reads ahead and seeks; the loader
    /// keeps at most `PlaybackLoader.maxStreams` (4) open, so a server that limits each address's
    /// connections is not refused. Plays from 100 s and seeks back and forth, with each 64 KB
    /// answer a second late so the reads overlap.
    @MainActor
    func testRangeRequestsStayWithinTheLimit() throws {
        let app = launch(page: "/hostile-range?mode=slow&start=100")
        XCTAssertNotNil(waitForReport("hostile-range", timeout: 20) { (Double($0["t"] ?? "") ?? 0) >= 100 })
        resetState()
        openNativePlayer(app)
        Thread.sleep(forTimeInterval: 6)
        for press in [XCUIRemote.Button.right, .right, .left, .right] {
            XCUIRemote.shared.press(press)
            Thread.sleep(forTimeInterval: 3)
        }
        XCTAssertFalse(app.buttons["OK"].exists, "Can't Play This Video while seeking")
        let most = state()?["hostile-most"] as? Int ?? 0
        print("hostile-range: at most \(most) requests open at once")
        XCTAssertGreaterThan(most, 0, "the film was never asked for")
        XCTAssertLessThanOrEqual(most, 4, "\(most) range requests were open at once")
    }

    /// Measures whether AVFoundation's own segment requests carry the page's cookie, with the
    /// loader (whose asset address uses the app's own `wbmedia-` scheme) and without it. The page
    /// sets `schemes=1` for its own host; its segments are on the same host.
    @MainActor
    func testSegmentsCarryThePageCookieWithAndWithoutTheLoader() throws {
        for checks in ["YES", "NO"] {
            let app = launch(
                page: "/playlist-schemes?kind=stream-subtitles",
                arguments: Self.englishStreamSubtitles + ["-settings.checkVideoStreams", checks])
            resetState()
            openNativePlayer(app)
            let media = try waitForMedia { $0.contains { ($0["path"] ?? "").hasPrefix("/schemes/seg") } }
            let segments = media.filter { ($0["path"] ?? "").hasPrefix("/schemes/seg") }
            print("check streams \(checks): segment cookies \(segments.map { $0["cookie"] ?? "" })")
            XCTAssertTrue(
                segments.allSatisfy { ($0["cookie"] ?? "").contains("schemes=1") },
                "check streams \(checks): a segment went without the page's cookie: \(segments)")
        }
    }

    /// Plays `/hostile-range?mode=<mode>` from the start and from 100 s of the 180 s film, and
    /// checks each played on for 8 s with no alert.
    @MainActor
    private func expectHostileRangePlays(_ mode: String, starts: [Double?] = [nil, 100]) throws {
        for start in starts {
            let page = "/hostile-range?mode=\(mode)" + (start.map { "&start=\(Int($0))" } ?? "")
            let app = launch(page: page)
            if let start {
                XCTAssertNotNil(
                    waitForReport("hostile-range", timeout: 20) { (Double($0["t"] ?? "") ?? 0) >= start },
                    "the page did not move to \(start) s")
            }
            resetState()
            openNativePlayer(app)
            Thread.sleep(forTimeInterval: 12)
            XCTAssertFalse(app.buttons["OK"].exists, "Can't Play This Video for \(page)")
            pressMenu(app, until: [Self.surface])
            let past = (start ?? 0) + 8
            let back = waitForReport("hostile-range") { (Double($0["t"] ?? "") ?? 0) >= past }
            XCTAssertNotNil(back, "\(page) did not play past \(past) s: \(state()?["hostile-range"] ?? "nothing")")
        }
    }

    /// SplitMix64, as in Monkey: the same seed draws the same seeks on every machine.
    private struct SeekGenerator {
        var state: UInt64
        mutating func below(_ n: Int) -> Int {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Int((z ^ (z >> 31)) % UInt64(n))
        }
    }

    /// Plays `page` in the native player for long enough to pass `seconds`, then checks the time
    /// handed back, that no alert came, and that the refused host's segments came from this one.
    /// `replayed` seconds may have played twice.
    @MainActor
    private func expectMirrorsPlay(
        _ page: String, past seconds: Double, replaying replayed: Double = 0, waitForPage start: Double? = nil
    ) throws {
        let app = launch(page: page)
        if let start {
            XCTAssertNotNil(
                waitForReport("mirrors", timeout: 20) { (Double($0["t"] ?? "") ?? 0) >= start },
                "the page did not move to \(start) s")
        }
        resetState()
        openNativePlayer(app)
        let opened = Date()
        let host = "127.0.0.1:\(port)"
        let moved = try waitForMedia(timeout: 40) { requests in
            requests.contains { ($0["path"] ?? "").hasPrefix("/mirrors/seg/seg003.ts") && $0["host"] == host }
        }
        // Long enough to play from where it started past `seconds`, with a margin for the start.
        // A refusal AVFoundation meets once playing (`later`) it retries quietly, and the item
        // fails, and moves, only after the picture has waited on it some seconds: then the time
        // to play on counts from the move.
        let playing = seconds - (start ?? 0) + 3
        Thread.sleep(forTimeInterval: max(14, playing - Date().timeIntervalSince(opened)))
        XCTAssertFalse(app.buttons["OK"].exists, "Can't Play This Video for \(page): \(moved)")
        pressMenu(app, until: [Self.surface])
        let least = seconds - replayed
        let back = waitForReport("mirrors") { (Double($0["t"] ?? "") ?? 0) >= least }
        XCTAssertNotNil(back, "\(page) did not play past \(least) s: \(state()?["mirrors"] ?? "nothing"), \(moved)")
    }

    // MARK: Playing without the loader

    /// A stream that fails through the browser's loader for a reason that is not a refusal (here a
    /// server that answers only AVFoundation's own requests) plays once with AVFoundation's
    /// loading, by itself: Can't Play This Video no longer asks the viewer to press Play Without
    /// Checking (owner, 2026-12-13). Check Video Streams stays on, so the next Play Video goes
    /// through the loader again first.
    @MainActor
    func testAFailingLoaderPlaysDirectlyOnceAndKeepsTheSetting() throws {
        let app = launch(page: "/playlist-schemes?kind=player-only")
        resetState()
        openNativePlayer(app)
        let isMaster: ([String: String]) -> Bool = { $0["path"] == "/schemes/master.m3u8?kind=player-only" }
        let played = try waitForMedia { requests in
            requests.contains { isMaster($0) && $0["session"] != "" }
                && requests.contains { ($0["path"] ?? "").hasPrefix("/schemes/seg") }
        }
        Thread.sleep(forTimeInterval: 4)
        pressMenu(app, until: [Self.surface])
        let back = waitForReport("playlist-schemes") { (Double($0["t"] ?? "") ?? 0) >= 2 }
        XCTAssertNotNil(back, "the video did not play without the loader: \(played)")
        XCTAssertTrue(
            played.contains { isMaster($0) && $0["session"] == "" },
            "the loader did not try the master first: \(played)")
        XCTAssertFalse(app.buttons["OK"].exists, "Can't Play This Video came up")

        // Once only: the setting is still on, so the loader asks first again.
        resetState()
        openNativePlayer(app)
        let again = try waitForMedia { $0.contains { isMaster($0) && $0["session"] == "" } }
        XCTAssertTrue(again.contains { isMaster($0) && $0["session"] == "" }, "the loader was skipped: \(again)")
        pressMenu(app, until: [Self.surface])
    }

    /// After the loader refused what a playlist named (here `file:` variant and subtitle playlists),
    /// playing without the check is what a hostile page wants, so the player never does it.
    @MainActor
    func testNoDirectPlayAfterARefusal() throws {
        let app = launch(page: "/playlist-schemes")
        let container = clearAppLog()
        resetState()
        openNativePlayer(app)
        let ok = app.buttons["OK"].firstMatch
        XCTAssertTrue(ok.waitForExistence(timeout: 15), "no Can't Play This Video for a stream of file: playlists")
        XCTAssertFalse(
            appLog(container).contains("without the browser's loader"), "played without the loader after a refusal")
        moveFocus(app, to: ok)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(ok.waitForNonExistence(timeout: 10), "OK did not close Can't Play This Video")
    }

    /// English remembered for a stream's own subtitles (`PlayerChoices`), so the player chooses the
    /// stream's English subtitles once the item is ready and AVFoundation loads their playlist: it
    /// loads no subtitle playlist nobody chose.
    /// The JSON is a quoted string in the argument: a bare `{` would be read as a property list.
    private static let englishStreamSubtitles = ["-settings.playerChoices", #""{\"t\":\"en\"}""#]

    /// The first number of a Range header ("bytes=123-"), or 0.
    private static func rangeStart(_ range: String?) -> Int {
        Int(range?.dropFirst("bytes=".count).split(separator: "-").first ?? "") ?? 0
    }

    /// The media requests seen within `seconds`, or as soon as `done` takes them.
    private func mediaAfter(seconds: TimeInterval, until done: ([[String: String]]) -> Bool) -> [[String: String]] {
        var seen: [[String: String]] = []
        let deadline = Date().addingTimeInterval(seconds)
        repeat {
            Thread.sleep(forTimeInterval: 0.5)
            seen = (state()?["media"] as? [[String: Any]] ?? []).map { $0.compactMapValues { $0 as? String } }
        } while Date() < deadline && !done(seen)
        return seen
    }

    // MARK: Click catchers (C27)

    /// With Let Clicks Through on, an invisible layer over the whole page no longer takes the
    /// click meant for what is under it.
    @MainActor
    func testInvisibleCatcherLetsTheClickThrough() throws {
        resetState()
        let app = launch(page: "/click-catcher", arguments: ["-settings.clickThroughLayers", "YES"])
        XCTAssertNotNil(waitForReport("click-catcher") { $0["pe"] == "none" }, "the catcher was not defused")
        XCUIRemote.shared.press(.select)
        XCTAssertNotNil(
            waitForReport("click-catcher") { $0["got"] == "target" },
            "the click did not reach the page: \(report("click-catcher") ?? [:])")
        _ = app
    }

    /// Real overlays keep their clicks with the option on: a transparent layer holding a dialog
    /// with a button, a cookie banner's wrapper, a visible dark backdrop (Clear Overlays' job), and
    /// a player's own click layer over a full-screen video.
    @MainActor
    func testRealOverlaysKeepTheirClicks() throws {
        for kind in ["dialog", "banner", "dim", "player"] {
            resetState()
            let app = launch(page: "/click-catcher?kind=\(kind)", arguments: ["-settings.clickThroughLayers", "YES"])
            XCTAssertNotNil(waitForReport("click-catcher") { $0["kind"] == kind }, "the \(kind) page does not report")
            Thread.sleep(forTimeInterval: 3)
            XCTAssertEqual(report("click-catcher")?["pe"], "auto", "the \(kind) layer was defused")
            app.terminate()
        }
    }

    /// Off by default: the page is left as it is, catcher included.
    @MainActor
    func testCatcherStaysWhenTheSettingIsOff() throws {
        resetState()
        _ = launch(page: "/click-catcher")
        Thread.sleep(forTimeInterval: 3)
        XCUIRemote.shared.press(.select)
        XCTAssertNotNil(
            waitForReport("click-catcher") { $0["got"] == "catcher" },
            "the catcher did not get the click: \(report("click-catcher") ?? [:])")
    }

    // MARK: Subtitles made in script (4b)

    /// A `<track>` whose file the page made itself (a `blob:` address) only exists inside the page;
    /// the native player shows its cues as WebKit loaded them.
    @MainActor
    func testBlobSubtitlesShowInTheNativePlayer() throws {
        resetState()
        let app = launch(page: "/script-cues")
        // WebKit loads the blob: file on its own time; Play Video before that finds no cues.
        XCTAssertNotNil(waitForReport("script-cues") { $0["ready"] == "2" }, "WebKit did not load the blob: track")
        openNativePlayer(app)
        let line = app.staticTexts["Blob line one"].firstMatch
        let shown = line.waitForExistence(timeout: 8)
        if !shown { print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END") }
        XCTAssertTrue(shown, "the page's blob: subtitles do not show")
        pressMenu(app, until: [Self.surface])
    }

    // MARK: Subtitle delay (C13)

    /// `/subtitle-delay` times every cue 2 s late. Earlier four times (-2.0 sec) must show the
    /// cue due 2 s later at once; the delay must come back when the same video opens again, and
    /// Reset must take it away. The player is paused, so the time stands still and only the delay
    /// moves the cue: with cues a second long, -2 s shows exactly the cue numbered 2 higher.
    @MainActor
    func testSubtitleDelayMovesTheShownCue() throws {
        let app = launch(page: "/subtitle-delay")
        waitForShownLateTrack()
        openNativePlayer(app)
        try pauseOnCue(app)
        // A delay left by an earlier run of this test is remembered too: start from 0.
        chooseSubtitleDelay(app, "Reset")
        Thread.sleep(forTimeInterval: 0.5)
        let start = try cueNumber(app)
        for step in 1...4 {
            chooseSubtitleDelay(app, "Earlier")
            Thread.sleep(forTimeInterval: 0.5)
            if step == 1 { XCTAssertLessThanOrEqual(try cueNumber(app) - start, 1, "one press moved more than 0.5 s") }
        }
        XCTAssertEqual(try cueNumber(app), start + 2, "-2.0 sec does not show the cue due 2 s later")

        // Closed and opened again: the same video keeps its delay.
        pressMenu(app, until: [Self.surface])
        openNativePlayer(app)
        try pauseOnCue(app)
        let delayed = try cueNumber(app)
        openSubtitleDelayMenu(app)
        XCTAssertTrue(shownDelay(app).contains("2"), "the menu does not show the remembered delay")
        let reset = menuItem(app, "Reset")
        moveFocus(app, to: reset)
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(
            try cueNumber(app), delayed - 2, "the remembered delay was not applied, or Reset did not undo it")
        pressMenu(app, until: [Self.surface])
    }

    /// A delay chosen in a private tab lives in memory: the private tab gets it back, and a normal
    /// tab with the same video, after a relaunch, does not find it in the store.
    @MainActor
    func testSubtitleDelayInAPrivateTabIsNotStored() throws {
        var app = launch(page: "/subtitle-delay")
        waitForShownLateTrack()
        openNativePlayer(app)
        try pauseOnCue(app)
        chooseSubtitleDelay(app, "Reset")
        app.terminate()

        app = launch(page: "/subtitle-delay", arguments: ["-WBTestPrivate", "YES"])
        waitForShownLateTrack()
        openNativePlayer(app)
        try pauseOnCue(app)
        chooseSubtitleDelay(app, "Earlier")
        pressMenu(app, until: [Self.surface])
        openNativePlayer(app)
        try pauseOnCue(app)
        openSubtitleDelayMenu(app)
        XCTAssertTrue(shownDelay(app).contains("5"), "the private tab lost its delay")
        app.terminate()

        app = launch(page: "/subtitle-delay")
        waitForShownLateTrack()
        openNativePlayer(app)
        try pauseOnCue(app)
        openSubtitleDelayMenu(app)
        XCTAssertFalse(shownDelay(app).contains("5"), "the private tab's delay reached the store")
        XCUIRemote.shared.press(.menu)
    }

    // MARK: Block Automatic Redirects (C55)

    /// A timer that sends the page to another site is stopped while Block Automatic Redirects is
    /// on, and goes through while it is off (the default): the owner turns it on per site, since
    /// sign-ins redirect without a click too.
    @MainActor
    func testTimerRedirectIsStoppedOnlyWhenBlocking() throws {
        resetState()
        var app = launch(page: "/redirects?kind=timer", arguments: ["-settings.blockRedirects", "YES"])
        // The toast names where the page wanted to go.
        let toast = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Stopped a redirect to'")).firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: 4), "no toast for the stopped redirect")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertNil(report("redirects"), "the timer's redirect went through with blocking on")
        // The page menu offers it once: Open <host> loads it.
        openPageMenu(app)
        let open = app.buttons["page.offer.allowRedirect"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 3), "the page menu does not offer the stopped redirect")
        XCTAssertTrue(app.buttons["page.offer.alwaysAllowRedirects"].exists)
        moveFocus(app, to: open)
        XCUIRemote.shared.press(.select)
        XCTAssertEqual(
            waitForReport("redirects") { $0["landed"] == "timer" }?["landed"], "timer", "Open did not load it")
        app.terminate()

        resetState()
        app = launch(page: "/redirects?kind=timer")
        XCTAssertNotNil(
            waitForReport("redirects") { $0["landed"] == "timer" }, "with the setting off the redirect was stopped")
        app.terminate()
    }

    /// A script redirect at load, a refresh tag and a timer that clicks a link by script are
    /// stopped as the timer is: none follows the user's click, though WebKit calls the last one a
    /// link activation.
    @MainActor
    func testScriptAndRefreshRedirectsAreStopped() throws {
        for kind in ["script", "meta", "timer-click"] {
            resetState()
            let app = launch(page: "/redirects?kind=\(kind)", arguments: ["-settings.blockRedirects", "YES"])
            Thread.sleep(forTimeInterval: 3)
            XCTAssertNil(report("redirects"), "the \(kind) redirect went through with blocking on")
            app.terminate()
        }
    }

    /// What the user clicks still goes to another site, and a sign-in provider that sends the
    /// user back by itself, by script or by a form it posts, is let through: back to the site the
    /// user came from.
    @MainActor
    func testClickAndSignInRedirectsGoThrough() throws {
        for kind in ["click", "signin", "signin-post"] {
            resetState()
            let app = launch(page: "/redirects?kind=\(kind)", arguments: ["-settings.blockRedirects", "YES"])
            XCUIRemote.shared.press(.select)
            XCTAssertNotNil(
                waitForReport("redirects", timeout: 12) { $0["landed"] == kind }, "\(kind) did not reach its page")
            app.terminate()
        }
    }

    // MARK: The site's own Skip Intro (C23)

    /// The page menu offers the site's own Skip Intro, Next Episode (Turkish, with a countdown) and
    /// Skip Recap (German, in an English app: the page's words count in every language) and presses
    /// them; not a Skip Ad in another site's frame, a link to another site, or a heading.
    @MainActor
    func testPageMenuPressesTheSitesSkipIntro() throws {
        resetState()
        let app = launch(page: "/skip-controls")
        openPageMenu(app)
        let intro = app.buttons["page.offer.skipIntro"].firstMatch
        XCTAssertTrue(intro.waitForExistence(timeout: 4), "the page menu does not offer Skip Intro")
        XCTAssertTrue(app.buttons["page.offer.nextEpisode"].exists, "Sonraki Bölüm is not offered")
        XCTAssertTrue(app.buttons["page.offer.skipRecap"].exists, "German Rückblick überspringen is not offered")
        XCTAssertFalse(app.buttons["page.offer.skipAd"].exists, "an ad frame's Skip Ad is offered")
        moveFocus(app, to: intro)
        XCUIRemote.shared.press(.select)
        XCTAssertEqual(waitForReport("skip-controls") { _ in true }?["pressed"], "intro", "Skip Intro was not pressed")
    }

    /// C23 in another site's frame (2026-12-18): a film site embeds its player from another
    /// site, and its Skip Intro and Next Episode live in that frame. The page menu offers both and
    /// presses Skip Intro there, as the user's click (Trusted Clicks). Not that frame's Skip Ad,
    /// and not the Next Episode of an ad's small frame from the same other site whose video fills
    /// it: an ad's creative draws both.
    @MainActor
    func testPageMenuPressesSkipIntroInAnotherSitesPlayerFrame() throws {
        resetState()
        let app = launch(page: "/skip-controls?framed=1")
        openPageMenu(app)
        let intro = app.buttons["page.offer.skipIntro"].firstMatch
        XCTAssertTrue(intro.waitForExistence(timeout: 6), "the page menu does not offer the player frame's Skip Intro")
        XCTAssertTrue(app.buttons["page.offer.nextEpisode"].exists, "the player frame's Next Episode is not offered")
        XCTAssertFalse(app.buttons["page.offer.skipAd"].exists, "a Skip Ad in another site's frame is offered")
        let container = clearAppLog()
        moveFocus(app, to: intro)
        XCUIRemote.shared.press(.select)
        let pressed = waitForReport("skip-controls") { _ in true }?["pressed"]
        let log = appLog(container).split(separator: "\n").filter { $0.contains(" input ") }
        XCTAssertEqual(pressed, "frame-intro", "the player frame's Skip Intro was not pressed: \(log)")
    }

    // MARK: Video Streams (C20)

    /// A film site's page loads the film, a trailer and, last, a pre-roll, and Play Video would
    /// play the newest stream, the ad. The page menu's Video Streams lists the film first with its
    /// length and size, then the trailer, and leaves the 30-second pre-roll out; the film picked
    /// plays in the native player.
    @MainActor
    func testVideoStreamsFromThePageMenuPlaysTheFilm() throws {
        resetState()
        let app = launch(page: "/stream-choice")
        XCTAssertNotNil(
            waitForReport("stream-choice-page", timeout: 15) { $0["ready"] == "1" },
            "the page did not load its three streams: \(list("stream-choice"))")
        openPageMenu(app)
        let offer = app.buttons["page.offer.chooseStream"].firstMatch
        XCTAssertTrue(offer.waitForExistence(timeout: 4), "the page menu does not offer Video Streams")
        moveFocus(app, to: offer)
        XCUIRemote.shared.press(.select)
        let film = streamRow(app, "1:30:")
        XCTAssertTrue(film.waitForExistence(timeout: 8), "Video Streams does not list the film: \(sheetRows(app))")
        XCTAssertTrue(film.label.contains("720p"), "the film's row does not name its size: \(film.label)")
        XCTAssertTrue(film.label.contains("127.0.0.1"), "the film's row does not name its host: \(film.label)")
        XCTAssertFalse(film.label.contains("/"), "a row shows more of the address than its host: \(film.label)")
        XCTAssertTrue(streamRow(app, "2:0").exists, "Video Streams does not list the trailer")
        XCTAssertFalse(streamRow(app, "0:").exists, "Video Streams lists the 30-second pre-roll")
        XCTAssertLessThan(
            film.frame.minY, streamRow(app, "2:0").frame.minY, "the film is not above the trailer")
        let picked = Date().timeIntervalSince1970
        moveFocus(app, to: film)
        XCUIRemote.shared.press(.select)
        expectFocus(app, notOn: Self.surface, "the native player", timeout: 10)
        XCTAssertNotNil(
            waitForList("stream-choice", timeout: 15) { entry in
                entry["name"] == "film" && entry["file"]?.hasSuffix(".ts") == true
                    && (Double(entry["at"] ?? "") ?? 0) > picked
            }, "the native player did not play the film: \(list("stream-choice"))")
        XCTAssertFalse(
            list("stream-choice").contains { $0["name"] == "ad" && $0["file"]?.hasSuffix(".ts") == true },
            "the ad's segments were fetched")
        pressMenu(app, until: [Self.surface])
    }

    /// Play Video on the same page plays the ad, the browser's own pick. Video Streams in the
    /// transport bar lists it as playing now, with the film above it; the film picked replaces it
    /// in the native player.
    @MainActor
    func testVideoStreamsInThePlayerSwitchesToTheFilm() throws {
        resetState()
        let app = launch(page: "/stream-choice")
        XCTAssertNotNil(
            waitForReport("stream-choice-page", timeout: 15) { $0["ready"] == "1" },
            "the page did not load its three streams: \(list("stream-choice"))")
        openNativePlayer(app)
        XCTAssertNotNil(
            waitForList("stream-choice", timeout: 10) { $0["name"] == "ad" && $0["file"]?.hasSuffix(".ts") == true },
            "Play Video did not play the newest stream, the ad: \(list("stream-choice"))")
        // Paused, the transport bar stays up while its button is found.
        XCUIRemote.shared.press(.playPause)
        Thread.sleep(forTimeInterval: 1.5)
        let button = app.cells["Video Streams"].firstMatch
        XCUIRemote.shared.press(.up)
        Thread.sleep(forTimeInterval: 0.6)
        for _ in 0..<4 where !button.hasFocus {
            XCUIRemote.shared.press(.left)
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertTrue(button.hasFocus, "Video Streams is not in the transport bar")
        XCUIRemote.shared.press(.select)
        let film = streamRow(app, "1:30:")
        XCTAssertTrue(
            film.waitForExistence(timeout: 8), "Video Streams over the player does not list the film: \(sheetRows(app))"
        )
        let ad = streamRow(app, "0:30")
        XCTAssertTrue(ad.exists, "the ad playing now is not listed")
        XCTAssertTrue(ad.label.hasSuffix("Playing now"), "the ad's row does not say it plays now: \(ad.label)")
        let picked = Date().timeIntervalSince1970
        moveFocus(app, to: film)
        XCUIRemote.shared.press(.select)
        XCTAssertNotNil(
            waitForList("stream-choice", timeout: 15) { entry in
                entry["name"] == "film" && entry["file"]?.hasSuffix(".ts") == true
                    && (Double(entry["at"] ?? "") ?? 0) > picked
            }, "the native player did not switch to the film: \(list("stream-choice"))")
        expectFocus(app, notOn: Self.surface, "the native player with the film", timeout: 10)
        pressMenu(app, until: [Self.surface])
    }

    /// The buttons on screen, from one snapshot, for a failure's message.
    @MainActor
    private func sheetRows(_ app: XCUIApplication) -> String {
        app.debugDescription.split(separator: "\n").filter { $0.contains("Button") }.joined(separator: "\n")
    }

    /// A row of the open Video Streams sheet whose label starts with `prefix` (its length).
    @MainActor
    private func streamRow(_ app: XCUIApplication, _ prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    // MARK: Skipping in the native player (C12)

    /// The native player skips with AVKit's own click on the clickpad's right edge (Right), as the
    /// TV app does, and has no skip buttons of ours: the owner had them removed (2026-11-16), since
    /// the edge click already skips 10 s and the TV app shows none. Right once while the video
    /// plays moves it 10 s, and the page gets that position back when the player closes (the page
    /// writes each seek's time into its title). It skips while playing: paused, Right only moves
    /// AVKit's scrub preview until Select confirms it (simulator, tvOS 27.2).
    @MainActor
    func testRightClickSkipsTheNativePlayer() throws {
        let app = launch(page: "/fullscreen?time=1")
        openNativePlayer(app)
        Thread.sleep(forTimeInterval: 1)
        XCUIRemote.shared.press(.right)
        Thread.sleep(forTimeInterval: 1)
        XCUIRemote.shared.press(.playPause)
        Thread.sleep(forTimeInterval: 1)
        XCUIRemote.shared.press(.up)
        Thread.sleep(forTimeInterval: 0.6)
        let buttons = app.cells.matching(NSPredicate(format: "label BEGINSWITH 'Skip '"))
        XCTAssertEqual(buttons.count, 0, "the transport bar still has skip buttons")
        pressMenu(app, until: [Self.surface])
        let title = ToolbarPath.pageTitle(app)
        let seconds = title.components(separatedBy: " at ").last.flatMap { Int($0) } ?? -1
        // Paused about 3 s after the start, so without the skip the page would be back near 4.
        XCTAssertTrue((11...19).contains(seconds), "the page did not get the skipped position back: \(title)")
    }

    // MARK: The video's end (C60)

    /// AVKit on tvOS leaves the player open at the video's end on a black screen with no controls,
    /// until a press (docs/research/2026-12-17-new-user-walkthrough.md, finding 5). The 6 s video
    /// plays to its end with nothing pressed: the player closes by itself, and the page gets its
    /// video back at the end and sees it end, as a site's next-episode or replay screen needs.
    @MainActor
    func testPlayerClosesAtTheVideosEnd() throws {
        let app = launch(page: "/video-end")
        XCTAssertNotNil(
            waitForReport("video-end") { (Double($0["d"] ?? "") ?? 0) > 5 }, "the page's video did not load")
        openNativePlayer(app)
        // The page reports nothing while the player covers it (WebKit suspends it), so a report
        // with the end in it comes only once the player has gone.
        let back = waitForReport("video-end", timeout: 30) { $0["ended"] == "1" }
        let report = try XCTUnwrap(
            back, "the player did not close at the video's end: \(state()?["video-end"] ?? "nothing")")
        XCTAssertEqual(report["t"], "6.0", "the page's video is not at its end")
        XCTAssertEqual(report["paused"], "true", "the page's video plays again after its end")
        // Back on the browser: the toolbar the player was opened from, or the page.
        FocusLook.wait(app, "the browser after the video's end", timeout: 5) {
            $0 == Self.surface || $0.hasPrefix("toolbar.")
        }
    }

    // MARK: Remembered player choices (C15)

    /// Turkish subtitles chosen in the player come back by themselves when the next video opens,
    /// though the page shows none.
    @MainActor
    func testChosenSubtitleLanguageIsRemembered() throws {
        // Nothing remembered from an earlier run: the player starts with subtitles off.
        let app = launch(page: "/player-choices", arguments: ["-settings.playerChoices", ""])
        openNativePlayer(app)
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(app.staticTexts["Turkish subtitle"].exists, "subtitles showed before any was chosen")
        let subtitles = app.cells["Subtitles"].firstMatch
        XCUIRemote.shared.press(.up)
        Thread.sleep(forTimeInterval: 0.6)
        for _ in 0..<4 where !subtitles.hasFocus {
            XCUIRemote.shared.press(.left)
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertTrue(subtitles.hasFocus, "Subtitles is not in the transport bar")
        XCUIRemote.shared.press(.select)
        let turkish = app.cells.matching(NSPredicate(format: "label BEGINSWITH 'Türkçe'")).firstMatch
        XCTAssertTrue(turkish.waitForExistence(timeout: 3), "no Türkçe in the Subtitles menu")
        moveFocus(app, to: turkish)
        XCUIRemote.shared.press(.select)
        let line = app.staticTexts["Turkish subtitle"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 5), "Türkçe did not show")
        pressMenu(app, until: [Self.surface])
        openNativePlayer(app)
        XCTAssertTrue(
            app.staticTexts["Turkish subtitle"].firstMatch.waitForExistence(timeout: 6),
            "the next video did not start with the remembered language")
        pressMenu(app, until: [Self.surface])
    }

    // MARK: Full Screen Like an iPhone

    /// A film site's player adds its subtitles as a `<track>` only on an iPhone: a touch device whose
    /// element full screen is off, with a video that has `webkitEnterFullscreen`. The track stays
    /// hidden until `webkitbeginfullscreen`, when the page shows it. With Full Screen Like an iPhone
    /// (on by default) the page takes that path, the browser tells it when the native player opens,
    /// and the player starts on the page's Turkish track without the Subtitles menu
    /// (docs/bugs/2026-12-13-script-drawn-subtitles-not-in-native-player.md). Off in the menu still
    /// turns them off, and closing the player tells the page its video left full screen.
    @MainActor
    func testIPhoneOnlySubtitlesShowWithoutTheMenu() throws {
        resetState()
        let app = launch(page: "/iphone-subtitles", arguments: ["-settings.playerChoices", ""])
        let load = try XCTUnwrap(
            waitForIPhoneReport { $0["event"] == "load" }, "the page did not report: \(iPhoneReports())")
        XCTAssertEqual(load["way"], "track", "the page did not take the iPhone path: \(load)")
        XCTAssertEqual(load["fullscreenEnabled"], "false", "\(load)")
        openNativePlayer(app)
        let begin = waitForIPhoneReport { $0["event"] == "webkitbeginfullscreen" }
        XCTAssertNotNil(begin, "the page was not told its video went full screen: \(iPhoneReports())")
        XCTAssertEqual(
            begin?["displaying"], "true", "webkitDisplayingFullscreen disagrees with the event: \(begin ?? [:])")
        XCTAssertEqual(begin?["presentation"], "fullscreen", "webkitPresentationMode disagrees: \(begin ?? [:])")
        let line = app.staticTexts["Turkish subtitle"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 6), "the page's Turkish track did not start on")
        // Off in the Subtitles menu turns them off.
        let subtitles = app.cells["Subtitles"].firstMatch
        XCUIRemote.shared.press(.up)
        Thread.sleep(forTimeInterval: 0.6)
        for _ in 0..<4 where !subtitles.hasFocus {
            XCUIRemote.shared.press(.left)
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertTrue(subtitles.hasFocus, "Subtitles is not in the transport bar")
        XCUIRemote.shared.press(.select)
        let off = app.cells.matching(NSPredicate(format: "label BEGINSWITH 'Off'")).firstMatch
        XCTAssertTrue(off.waitForExistence(timeout: 3), "no Off in the Subtitles menu")
        moveFocus(app, to: off)
        XCUIRemote.shared.press(.select)
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: line)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 5), .completed, "Off left the Turkish subtitles on")
        pressMenu(app, until: [Self.surface])
        let end = waitForIPhoneReport { $0["event"] == "webkitendfullscreen" }
        XCTAssertNotNil(end, "the page was not told its video left full screen: \(iPhoneReports())")
        XCTAssertEqual(end?["displaying"], "false", "\(end ?? [:])")
        XCTAssertEqual(end?["presentation"], "inline", "\(end ?? [:])")
    }

    /// A film site embeds its player from another site, where the main frame's script cannot
    /// reach the video. Play Video then asks the frames that reported media, so the player gets
    /// the frame's track and the frame hears both events (on the Apple TV, 2026-12-13, Play Video
    /// played the frame's captured stream with no tracks, and the owner saw no subtitles).
    @MainActor
    func testIPhoneOnlySubtitlesInAFrameFromAnotherSite() throws {
        resetState()
        let app = launch(page: "/iphone-subtitles?framed=1", arguments: ["-settings.playerChoices", ""])
        let load = try XCTUnwrap(
            waitForIPhoneReport { $0["event"] == "load" }, "the frame did not report: \(iPhoneReports())")
        XCTAssertEqual(load["way"], "track", "the frame did not take the iPhone path: \(load)")
        openNativePlayer(app)
        XCTAssertNotNil(
            waitForIPhoneReport { $0["event"] == "webkitbeginfullscreen" },
            "the frame was not told its video went full screen: \(iPhoneReports())")
        XCTAssertTrue(
            app.staticTexts["Turkish subtitle"].firstMatch.waitForExistence(timeout: 6),
            "the frame's Turkish track did not start on")
        pressMenu(app, until: [Self.surface])
        XCTAssertNotNil(
            waitForIPhoneReport { $0["event"] == "webkitendfullscreen" },
            "the frame was not told its video left full screen: \(iPhoneReports())")
    }

    /// With the setting off, element full screen answers on as WebKit's does, the page draws its
    /// subtitles itself from the file it fetched, and gets no begin event. Until 2026-12-16 the
    /// player then showed no subtitles, what the setting fixed; now it offers the file the page
    /// fetched (`FetchedSubtitles`), and starts with it, the one the page drew.
    @MainActor
    func testWithoutIPhoneFullScreenTheFetchedFileStillShows() throws {
        resetState()
        let app = launch(
            page: "/iphone-subtitles",
            arguments: ["-settings.playerChoices", "", "-settings.fullScreenLikeIPhone", "NO"])
        let load = try XCTUnwrap(
            waitForIPhoneReport { $0["event"] == "load" }, "the page did not report: \(iPhoneReports())")
        XCTAssertEqual(load["way"], "drawn", "\(load)")
        XCTAssertEqual(load["fullscreenEnabled"], "true", "\(load)")
        Thread.sleep(forTimeInterval: 1)
        openNativePlayer(app)
        XCTAssertTrue(
            app.staticTexts["Turkish subtitle"].firstMatch.waitForExistence(timeout: 6),
            "the file the page fetched and drew did not start on")
        pressMenu(app, until: [Self.surface])
        XCTAssertFalse(
            iPhoneReports().contains { $0["event"] != "load" },
            "the page heard full-screen events with the setting off: \(iPhoneReports())")
    }

    /// An HLS stream with a subtitle rendition, with the setting on: the begin event and the page's
    /// text tracks must not get in the way of the stream's own subtitles, which still load through
    /// the browser. Here WebKit's own player in the page has shown the rendition and loaded its cue
    /// before the hand-off. That track is WebKit's, not the page's, so it must not beat the
    /// remembered English and keep the player from asking for the stream's subtitle playlist. It
    /// did about half the time, depending on whether WebKit got there first
    /// (docs/bugs/2026-12-14-hls-subtitle-race.md); the test now waits until it has.
    @MainActor
    func testHLSSubtitleRenditionWithIPhoneFullScreen() throws {
        let app = launch(page: "/wk-fullscreen?src=hls", arguments: Self.englishStreamSubtitles)
        let page = waitForReport("wk-fullscreen") { ($0["tracks"] ?? "").hasPrefix("subtitles:English:en:showing:1:") }
        XCTAssertNotNil(
            page, "WebKit did not show the stream's subtitles in the page: \(state()?["wk-fullscreen"] ?? "")")
        resetState()
        openNativePlayer(app)
        try expectStreamSubtitlesThroughTheBrowser(app)
    }

    /// The other side of the same race: WebKit's own player is refused the subtitle playlist, so the
    /// page's track has no cues when the player opens. The stream's subtitles load through the
    /// browser all the same.
    @MainActor
    func testHLSSubtitleRenditionBeforeWebKitLoadsIt() throws {
        let app = launch(page: "/wk-fullscreen?src=hls&webkit-subs=refuse", arguments: Self.englishStreamSubtitles)
        let page = waitForReport("wk-fullscreen") { ($0["tracks"] ?? "").hasPrefix("subtitles:English:en:") }
        XCTAssertNotNil(page, "the page has no subtitle track: \(state()?["wk-fullscreen"] ?? "")")
        XCTAssertFalse(
            page?["tracks"]?.hasPrefix("subtitles:English:en:showing:1:") ?? true, "WebKit loaded the cue anyway")
        resetState()
        openNativePlayer(app)
        try expectStreamSubtitlesThroughTheBrowser(app)
    }

    /// The player asked for the stream's subtitle playlist through the browser's loader: no
    /// AVFoundation session header, which WebKit's own player in the page sends.
    @MainActor
    private func expectStreamSubtitlesThroughTheBrowser(_ app: XCUIApplication) throws {
        let seen = try waitForMedia {
            $0.contains { ($0["path"] ?? "").hasPrefix("/schemes/subtitles.m3u8") && $0["session"] == "" }
        }
        pressMenu(app, until: [Self.surface])
        XCTAssertTrue(
            seen.contains { ($0["path"] ?? "").hasPrefix("/schemes/master.m3u8?kind=stream-subtitles") },
            "not the stream: \(seen)")
    }

    // MARK: A wrapper around another site's player frame, and subtitles the page fetched

    /// A film site's page wraps another site's player frame and asks full screen for the wrapper,
    /// which holds no video: the video is in the frame, out of the page's reach. The frame's video
    /// must open, with its track and its full-screen events; not the page's own muted preview,
    /// the document's first video, which the request used to fall back to
    /// (docs/research/2026-12-13-tracked-sources.md, item 2).
    @MainActor
    func testWrapperOfAPlayerFrameOpensTheFramesVideo() throws {
        try expectWrappedFrameOpens(page: "/wrapped-player?anyclick=1&decoy=1")
    }

    /// The same with the player one frame deeper, inside the wrapper's frame.
    @MainActor
    func testWrapperOfANestedPlayerFrameOpensItsVideo() throws {
        try expectWrappedFrameOpens(page: "/wrapped-player?anyclick=1&nested=1")
    }

    @MainActor
    private func expectWrappedFrameOpens(page: String) throws {
        resetState()
        let app = launch(page: page, arguments: ["-settings.playerChoices", ""])
        XCTAssertNotNil(
            waitForList("wrapped-player") { $0["from"] == "frame" && $0["event"] == "load" },
            "the player frame did not load: \(list("wrapped-player"))")
        // The page asks full screen for its wrapper on a click anywhere but a button.
        XCUIRemote.shared.press(.select)
        expectFocus(app, notOn: Self.surface, "the native player for the wrapper's request", timeout: 10)
        XCTAssertNotNil(
            waitForList("wrapped-player") { $0["from"] == "frame" && $0["event"] == "webkitbeginfullscreen" },
            "the frame was not told its video went full screen: \(list("wrapped-player"))")
        XCTAssertTrue(
            app.staticTexts["First subtitle line"].firstMatch.waitForExistence(timeout: 8),
            "the frame's shown track did not start on: the player did not take the frame's video")
        pressMenu(app, until: [Self.surface])
        XCTAssertNotNil(
            waitForList("wrapped-player") { $0["from"] == "frame" && $0["event"] == "webkitendfullscreen" },
            "the frame was not told its video left full screen: \(list("wrapped-player"))")
    }

    /// A film site's player fetched its subtitle file by script and drew it itself, so the video had
    /// no track and the native player showed none
    /// (docs/bugs/2026-12-13-script-drawn-subtitles-not-in-native-player.md). The file the page
    /// fetched now starts on in the player, fetched again with the page as its Referer; the seek
    /// previews it fetched as WebVTT are not offered.
    @MainActor
    func testSubtitlesThePageFetchedShowInTheNativePlayer() throws {
        let fetched = try expectFetchedSubtitles(page: "/fetched-subtitles", line: "Fetched line one")
        let again = fetched.filter { ($0["path"] ?? "") == "/fetched-subs/s" }
        XCTAssertEqual(again.count, 2, "the page's fetch, then the player's: \(fetched)")
        XCTAssertTrue(again.last?["referer"]?.contains("/fetched-subtitles") ?? false, "\(again)")
        XCTAssertEqual(
            fetched.filter { ($0["path"] ?? "").hasSuffix("thumbs.vtt") }.count, 1, "previews fetched again: \(fetched)"
        )
    }

    /// The same from a frame of another site, read with XMLHttpRequest, in SubRip: the file is the
    /// frame's, so the player's request carries the frame's address as its Referer.
    @MainActor
    func testSubRipAFrameFetchedShowsWithTheFramesReferer() throws {
        let fetched = try expectFetchedSubtitles(
            page: "/fetched-subtitles?framed=1&via=xhr&file=srt", line: "Fetched SubRip line")
        let again = fetched.filter { ($0["path"] ?? "") == "/fetched-subs/film.srt" }
        XCTAssertEqual(again.count, 2, "\(fetched)")
        let frameHost = again.first?["host"] ?? "-"
        XCTAssertTrue(
            again.last?["referer"]?.contains("\(frameHost)/fetched-subtitles") ?? false,
            "not the frame's Referer: \(again)")
    }

    /// A page that fetches its file and also gives the video a `<track>` of it: the menu lists the
    /// page's own track once, not the file a second time.
    @MainActor
    func testFetchedFileWithAPageTrackIsOfferedOnce() throws {
        resetState()
        let app = launch(page: "/fetched-subtitles?file=vtt&track=1", arguments: ["-settings.playerChoices", ""])
        let container = clearAppLog()
        XCTAssertNotNil(waitForList("fetched-subtitles") { $0["event"] == "drawn" }, "\(list("fetched-subtitles"))")
        openNativePlayer(app)
        Thread.sleep(forTimeInterval: 2)
        pressMenu(app, until: [Self.surface])
        let log = appLog(container)
        XCTAssertTrue(
            log.contains("Native player: the page fetched 1 subtitle file(s)"), "no fetched file reached the player")
        XCTAssertTrue(
            log.contains("Native player: the page fetched 1 subtitle file(s); 0 offered beside 1 track(s) of its own"),
            "the fetched file was offered beside the page's own track")
    }

    // MARK: Caption lists of page players (C14)

    /// JW Player, video.js and PlayerJS draw the language shown from the one file they fetched and
    /// keep the rest of their list to themselves (2026-12-18). Each stand-in, in a frame from
    /// another site, shows Turkish and fetched only that file; with English remembered, the native
    /// player starts on the English file only the player's list names, fetched with the frame's
    /// Referer. Before, it had the fetched Turkish file alone, with no name.
    @MainActor
    func testCaptionsOfAFramedJWLikePlayerReachTheNativePlayer() throws {
        try expectPlayerCaptions(player: "jw")
    }

    @MainActor
    func testCaptionsOfAFramedVideoJSLikePlayerReachTheNativePlayer() throws {
        try expectPlayerCaptions(player: "videojs")
    }

    @MainActor
    func testCaptionsOfAFramedPlayerJSSetupReachTheNativePlayer() throws {
        try expectPlayerCaptions(player: "playerjs")
    }

    @MainActor
    private func expectPlayerCaptions(player: String) throws {
        resetState()
        let app = launch(page: "/player-captions?player=\(player)&framed=1", arguments: Self.englishStreamSubtitles)
        let container = clearAppLog()
        let drawn = waitForList("player-captions") { $0["event"] == "drawn" }
        XCTAssertEqual(drawn?["tracks"], "0", "the stand-in gave its video a track: \(list("player-captions"))")
        XCTAssertFalse(
            list("player-subs").contains { $0["path"] == "/player-subs/en.vtt" },
            "the page fetched the English file itself: \(list("player-subs"))")
        openNativePlayer(app)
        XCTAssertTrue(
            app.staticTexts["English player line"].firstMatch.waitForExistence(timeout: 8),
            "the English file of the player's list did not start: \(list("player-subs"))")
        pressMenu(app, until: [Self.surface])
        let log = appLog(container)
        XCTAssertTrue(
            log.contains("Native player: the page's player (\(player)) lists 2 subtitle file(s); 2 offered"),
            "the player's list did not reach the native player")
        let english = list("player-subs").filter { $0["path"] == "/player-subs/en.vtt" }
        let frameHost = english.first?["host"] ?? "-"
        XCTAssertTrue(
            english.last?["referer"]?.contains("\(frameHost)/player-captions") ?? false,
            "not the frame's Referer: \(english)")
    }

    @MainActor
    private func expectFetchedSubtitles(page: String, line: String) throws -> [[String: String]] {
        resetState()
        let app = launch(page: page, arguments: ["-settings.playerChoices", ""])
        let drawn = waitForList("fetched-subtitles") { $0["event"] == "drawn" }
        XCTAssertEqual(drawn?["tracks"], "0", "the page gave its video a track: \(list("fetched-subtitles"))")
        openNativePlayer(app)
        XCTAssertTrue(
            app.staticTexts[line].firstMatch.waitForExistence(timeout: 8),
            "the file the page fetched did not start on: \(list("fetched-subs"))")
        pressMenu(app, until: [Self.surface])
        return list("fetched-subs")
    }

    /// A list a page or the server keeps in `/test-state`.
    private func list(_ name: String) -> [[String: String]] {
        (state()?[name] as? [[String: Any]] ?? []).map { $0.compactMapValues { $0 as? String } }
    }

    private func waitForList(
        _ name: String, timeout: TimeInterval = 10, _ accepts: ([String: String]) -> Bool
    ) -> [String: String]? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let entry = list(name).first(where: accepts) { return entry }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        return nil
    }

    // MARK: Subtitles that come after the native player opened

    /// When You Start a Video opened the native player as a film site's play button started the
    /// video, before the site's player had fetched its subtitle file, and that opening had none
    /// (Apple TV, 2026-12-17). Subtitles that come while the player shows the video now reach it
    /// and turn on, nothing showing yet and the viewer having picked nothing.
    @MainActor
    func testFetchedFileAfterTheStartReachesTheOpenPlayer() throws {
        try expectLateSubtitles(kind: "fetch", line: "Late fetched line", logs: "(1 fetched), turned on")
    }

    /// The same for a `<track>` the page adds a second after its video started.
    @MainActor
    func testTrackAddedAfterTheStartReachesTheOpenPlayer() throws {
        try expectLateSubtitles(kind: "track", line: "Late track line", logs: "(0 fetched), turned on")
    }

    /// Full Screen Like an iPhone: a player that adds its track a second after
    /// `webkitbeginfullscreen`, not at once, gets it into the player too.
    @MainActor
    func testTrackAddedAfterTheBeginEventReachesTheOpenPlayer() throws {
        try expectLateSubtitles(kind: "begin", line: "Late track line", logs: "(0 fetched), turned on")
    }

    /// A page that fetched its file and then added its own track of it: the menu keeps the
    /// track and drops the fetched copy, so the subtitles are listed once, and they stay on.
    @MainActor
    func testOwnTrackAfterTheFetchedFileTakesItsPlace() throws {
        try expectLateSubtitles(
            kind: "both", line: "Late fetched line", logs: "(0 fetched), the fetched copies gone, turned on",
            waitsFor: "added")
    }

    /// A player that fetches its file as its video starts: the video was read at the play event and
    /// the file came before the player opened, so no change came after it. The bridge posts the
    /// video once as the player opens (on the Apple TV, 2026-12-17, the film site's file came that
    /// way).
    @MainActor
    func testFetchedFileAtTheStartReachesTheOpenPlayer() throws {
        try expectLateSubtitles(
            kind: "atplay", line: "Late fetched line", logs: "(1 fetched), turned on", waitsFor: "fetched")
    }

    /// Full Screen Like an iPhone: a track added inside the `webkitbeginfullscreen` listener came
    /// after the player read the video's tracks, and was lost.
    @MainActor
    func testTrackAddedInTheBeginEventReachesTheOpenPlayer() throws {
        try expectLateSubtitles(kind: "onbegin", line: "Late track line", logs: "(0 fetched), turned on")
    }

    @MainActor
    private func expectLateSubtitles(kind: String, line: String, logs: String, waitsFor: String? = nil) throws {
        resetState()
        // No remembered choice: an Off another test remembered for this site would rightly leave
        // them off.
        let app = launch(
            page: "/late-subtitles?kind=\(kind)",
            arguments: ["-settings.videoStart", "native", "-settings.playerChoices", ""])
        let container = clearAppLog()
        // The page's Go button fills the screen, under the pointer.
        XCUIRemote.shared.press(.select)
        expectFocus(app, notOn: Self.surface, "the native player as the video starts", timeout: 10)
        XCTAssertNotNil(
            waitForList("late-subtitles", timeout: 8) {
                $0["event"] == (waitsFor ?? (kind == "fetch" ? "fetched" : "added"))
            },
            "the page did not get its subtitles: \(list("late-subtitles"))")
        let shows = app.staticTexts[line].firstMatch.waitForExistence(timeout: 8)
        let log = appLog(container)
        let lines = log.split(separator: "\n").filter { $0.contains("Native player") || $0.contains("native player") }
        pressMenu(app, until: [Self.surface])
        XCTAssertTrue(shows, "the subtitles that came after the player opened did not show: \(lines.suffix(8))")
        XCTAssertTrue(
            log.contains("arrived after it opened \(logs)"), "the log did not say \(logs): \(lines.suffix(8))")
    }

    /// A seeded remembered Off, as a plist string: the argument domain would read a bare `{...}`
    /// as a dictionary.
    private static let rememberedOff = [
        "-settings.rememberSubtitleLanguage", "YES", "-settings.playerChoices", #""{\"t\":\"off\",\"p\":[]}""#,
    ]

    /// A remembered Off keeps the track a page shows on `webkitbeginfullscreen` off: when the viewer
    /// picked Off, subtitles stay off until they turn them on (owner, 2026-12-17). For one night
    /// that track won over a remembered Off (cf83ec94), since a film site shows it there only while
    /// its own subtitle switch is on; the owner chose the viewer's Off. The log names the rule, so
    /// the missing lines are not mistaken for a page without subtitles.
    @MainActor
    func testRememberedOffKeepsTheBeginTrackOff() throws {
        resetState()
        let app = launch(page: "/iphone-subtitles", arguments: Self.rememberedOff)
        XCTAssertNotNil(waitForIPhoneReport { $0["event"] == "load" }, "the page did not report: \(iPhoneReports())")
        let container = clearAppLog()
        openNativePlayer(app)
        XCTAssertNotNil(
            waitForIPhoneReport { $0["event"] == "webkitbeginfullscreen" },
            "the page was not told its video went full screen: \(iPhoneReports())")
        let shows = app.staticTexts["Turkish subtitle"].firstMatch.waitForExistence(timeout: 4)
        let log = appLog(container)
        let lines = log.split(separator: "\n").filter { $0.contains("Native player") }
        pressMenu(app, until: [Self.surface])
        XCTAssertFalse(shows, "the page's begin track showed over a remembered Off")
        XCTAssertTrue(
            log.contains("Native player: 1 page subtitle track(s), starts off: remembered Off"),
            "the log did not say the remembered Off kept them off: \(lines.suffix(8))")
    }

    /// Tracks the page does not show still respect a remembered Off, and the log says that was it,
    /// not a page without subtitles.
    @MainActor
    func testRememberedOffKeepsTracksThePageDoesNotShowOff() throws {
        resetState()
        let app = launch(page: "/player-choices", arguments: Self.rememberedOff)
        let container = clearAppLog()
        openNativePlayer(app)
        let shows = app.staticTexts["Turkish subtitle"].firstMatch.waitForExistence(timeout: 3)
        let log = appLog(container)
        let lines = log.split(separator: "\n").filter { $0.contains("Native player") }
        pressMenu(app, until: [Self.surface])
        XCTAssertFalse(shows, "subtitles showed under a remembered Off")
        XCTAssertTrue(
            log.contains("page subtitle track(s), starts off: remembered Off"),
            "the log did not say the remembered Off kept them off: \(lines.suffix(8))")
    }

    private func iPhoneReports() -> [[String: String]] {
        (state()?["iphone-subtitles"] as? [[String: Any]] ?? []).map { $0.compactMapValues { $0 as? String } }
    }

    private func waitForIPhoneReport(
        timeout: TimeInterval = 10, _ accepts: ([String: String]) -> Bool
    ) -> [String: String]? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let report = iPhoneReports().first(where: accepts) { return report }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        return nil
    }

    // MARK: Other apps (C21, YouTube), with the test opener

    /// Open in Infuse is in Share's Open In group, not in the page menu (owner, 2026-11-15): it hands
    /// the page to another app rather than acting on it. It hands Infuse the video's address and the
    /// page's time.
    @MainActor
    func testOpenInInfuseHandsOverTheVideo() throws {
        let app = launch(page: "/video", arguments: ["-WBTestAppOpener", "YES"])
        openPageMenu(app)
        XCTAssertFalse(
            app.buttons["page.offer.openInInfuse"].exists, "the page menu still offers Open in Infuse")
        XCUIRemote.shared.press(.menu)
        Thread.sleep(forTimeInterval: 1)
        openShareMenu(app)
        let infuse = app.buttons["share.openInInfuse"].firstMatch
        XCTAssertTrue(infuse.waitForExistence(timeout: 4), "Share does not offer Open in Infuse")
        XCTAssertEqual(infuse.value as? String, "Without the site's sign-in", "the row does not say what stays behind")
        moveFocus(app, to: infuse)
        XCUIRemote.shared.press(.select)
        let opened = app.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH 'App: infuse://x-callback-url/play?url='")
        )
        .firstMatch
        XCTAssertTrue(opened.waitForExistence(timeout: 4), "Infuse was not opened")
        XCTAssertTrue(opened.label.contains("test.mp4"), opened.label)
    }

    /// Can't Play This Video offers Infuse too.
    @MainActor
    func testCantPlayThisVideoOffersInfuse() throws {
        let app = launch(page: "/broken-video", arguments: ["-WBTestAppOpener", "YES"])
        openNativePlayer(app)
        let infuse = app.buttons["Open in Infuse"].firstMatch
        XCTAssertTrue(infuse.waitForExistence(timeout: 10), "Can't Play This Video has no Open in Infuse")
        moveFocus(app, to: infuse)
        XCUIRemote.shared.press(.select)
        let opened = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'App: infuse://'")).firstMatch
        XCTAssertTrue(opened.waitForExistence(timeout: 5), "Infuse was not opened")
    }

    /// YouTube's own Open App button opens the YouTube app at its video when clicked; the same
    /// address tried by a timer opens nothing.
    @MainActor
    func testYouTubeOpenAppButtonOpensTheApp() throws {
        var app = launch(page: "/youtube-open", arguments: ["-WBTestAppOpener", "YES"])
        XCUIRemote.shared.press(.select)
        let opened = app.staticTexts["App: youtube://www.youtube.com/watch?v=dQw4w9WgXcQ"].firstMatch
        XCTAssertTrue(opened.waitForExistence(timeout: 4), "the YouTube app was not opened")
        app.terminate()
        app = launch(page: "/youtube-open?timer=1", arguments: ["-WBTestAppOpener", "YES"])
        Thread.sleep(forTimeInterval: 2.5)
        XCTAssertFalse(
            app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'App: '")).firstMatch.exists,
            "a timer opened the YouTube app")
    }

    /// Share from the toolbar's Share button; Open in Infuse joins its rows after the page answers.
    @MainActor
    private func openShareMenu(_ app: XCUIApplication) {
        ToolbarPath.raise(app)
        let control = app.buttons["toolbar.share"].firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 3), "no Share button")
        moveFocus(app, to: control)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["share.qrCode"].firstMatch.waitForExistence(timeout: 3), "Share did not open")
        Thread.sleep(forTimeInterval: 1)
    }

    // MARK: A blocked page says so (C25)

    /// Guest (memory only, so nothing is left behind) with `/blocked-page/target` in My Filters,
    /// passed as the profile's record: the rule converts at launch and compiles after the lists.
    @MainActor
    private func launchWithBlockedTarget() -> XCUIApplication {
        let record = Data(#"{"t":"/blocked-page/target","on":true}"#.utf8)
        return launch(
            page: "/blocked-page",
            arguments: [
                "-WBProfile", "guest", "-blocking.myFilters",
                "<" + record.map { String(format: "%02x", $0) }.joined() + ">",
            ])
    }

    /// Selects the link in the middle of `/blocked-page`, under the pointer that starts there,
    /// until the blocked page shows. On a fresh install My Filters' list compiles after every
    /// block list (about 20 s in the simulator), so until then the target opens: Back, and again.
    @MainActor
    private func openBlockedLink(_ app: XCUIApplication) {
        // The sentence that names what blocked it, found by its identifier (looking the title up
        // by its text found nothing, though the screen showed it).
        let named = app.staticTexts["error.blockedBy"].firstMatch
        for _ in 0..<12 {
            resetState()
            XCUIRemote.shared.press(.select)
            if named.waitForExistence(timeout: 4) {
                resetState()
                return
            }
            // Since the reset, however long ago: `report` takes only the last 3 s.
            guard state()?["blocked-page"] != nil else { break }
            pressMenu(app, until: [Self.surface])
            Thread.sleep(forTimeInterval: 3)
        }
        XCTFail("no blocked page (the target \(state()?["blocked-page"] == nil ? "did not load either" : "loaded"))")
    }

    /// A page My Filters stopped gets the browser's own screen, not "Can't Open the Page" with a
    /// Reload that is blocked again: it names the owner's rule, Go Back holds focus, and Allow
    /// This Website opens the page.
    @MainActor
    func testBlockedPageNamesTheRuleAndAllowOpensIt() throws {
        resetState()
        let app = launchWithBlockedTarget()
        openBlockedLink(app)
        let named = app.staticTexts["error.blockedBy"].firstMatch
        XCTAssertTrue(named.exists, "the blocked page does not say what blocked it")
        XCTAssertTrue(named.label.contains("/blocked-page/target") && named.label.contains("My Filters"), named.label)
        XCTAssertFalse(app.buttons["error.reload"].exists, "Reload would only be blocked again")
        expectFocus(app, on: "error.goBack", "the blocked page")
        XCTAssertNil(state()?["blocked-page"], "the blocked page loaded")
        let allow = app.buttons["error.allowSite"].firstMatch
        moveFocus(app, to: allow)
        XCUIRemote.shared.press(.select)
        XCTAssertEqual(
            waitForReport("blocked-page") { $0["landed"] == "1" }?["landed"], "1", "Allow This Website did not open it")
        app.terminate()
    }

    /// The page menu offers the same Allow above Zoom, as it offers a stopped redirect, and it
    /// opens the page too.
    @MainActor
    func testPageMenuOffersAllowOnTheBlockedPage() throws {
        resetState()
        let app = launchWithBlockedTarget()
        openBlockedLink(app)
        openPageMenu(app)
        let offer = app.buttons["page.offer.allowBlockedSite"].firstMatch
        XCTAssertTrue(offer.exists, "the page menu does not offer Allow This Website")
        moveFocus(app, to: offer)
        XCUIRemote.shared.press(.select)
        XCTAssertEqual(
            waitForReport("blocked-page") { $0["landed"] == "1" }?["landed"], "1", "the menu's Allow did not open it")
        app.terminate()
    }

    /// Go Back keeps the block: the page before shows again and the blocked one never loads.
    @MainActor
    func testGoBackLeavesTheBlockedPage() throws {
        resetState()
        let app = launchWithBlockedTarget()
        openBlockedLink(app)
        expectFocus(app, on: "error.goBack", "the blocked page")
        XCUIRemote.shared.press(.select)
        expectFocus(app, on: Self.surface, "the page before the blocked one")
        XCTAssertFalse(app.staticTexts["error.blockedBy"].exists, "the blocked page is still on screen")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertNil(state()?["blocked-page"], "Go Back opened the blocked page")
        app.terminate()
    }

    /// The page menu from the toolbar's page menu control.
    @MainActor
    private func openPageMenu(_ app: XCUIApplication) {
        ToolbarPath.raise(app)
        let control = app.buttons["toolbar.pageMenu"].firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 3), "no page menu control")
        moveFocus(app, to: control)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["page.zoomIn"].firstMatch.waitForExistence(timeout: 3), "the page menu did not open")
        // The page's own rows join after the scan.
        Thread.sleep(forTimeInterval: 1)
    }

    // MARK: Helpers

    /// The current delay as the open Subtitle Delay menu shows it under Reset ("Now -0.5 sec").
    @MainActor
    private func shownDelay(_ app: XCUIApplication) -> String {
        let now = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Now '")).firstMatch
        XCTAssertTrue(now.waitForExistence(timeout: 2), "the menu does not show the delay")
        return now.label
    }

    /// `/subtitle-delay`'s track loaded and shown in the page: the native player starts with the
    /// track the page shows, and with subtitles off when the page shows none, which is what "no
    /// subtitle line" would look like (docs/bugs/2026-11-15-ui-subtitle-delay-no-cue.md).
    @MainActor
    private func waitForShownLateTrack() {
        XCTAssertNotNil(
            waitForReport("subtitle-delay") { $0["ready"] == "2" && $0["mode"] == "showing" },
            "WebKit did not load and show the page's subtitle track: \(report("subtitle-delay") ?? [:])")
    }

    /// Pauses the native player once a cue of `/subtitle-delay` shows; the transport bar stays.
    @MainActor
    private func pauseOnCue(_ app: XCUIApplication) throws {
        let cue = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'At '")).firstMatch
        XCTAssertTrue(cue.waitForExistence(timeout: 8), "no subtitle line in the native player")
        XCUIRemote.shared.press(.playPause)
        Thread.sleep(forTimeInterval: 1.5)
    }

    /// N of the cue on screen, "At N s".
    @MainActor
    private func cueNumber(_ app: XCUIApplication) throws -> Int {
        let cue = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'At '")).firstMatch
        let label = cue.exists ? cue.label : ""
        return try XCTUnwrap(Int(label.dropFirst(3).prefix { $0.isNumber }), "no cue to read: '\(label)'")
    }

    /// Opens the transport bar's Subtitle Delay menu: Up from the progress bar reaches the
    /// Subtitles button, Right the next one. Left and Right on the progress bar would scrub.
    @MainActor
    private func openSubtitleDelayMenu(_ app: XCUIApplication) {
        let button = app.cells["Subtitle Delay"].firstMatch
        if !button.hasFocus {
            XCUIRemote.shared.press(.up)
            Thread.sleep(forTimeInterval: 0.6)
            for _ in 0..<4 where !button.hasFocus {
                XCUIRemote.shared.press(.right)
                Thread.sleep(forTimeInterval: 0.6)
            }
        }
        XCTAssertTrue(button.hasFocus, "Subtitle Delay is not in the transport bar")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(menuItem(app, "Earlier").waitForExistence(timeout: 3), "the Subtitle Delay menu did not open")
    }

    /// An item of the open menu that takes focus. AVKit lists each item twice; the one that takes
    /// focus has its image's name after a comma ("Earlier, remove").
    @MainActor
    private func menuItem(_ app: XCUIApplication, _ title: String) -> XCUIElement {
        app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", title + ",")).firstMatch
    }

    /// Chooses `item` in the Subtitle Delay menu; the menu closes after each choice.
    @MainActor
    private func chooseSubtitleDelay(_ app: XCUIApplication, _ item: String) {
        openSubtitleDelayMenu(app)
        let cell = menuItem(app, item)
        moveFocus(app, to: cell)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(cell.waitForNonExistence(timeout: 3), "the menu stayed open after \(item)")
    }

    static let surface = "browser.surface"

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    private var port: Int { URL(string: server)?.port ?? 80 }

    @MainActor
    private func launch(page: String, arguments: [String] = []) -> XCUIApplication {
        XCTAssertNotNil(state(), "No test server answers at \(server); start scripts/test-server.py (docs/testing.md)")
        let app = XCUIApplication()
        // These tests aim with the pointer, which starts in the middle of the screen; smart focus,
        // the default since stage 6c, has its own tests (SmartFocusTests), and a test here that
        // needs it passes its own Pointer Mode.
        let surface = arguments.contains("-settings.pointerMode") ? [] : ["-settings.pointerMode", "pointer"]
        app.launchArguments =
            TestLaunch.arguments + ["-settings.showHints", "NO", "-settings.restoreTabs", "NO"] + surface + [
                "-WBOpenURL", server + page,
            ]
            + arguments
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        expectFocus(app, on: Self.surface, "the page after launch", timeout: 10)
        Thread.sleep(forTimeInterval: 1.5)
        return app
    }

    /// Opens the native player with the toolbar's Play Video (a held Play/Pause over playing media
    /// raises the toolbar instead).
    @MainActor
    private func openNativePlayer(_ app: XCUIApplication) {
        ToolbarPath.raise(app)
        let offer = app.buttons["toolbar.pageOffer"].firstMatch
        XCTAssertTrue(offer.waitForExistence(timeout: 5), "no Play Video in the toolbar")
        moveFocus(app, to: offer)
        XCUIRemote.shared.press(.select)
        expectFocus(app, notOn: Self.surface, "the native player", timeout: 10)
    }

    // MARK: Test server state

    /// `/test-state` from the server.
    private func state(reset: Bool = false) -> [String: Any]? {
        guard let url = URL(string: server + "/test-state" + (reset ? "?reset=1" : "")) else { return nil }
        let done = XCTestExpectation(description: "test state")
        let box = Box()
        let task = URLSession.shared.dataTask(with: url) { data, _, _ in
            box.value = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            done.fulfill()
        }
        task.resume()
        _ = XCTWaiter().wait(for: [done], timeout: 5)
        task.cancel()
        return box.value
    }

    nonisolated private final class Box: @unchecked Sendable {
        var value: [String: Any]?
    }

    private func resetState() { _ = state(reset: true) }

    /// A page's latest report (`/<name>/report`), if it is less than 3 s old.
    private func report(_ name: String) -> [String: String]? {
        guard let report = state()?[name] as? [String: Any], let at = report["at"] as? Double,
            Date().timeIntervalSince1970 - at < 3
        else { return nil }
        return report.compactMapValues { $0 as? String }
    }

    private func waitForReport(
        _ name: String, timeout: TimeInterval = 10, _ accepts: ([String: String]) -> Bool
    ) -> [String: String]? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let report = report(name), accepts(report) { return report }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        return nil
    }

    /// The media requests the server saw (`/redirect-media/`, `/redirected/`), once `accepts`
    /// takes them.
    private func waitForMedia(
        timeout: TimeInterval = 15, _ accepts: ([[String: String]]) -> Bool
    ) throws -> [[String: String]] {
        let deadline = Date().addingTimeInterval(timeout)
        var seen: [[String: String]] = []
        repeat {
            seen = (state()?["media"] as? [[String: Any]] ?? []).map { $0.compactMapValues { $0 as? String } }
            if accepts(seen) { return seen }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        XCTFail("the native player's requests did not arrive: \(seen)")
        return seen
    }

    // MARK: Focus (as in PlayerAndSignIn)

    @MainActor
    private func moveFocus(_ app: XCUIApplication, to target: XCUIElement) {
        for _ in 0..<24 {
            if target.hasFocus { return }
            guard let from = FocusLook.focused(app) else { break }
            let a = from.frame
            let b = target.frame
            let button: XCUIRemote.Button =
                b.minY >= a.maxY - 4 ? .down : b.maxY <= a.minY + 4 ? .up : b.midX > a.midX ? .right : .left
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(target.hasFocus, "could not move focus to \(target.identifier) \(target.label)")
    }

    /// Presses Menu, at most six times, until one of `identifiers` holds focus (the native
    /// player may first hide its controls).
    @MainActor
    private func pressMenu(_ app: XCUIApplication, until identifiers: Set<String>) {
        for _ in 0..<6 {
            XCUIRemote.shared.press(.menu)
            let deadline = Date().addingTimeInterval(3)
            repeat {
                if let id = FocusLook.focused(app)?.identifier, identifiers.contains(id) { return }
                Thread.sleep(forTimeInterval: 0.25)
            } while Date() < deadline
        }
        expectFocus(app, on: identifiers.first ?? "", "after Menu", timeout: 0.5)
    }

    @MainActor
    private func expectFocus(_ app: XCUIApplication, on identifier: String, _ what: String, timeout: TimeInterval = 5) {
        FocusLook.wait(app, what, timeout: timeout) { $0 == identifier }
    }

    @MainActor
    private func expectFocus(_ app: XCUIApplication, notOn excluded: String, _ what: String, timeout: TimeInterval = 5)
    {
        FocusLook.wait(app, what, timeout: timeout) { $0 != excluded }
    }
}
