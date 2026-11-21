import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// Runs `script` in a fresh JavaScriptCore context with the stand-ins the pointer scripts need:
/// documents whose `elementFromPoint` answers from a list of boxes, and a recording element.
func runPointerScript(_ script: String) throws -> JSValue {
    let context = try #require(JSContext())
    context.evaluateScript(
        """
        var window = this;
        // A document whose elementFromPoint returns the last box containing the point.
        function makeDoc(boxes) {
          var doc = {boxes: boxes, calls: [],
                     elementFromPoint: function(x, y) {
                       this.calls.push([x, y]);
                       for (var i = boxes.length - 1; i >= 0; i--) {
                         var b = boxes[i];
                         if (x >= b.l && x < b.r && y >= b.t && y < b.b) { return b.el; }
                       }
                       return null;
                     }};
          doc.defaultView = {getComputedStyle: function(el) { return el.style || {}; }};
          for (var i = 0; i < boxes.length; i++) { boxes[i].el.ownerDocument = doc; }
          return doc;
        }
        function box(el, l, t, r, b) { return {el: el, l: l, t: t, r: r, b: b}; }
        function element(tag, props) {
          var el = {tagName: tag, events: [],
                    dispatchEvent: function(e) { this.events.push(e); return true; }};
          for (var k in props) { el[k] = props[k]; }
          return el;
        }
        """)
    let value = try #require(context.evaluateScript(script))
    #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
    return value
}

/// The pointer must reach what the user sees under it. Elements inside open shadow roots (web
/// components) and inside same-origin frames were unreachable: hover, click and drag stopped at
/// the host or the frame element, so a field in a frame could not be clicked.
@Suite struct DeepElementTests {
    private func resolve(_ setup: String, x: Double, y: Double) throws -> String {
        try runPointerScript(
            """
            (function(){
              \(setup)
              var hit = (\(PageFunctions.deepElement))(doc, \(x), \(y));
              return hit ? hit.el.name + '@' + hit.x + ',' + hit.y : 'none';
            })()
            """
        ).toString()
    }

    @Test("A plain element is returned with the point unchanged")
    func plain() throws {
        #expect(
            try resolve("var doc = makeDoc([box(element('A', {name: 'link'}), 0, 0, 100, 100)]);", x: 10, y: 20)
                == "link@10,20")
    }

    @Test("An open shadow root is asked with the same viewport point, not one relative to its host")
    func shadowRootUsesViewportPoint() throws {
        let setup = """
            var inner = element('BUTTON', {name: 'inner'});
            var host = element('MY-PLAYER', {name: 'host'});
            var root = makeDoc([box(inner, 300, 300, 400, 400)]);
            host.shadowRoot = root;
            var doc = makeDoc([box(host, 200, 200, 600, 600)]);
            """
        // The host starts at 200, 200; subtracting that would ask the root for (150, 150) and miss.
        #expect(try resolve(setup, x: 350, y: 350) == "inner@350,350")
    }

    @Test("A field's own user agent shadow root is not entered; a page's root on a div or custom element is")
    func userAgentShadowRootsStayClosed() throws {
        // In the world that reaches closed shadow roots, `input.shadowRoot` answers with the
        // field's inner text box. Taking that for the target made a click open no keyboard.
        let field = """
            var innerBox = element('DIV', {name: 'inner-box'});
            var input = element('INPUT', {name: 'field', shadowRoot: makeDoc([box(innerBox, 0, 0, 100, 40)])});
            var doc = makeDoc([box(input, 0, 0, 100, 40)]);
            """
        #expect(try resolve(field, x: 10, y: 10) == "field@10,10")
        let video = """
            var controls = element('DIV', {name: 'controls'});
            var v = element('VIDEO', {name: 'video', shadowRoot: makeDoc([box(controls, 0, 0, 100, 40)])});
            var doc = makeDoc([box(v, 0, 0, 100, 40)]);
            """
        #expect(try resolve(video, x: 10, y: 10) == "video@10,10")
        let div = """
            var button = element('BUTTON', {name: 'button'});
            var host = element('DIV', {name: 'host', shadowRoot: makeDoc([box(button, 0, 0, 100, 40)])});
            var doc = makeDoc([box(host, 0, 0, 100, 40)]);
            """
        #expect(try resolve(div, x: 10, y: 10) == "button@10,10")
    }

    /// Reader's article is in a closed shadow root (`ReaderScript.show`), so its host answers no
    /// `shadowRoot`. The click runs in the client world on a WebKit without the pointer world, and
    /// that world keeps the root on `window.__wbReader`; without it a click on Reader's link
    /// landed on the host.
    @Test("Reader's closed root is entered through the client world's record of it, and only under its host")
    func readerClosedRoot() throws {
        func hit(recordedHost: String) throws -> String {
            try resolve(
                """
                var link = element('A', {name: 'link'});
                var host = element('DIV', {name: 'host'});
                var other = element('DIV', {name: 'other'});
                var doc = makeDoc([box(host, 0, 0, 1920, 1080)]);
                doc.defaultView.__wbReader = {host: \(recordedHost), root: makeDoc([box(link, 100, 100, 300, 140)])};
                """, x: 120, y: 120)
        }
        #expect(try hit(recordedHost: "host") == "link@120,120")
        #expect(try hit(recordedHost: "other") == "host@120,120")
    }

    @Test("A same-origin frame is entered with the frame's offset, border and padding subtracted")
    func sameOriginFrame() throws {
        let setup = """
            var field = element('INPUT', {name: 'field'});
            var inside = makeDoc([box(field, 10, 10, 200, 60)]);
            inside.defaultView.innerWidth = 784;
            var frame = element('IFRAME', {name: 'frame', contentDocument: inside,
                                           style: {borderLeftWidth: '2px', borderTopWidth: '2px', borderRightWidth: '2px',
                                                   paddingLeft: '5px', paddingTop: '3px', paddingRight: '5px'},
                                           getBoundingClientRect: function() { return {left: 100, top: 400, width: 798}; }});
            var doc = makeDoc([box(frame, 100, 400, 900, 900)]);
            """
        #expect(try resolve(setup, x: 150, y: 430) == "field@43,25")
    }

    @Test("Under the page zoom, the point is divided by the frame's scale on the way in")
    func zoomedFrame() throws {
        // At 150% the parent's box for a 400-pixel frame (with a 10-pixel border) is 630 wide,
        // while the frame's own document still counts 400 pixels.
        let setup = """
            var field = element('INPUT', {name: 'field'});
            var inside = makeDoc([box(field, 20, 20, 120, 60)]);
            inside.defaultView.innerWidth = 400;
            var frame = element('IFRAME', {name: 'frame', contentDocument: inside,
                                           style: {borderLeftWidth: '10px', borderTopWidth: '10px', borderRightWidth: '10px'},
                                           getBoundingClientRect: function() { return {left: 300, top: 200, width: 630}; }});
            var doc = makeDoc([box(frame, 300, 200, 930, 900)]);
            """
        // (360 - 300) / 1.5 - 10 = 30 and (260 - 200) / 1.5 - 10 = 30: inside the field.
        #expect(try resolve(setup, x: 360, y: 260) == "field@30,30")
    }

    @Test("A frame from another origin stops the walk at the frame element", arguments: ["null", "throws"])
    func crossOriginFrame(kind: String) throws {
        let document =
            kind == "throws"
            ? "Object.defineProperty(frame, 'contentDocument', {get: function() { throw new Error('denied'); }});"
            : "frame.contentDocument = null;"
        let setup = """
            var frame = element('IFRAME', {name: 'frame', getBoundingClientRect: function() { return {left: 0, top: 0, width: 500}; }});
            \(document)
            var doc = makeDoc([box(frame, 0, 0, 500, 500)]);
            """
        #expect(try resolve(setup, x: 50, y: 50) == "frame@50,50")
    }

    @Test("A shadow root inside a frame is reached in the frame's coordinates")
    func shadowInFrame() throws {
        let setup = """
            var inner = element('BUTTON', {name: 'inner'});
            var host = element('X-WIDGET', {name: 'host', shadowRoot: makeDoc([box(inner, 0, 0, 50, 50)])});
            var frame = element('IFRAME', {name: 'frame', contentDocument: makeDoc([box(host, 0, 0, 300, 300)]),
                                           getBoundingClientRect: function() { return {left: 100, top: 100, width: 400}; }});
            var doc = makeDoc([box(frame, 100, 100, 500, 500)]);
            """
        #expect(try resolve(setup, x: 120, y: 130) == "inner@20,30")
    }

    @Test("A shadow root that answers with its own host, or nothing, keeps the host")
    func hostItself() throws {
        let setup = """
            var host = element('X-EMPTY', {name: 'host'});
            host.shadowRoot = {elementFromPoint: function() { return host; }};
            var doc = makeDoc([box(host, 0, 0, 100, 100)]);
            """
        #expect(try resolve(setup, x: 5, y: 5) == "host@5,5")
        #expect(try resolve("var doc = makeDoc([]);", x: 5, y: 5) == "none")
    }
}

/// Snap to Links needs the boxes of what is clickable around the pointer, in the main viewport's
/// coordinates: from inside a frame too, and only for clickable elements.
@Suite struct ClickableBoxesTests {
    private func boxes(_ setup: String) throws -> String {
        try runPointerScript(
            """
            (function(){
              \(setup)
              var out = (\(PageFunctions.clickableBoxes))(\(PageFunctions.deepElement), doc, 100, 100, 28, 'a');
              return out.map(function(b) { return [b.l, b.t, b.r, b.b].join(','); }).join(' ');
            })()
            """
        ).toString()
    }

    private let link = """
        function link(name, l, t, w, h) {
          var el = element('A', {name: name});
          el.closest = function(sel) { return sel === 'a' ? el : null; };
          el.getClientRects = function() { return [{left: l, top: t, right: l + w, bottom: t + h, width: w, height: h}]; };
          return el;
        }
        """

    @Test("A link beside the pointer is found once, with its box")
    func linkBeside() throws {
        let setup = """
            \(link)
            var a = link('a', 120, 90, 60, 20);
            var doc = makeDoc([box(a, 120, 90, 180, 110)]);
            """
        #expect(try boxes(setup) == "120,90,180,110")
    }

    @Test("Elements that are not clickable give no box")
    func notClickable() throws {
        let setup = """
            var text = element('P', {closest: function() { return null; }});
            var doc = makeDoc([box(text, 0, 0, 1000, 1000)]);
            """
        #expect(try boxes(setup) == "")
    }

    @Test("A link inside a frame comes back in the main viewport's coordinates")
    func linkInFrame() throws {
        let setup = """
            \(link)
            var a = link('a', 15, 5, 40, 20);
            var frame = element('IFRAME', {contentDocument: makeDoc([box(a, 15, 5, 55, 25)]),
                                           getBoundingClientRect: function() { return {left: 100, top: 90, width: 500}; }});
            frame.contentDocument.defaultView.innerWidth = 500;
            var doc = makeDoc([box(frame, 100, 90, 600, 600)]);
            """
        #expect(try boxes(setup) == "115,95,155,115")
    }

    @Test("A link inside a zoomed frame comes back scaled to the main viewport")
    func linkInZoomedFrame() throws {
        let setup = """
            \(link)
            var a = link('a', 5, 2, 40, 20);
            var frame = element('IFRAME', {contentDocument: makeDoc([box(a, 5, 2, 45, 22)]),
                                           getBoundingClientRect: function() { return {left: 100, top: 90, width: 600}; }});
            frame.contentDocument.defaultView.innerWidth = 300;
            var doc = makeDoc([box(frame, 100, 90, 700, 700)]);
            """
        #expect(try boxes(setup) == "110,94,190,134")
    }
}

/// The hover state used to refresh only after the pointer moved, so a menu that opened under a
/// resting pointer, or a page that scrolled itself, left the pointer showing the old state. The
/// page now reports changes, but a burst of mutations must cost one report, and a page that
/// changes all the time must still report now and then.
@Suite struct ChangeNotifierTests {
    /// Runs `calls` (times in ms at which the page changed) through the notifier with a fake
    /// clock, and returns the times at which it sent.
    private func sends(_ calls: [Int], until end: Int = 5_000) throws -> [Int] {
        let script = """
            (function(){
              var clock = 0, timers = [], sent = [];
              function setTimer(f, ms) { var t = {at: clock + ms, f: f, live: true}; timers.push(t); return t; }
              function clearTimer(t) { t.live = false; }
              var changed = (\(PageFunctions.changeNotifier))(function() { sent.push(clock); }, setTimer, clearTimer,
                function() { return clock; }, 300, 1000);
              var calls = \(calls);
              for (clock = 0; clock <= \(end); clock++) {
                while (calls.length && calls[0] === clock) { calls.shift(); changed(); }
                for (var i = 0; i < timers.length; i++) {
                  var t = timers[i];
                  if (t.live && t.at <= clock) { t.live = false; t.f(); }
                }
              }
              return sent.join(',');
            })()
            """
        let text = try runPointerScript(script).toString() ?? ""
        return text.isEmpty ? [] : text.split(separator: ",").compactMap { Int($0) }
    }

    @Test("A burst of changes sends once, after the page goes quiet")
    func burstSendsOnce() throws {
        #expect(try sends([0, 10, 20, 50, 120]) == [420])
    }

    @Test("A page that keeps changing still sends about once a second")
    func continuousChangesStillSend() throws {
        let everyFrame = Array(stride(from: 0, through: 2_500, by: 16))
        let sent = try sends(everyFrame)
        #expect(sent.count >= 2 && sent.count <= 3)
        #expect(sent.first == 1_000)
    }

    @Test("No change, no report")
    func quietPage() throws {
        #expect(try sends([]) == [])
    }
}

/// `element.click()` gave pages a click with no position, so seek bars and sliders that read
/// `clientX` jumped to their start, and sites that set a link's `href` on mousemove got no
/// mousemove. The click must come as a real mouse sends it, in a real mouse's order.
@Suite struct MouseClickTests {
    private func events(detail: Int, pointerEvents: Bool = true) throws -> [String] {
        let script = """
            (function(){
              function Mouse(type, init) { this.type = type; this.init = init; }
              var view = {MouseEvent: Mouse};
              if (\(pointerEvents)) { view.PointerEvent = function(type, init) { this.type = type; this.init = init; }; }
              var el = element('A', {focus: function() { this.events.push({type: 'focus', init: {}}); }});
              (\(PageFunctions.mouseClick))(el, view, 120, 45, \(detail));
              return el.events.map(function(e) {
                var i = e.init;
                return e.type + (i.buttons === undefined ? '' : ':' + i.buttons + ':' + i.detail + ':' + i.clientX + ',' + i.clientY);
              }).join(' ');
            })()
            """
        return (try runPointerScript(script).toString() ?? "").split(separator: " ").map(String.init)
    }

    @Test("A click sends move, down, focus, up and click in a real mouse's order")
    func order() throws {
        let types = try events(detail: 1).map { String($0.split(separator: ":").first ?? "") }
        #expect(
            types == [
                "pointerover", "mouseover", "pointermove", "mousemove", "pointerdown", "mousedown", "focus",
                "pointerup", "mouseup", "click",
            ])
    }

    @Test("Down events carry button 1 pressed; the rest none; every event carries the point")
    func buttonsAndPoint() throws {
        let sent = try events(detail: 1)
        #expect(sent.contains("pointerdown:1:0:120,45"))
        #expect(sent.contains("mousedown:1:1:120,45"))
        #expect(sent.contains("mouseup:0:1:120,45"))
        #expect(sent.contains("click:0:1:120,45"))
        #expect(sent.contains("mousemove:0:0:120,45"))
    }

    @Test("The second click of a double click has detail 2 and ends with a dblclick")
    func doubleClick() throws {
        let sent = try events(detail: 2)
        #expect(sent.contains("mousedown:1:2:120,45"))
        #expect(sent.contains("click:0:2:120,45"))
        #expect(sent.last == "dblclick:0:2:120,45")
        #expect(try events(detail: 1).allSatisfy { !$0.hasPrefix("dblclick") })
    }

    @Test("Without pointer events, the mouse events still go out")
    func noPointerEvents() throws {
        let types = try events(detail: 1, pointerEvents: false).map { String($0.split(separator: ":").first ?? "") }
        #expect(types == ["mouseover", "mousemove", "mousedown", "focus", "mouseup", "click"])
    }
}

/// Click-and-hold grabs what can be dragged and only that: anywhere else it must switch the page
/// back to smart focus.
@Suite struct GrabKindTests {
    private func kind(_ matches: [String], cursor: String = "auto") throws -> String {
        let list = matches.map { "'\($0)'" }.joined(separator: ",")
        return try runPointerScript(
            """
            (function(){
              var hits = [\(list)];
              var el = {closest: function(sel) {
                return sel.split(',').some(function(s) { return hits.indexOf(s) >= 0; }) ? el : null; }};
              var view = {getComputedStyle: function() { return {cursor: '\(cursor)'}; }};
              return (\(PageFunctions.grabKind))(el, view);
            })()
            """
        ).toString()
    }

    @Test("Sliders, draggable elements, canvases, maps and SVG are grabbed")
    func grabbable() throws {
        #expect(try kind(["input[type=range]"]) == "range")
        #expect(try kind(["[role=slider]"]) == "slider")
        #expect(try kind(["[draggable=true]"]) == "draggable")
        #expect(try kind(["canvas"]) == "canvas")
        #expect(try kind([".leaflet-container", "svg"]) == "map", "a map's own SVG is the map")
        #expect(try kind(["svg"]) == "svg")
        #expect(try kind([], cursor: "grab") == "cursor")
        #expect(try kind([], cursor: "move") == "cursor")
    }

    @Test("Text, links and buttons are not grabbed")
    func notGrabbable() throws {
        #expect(try kind([]) == "")
        #expect(try kind([], cursor: "pointer") == "")
    }
}

/// A native range slider ignores untrusted mouse events, so a drag sets its value from where the
/// pointer is, the way the slider itself would.
@Suite struct RangeValueTests {
    private func value(x: Double, min: String = "''", max: String = "''", step: String = "''") throws -> Double {
        try runPointerScript(
            """
            (\(PageFunctions.rangeValue))({min: \(min), max: \(max), step: \(step),
              getBoundingClientRect: function() { return {left: 100, width: 400}; }}, \(x))
            """
        ).toDouble()
    }

    @Test("The value follows the point along the slider, 0 to 100 by default")
    func defaults() throws {
        #expect(try value(x: 100) == 0)
        #expect(try value(x: 300) == 50)
        #expect(try value(x: 500) == 100)
    }

    @Test("Points past either end stop at the ends")
    func clamped() throws {
        #expect(try value(x: 20) == 0)
        #expect(try value(x: 900) == 100)
    }

    @Test("min, max and step are honoured")
    func range() throws {
        #expect(try value(x: 300, min: "'10'", max: "'20'") == 15)
        #expect(try value(x: 233, min: "'0'", max: "'10'", step: "'2'") == 4)
        #expect(try value(x: 233, min: "'0'", max: "'10'", step: "'any'") == 3.325)
    }
}

/// While dragging, the page must see the button held (`buttons` 1) on every move and released on
/// the drop, or handlers that check `buttons` ignore the drag.
@Suite struct DragStepTests {
    @Test("Down and move carry the held button, up releases it")
    func buttons() throws {
        let sent = try runPointerScript(
            """
            (function(){
              function Mouse(type, init) { this.type = type; this.init = init; }
              function Pointer(type, init) { this.type = type; this.init = init; }
              var el = element('CANVAS', {});
              var g = {el: el, view: {MouseEvent: Mouse, PointerEvent: Pointer}, kind: 'canvas'};
              var step = \(PageFunctions.dragStep), rv = \(PageFunctions.rangeValue);
              step(rv, g, 'down', el, 10, 20);
              step(rv, g, 'move', el, 15, 25);
              step(rv, g, 'up', el, 15, 25);
              return el.events.map(function(e) { return e.type + ':' + e.init.buttons + ':' + e.init.clientX; }).join(' ');
            })()
            """
        ).toString()
        #expect(
            sent
                == "pointerdown:1:10 mousedown:1:10 pointermove:1:15 mousemove:1:15 pointerup:0:15 mouseup:0:15")
    }

    @Test("A range input takes its value from the point, with input on change and change on release")
    func range() throws {
        let sent = try runPointerScript(
            """
            (function(){
              function Mouse(type, init) { this.type = type; }
              function Ev(type) { this.type = type; }
              var el = element('INPUT', {value: '0', min: '', max: '', step: '',
                getBoundingClientRect: function() { return {left: 0, width: 200}; }});
              var g = {el: el, view: {MouseEvent: Mouse, Event: Ev}, kind: 'range'};
              var step = \(PageFunctions.dragStep), rv = \(PageFunctions.rangeValue);
              step(rv, g, 'down', el, 50, 5);
              step(rv, g, 'move', el, 50, 5);
              step(rv, g, 'move', el, 150, 5);
              step(rv, g, 'up', el, 150, 5);
              return el.value + ' ' + el.events.map(function(e) { return e.type; }).join(',');
            })()
            """
        ).toString()
        #expect(sent == "75 mousedown,input,mousemove,mousemove,input,mouseup,change")
    }
}
