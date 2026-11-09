import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// Let Clicks Through gives `pointer-events: none` to an invisible layer over the page that takes
/// the first click to open an ad (C27). The cost of a wrong answer is lopsided again: a catcher
/// left in place costs one more click, but defusing a real overlay makes its buttons, its dialog
/// or the page's player stop answering, with nothing on screen to say why. So only a layer that
/// draws nothing and holds nothing to press is touched, after every keep rule of Clear Overlays.
@Suite struct ClickCatchersTests {
    /// The catcher: a transparent, empty layer over the whole page, on top, with the page under it.
    private let catcher =
        "{cover: 1, inFullscreen: false, holdsVideo: false, onVideo: false, textLength: 0, textShare: 0, "
        + "onTop: true, z: 2147483647, overContent: true, dialog: false, translucent: true, invisible: false, "
        + "blocksClicks: true, modal: false, controls: false, visible: false}"

    private func verdict(_ change: String = "") throws -> (defuse: Bool, why: String) {
        let context = try #require(JSContext())
        let value = try #require(
            context.evaluateScript(
                "(function(){ var c = \(catcher); \(change); return (\(ClickCatchers.verdict))(c, \(ClearOverlays.verdict)); })()"
            ))
        #expect(context.exception == nil, "the verdict threw: \(String(describing: context.exception))")
        return (value.forProperty("defuse").toBool(), value.forProperty("why").toString())
    }

    @Test("An empty, transparent layer over the whole page is a catcher")
    func catcherDefused() throws {
        #expect(try verdict() == (true, "catcher"))
        // Fully transparent by opacity, and with the name a catcher often has, too.
        #expect(try verdict("c.invisible = true; c.dialog = true") == (true, "catcher"))
    }

    @Test("A real dialog keeps its clicks, even an empty one: its role says it is one")
    func dialogKept() throws {
        #expect(try verdict("c.modal = true; c.dialog = true") == (false, "dialog"))
    }

    @Test("A layer holding a button, a link, a field or a player keeps its clicks: a cookie banner, a sign-up box")
    func controlsKept() throws {
        #expect(try verdict("c.controls = true") == (false, "controls"))
    }

    @Test("A layer that draws anything is left to Clear Overlays: a dimmed backdrop is seen, so it is no trap")
    func visibleKept() throws {
        #expect(try verdict("c.visible = true") == (false, "visible"))
    }

    @Test("Clear Overlays' keep rules hold: the player and its click layer, full screen, small layers, the page itself")
    func clearOverlaysKeeps() throws {
        #expect(try verdict("c.onVideo = true") == (false, "video"))
        #expect(try verdict("c.holdsVideo = true") == (false, "video"))
        #expect(try verdict("c.inFullscreen = true") == (false, "fullscreen"))
        #expect(try verdict("c.cover = 0.5") == (false, "small"))
        #expect(try verdict("c.textShare = 0.9; c.textLength = 3000") == (false, "content"))
        #expect(try verdict("c.overContent = false") == (false, "nothing-under"))
    }

    @Test("A layer that lets clicks through already is left alone")
    func passingLayerKept() throws {
        #expect(try verdict("c.blocksClicks = false") == (false, "passes-clicks"))
    }

    @Test("Controls are what a person presses or watches: links, buttons, fields, players and frames")
    func controlSelector() {
        for name in [
            "a[href]", "button", "input", "select", "textarea", "video", "iframe", "[role=button]", "[onclick]",
        ] {
            #expect(
                ClickCatchers.controlSelector.split(separator: ",").contains(Substring(name)),
                "\(name) is not a control")
        }
    }

    @Test("The sweep's report counts newly defused layers; anything else is ignored")
    func report() {
        #expect(ClickCatchers.defusedCount(message: ["defused": 2]) == 2)
        #expect(ClickCatchers.defusedCount(message: ["defused": 0]) == nil)
        #expect(ClickCatchers.defusedCount(message: "2") == nil)
    }
}
