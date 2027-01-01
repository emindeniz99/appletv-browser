import BrowserCore
import CoreGraphics
import Foundation
import JavaScriptCore
import Testing

/// Runs `script` with stand-ins for scrolling: elements with a box, content size, overflow and a
/// `scrollBy` that clamps (and, with `whole`, rounds to whole pixels as WebKit may), documents and
/// frames.
private func runScrollScript(_ script: String) throws -> JSValue {
    let context = try #require(JSContext())
    context.evaluateScript(
        """
        var topView = {};
        topView.top = topView;
        function makeDoc(view) {
          var doc = {nodeType: 9, defaultView: view};
          view.getComputedStyle = function(el) { return el.style || {overflowX: 'visible', overflowY: 'visible'}; };
          doc.documentElement = node(doc, null, {style: {overflowX: 'visible', overflowY: 'visible'}});
          doc.documentElement.parentNode = doc;
          doc.body = node(doc, doc.documentElement, {});
          doc.scrollingElement = doc.documentElement;
          return doc;
        }
        function node(doc, parent, props) {
          var el = {nodeType: 1, ownerDocument: doc, parentNode: parent, scrollLeft: 0, scrollTop: 0,
                    scrollWidth: 100, clientWidth: 100, scrollHeight: 100, clientHeight: 100, whole: false,
                    steps: [],
                    scrollBy: function(o) {
                      this.steps.push(o);
                      var l = this.scrollLeft + o.left, t = this.scrollTop + o.top;
                      if (this.whole) { l = Math.round(l); t = Math.round(t); }
                      this.scrollLeft = Math.max(0, Math.min(this.scrollWidth - this.clientWidth, l));
                      this.scrollTop = Math.max(0, Math.min(this.scrollHeight - this.clientHeight, t));
                    },
                    getBoundingClientRect: function() { return {width: this.boxWidth || this.clientWidth}; }};
          for (var k in props) { el[k] = props[k]; }
          return el;
        }
        // A box that scrolls up and down: 300 high, content 1,000, so 700 of room.
        function panel(doc, parent, props) {
          var el = node(doc, parent, {style: {overflowX: 'hidden', overflowY: 'auto'}, clientHeight: 300, scrollHeight: 1000});
          for (var k in props) { el[k] = props[k]; }
          return el;
        }
        var doc = makeDoc(topView);
        """)
    let value = try #require(context.evaluateScript(script))
    #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
    return value
}

/// The remote's scrolling moved only the page's scroll view, so a side panel with its own scroll
/// box (a station list beside a map, on the TV) could not be scrolled at all. The chain must find
/// what scrolls under the pointer, nearest first, and leave the page's own scrolling to the page.
@Suite struct ScrollChainTests {
    private func chain(_ setup: String) throws -> String {
        try runScrollScript(
            """
            (function(){
              \(setup)
              return (\(PageFunctions.scrollChain))(start, 1)
                .map(function(c) { return c.el.name + (c.x ? 'x' : '') + (c.y ? 'y' : '') + '@' + c.s; }).join(' ');
            })()
            """
        ).toString()
    }

    @Test("A panel that scrolls is found from an element inside it; the page's root and body are not")
    func panelInPage() throws {
        let found = try chain(
            """
            var p = panel(doc, doc.body, {name: 'panel'});
            var start = node(doc, node(doc, p, {name: 'list'}), {name: 'item'});
            doc.documentElement.scrollHeight = 5000;
            doc.body.style = {overflowX: 'auto', overflowY: 'auto'};
            doc.body.scrollHeight = 5000;
            """)
        #expect(found == "panely@1")
    }

    @Test("Nearest first: an inner scroller, then the panel holding it")
    func nested() throws {
        let found = try chain(
            """
            var outer = panel(doc, doc.body, {name: 'outer'});
            var inner = panel(doc, outer, {name: 'inner', style: {overflowX: 'scroll', overflowY: 'hidden'},
                                           clientWidth: 200, scrollWidth: 900});
            var start = node(doc, inner, {name: 'cell'});
            """)
        #expect(found == "innerx@1 outery@1")
    }

    @Test("A box whose overflow is hidden or visible, or whose content fits, is not a scroller")
    func notScrollers() throws {
        let found = try chain(
            """
            var hidden = panel(doc, doc.body, {name: 'hidden', style: {overflowX: 'hidden', overflowY: 'hidden'}});
            var fits = panel(doc, hidden, {name: 'fits', scrollHeight: 300});
            var visible = panel(doc, fits, {name: 'visible', style: {overflowX: 'visible', overflowY: 'visible'}});
            var start = node(doc, visible, {name: 'text'});
            """)
        #expect(found == "")
    }

    @Test("Out of a shadow root through its host, and a slotted element through its slot")
    func shadowAndSlot() throws {
        let found = try chain(
            """
            var p = panel(doc, doc.body, {name: 'panel'});
            var host = node(doc, p, {name: 'host'});
            var root = {nodeType: 11, host: host};
            var inner = panel(doc, root, {name: 'shadowList'});
            var slot = node(doc, inner, {name: 'slot'});
            var start = node(doc, host, {name: 'slotted', assignedSlot: slot});
            """)
        #expect(found == "shadowListy@1 panely@1")
    }

    @Test("A same-origin frame's own page scrolls, then what holds the frame, at the frame's scale")
    func sameOriginFrame() throws {
        // The frame is 400 wide in the page for 196 CSS pixels plus 4 of border: scale 2.
        let found = try chain(
            """
            var p = panel(doc, doc.body, {name: 'panel'});
            var frame = node(doc, p, {name: 'frame', boxWidth: 400,
                                      style: {overflowX: 'visible', overflowY: 'visible', borderLeftWidth: '2px', borderRightWidth: '2px'}});
            var frameView = {top: topView, innerWidth: 196, frameElement: frame};
            var inner = makeDoc(frameView);
            inner.documentElement.name = 'framePage';
            inner.documentElement.scrollHeight = 900;
            var start = node(inner, inner.body, {name: 'text'});
            """)
        #expect(found == "framePagey@1 panely@0.5")
    }
}

/// Each scroll goes to the nearest element that has room, and what it cannot take moves on, at the
/// end to the page: a panel at its end hands the scroll on as a desktop wheel does.
@Suite struct ScrollAlongTests {
    private func along(_ setup: String, _ steps: [(Double, Double)]) throws -> String {
        let calls = steps.map {
            "out.push((\(PageFunctions.scrollAlong))(chain, \($0.0), \($0.1), false).join(','));"
        }
        return try runScrollScript(
            """
            (function(){
              var out = [];
              \(setup)
              \(calls.joined(separator: "\n"))
              return out.join(' ') + ' | '
                + chain.map(function(c) { return c.el.scrollLeft + ',' + c.el.scrollTop; }).join(' ');
            })()
            """
        ).toString()
    }

    private let onePanel = """
        var p = panel(doc, doc.body, {});
        var chain = [{el: p, s: 1, x: false, y: true}];
        """

    @Test("The panel takes a scroll it has room for; nothing reaches the page")
    func inside() throws {
        #expect(try along(onePanel, [(0, 30), (0, 40)]) == "0,0 0,0 | 0,70")
    }

    @Test("Past its end the rest goes to the page; once at its end, all of it does")
    func chainsAtEdge() throws {
        #expect(try along(onePanel, [(0, 650), (0, 100), (0, 25)]) == "0,0 0,50 0,25 | 0,700")
    }

    @Test("Up at the top goes to the page, and so does sideways on a panel that scrolls only up and down")
    func otherDirections() throws {
        #expect(try along(onePanel, [(0, -20), (35, 0)]) == "0,-20 35,0 | 0,0")
    }

    @Test("An inner scroller at its end passes the scroll to the one holding it")
    func nestedChain() throws {
        let setup = """
            var outer = panel(doc, doc.body, {});
            var inner = panel(doc, outer, {scrollTop: 700});
            var chain = [{el: inner, s: 1, x: false, y: true}, {el: outer, s: 1, x: false, y: true}];
            """
        #expect(try along(setup, [(0, 10)]) == "0,0 | 0,700 0,10")
    }

    @Test("Steps under a pixel scroll the panel even where its position moves only in whole pixels")
    func subPixel() throws {
        // A slow swipe: twelve steps of 0.4. Counting only what moved would have sent every step
        // to the page, and the panel would never have moved.
        let setup = """
            var p = panel(doc, doc.body, {whole: true});
            var chain = [{el: p, s: 1, x: false, y: true}];
            """
        let result = try along(setup, Array(repeating: (0, 0.4), count: 12))
        #expect(result.hasPrefix(Array(repeating: "0,0", count: 12).joined(separator: " ")))
        #expect(result.hasSuffix("| 0,5"), "4.8 pixels in all, kept within a pixel")
    }

    @Test("In a frame drawn at twice its size, a step of 20 screen pixels is 10 of the frame's")
    func frameScale() throws {
        let setup = """
            var p = panel(doc, doc.body, {});
            var chain = [{el: p, s: 2, x: false, y: true}];
            """
        #expect(try along(setup, [(0, 20)]) == "0,0 | 0,10")
        // 700 of room is 1,400 screen pixels: a step of 1,500 leaves 100 for the page.
        #expect(try along(setup, [(0, 1_500)]) == "0,100 | 0,700")
    }

    @Test("Steps are instant, so a page's scroll-behavior: smooth does not hold each one back")
    func instant() throws {
        let behavior = try runScrollScript(
            """
            (function(){
              var p = panel(doc, doc.body, {});
              (\(PageFunctions.scrollAlong))([{el: p, s: 1, x: false, y: true}], 0, 10, false);
              (\(PageFunctions.scrollAlong))([{el: p, s: 1, x: false, y: true}], 0, 10, true);
              return p.steps.map(function(o) { return o.behavior; }).join(',');
            })()
            """
        ).toString()
        #expect(behavior == "instant,smooth")
    }
}

@Suite struct ScrollJumpTests {
    @Test("An arrow's jump is a share of the first scroller's box on that axis, in screen pixels")
    func share() throws {
        let jump = try runScrollScript(
            """
            (function(){
              var side = node(doc, doc.body, {clientWidth: 400});
              var p = panel(doc, doc.body, {});
              var chain = [{el: side, s: 2, x: true, y: false}, {el: p, s: 2, x: false, y: true}];
              return (\(PageFunctions.scrollJump))(chain, 0.5, -0.6).join(',');
            })()
            """
        ).toString()
        #expect(jump == "400,-360", "half of 400 at scale 2 sideways; 60% of 300 at scale 2 up")
    }
}

/// The browser's half: which point a scroll is aimed at, when to look again, and what the page's
/// scroll view gets.
@Suite struct ScrollRoutingTests {
    @Test("Look again when the anchor moved, the page changed, the page lost the elements, or never looked")
    func lookup() {
        let at = CGPoint(x: 100, y: 100)
        #expect(!ScrollRouting.needsLookup(anchor: at, lookedUpAt: at, pageChanged: false, stale: false))
        #expect(
            !ScrollRouting.needsLookup(
                anchor: CGPoint(x: 101, y: 102), lookedUpAt: at, pageChanged: false, stale: false))
        #expect(
            ScrollRouting.needsLookup(
                anchor: CGPoint(x: 140, y: 100), lookedUpAt: at, pageChanged: false, stale: false))
        #expect(ScrollRouting.needsLookup(anchor: at, lookedUpAt: at, pageChanged: true, stale: false))
        #expect(ScrollRouting.needsLookup(anchor: at, lookedUpAt: at, pageChanged: false, stale: true))
        #expect(ScrollRouting.needsLookup(anchor: at, lookedUpAt: nil, pageChanged: false, stale: false))
    }

    @Test("What the elements leave reaches the page's scroll view in points, at its zoom scale")
    func rest() throws {
        let rest = try #require(ScrollRouting.rest(answer: "0,-25.5", zoomScale: 2))
        #expect(rest.x == 0 && rest.y == -51)
        #expect(ScrollRouting.rest(answer: "none", zoomScale: 1) == nil, "the elements are gone: look again")
        #expect(ScrollRouting.rest(answer: nil, zoomScale: 1) == nil)
        #expect(ScrollRouting.rest(answer: "1,NaN", zoomScale: 1) == nil)
    }

    @Test("The anchor script's answer: elements, a frame from another origin to ask, or the page")
    func anchorAnswer() {
        #expect(ScrollAnchorTarget(answer: #"{"kind":"elements","count":2}"#) == .elements(count: 2))
        #expect(ScrollAnchorTarget(answer: #"{"kind":"elements","count":0}"#) == .page)
        #expect(ScrollAnchorTarget(answer: #"{"kind":"page"}"#) == .page)
        #expect(ScrollAnchorTarget(answer: nil) == .page)
        let frame = ScrollAnchorTarget(answer: #"{"kind":"frame","path":"0","x":10,"y":20,"w":900,"h":400,"s":2}"#)
        #expect(frame == .frame(FrameClickTarget(path: "0", x: 10, y: 20, width: 900, height: 400), scale: 2))
        #expect(
            ScrollAnchorTarget(answer: #"{"kind":"frame","path":"0;alert(1)","x":10,"y":20,"w":900,"h":400}"#)
                == .page, "a path that is not frame indexes never reaches a frame's script")
    }
}

/// Up at the top raises the toolbar (DESIGN.md, When the toolbar shows), and "the top" is the
/// scroller under the pointer: a page whose inner area can still scroll up must not raise it.
@Suite struct ScrollAtTopTests {
    private func atTop(_ setup: String) throws -> Bool {
        try runScrollScript(
            """
            (function(){
              \(setup)
              return (\(PageFunctions.scrollAtTop))((\(PageFunctions.scrollChain))(start, 1));
            })()
            """
        ).toBool()
    }

    @Test("An inner panel scrolled down is not at the top, though the page is")
    func innerPanelNotAtTop() throws {
        #expect(
            try !atTop(
                """
                var p = panel(doc, doc.body, {name: 'panel', scrollTop: 200});
                var start = node(doc, p, {name: 'item'});
                """))
    }

    @Test("Every scroller up the chain must be at its top; one that scrolls only sideways does not count")
    func wholeChain() throws {
        #expect(
            try atTop(
                """
                var outer = panel(doc, doc.body, {name: 'outer'});
                var inner = panel(doc, outer, {name: 'inner', style: {overflowX: 'scroll', overflowY: 'hidden'},
                                               clientWidth: 200, scrollWidth: 900, scrollLeft: 300});
                var start = node(doc, inner, {name: 'cell'});
                """))
        #expect(
            try !atTop(
                """
                var outer = panel(doc, doc.body, {name: 'outer', scrollTop: 1});
                var inner = panel(doc, outer, {name: 'inner'});
                var start = node(doc, inner, {name: 'cell'});
                """))
    }

    @Test("Under half a pixel is the top, as the scroll step treats it; nothing to scroll is the top")
    func roundingAndNothing() throws {
        #expect(try atTop("var p = panel(doc, doc.body, {scrollTop: 0.4}); var start = node(doc, p, {});"))
        #expect(try atTop("var start = node(doc, doc.body, {name: 'plain'});"))
    }
}

/// After a click by WebKit, a scroll in one step left the page's layout viewport, and with it every
/// fixed header and search field, where it was: the phone's tap on them hit what lies behind
/// (docs/bugs/2027-01-01-fixed-elements-missed-after-a-click.md). The repair scrolls to where the
/// page is, which must move nothing and must not run on a page that is right: it would end a
/// scroll the page itself runs.
@Suite struct SettleFixedTests {
    /// The `scrollTo` calls `settleFixed` makes in a window with this visual viewport.
    private func calls(viewport: String, at scroll: (x: Int, y: Int) = (12, 457)) throws -> String {
        try runScrollScript(
            """
            (function(){
              var calls = [];
              (\(PageFunctions.settleFixed))({visualViewport: \(viewport), scrollX: \(scroll.x), scrollY: \(scroll.y),
                scrollTo: function(o) { calls.push(o.left + ',' + o.top + ',' + o.behavior); }});
              return calls.join(' ');
            })()
            """
        ).toString()
    }

    @Test(
        "A layout viewport left behind is worked out again, without moving the page or gliding",
        arguments: [
            "{offsetLeft: 0, offsetTop: -457}", "{offsetLeft: 0, offsetTop: 36}", "{offsetLeft: 300, offsetTop: 0}",
        ])
    func leftBehind(viewport: String) throws {
        #expect(try calls(viewport: viewport) == "12,457,instant")
    }

    /// WebKit does nothing for a scroll to 0, 0 from there, so the header of a page scrolled back
    /// to its top stayed out of reach.
    @Test("At the top of the page it goes a pixel away and back")
    func atTheTop() throws {
        #expect(
            try calls(viewport: "{offsetLeft: 0, offsetTop: -457}", at: (0, 0)) == "0,1,instant 0,0,instant")
    }

    @Test(
        "A page whose viewports agree, or that has no visual viewport, is left alone",
        arguments: ["{offsetLeft: 0, offsetTop: 0}", "{offsetLeft: 0.4, offsetTop: -0.4}", "undefined"])
    func agreeing(viewport: String) throws {
        #expect(try calls(viewport: viewport) == "")
    }
}

/// The repair ends a scroll that still runs, so it must wait for the page to rest, and it must run
/// before the ring looks at the page again, 0.45 s after an arrow's jump.
@Suite struct ScrollSettleTests {
    @Test("A page that opens where it is, or stays there, has nothing to settle")
    func still() {
        var settle = ScrollSettle()
        for frame in 0..<120 {
            let due = settle.rested(at: CGPoint(x: 0, y: 500), now: Double(frame) / 60)
            #expect(!due)
        }
        #expect(!settle.isPending)
    }

    @Test("After a jump it is due once, after the jump's animation and before the ring looks")
    func jump() {
        var settle = ScrollSettle()
        _ = settle.rested(at: .zero, now: 9.9)
        let due = (0..<120).map { 10 + Double($0) / 60 }.filter {
            settle.rested(at: CGPoint(x: 0, y: 800), now: $0)
        }
        #expect(due.count == 1)
        #expect(due.allSatisfy { $0 > 10.35 && $0 < 10.45 })
    }

    @Test("While the page keeps moving it is never due")
    func keepsMoving() {
        var settle = ScrollSettle()
        for frame in 0..<300 {
            let due = settle.rested(at: CGPoint(x: 0, y: frame / 12), now: Double(frame) / 60)
            #expect(!due)
        }
        #expect(settle.isPending)
    }

    @Test("A click that settles the page first leaves nothing to settle again")
    func clickSettles() {
        var settle = ScrollSettle()
        _ = settle.rested(at: .zero, now: 1)
        _ = settle.rested(at: CGPoint(x: 0, y: 800), now: 1.1)
        #expect(settle.isPending)
        settle.settled()
        let due = settle.rested(at: CGPoint(x: 0, y: 800), now: 3)
        #expect(!due)
    }
}
