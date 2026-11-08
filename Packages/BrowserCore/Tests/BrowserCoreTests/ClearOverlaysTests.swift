import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// Clear Overlays exists for a page left unusable by a layer over it: a block list hid a pop-up and
/// its full-page backdrop stayed. The cost of a wrong answer is lopsided: a layer left in place is
/// one more press of This Site > Hide an Element, but hiding the page's own player or its content
/// leaves the user with a blank page and no undo short of a reload. So the rules hide what is
/// large, on top, over the page and near-empty, see-through or dialog-like, and spare the rest.
private func evaluate(_ script: String, setup: String = "") throws -> JSValue {
    let context = try #require(JSContext())
    context.evaluateScript(setup)
    #expect(context.exception == nil, "setup threw: \(String(describing: context.exception))")
    let value = try #require(context.evaluateScript(script))
    #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
    return value
}

/// A layer that the verdict hides: a dark backdrop with nothing in it, over the page.
private let backdrop =
    "{cover: 1, inFullscreen: false, holdsVideo: false, onVideo: false, textLength: 0, textShare: 0, "
    + "onTop: true, z: 1000, overContent: true, dialog: false, translucent: true, invisible: false, blocksClicks: true}"

@Suite struct OverlayVerdictTests {
    /// The verdict for the backdrop with `change` applied (`c.key = value; …`).
    private func verdict(_ change: String = "") throws -> (hide: Bool, why: String) {
        let value = try evaluate(
            "(function(){ var c = \(backdrop); \(change); return (\(ClearOverlays.verdict))(c); })()")
        return (value.forProperty("hide").toBool(), value.forProperty("why").toString())
    }

    @Test("A near-empty backdrop over the page is hidden: it is what a hidden pop-up leaves behind")
    func backdropHidden() throws {
        #expect(try verdict() == (true, "backdrop"))
        // Pointer events going through it do not save it: it still darkens the whole page.
        #expect(try verdict("c.onTop = false; c.blocksClicks = false") == (true, "backdrop"))
    }

    @Test("A layer under 60% of the viewport stays: a header, a cookie bar or a corner player is not a blocker")
    func smallStays() throws {
        #expect(try verdict("c.cover = 0.59") == (false, "small"))
        #expect(try verdict("c.cover = 0.6") == (true, "backdrop"))
    }

    @Test("The page's video player stays: in full screen, holding the largest video, or drawn on it as controls")
    func playerStays() throws {
        #expect(try verdict("c.inFullscreen = true") == (false, "fullscreen"))
        #expect(try verdict("c.holdsVideo = true") == (false, "video"))
        #expect(try verdict("c.onVideo = true; c.dialog = true") == (false, "video"))
    }

    @Test("A layer holding most of the page's text is the page itself (an app that scrolls inside a fixed shell)")
    func contentStays() throws {
        #expect(try verdict("c.textShare = 0.9; c.textLength = 5000; c.translucent = false") == (false, "content"))
        // A short dialog on a page with almost no text is not mistaken for the content.
        #expect(try verdict("c.textShare = 0.9; c.textLength = 80; c.dialog = true") == (true, "dialog"))
    }

    @Test("A layer beneath the content stays: a fixed background picture with a negative z-index")
    func belowStays() throws {
        #expect(try verdict("c.onTop = false; c.z = -1") == (false, "below"))
        #expect(try verdict("c.onTop = false; c.z = 0") == (false, "below"))
    }

    @Test("A layer with nothing of the page under it stays: a large hero picture covers nothing")
    func nothingUnderStays() throws {
        #expect(try verdict("c.overContent = false") == (false, "nothing-under"))
    }

    @Test(
        "An invisible layer that lets clicks through harms nothing and is not counted; one that catches clicks is hidden"
    )
    func invisibleLayers() throws {
        #expect(try verdict("c.invisible = true; c.blocksClicks = false") == (false, "invisible"))
        #expect(try verdict("c.invisible = true; c.blocksClicks = true") == (true, "backdrop"))
    }

    @Test("A dialog over the page goes even when it has text: a modal is what the backdrop belongs to")
    func dialogHidden() throws {
        #expect(
            try verdict("c.dialog = true; c.textLength = 600; c.textShare = 0.2; c.translucent = false") == (
                true, "dialog"
            ))
    }

    @Test("A see-through layer with text over the page is hidden; an opaque one that is no dialog stays")
    func translucency() throws {
        #expect(try verdict("c.textLength = 400; c.textShare = 0.1") == (true, "backdrop"))
        #expect(try verdict("c.textLength = 400; c.textShare = 0.1; c.translucent = false") == (false, "opaque"))
    }
}

@Suite struct ScrollLockTests {
    private func plan(html: String, body: String) throws -> JSValue {
        try evaluate("(\(ClearOverlays.scrollLock))(\(html), \(body))")
    }

    @Test("overflow: hidden on body or html is lifted: it is how a modal stops the page scrolling")
    func overflowLocks() throws {
        let body = try plan(
            html: "{overflowY: 'visible'}", body: "{overflowY: 'hidden', position: 'static', top: 'auto'}")
        #expect(body.forProperty("body").toBool() && !body.forProperty("html").toBool())
        let html = try plan(
            html: "{overflowY: 'clip'}", body: "{overflowY: 'visible', position: 'static', top: 'auto'}")
        #expect(html.forProperty("html").toBool())
    }

    @Test("overflow-x: hidden on body (which makes overflow-y auto) is no lock and does not keep html locked")
    func horizontalOnlyIsNoLock() throws {
        let value = try plan(
            html: "{overflowY: 'hidden'}", body: "{overflowY: 'auto', position: 'static', top: 'auto', scrolls: false}")
        #expect(value.forProperty("html").toBool())
        #expect(!value.forProperty("body").toBool())
    }

    @Test("A page that scrolls inside body behind a hidden html is left alone: it scrolls already")
    func bodyScroller() throws {
        let value = try plan(
            html: "{overflowY: 'hidden'}", body: "{overflowY: 'auto', position: 'static', top: 'auto', scrolls: true}")
        #expect(!value.forProperty("html").toBool())
    }

    @Test("A body pinned with position: fixed and a negative top goes back to where the reader was")
    func fixedBodyKeepsPlace() throws {
        let value = try plan(
            html: "{overflowY: 'visible'}", body: "{overflowY: 'visible', position: 'fixed', top: '-1200px'}")
        #expect(value.forProperty("fixed").toBool())
        #expect(value.forProperty("y").toDouble() == 1200)
        let top = try plan(
            html: "{overflowY: 'visible'}", body: "{overflowY: 'visible', position: 'fixed', top: '0px'}")
        #expect(top.forProperty("y").isNull)
    }

    @Test("A page that locks nothing is left as it was")
    func noLock() throws {
        let value = try plan(
            html: "{overflowY: 'visible'}", body: "{overflowY: 'visible', position: 'static', top: 'auto'}")
        for key in ["html", "body", "fixed"] { #expect(!value.forProperty(key).toBool()) }
        #expect(value.forProperty("y").isNull)
    }
}

/// The whole action against a stand-in page: elements with boxes in a 1920 by 1080 viewport, a
/// `layer` that decides what hit tests find (higher is on top), computed styles and inline styles
/// that record what the script changed.
private let page = """
    var window = this, innerWidth = 1920, innerHeight = 1080, scrollX = 0, scrolledTo = null;
    function scrollTo(o) { scrolledTo = typeof o === 'object' ? o.top : arguments[1]; }
    var order = 0;
    function El(tag, props) {
      var el = this;
      this.tagName = tag; this.nodeType = 1; this.kids = []; this.parentNode = null; this.attrs = {};
      this.order = order++; this.layer = 0; this.text = ''; this.className = ''; this.id = '';
      this.box = {l: 0, t: 0, r: 0, b: 0};
      this.cs = {position: 'static', display: 'block', visibility: 'visible', opacity: '1', zIndex: 'auto',
        backgroundColor: 'rgba(0, 0, 0, 0)', backgroundImage: 'none', pointerEvents: 'auto', overflowY: 'visible', top: 'auto'};
      this.set = {}; this.removed = [];
      this.style = {setProperty: function(p, v) { el.set[p] = v; }, removeProperty: function(p) { el.removed.push(p); }};
      for (var k in props) { if (k === 'cs') { for (var s in props.cs) { this.cs[s] = props.cs[s]; } } else { this[k] = props[k]; } }
    }
    El.prototype.appendChild = function(c) { c.parentNode = this; this.kids.push(c); return c; };
    El.prototype.removeChild = function(c) { this.kids.splice(this.kids.indexOf(c), 1); c.parentNode = null; };
    El.prototype.getRootNode = function() { return document; };
    El.prototype.getAttribute = function(n) { return n in this.attrs ? this.attrs[n] : null; };
    El.prototype.hasAttribute = function(n) { return n in this.attrs; };
    El.prototype.removeAttribute = function(n) { delete this.attrs[n]; };
    El.prototype.matches = function(s) { return s === ':modal' && !!this.modal; };
    El.prototype.close = function() { this.closed = true; };
    El.prototype.contains = function(o) { for (var n = o; n; n = n.parentNode) { if (n === this) { return true; } } return false; };
    El.prototype.getBoundingClientRect = function() {
      var b = this.box; return {left: b.l, top: b.t, right: b.r, bottom: b.b, width: b.r - b.l, height: b.b - b.t};
    };
    Object.defineProperty(El.prototype, 'children', {get: function() { return this.kids; }});
    Object.defineProperty(El.prototype, 'innerText', {get: function() {
      return [this.text].concat(this.kids.map(function(k) { return k.innerText; })).join(' ');
    }});
    El.prototype.querySelectorAll = function() {
      var out = [];
      (function walk(n) { n.kids.forEach(function(k) { out.push(k); walk(k); }); })(this);
      return out;
    };
    function shown(el) {
      for (var n = el; n; n = n.parentNode) { if (n.cs.display === 'none' || n.set.display === 'none' || n.closed) { return false; } }
      return true;
    }
    function hits(x, y) {
      return document.documentElement.querySelectorAll('*').concat([document.documentElement]).filter(function(el) {
        var b = el.box;
        return shown(el) && el.cs.pointerEvents !== 'none' && x >= b.l && x < b.r && y >= b.t && y < b.b;
      }).sort(function(a, b) { return b.layer - a.layer || b.order - a.order; });
    }
    var html = new El('HTML', {box: {l: 0, t: 0, r: 1920, b: 1080}});
    var body = html.appendChild(new El('BODY', {box: {l: 0, t: 0, r: 1920, b: 1080}, scrollHeight: 1080, clientHeight: 1080}));
    var document = {
      documentElement: html, body: body, head: html.appendChild(new El('HEAD')),
      fullscreenElement: null,
      querySelectorAll: function(s) { return html.querySelectorAll(s); },
      createElement: function(tag) { return new El(tag.toUpperCase(), {box: {l: 0, t: 0, r: 1920, b: 1080}}); },
      elementFromPoint: function(x, y) { return hits(x, y)[0] || null; },
      elementsFromPoint: function(x, y) { return hits(x, y); }
    };
    function getComputedStyle(el, pseudo) {
      if (pseudo) { return (el.pseudo && el.pseudo[pseudo]) || {content: 'none'}; }
      var cs = Object.create(el.cs);
      if (el.set.display) { cs.display = el.set.display; }
      return cs;
    }
    document.defaultView = window;
    function add(parent, tag, props) { return parent.appendChild(new El(tag, props)); }
    // The article every case shares: a long text under everything.
    var article = add(body, 'MAIN', {box: {l: 0, t: 0, r: 1920, b: 3000}, text: new Array(200).join('Readable text. ')});
    """

@Suite struct ClearOverlaysScriptTests {
    private func run(_ setup: String, report: String = "''") throws -> (result: ClearOverlays.Result, report: String) {
        let value = try evaluate("var answer = \(ClearOverlays.script)\n[answer, \(report)]", setup: page + setup)
        let result = try #require(ClearOverlays.Result(json: value.atIndex(0).toString()))
        return (result, value.atIndex(1).toString())
    }

    private let lockedBackdrop = """
        body.cs.overflowY = 'hidden';
        var bar = add(body, 'HEADER', {box: {l: 0, t: 0, r: 1920, b: 90}, layer: 5, text: 'Site header',
          cs: {position: 'fixed', zIndex: '10', backgroundColor: 'rgb(255, 255, 255)'}});
        var popup = add(body, 'DIV', {className: 'popup', cs: {display: 'none', position: 'fixed'}});
        var shade = add(body, 'DIV', {className: 'shade', box: {l: 0, t: 0, r: 1920, b: 1080}, layer: 9,
          cs: {position: 'fixed', zIndex: '1000', backgroundColor: 'rgba(0, 0, 0, 0.6)'}});
        """

    @Test("The backdrop a hidden pop-up left goes, the header stays, and body scrolls again")
    func backdropAndLock() throws {
        let (result, report) = try run(
            lockedBackdrop,
            report: "[shade.set.display, bar.set.display || 'kept', body.removed.join(','), "
                + "document.head.kids.map(function(s) { return s.textContent; }).join('')].join('|')")
        #expect(result == ClearOverlays.Result(hidden: 1, unlocked: true, reasons: ["backdrop"]))
        let parts = report.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        #expect(parts[0] == "none")
        #expect(parts[1] == "kept")
        #expect(parts[2].contains("overflow"))
        #expect(parts[3].contains("html body:not(#__wb_unlock):not(#__wb_unlock){overflow-y:visible!important;"))
    }

    @Test("A body pinned at top: -1200px is freed and the page scrolls back to 1200, where the reader was")
    func pinnedBody() throws {
        let (result, report) = try run(
            lockedBackdrop + "body.cs.overflowY = 'visible'; body.cs.position = 'fixed'; body.cs.top = '-1200px';",
            report: "scrolledTo + '|' + body.removed.join(',')")
        #expect(result.hidden == 1 && result.unlocked)
        #expect(report == "1200|position,top")
    }

    @Test("A modal wrapper and the backdrop inside it are one overlay, so the toast counts what the user saw")
    func nestedCountsOnce() throws {
        let (result, report) = try run(
            """
            var wrap = add(body, 'DIV', {className: 'modal', box: {l: 0, t: 0, r: 1920, b: 1080}, layer: 9,
              cs: {position: 'fixed', zIndex: '1050'}});
            var inner = add(wrap, 'DIV', {className: 'modal-backdrop', box: {l: 0, t: 0, r: 1920, b: 1080}, layer: 9,
              cs: {position: 'fixed', backgroundColor: 'rgba(0, 0, 0, 0.5)'}});
            """, report: "(wrap.set.display || '-') + '|' + (inner.set.display || '-')")
        #expect(result.hidden == 1)
        #expect(report == "none|-")
    }

    @Test("A backdrop that lets pointer events through is found too: the picker cannot point at it, this can")
    func passThroughBackdrop() throws {
        let (result, _) = try run(
            """
            add(body, 'DIV', {box: {l: 0, t: 0, r: 1920, b: 1080}, layer: 9,
              cs: {position: 'fixed', zIndex: '50', pointerEvents: 'none', backgroundColor: 'rgba(0, 0, 0, 0.7)'}});
            """)
        #expect(result.hidden == 1)
    }

    @Test("A backdrop drawn as body::after, which no element stands for, gets a rule that hides it")
    func pseudoBackdrop() throws {
        let (result, report) = try run(
            """
            body.cs.overflowY = 'hidden';
            body.pseudo = {'::after': {content: '""', position: 'fixed', display: 'block', width: '1920px', height: '1080px',
              top: '0px', left: '0px', right: '0px', bottom: '0px', opacity: '1', zIndex: 'auto',
              backgroundColor: 'rgba(0, 0, 0, 0.65)', pointerEvents: 'auto'}};
            """, report: "document.head.kids.map(function(s) { return s.textContent; }).join('')")
        #expect(result == ClearOverlays.Result(hidden: 1, unlocked: true, reasons: ["backdrop"]))
        #expect(report.contains("html body:not(#__wb_unlock):not(#__wb_unlock)::after{display:none!important}"))
    }

    @Test("A modal <dialog> is closed: its ::backdrop covers the page and makes the rest inert")
    func modalDialog() throws {
        let (result, report) = try run(
            """
            var dialog = add(body, 'DIALOG', {modal: true, open: true, box: {l: 760, t: 400, r: 1160, b: 680}, layer: 99,
              text: 'Please turn off your blocker', cs: {position: 'fixed'}});
            article.attrs.inert = '';
            """, report: "dialog.closed + '|' + article.hasAttribute('inert')")
        #expect(result == ClearOverlays.Result(hidden: 1, unlocked: true, reasons: ["dialog"]))
        #expect(report == "true|false")
    }

    @Test("A page with only its own layers keeps them: a background under the text, an app shell, a hero picture")
    func sparesThePage() throws {
        let (result, report) = try run(
            """
            var backdrop = add(body, 'DIV', {box: {l: 0, t: 0, r: 1920, b: 1080}, layer: -1,
              cs: {position: 'fixed', zIndex: '-1', backgroundImage: 'url(sky.jpg)'}});
            var shell = add(body, 'DIV', {id: 'app', box: {l: 0, t: 0, r: 1920, b: 1080}, layer: 3,
              cs: {position: 'fixed', backgroundColor: 'rgb(255, 255, 255)'}});
            shell.appendChild(article);
            body.kids.splice(body.kids.indexOf(article), 1);
            """, report: "(backdrop.set.display || '-') + (shell.set.display || '-')")
        #expect(result == ClearOverlays.Result(hidden: 0, unlocked: false))
        #expect(report == "--")
    }

    @Test("The script compiles, and an answer without overlays decodes")
    func compiles() throws {
        let context = try #require(JSContext())
        context.evaluateScript("(function () { return function () {\n" + ClearOverlays.script + "\n}; })()")
        #expect(context.exception == nil, "\(context.exception?.toString() ?? "")")
        #expect(
            ClearOverlays.Result(json: #"{"hidden":0,"unlocked":false,"reasons":[]}"#)
                == ClearOverlays.Result(hidden: 0, unlocked: false))
        #expect(ClearOverlays.Result(json: "") == nil)
    }
}

/// The picker points with hit tests, which pass through a layer with `pointer-events: none`: on a page
/// darkened by such a backdrop, pointing selects the paragraph under it and the backdrop cannot be
/// chosen. Up ("larger") from the top of the page reaches it instead.
@Suite struct PickerLayerTests {
    private func layer(_ setup: String, at point: (Double, Double) = (960, 540), from: String = "paragraph") throws
        -> String
    {
        try evaluate(
            "var found = (\(ElementPicker.passThroughLayer))(document, \(point.0), \(point.1), \(from), []); "
                + "found ? (found.id || found.tagName) : 'none'",
            setup: page + "var paragraph = add(article, 'P', {box: {l: 90, t: 500, r: 900, b: 560}});" + setup
        ).toString()
    }

    @Test("A see-through backdrop that hit tests miss is offered above the element pointed at")
    func passThroughBackdrop() throws {
        let setup = """
            add(body, 'DIV', {id: 'shade', box: {l: 0, t: 0, r: 1920, b: 1080},
              cs: {position: 'fixed', pointerEvents: 'none', backgroundColor: 'rgba(0, 0, 0, 0.6)'}});
            """
        #expect(try layer(setup) == "shade")
    }

    @Test("A layer hit tests do find, a small one, an invisible one or one off the point is not offered")
    func notOffered() throws {
        #expect(
            try layer("add(body, 'DIV', {id: 'hit', box: {l: 0, t: 0, r: 1920, b: 1080}, cs: {position: 'fixed'}});")
                == "none")
        #expect(
            try layer(
                "add(body, 'DIV', {box: {l: 0, t: 0, r: 1920, b: 500}, cs: {position: 'fixed', pointerEvents: 'none'}});",
                at: (960, 100)) == "none")
        #expect(
            try layer(
                "add(body, 'DIV', {box: {l: 0, t: 0, r: 1920, b: 1080}, cs: {position: 'fixed', pointerEvents: 'none', opacity: '0'}});"
            ) == "none")
        #expect(
            try layer(
                "add(body, 'DIV', {box: {l: 0, t: 0, r: 1920, b: 1080}, cs: {position: 'fixed', pointerEvents: 'none'}});",
                at: (1950, 540)) == "none")
    }
}
