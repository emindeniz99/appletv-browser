import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// Pointer Mode > Keyboard mode (C7): a site with its own TV or keyboard layout gets the remote as a
/// keyboard. It must work as a keyboard does (the keys TV layouts read, a held arrow repeating, a
/// keyup for every keydown), and it must never take the remote's way out: Play/Pause and Back are
/// not keys, and a held Select leaves for the pointer.
@Suite struct KeyModeTests {
    @Test("Every key carries the key name and the legacy keyCode TV layouts read")
    func keyNames() {
        #expect(PageKey.arrowLeft.keyCode == 37)
        #expect(PageKey.arrowUp.keyCode == 38)
        #expect(PageKey.arrowRight.keyCode == 39)
        #expect(PageKey.arrowDown.keyCode == 40)
        #expect(PageKey.enter.keyCode == 13)
        #expect(PageKey(.down).key == "ArrowDown")
    }

    @Test("WebKit gets only the key names it maps; any other name it would type letter by letter")
    func webKitNames() {
        #expect(PageKey.allCases.map(\.webKitName) == ["Up", "Down", "Left", "Right", "Return"])
    }

    @Test("The script sends what a keyboard does: keydown, repeats while held, one keyup")
    func scriptStrokes() {
        let script = KeyDelivery.script
        #expect(script.events(for: .down, of: .arrowDown) == [.keydown(repeat: false)])
        #expect(script.events(for: .repeatDown, of: .arrowDown) == [.keydown(repeat: true)])
        #expect(script.events(for: .up, of: .arrowDown) == [.keyup])
        // Select is a whole press; Enter also has the keypress older pages submit on.
        #expect(script.events(for: .tap, of: .enter) == [.keydown(repeat: false), .keypress, .keyup])
        #expect(script.events(for: .tap, of: .arrowLeft) == [.keydown(repeat: false), .keyup])
    }

    @Test("WebKit's press is keydown and keyup at once: a press per repeat, nothing at the release")
    func webKitStrokes() {
        let webKit = KeyDelivery.webKit
        #expect(webKit.events(for: .down, of: .arrowUp) == [.webKitPress])
        #expect(webKit.events(for: .repeatDown, of: .arrowUp) == [.webKitPress])
        #expect(webKit.events(for: .up, of: .arrowUp).isEmpty, "a second press at the release would move twice")
        #expect(webKit.events(for: .tap, of: .enter) == [.webKitPress])
    }

    @Test("Keys go through WebKit only with Trusted Clicks on and a WebKit that can press them")
    func route() {
        #expect(KeyDelivery.route(trustedInput: true, webKitCanPress: true) == .webKit)
        #expect(KeyDelivery.route(trustedInput: false, webKitCanPress: true) == .script)
        #expect(KeyDelivery.route(trustedInput: true, webKitCanPress: false) == .script)
    }

    @Test("A held arrow repeats after a keyboard's delay, then ten times a second, never faster")
    func repeatTiming() {
        var held = KeyRepeat(key: .arrowDown, at: 10)
        let tooSoon = held.due(at: 10 + KeyRepeat.delay - 0.01)
        #expect(!tooSoon, "repeated before the delay: a short press would move twice")
        let first = held.due(at: 10 + KeyRepeat.delay)
        #expect(first)
        let again = held.due(at: 10 + KeyRepeat.delay + 0.05)
        #expect(!again, "repeated twice within one interval")
        let next = held.due(at: 10 + KeyRepeat.delay + KeyRepeat.interval)
        #expect(next)
    }

    @Test("In Keyboard mode every arrow is the page's, also where the pointer settings say otherwise")
    func arrowsAreKeys() {
        #expect(
            ArrowPress.action(isDragging: false, arrowsMovePointer: true, touchMovesPointer: false, keyMode: true)
                == .sendKey)
        // Over a full-screen video the site's player takes Left and Right, not the browser's skip.
        #expect(MediaSeek.arrowSkip(.left, arrow: .sendKey, videoFullScreen: true) == nil)
    }

    @Test("Held Select leaves Keyboard mode for the pointer; Tap to Click is Enter")
    func wayOut() {
        let hold = HeldSelect.action(
            mode: .keys, isDragging: false, site: .keys, profile: .smartFocus, voiceOver: false)
        #expect(hold == .showPointer(.pointer))
        #expect(TapToClick.action(on: .page(.keys, isDragging: false, isMediaPlaying: false)) == .pageSelect)
    }

    @Test("Keyboard mode is a site's choice: the profile's Pointer Mode does not offer it")
    func siteOnly() {
        #expect(!PointerMode.profileChoices.contains(.keys))
        #expect(Set(PointerMode.profileChoices + [.keys]) == Set(PointerMode.allCases))
        // VoiceOver gets smart focus whatever the site says, as for the pointer.
        #expect(PageMode.resolve(voiceOver: true, page: nil, site: .keys, profile: .smartFocus) == .smartFocus)
    }
}

/// `PageFunctions.sendKey` in JavaScriptCore, against stand-in elements: the key must reach the
/// element that has focus, through a shadow root and a same-origin frame, as a keyboard's would.
@Suite struct SendKeyScriptTests {
    private func dispatch(_ setup: String) throws -> [String: Any] {
        let context = try #require(JSContext())
        context.evaluateScript(
            """
            var window = this, sent = [];
            function KeyboardEvent(type, init) {
              this.type = type; this.key = init.key; this.repeat = init.repeat; this.bubbles = init.bubbles;
            }
            function el(id, extra) {
              var e = {id: id, nodeName: 'DIV', dispatchEvent: function(ev) { sent.push({to: id, ev: ev}); return true; }};
              for (var k in extra) { e[k] = extra[k]; }
              return e;
            }
            """)
        let target = try #require(
            context.evaluateScript(
                "(function(){ \(setup); return (\(PageFunctions.sendKey))(doc, 'ArrowDown', 40, 'keydown', true); })()"
            ))
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        let summary = try #require(
            context.evaluateScript(
                "JSON.stringify({to: sent[0].to, keyCode: sent[0].ev.keyCode, which: sent[0].ev.which,"
                    + " bubbles: sent[0].ev.bubbles, repeat: sent[0].ev.repeat})"
            ).toString())
        var result = try #require(
            JSONSerialization.jsonObject(with: Data(summary.utf8)) as? [String: Any])
        result["target"] = target.toString()
        return result
    }

    @Test("The focused element gets it, bubbling, with keyCode set although the constructor ignored it")
    func focusedElement() throws {
        let result = try dispatch("var field = el('field'); var doc = {activeElement: field, body: el('body')};")
        #expect(result["to"] as? String == "field")
        #expect(result["bubbles"] as? Bool == true)
        #expect(result["repeat"] as? Bool == true)
        #expect((result["keyCode"] as? NSNumber)?.intValue == 40, "a TV layout reading keyCode would see 0")
        #expect((result["which"] as? NSNumber)?.intValue == 40)
        #expect(result["target"] as? String == "field")
    }

    @Test("Focus inside a shadow root and a same-origin frame is followed to the element")
    func deepFocus() throws {
        let result = try dispatch(
            """
            var inner = el('inner');
            var host = el('host', {shadowRoot: {activeElement: inner}});
            var frameDoc = {activeElement: host, body: el('frameBody'), defaultView: window};
            var frame = el('frame', {contentDocument: frameDoc});
            var doc = {activeElement: frame, body: el('body')};
            """)
        #expect(result["to"] as? String == "inner")
    }

    @Test("A frame from another origin, whose document cannot be read, gets it at the frame")
    func crossOriginFrame() throws {
        let result = try dispatch(
            """
            var frame = el('frame');
            Object.defineProperty(frame, 'contentDocument', {get: function() { throw new Error('SecurityError'); }});
            var doc = {activeElement: frame, body: el('body')};
            """)
        #expect(result["to"] as? String == "frame")
    }

    @Test("With nothing focused the body gets it")
    func body() throws {
        let result = try dispatch("var doc = {activeElement: null, body: el('body')};")
        #expect(result["to"] as? String == "body")
    }
}
