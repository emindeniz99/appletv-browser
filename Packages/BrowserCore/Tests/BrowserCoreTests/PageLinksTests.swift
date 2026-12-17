import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// Smart focus's page side runs in WebKit, but what it lists and what it leaves out are plain
/// JavaScript rules. These tests run them in JavaScriptCore against a small stand-in DOM: elements
/// with fixed boxes, computed styles, attributes, shadow roots and frames, a hit test that returns
/// the last element in document order under a point, and scroll boxes that move their children.
/// A rule that lists a hidden or covered element puts the ring on nothing; one that drops a
/// usable element makes it unreachable without the pointer.
private func context() throws -> JSContext {
    let context = try #require(JSContext())
    context.exceptionHandler = { _, exception in
        Issue.record("JavaScript threw: \(exception?.toString() ?? "?")")
    }
    context.evaluateScript(
        #"""
        // `tag[attr=value]`, and one `:not([attr=value i])` after it (`editableSelector`).
        function parseSimple(sel) {
          var m = /^([a-zA-Z0-9-]*)(?:\[([a-z-]+)(?:=([^\]\s]+))?\])?(?::not\(\[([a-z-]+)=([^\]\s]+)( i)?\]\))?$/.exec(sel.trim());
          if (!m) { return null; }
          return {tag: m[1].toUpperCase(), attr: m[2] || null, value: m[3] === undefined ? null : m[3],
                  not: m[4] ? {attr: m[4], value: m[5], fold: !!m[6]} : null};
        }
        function El(tag, props, kids) {
          props = props || {};
          var e = {tagName: tag.toUpperCase(), nodeType: 1, attrs: props.attrs || {}, kids: kids || [],
                   box: props.rect || null, lines: props.lines || null, disabled: !!props.disabled,
                   scrollTop: 0, scrollLeft: 0, clientTop: 0, clientLeft: 0, innerText: props.text || '',
                   offsetWidth: props.rect ? props.rect[2] : 0,
                   style: {visibility: 'visible', opacity: '1', overflowX: 'visible', overflowY: 'visible',
                           position: 'static', cursor: 'auto', pointerEvents: 'auto'}};
          for (var k in (props.style || {})) { e.style[k] = props.style[k]; }
          if (props.modal) { e.modal = true; }
          if (props.scroll) { e.scrollHeight = props.scroll[1]; e.scrollWidth = props.scroll[0]; }
          e.clientWidth = e.box ? e.box[2] : 0;
          e.clientHeight = e.box ? e.box[3] : 0;
          if (e.scrollHeight === undefined) { e.scrollHeight = e.clientHeight; e.scrollWidth = e.clientWidth; }
          e.getAttribute = function(n) { return Object.prototype.hasOwnProperty.call(this.attrs, n) ? this.attrs[n] : null; };
          e.hasAttribute = function(n) { return this.getAttribute(n) !== null; };
          e.shift = function() {
            var x = 0, y = 0;
            for (var p = this.parentNode; p && p.nodeType === 1; p = p.parentNode) { x += p.scrollLeft; y += p.scrollTop; }
            return [x, y];
          };
          e.getBoundingClientRect = function() {
            if (!this.box) { return {left: 0, top: 0, right: 0, bottom: 0, width: 0, height: 0}; }
            var s = this.shift(), b = this.box;
            return {left: b[0] - s[0], top: b[1] - s[1], right: b[0] + b[2] - s[0], bottom: b[1] + b[3] - s[1], width: b[2], height: b[3]};
          };
          e.getClientRects = function() {
            if (!this.box) { return []; }
            if (!this.lines) { return [this.getBoundingClientRect()]; }
            var s = this.shift();
            return this.lines.map(function(b) {
              return {left: b[0] - s[0], top: b[1] - s[1], right: b[0] + b[2] - s[0], bottom: b[1] + b[3] - s[1], width: b[2], height: b[3]};
            });
          };
          e.matches = function(selector) {
            var self = this;
            return selector.split(',').some(function(part) {
              var p = parseSimple(part);
              if (!p) { return false; }
              if (p.tag && p.tag !== self.tagName) { return false; }
              if (p.attr) {
                var v = self.getAttribute(p.attr);
                if (v === null) { return false; }
                if (p.value !== null && v !== p.value) { return false; }
              }
              if (p.not) {
                var n = self.getAttribute(p.not.attr);
                if (n !== null && (p.not.fold ? n.toLowerCase() === p.not.value : n === p.not.value)) { return false; }
              }
              return true;
            });
          };
          e.contains = function(o) { for (; o; o = o.parentNode || o.host) { if (o === this) { return true; } } return false; };
          e.getRootNode = function() { var n = this; while (n.parentNode) { n = n.parentNode; } return n; };
          e.scrollBy = function(o) { this.scrollLeft += o.left || 0; this.scrollTop += o.top || 0; };
          e.querySelector = function(sel) {
            var all = descendants(this), p = parseSimple(sel);
            for (var i = 0; i < all.length; i++) { if (all[i].matches(sel)) { return all[i]; } }
            return null;
          };
          e.isConnected = true;
          e.children = e.kids;
          if (props.shadow) { e.shadowRoot = makeRoot(props.shadow, 11); e.shadowRoot.host = e; }
          for (var i = 0; i < e.kids.length; i++) { e.kids[i].parentNode = e; }
          return e;
        }
        function descendants(node, out) {
          out = out || [];
          (node.kids || []).forEach(function(k) { out.push(k); descendants(k, out); });
          return out;
        }
        function makeRoot(kids, type) {
          var root = {nodeType: type, kids: kids, children: kids};
          kids.forEach(function(k) { k.parentNode = root; });
          root.querySelectorAll = function() { return descendants(root); };
          // Only what the scanner asks for: an open modal <dialog> (its `modal` prop).
          root.querySelector = function(sel) {
            if (sel !== 'dialog:modal') { return null; }
            var all = descendants(root);
            for (var i = 0; i < all.length; i++) { if (all[i].tagName === 'DIALOG' && all[i].modal) { return all[i]; } }
            return null;
          };
          root.elementFromPoint = function(x, y) {
            var all = descendants(root), hit = null;
            for (var i = 0; i < all.length; i++) {
              var el = all[i];
              if (el.style.pointerEvents === 'none' || el.style.visibility === 'hidden') { continue; }
              var r = el.getBoundingClientRect();
              if (r.width > 0 && x >= r.left && x < r.right && y >= r.top && y < r.bottom) { hit = el; }
            }
            if (hit && hit.shadowRoot) { return hit; }
            return hit;
          };
          return root;
        }
        // A window of w × h whose document holds `kids` inside <html><body>.
        function Win(w, h, kids) {
          var body = El('body', {rect: [0, 0, w, h]}, kids);
          var html = El('html', {rect: [0, 0, w, h]}, [body]);
          var doc = makeRoot([html], 9);
          var win = {innerWidth: w, innerHeight: h, scrollX: 0, scrollY: 0, length: 0, document: doc, frameElement: null};
          win.top = win;
          win.parent = win;
          win.getComputedStyle = function(el) { return el.style; };
          doc.defaultView = win;
          doc.documentElement = html;
          doc.body = body;
          doc.scrollingElement = html;
          function own(n) { n.ownerDocument = doc; (n.kids || []).forEach(own); if (n.shadowRoot) { n.shadowRoot.kids.forEach(own); } }
          own(html);
          return win;
        }
        // Frame element `frame` shows window `inner`: same origin unless `cross`.
        function attach(outer, frame, inner, cross) {
          var index = outer.length;
          outer[index] = inner;
          outer.length = index + 1;
          inner.parent = outer;
          inner.top = outer.top;
          frame.contentWindow = inner;
          if (cross) {
            Object.defineProperty(frame, 'contentDocument', {get: function() { throw new Error('cross-origin'); }});
          } else {
            frame.contentDocument = inner.document;
            inner.frameElement = frame;
          }
        }
        """#)
    return context
}

private struct Listed: Equatable {
    var rects: [[Double]]
    var hidden: [Bool]
    var kinds: [String]
    var names: [String]
}

/// Runs `linkTargets` on the window `setup` builds (its last expression), and returns the items
/// with each element's `id` attribute.
private func list(_ setup: String) throws -> (Listed, JSValue) {
    let context = try context()
    let script = """
        (function(){
          var win = (function(){ \(setup) })();
          var res = (\(PageFunctions.linkTargets))(win, '\(PageFunctions.linkSelector)', '\(PageFunctions.linkWeakSelector)',
            \(PageFunctions.framePath));
          return {rects: res.items.map(function(m) { return [m.l, m.t, m.r, m.b]; }),
                  hidden: res.items.map(function(m) { return !!m.o; }),
                  kinds: res.items.map(function(m) { return m.k; }),
                  autofocus: res.items.map(function(m) { return !!m.af; }),
                  focused: res.items.map(function(m) { return !!m.fo; }),
                  names: res.els.map(function(e) { return e.getAttribute('id') || ''; }),
                  frames: res.frames, pics: res.pics};
        })()
        """
    let value = try #require(context.evaluateScript(script))
    let listed = Listed(
        rects: (value.forProperty("rects").toArray() as? [[Double]]) ?? [],
        hidden: (value.forProperty("hidden").toArray() as? [Bool]) ?? [],
        kinds: (value.forProperty("kinds").toArray() as? [String]) ?? [],
        names: (value.forProperty("names").toArray() as? [String]) ?? [])
    return (listed, value)
}

@Suite struct LinkTargetsScriptTests {
    @Test("Drawn surfaces on screen are listed apart from the targets, for the Vision fallback")
    func pictures() throws {
        let (listed, value) = try list(
            """
            return Win(1000, 600, [
              El('canvas', {rect: [10, 10, 400, 200], attrs: {id: 'game'}}),
              El('img', {rect: [450, 10, 200, 60], attrs: {id: 'button-picture'}}),
              El('svg', {rect: [700, 10, 20, 10], attrs: {id: 'icon'}}),
              El('canvas', {rect: [10, 300, 300, 100], attrs: {id: 'hidden'}, style: {visibility: 'hidden'}}),
              El('img', {rect: [10, 700, 300, 100], attrs: {id: 'below'}}),
              El('a', {rect: [450, 300, 100, 30], attrs: {href: '/a', id: 'link'}}),
            ]);
            """)
        // The canvas and the picture of a button; not the 20 x 10 icon, the hidden canvas or the
        // picture below the screen. None of them is a target: nothing marks them as clickable.
        let pics = (value.forProperty("pics").toArray() as? [[String: Double]]) ?? []
        #expect(pics.map { [$0["l"], $0["t"], $0["r"], $0["b"]] } == [[10, 10, 410, 210], [450, 10, 650, 70]])
        #expect(listed.names == ["link"])
    }

    @Test("Links, buttons, fields and players are listed with their kind; things that cannot be used are not")
    func whatIsListed() throws {
        let (listed, _) = try list(
            """
            return Win(1000, 600, [
              El('a', {rect: [10, 10, 100, 30], attrs: {href: '/a', id: 'link'}}),
              El('a', {rect: [10, 50, 100, 30], attrs: {id: 'anchor-without-href'}}),
              El('button', {rect: [10, 90, 100, 30], attrs: {id: 'button'}}),
              El('button', {rect: [10, 130, 100, 30], attrs: {id: 'disabled'}, disabled: true}),
              El('button', {rect: [10, 170, 100, 30], attrs: {id: 'aria-disabled', 'aria-disabled': 'true'}}),
              El('input', {rect: [10, 210, 200, 30], attrs: {id: 'field', type: 'search'}}),
              El('input', {rect: [10, 250, 20, 20], attrs: {id: 'box', type: 'checkbox'}}),
              El('input', {attrs: {id: 'hidden-input', type: 'hidden'}}),
              El('select', {rect: [300, 10, 100, 30], attrs: {id: 'select'}}),
              El('video', {rect: [300, 60, 320, 180], attrs: {id: 'video'}}),
              El('button', {rect: [300, 300, 100, 30], attrs: {id: 'invisible'}, style: {visibility: 'hidden'}}),
              El('button', {rect: [300, 340, 1, 1], attrs: {id: 'pixel'}}),
            ]);
            """)
        #expect(listed.names == ["link", "button", "field", "box", "select", "video"])
        #expect(listed.kinds == ["l", "b", "f", "b", "f", "m"])
        #expect(listed.hidden.allSatisfy { !$0 })
    }

    @Test("Every editable element is a field: contenteditable with no value and plaintext-only too")
    func editableElements() throws {
        // `[contenteditable=true]` matched only the first, so the ring never reached the others
        // (docs/bugs/2026-12-07-date-and-editable-fields-no-prompt.md). An island marked `false`
        // inside an editor, in any case, is no target of its own: the editor around it is.
        let (listed, _) = try list(
            """
            var island = El('span', {rect: [20, 20, 100, 30], attrs: {id: 'island', contenteditable: 'False'}});
            var t = El('div', {rect: [10, 10, 300, 60], attrs: {id: 'true', contenteditable: 'true'}}, [island]);
            var bare = El('div', {rect: [10, 90, 300, 60], attrs: {id: 'bare', contenteditable: ''}});
            var plain = El('div', {rect: [10, 170, 300, 60], attrs: {id: 'plain', contenteditable: 'plaintext-only'}});
            var off = El('div', {rect: [10, 250, 300, 60], attrs: {id: 'off', contenteditable: 'false'}});
            [t, bare, plain].forEach(function(e) { e.isContentEditable = true; });
            [island, off].forEach(function(e) { e.isContentEditable = false; });
            return Win(1000, 600, [t, bare, plain, off]);
            """)
        #expect(listed.names == ["true", "bare", "plain"])
        #expect(listed.kinds == ["f", "f", "f"])
    }

    @Test("Transparent, inert and clipped-away elements are left out; a fixed element escapes its parent's clip")
    func hiddenByAncestors() throws {
        let (listed, _) = try list(
            """
            return Win(1000, 600, [
              El('div', {rect: [0, 0, 300, 100], style: {opacity: '0'}}, [El('a', {rect: [10, 10, 80, 20], attrs: {href: '#', id: 'faded'}})]),
              El('div', {rect: [0, 100, 300, 100], attrs: {inert: ''}}, [El('a', {rect: [10, 110, 80, 20], attrs: {href: '#', id: 'inert'}})]),
              El('ul', {rect: [400, 0, 200, 0], style: {overflowY: 'hidden'}}, [
                El('a', {rect: [400, 10, 80, 20], attrs: {href: '#', id: 'closed-menu'}}),
                El('a', {rect: [400, 30, 80, 20], attrs: {href: '#', id: 'closed-fixed'}, style: {position: 'fixed'}}),
              ]),
              El('div', {rect: [0, 300, 200, 50], style: {overflowX: 'hidden'}}, [
                El('a', {rect: [10, 310, 80, 20], attrs: {href: '#', id: 'slide-1'}}),
                El('a', {rect: [210, 310, 80, 20], attrs: {href: '#', id: 'slide-2'}}),
              ]),
            ]);
            """)
        #expect(listed.names == ["closed-fixed", "slide-1"])
    }

    @Test("Something covering an element on screen hides it, unless it is a small fixed or sticky bar")
    func covered() throws {
        let (listed, _) = try list(
            """
            return Win(1000, 600, [
              El('a', {rect: [10, 20, 80, 20], attrs: {href: '#', id: 'under-header'}}),
              El('a', {rect: [10, 300, 80, 20], attrs: {href: '#', id: 'under-dialog'}}),
              El('header', {rect: [0, 0, 1000, 60], style: {position: 'sticky'}}),
              El('div', {rect: [0, 200, 1000, 400], style: {position: 'fixed'}}, [
                El('button', {rect: [400, 400, 100, 40], attrs: {id: 'dialog-button'}}),
              ]),
            ]);
            """)
        // The header is 60 of 600 points: under it is kept, marked hidden (a scroll brings it out).
        // The dialog's box is 400 of 600: under it is gone, and the ring stays in the dialog.
        #expect(listed.names == ["under-header", "dialog-button"])
        #expect(listed.hidden == [true, false])
    }

    @Test("Off screen is kept and marked; more than three screens away is not listed")
    func offScreen() throws {
        let (listed, _) = try list(
            """
            return Win(1000, 600, [
              El('a', {rect: [10, 700, 80, 20], attrs: {href: '#', id: 'next-screen'}}),
              El('a', {rect: [10, 600 * 3 + 50, 80, 20], attrs: {href: '#', id: 'far'}}),
            ]);
            """)
        #expect(listed.names == ["next-screen"])
        #expect(listed.hidden == [true])
    }

    @Test("A long list in its own scroll box: items scrolled out of the box are kept, marked, not taken as covered")
    func scrollBox() throws {
        let (listed, _) = try list(
            """
            var items = [];
            for (var i = 0; i < 10; i++) { items.push(El('a', {rect: [10, 100 + i * 50, 200, 40], attrs: {href: '#', id: 'item-' + i}})); }
            return Win(1000, 600, [
              El('div', {rect: [0, 100, 300, 200], scroll: [300, 500], style: {overflowY: 'auto'}}, items),
              El('p', {rect: [0, 300, 1000, 300]}),
            ]);
            """)
        #expect(listed.names.count == 10)
        // Items 0 to 3 show in the 200-point box; the rest sit under the paragraph after it on
        // screen, which a hit test would have taken as covering them.
        #expect(listed.hidden == [false, false, false, false] + Array(repeating: true, count: 6))
    }

    @Test(
        "onclick and tabindex count unless the tabindex is negative or the element fills the screen; a pointer cursor counts once"
    )
    func weakAndCursor() throws {
        let (listed, _) = try list(
            """
            return Win(1000, 600, [
              El('div', {rect: [10, 10, 100, 30], attrs: {onclick: 'go()', id: 'onclick'}}),
              El('div', {rect: [10, 50, 100, 30], attrs: {tabindex: '0', id: 'tabindex'}}),
              El('div', {rect: [10, 90, 100, 30], attrs: {tabindex: '-1', id: 'programmatic'}}),
              El('div', {rect: [0, 0, 1000, 600], attrs: {onclick: 'x()', id: 'wrapper'}, style: {pointerEvents: 'none'}}),
              El('div', {rect: [300, 10, 200, 60], attrs: {id: 'card'}, style: {cursor: 'pointer'}}, [
                El('span', {rect: [310, 20, 50, 20], attrs: {id: 'card-text'}, style: {cursor: 'pointer'}}),
              ]),
            ]);
            """)
        #expect(listed.names == ["onclick", "tabindex", "card"])
    }

    @Test("A label is skipped when its control is drawn, kept when the control is hidden (a styled checkbox)")
    func labels() throws {
        let (listed, _) = try list(
            """
            var shown = El('input', {rect: [120, 10, 20, 20], attrs: {type: 'checkbox', id: 'shown-box'}});
            var styled = El('input', {attrs: {type: 'checkbox', id: 'styled-box'}});
            var a = El('label', {rect: [10, 10, 100, 20], attrs: {id: 'label-a'}});
            var b = El('label', {rect: [10, 50, 100, 20], attrs: {id: 'label-b'}});
            a.control = shown;
            b.control = styled;
            return Win(1000, 600, [a, shown, b, styled]);
            """)
        #expect(listed.names == ["shown-box", "label-b"])
    }

    @Test("Shadow roots and same-origin frames are walked; their boxes come back in the page's pixels")
    func shadowAndFrames() throws {
        let (listed, _) = try list(
            """
            var inner = Win(400, 200, [El('a', {rect: [20, 30, 100, 20], attrs: {href: '#', id: 'in-frame'}})]);
            var frame = El('iframe', {rect: [300, 100, 432, 232],
              style: {borderLeftWidth: '6', paddingLeft: '10', borderTopWidth: '6', paddingTop: '10', borderRightWidth: '6', paddingRight: '10'}});
            var host = El('my-widget', {rect: [10, 400, 200, 50], shadow: [El('button', {rect: [20, 410, 80, 30], attrs: {id: 'in-shadow'}})]});
            var win = Win(1000, 600, [frame, host]);
            attach(win, frame, inner, false);
            return win;
            """)
        #expect(listed.names == ["in-frame", "in-shadow"])
        // The frame's content starts 16 points in (6 border, 10 padding), at scale 1.
        #expect(listed.rects.first == [336, 146, 436, 166])
    }

    /// Reader's article is in a closed shadow root, so its host answers no `shadowRoot`. Without
    /// the pointer world, smart focus runs in the client world, which keeps the root on
    /// `window.__wbReader` (`ReaderScript.show`); without that, Reader's links were out of reach.
    @Test("Reader's closed root is walked through the client world's own record of it, and only its host's")
    func readerClosedRoot() throws {
        func names(recordedHost: String) throws -> [String] {
            try list(
                """
                var reader = El('div', {rect: [0, 0, 1000, 600], attrs: {'data-wb-reader': ''}});
                var detached = El('div', {rect: [0, 0, 1000, 600]});
                var link = El('a', {rect: [100, 200, 300, 40], attrs: {href: '/part-2', id: 'in-reader'}});
                var root = makeRoot([link], 11);
                root.host = reader;
                var win = Win(1000, 600, [reader]);
                link.ownerDocument = win.document;
                win.__wbReader = {host: \(recordedHost), root: root};
                return win;
                """
            ).0.names
        }
        #expect(try names(recordedHost: "reader") == ["in-reader"])
        #expect(try names(recordedHost: "detached") == [], "a root recorded for another element was walked")
    }

    @Test("A frame from another origin is listed with its path and content box, for the browser to ask")
    func crossOriginFrame() throws {
        let (_, value) = try list(
            """
            var inner = Win(400, 200, []);
            var frame = El('iframe', {rect: [300, 100, 400, 200]});
            var win = Win(1000, 600, [El('a', {rect: [10, 10, 80, 20], attrs: {href: '#'}}), frame]);
            attach(win, frame, inner, true);
            return win;
            """)
        let frames = value.forProperty("frames").toArray() as? [[String: Any]] ?? []
        #expect(frames.count == 1)
        #expect(frames.first?["path"] as? String == "0")
        #expect((frames.first?["l"] as? NSNumber)?.doubleValue == 300)
        #expect((frames.first?["w"] as? NSNumber)?.doubleValue == 400)
    }
}

/// The five smart focus defects of the owner's site trial (2026-11-14), each a page shape the
/// scanner got wrong. Page shapes only; the fixtures are generic.
@Suite struct LinkTargetsTrialTests {
    @Test("A large hidden menu before the content does not use up the scan: a subtree with no box is skipped")
    func hiddenMenuBudget() throws {
        // A display: none menu of 7,000 items (14,000 elements) sits before the content's tiles.
        // Walked element by element it spent the whole budget, and the ring never reached a tile.
        let (listed, _) = try list(
            """
            var items = [];
            for (var i = 0; i < 7000; i++) { items.push(El('li', {}, [El('a', {attrs: {href: '/m' + i}})])); }
            var tiles = [];
            for (var t = 0; t < 6; t++) { tiles.push(El('a', {rect: [20 + t * 300, 400, 280, 160], attrs: {href: '/t' + t, id: 'tile-' + t}})); }
            return Win(1920, 1080, [
              El('a', {rect: [20, 20, 100, 40], attrs: {href: '/', id: 'logo'}}),
              El('nav', {style: {display: 'none'}}, [El('ul', {}, items)]),
              El('div', {style: {display: 'contents'}}, tiles),
            ]);
            """)
        // The tiles sit inside a display: contents box, which has no box of its own but draws
        // its children: it must not be skipped like the hidden menu.
        #expect(listed.names == ["logo"] + (0..<6).map { "tile-\($0)" })
    }

    @Test("The scan still stops after 6,000 drawn elements, so a huge page costs what a large one does")
    func drawnBudget() throws {
        let (listed, _) = try list(
            """
            var filler = [];
            for (var i = 0; i < 6500; i++) { filler.push(El('span', {rect: [0, 700, 10, 10]})); }
            return Win(1920, 1080, filler.concat([El('a', {rect: [20, 800, 100, 40], attrs: {href: '/', id: 'late'}})]));
            """)
        #expect(listed.names.isEmpty, "the bound on the scan's cost no longer holds")
    }

    @Test("A play surface larger than 60% of the screen is a target when nothing reachable is inside it")
    func playSurface() throws {
        // A click-to-play poster over a 16:9 player, 1780 × 1000 in a 1920 × 1080 viewport.
        let (poster, _) = try list(
            """
            return Win(1920, 1080, [
              El('a', {rect: [70, 0, 200, 30], attrs: {href: '#', id: 'above'}}),
              El('div', {rect: [70, 40, 1780, 1000], attrs: {id: 'poster'}, style: {cursor: 'pointer'}}, [
                El('span', {rect: [900, 480, 120, 120], style: {cursor: 'pointer'}}),
              ]),
            ]);
            """)
        #expect(poster.names == ["above", "poster"])
        // The same poster inside a frame from another origin, measured against that frame's own
        // viewport, where it covers all of it.
        let (framed, _) = try list(
            """
            return Win(1780, 1000, [El('div', {rect: [0, 0, 1780, 1000], attrs: {id: 'frame-poster'}, style: {cursor: 'pointer'}})]);
            """)
        #expect(framed.names == ["frame-poster"])
        // A page wrapper with a click handler holds the page's links: it stays out, they are in.
        let (wrapper, _) = try list(
            """
            return Win(1920, 1080, [
              El('div', {rect: [0, 0, 1920, 1080], attrs: {onclick: 'x()', id: 'wrapper'}}, [
                El('a', {rect: [20, 20, 200, 40], attrs: {href: '#', id: 'inside'}}),
              ]),
            ]);
            """)
        #expect(wrapper.names == ["inside"])
    }

    @Test("A video under its own transparent controls layer is a target; one under something larger is not")
    func videoUnderControls() throws {
        let (listed, _) = try list(
            """
            return Win(1920, 1080, [
              El('div', {rect: [70, 40, 1780, 1000]}, [
                El('video', {rect: [70, 40, 1780, 1000], attrs: {id: 'video'}}),
                El('div', {rect: [70, 40, 1780, 1000], attrs: {id: 'layer'}}, [
                  El('button', {rect: [100, 980, 60, 50], attrs: {id: 'play'}}),
                ]),
              ]),
            ]);
            """)
        // Before, only the control bar's button was reachable: the layer covered the video's
        // middle and the video counted as covered.
        #expect(listed.names == ["video", "play"])
        let (dialog, _) = try list(
            """
            return Win(1920, 1080, [
              El('video', {rect: [70, 40, 800, 450], attrs: {id: 'video'}}),
              El('div', {rect: [0, 0, 1920, 1080], attrs: {id: 'cover'}}),
            ]);
            """)
        #expect(dialog.names.isEmpty)
    }

    @Test("Under a modal only the modal's targets are listed: not the page on screen, not the page below")
    func modal() throws {
        // A fixed full-screen wrapper that lets clicks through, a dim layer that does too, and a
        // centred panel that is one big link with a small close button in its corner.
        let (through, _) = try list(
            """
            return Win(1920, 1080, [
              El('a', {rect: [20, 20, 200, 40], attrs: {href: '#', id: 'card-top'}}),
              El('a', {rect: [20, 1200, 200, 40], attrs: {href: '#', id: 'card-below'}}),
              El('div', {rect: [0, 0, 1920, 1080], attrs: {id: 'dim'}, style: {position: 'fixed', pointerEvents: 'none'}}),
              El('div', {rect: [0, 0, 1920, 1080], style: {position: 'fixed', pointerEvents: 'none'}}, [
                El('a', {rect: [324, 180, 1272, 721], attrs: {href: '#', id: 'promo'}, style: {pointerEvents: 'auto'}}),
                El('button', {rect: [1540, 190, 46, 46], attrs: {id: 'close'}, style: {pointerEvents: 'auto'}}),
              ]),
            ]);
            """)
        #expect(through.names == ["promo", "close"])
        // A backdrop that catches clicks already hid the page on screen, but not the page below
        // the screen, which a Down then scrolled to under the fixed modal.
        let (catching, _) = try list(
            """
            return Win(1920, 1080, [
              El('a', {rect: [20, 1200, 200, 40], attrs: {href: '#', id: 'card-below'}}),
              El('div', {rect: [0, 0, 1920, 1080], style: {position: 'fixed'}}, [
                El('a', {rect: [324, 180, 1272, 721], attrs: {href: '#', id: 'promo'}}),
              ]),
            ]);
            """)
        #expect(catching.names == ["promo"])
        // An open modal <dialog> makes everything else inert, whatever its size.
        let (dialog, _) = try list(
            """
            return Win(1920, 1080, [
              El('a', {rect: [20, 20, 200, 40], attrs: {href: '#', id: 'card-top'}}),
              El('a', {rect: [20, 1200, 200, 40], attrs: {href: '#', id: 'card-below'}}),
              El('dialog', {rect: [700, 400, 500, 200], modal: true}, [El('button', {rect: [750, 450, 100, 40], attrs: {id: 'ok'}})]),
            ]);
            """)
        #expect(dialog.names == ["ok"])
    }

    @Test("A fixed layer that holds nothing reachable (a page's background) is no modal")
    func fixedBackground() throws {
        let (listed, _) = try list(
            """
            return Win(1920, 1080, [
              El('div', {rect: [0, 0, 1920, 1080], style: {position: 'fixed'}}),
              El('a', {rect: [20, 20, 200, 40], attrs: {href: '#', id: 'top'}}),
              El('a', {rect: [20, 1200, 200, 40], attrs: {href: '#', id: 'below'}}),
            ]);
            """)
        #expect(listed.names == ["top", "below"])
    }
}

@Suite struct LinkRevealScriptTests {
    @Test("A list item below its scroll box's edge is scrolled just inside it, and nothing else moves")
    func revealInScrollBox() throws {
        let context = try context()
        let result = try #require(
            context.evaluateScript(
                """
                (function(){
                  var items = [];
                  for (var i = 0; i < 10; i++) { items.push(El('a', {rect: [10, 100 + i * 50, 200, 40], attrs: {href: '#'}})); }
                  var box = El('div', {rect: [0, 100, 300, 200], scroll: [300, 500], style: {overflowY: 'auto'}}, items);
                  var win = Win(1000, 600, [box]);
                  (\(PageFunctions.revealInside))(\(PageFunctions.scrollChain), \(PageFunctions.linkBox), items[7], 24);
                  var r = items[7].getBoundingClientRect();
                  return [box.scrollTop, r.top, r.bottom, win.document.documentElement.scrollTop];
                })()
                """))
        let numbers = result.toArray() as? [Double] ?? []
        // Item 7 starts at 450 and ends at 490; the box shows 100 to 300, so it moves up by
        // 490 - 300 + 24 = 214, leaving its bottom 24 points above the box's.
        #expect(numbers == [214, 236, 276, 0])
    }

    @Test("The ring's box is a wrapped link's first line, mapped out of a same-origin frame")
    func linkBoxFirstLineInFrame() throws {
        let context = try context()
        let result = try #require(
            context.evaluateScript(
                """
                (function(){
                  var link = El('a', {rect: [20, 30, 300, 50], lines: [[200, 30, 120, 20], [20, 60, 80, 20]]});
                  var inner = Win(400, 200, [link]);
                  var frame = El('iframe', {rect: [100, 100, 800, 400]});
                  var win = Win(1000, 600, [frame]);
                  attach(win, frame, inner, false);
                  var b = (\(PageFunctions.linkBox))(link, null);
                  return [b.l, b.t, b.r, b.b];
                })()
                """))
        // The frame is 400 pixels wide drawn 800 wide: scale 2, offset (100, 100).
        #expect(result.toArray() as? [Double] == [500, 160, 740, 200])
    }

    @Test("The name is the label, else the text with spaces collapsed, else an image's alt")
    func names() throws {
        let context = try context()
        func name(_ setup: String) -> String {
            context.evaluateScript("(\(PageFunctions.linkName))(\(setup))")?.toString() ?? ""
        }
        #expect(name("El('a', {attrs: {'aria-label': 'Home page'}, text: 'ignored'})") == "Home page")
        #expect(name("El('a', {text: '  Row 2,\\n   column 3 '})") == "Row 2, column 3")
        #expect(name("El('a', {}, [El('img', {attrs: {alt: 'Logo'}})])") == "Logo")
        // A <select>'s text is every option's; its name is the chosen one (else its label).
        let select =
            "(function(){ var s = El('select', {text: 'Newest Oldest Popular'}); "
            + "s.options = [{text: 'Newest'}, {text: 'Oldest'}, {text: 'Popular'}]; s.selectedIndex = 1; return s; })()"
        #expect(name(select) == "Oldest")
        #expect(
            name(
                select.replacingOccurrences(
                    of: "{text: 'Newest Oldest Popular'}", with: "{text: 'x', attrs: {'aria-label': 'Sort by'}}"))
                == "Sort by")
    }

    @Test("A field the page focused loses focus when the highlight goes elsewhere; a button keeps it")
    func leaveField() throws {
        let context = try context()
        func run(_ active: String, highlight: String = "El('button', {rect: [0, 50, 80, 30]})") -> [Bool] {
            let target = highlight == "same" ? "active" : highlight
            let script = """
                (function(){
                  var active = \(active), blurred = false;
                  active.blur = function() { blurred = true; };
                  var doc = {activeElement: active};
                  var left = (\(PageFunctions.leaveField))(doc, \(target));
                  return [left, blurred];
                })()
                """
            return context.evaluateScript(script)?.toArray() as? [Bool] ?? []
        }
        // A sign-in page's autofocused field kept WebKit's ring beside the highlight on its button.
        #expect(run("El('input', {attrs: {type: 'text'}})") == [true, true])
        #expect(run("El('textarea', {})") == [true, true])
        // The highlight moving onto the focused field itself leaves it focused for its prompt.
        #expect(run("El('input', {attrs: {type: 'email'}})", highlight: "same") == [false, false])
        // WebKit draws no ring on a focused button or checkbox: their focus is the page's business.
        #expect(run("El('button', {})") == [false, false])
        #expect(run("(function(){ var e = El('input', {}); e.type = 'checkbox'; return e; })()") == [false, false])
    }

    @Test("The corner is the element's own radius as a share of its side: pixels, percent, ellipse")
    func corner() throws {
        let context = try context()
        func share(_ radius: String, rect: String = "[0, 0, 200, 40]") -> Double {
            let script = """
                (function(){
                  var el = El('button', {rect: \(rect), style: {borderTopLeftRadius: '\(radius)'}});
                  Win(1000, 600, [el]);
                  return (\(PageFunctions.linkCorner))(el);
                })()
                """
            return context.evaluateScript(script)?.toDouble() ?? -1
        }
        #expect(share("0px") == 0, "a square link stays square")
        #expect(share("8px") == 0.2, "8 of a 40-point side")
        #expect(share("9999px") == 0.5, "a pill's huge radius is half its side")
        #expect(share("50%") == 0.5, "a percentage is of the side")
        #expect(share("10px 20px") == 0.25, "an elliptical corner takes its first value")
        #expect(share("") == 0)
        // WebKit's own button look has no radius in its style, and tvOS draws it as a capsule.
        func native(_ setup: String) -> Double {
            context.evaluateScript(
                "(function(){ var el = \(setup); Win(1000, 600, [el]); return (\(PageFunctions.linkCorner))(el); })()")?
                .toDouble() ?? -1
        }
        #expect(
            native("El('button', {rect: [0, 0, 80, 30], style: {borderTopLeftRadius: '0px', appearance: 'auto'}})")
                == 0.5)
        #expect(
            native("El('button', {rect: [0, 0, 80, 30], style: {borderTopLeftRadius: '0px', appearance: 'none'}})") == 0
        )
        #expect(
            native(
                "(function(){ var e = El('input', {rect: [0, 0, 80, 30], style: {appearance: 'auto'}}); e.type = 'submit'; return e; })()"
            )
                == 0.5)
        #expect(native("El('a', {rect: [0, 0, 80, 30], style: {borderTopLeftRadius: '0px', appearance: 'auto'}})") == 0)
    }
}

/// Select's hover (rule A of docs/bugs/2026-11-14-hover-menu-traps-down.md) opens a `:hover`
/// menu and stops only when targets appeared. These marks are how the browser tells: if they
/// marked targets that were already there, every Select would stop and never click; if they
/// missed a menu's items, Select would click the trigger and the menu would stay out of reach.
@Suite struct LinkHoverMarksTests {
    /// A bar with a trigger whose menu (display: none until hovered) holds two links, over a
    /// cell. `scan(base)` runs `linkTargets` and then `linkHoverMarks` with the trigger as the
    /// ring's element; `openMenu()` and `closeMenu()` stand for the hover's effect.
    private static let page = """
        var items = [El('a', {attrs: {href: '/1', id: 'item-1'}}), El('a', {attrs: {href: '/2', id: 'item-2'}})];
        var list = El('ul', {style: {display: 'none'}}, items);
        var trigger = El('a', {rect: [100, 10, 120, 40], attrs: {href: '/products', id: 'trigger'}});
        var win = Win(1000, 600, [
          El('nav', {rect: [0, 0, 1000, 60]}, [El('div', {rect: [100, 10, 120, 40]}, [trigger, list])]),
          El('a', {rect: [100, 300, 200, 80], attrs: {href: '/cell', id: 'cell'}}),
        ]);
        function openMenu() {
          list.style.display = 'block'; list.box = [100, 50, 200, 100];
          items[0].box = [100, 50, 200, 50]; items[1].box = [100, 100, 200, 50];
        }
        function closeMenu() { list.style.display = 'none'; list.box = null; items[0].box = null; items[1].box = null; }
        function scan(base) {
          var res = (\(PageFunctions.linkTargets))(win, '\(PageFunctions.linkSelector)', '\(PageFunctions.linkWeakSelector)',
            \(PageFunctions.framePath));
          var trig = (\(PageFunctions.linkHoverMarks))(win, res.items, res.els, trigger, base);
          return res.els.map(function(e, i) { return e.getAttribute('id') + (res.items[i].a ? '+' : ''); })
            .concat(['trig=' + trig]).join(' ');
        }
        """

    private func run(_ steps: String) throws -> [String] {
        let context = try context()
        let value = try #require(context.evaluateScript("(function(){ \(Self.page) return [\(steps)]; })()"))
        return value.toArray() as? [String] ?? []
    }

    @Test("Before any hover nothing is marked, and no element is the trigger")
    func nothingBeforeTheHover() throws {
        #expect(
            try run("scan(false), (openMenu(), scan(false))") == [
                "trigger cell trig=-1", "trigger item-1 item-2 cell trig=-1",
            ])
    }

    @Test("The menu's items the hover brought out are marked; what was there before is not; the trigger is found")
    func menuItemsAppear() throws {
        let steps = try run("scan(true), (openMenu(), scan(false)), scan(false)")
        #expect(steps[0] == "trigger cell trig=0", "the scan before the hover marks nothing")
        #expect(steps[1] == "trigger item-1+ item-2+ cell trig=0", "the menu's two items appeared")
        #expect(steps[2] == steps[1], "the marks hold while the arrows walk the open menu")
    }

    @Test("Once the menu closed, the next Select's hover starts again from what is there then")
    func nextHoverStartsAgain() throws {
        let steps = try run(
            "scan(true), (openMenu(), scan(false)), (closeMenu(), scan(true)), scan(false), (openMenu(), scan(true)), scan(false)"
        )
        #expect(steps[2] == "trigger cell trig=0")
        #expect(steps[3] == "trigger cell trig=0", "a closed menu leaves no marks")
        // A hover made with the menu already open finds nothing new: Select clicks.
        #expect(steps[5] == "trigger item-1 item-2 cell trig=0")
    }
}

/// The second round of the owner's site trial (2026-11-15): players, popups that open late, and
/// names for players. A player listed as anything else is never reached first from links over
/// its picture; a modal the check misses leaves the ring on the backdrop's far side.
@Suite struct LinkTargetsSecondTrialTests {
    @Test("A box that clicks and holds a video is a player, as is a play surface; autofocus is marked")
    func playersAndAutofocus() throws {
        let (listed, value) = try list(
            """
            return Win(1920, 1080, [
              El('div', {rect: [100, 100, 700, 470], attrs: {id: 'player'}, style: {cursor: 'pointer'}}, [
                El('video', {rect: [100, 100, 700, 400], attrs: {id: 'video'}}),
              ]),
              El('div', {rect: [900, 100, 300, 200], attrs: {id: 'card'}, style: {cursor: 'pointer'}}),
              El('button', {rect: [900, 400, 100, 40], attrs: {id: 'accept', autofocus: ''}}),
            ]);
            """)
        #expect(listed.names == ["player", "video", "card", "accept"])
        #expect(listed.kinds == ["m", "m", "b", "b"])
        let autofocus = value.forProperty("autofocus").toArray() as? [Bool]
        #expect(autofocus == [false, false, false, true])
        // Only the page's focus is `fo`: the ring follows it after a click took the clicked element
        // away (`LinkNavigation.focusTaken`), and an `autofocus` attribute the page set at load is
        // not where it moved focus since.
        let (_, focusValue) = try list(
            """
            var bar = El('input', {rect: [110, 5, 730, 32], attrs: {id: 'bar'}});
            var w = Win(1920, 1080, [El('input', {rect: [100, 400, 300, 40], attrs: {id: 'login', autofocus: ''}}), bar]);
            w.document.activeElement = bar;
            return w;
            """)
        #expect(focusValue.forProperty("focused").toArray() as? [Bool] == [false, true])
        #expect(focusValue.forProperty("autofocus").toArray() as? [Bool] == [true, true])
        let (surface, _) = try list(
            """
            return Win(1780, 1000, [El('div', {rect: [0, 0, 1780, 1000], attrs: {id: 'surface'}, style: {cursor: 'pointer'}})]);
            """)
        #expect(surface.kinds == ["m"], "a play surface covering the frame is a player")
    }

    /// Runs `linkOutsideModal` on the page `setup` builds, for the element with id `ring`.
    private func outside(_ setup: String, ring: String) throws -> Bool {
        let context = try context()
        let script = """
            (function(){
              var win = (function(){ \(setup) })();
              var all = descendants(win.document), el = null;
              for (var i = 0; i < all.length; i++) { if (all[i].getAttribute('id') === '\(ring)') { el = all[i]; } }
              return (\(PageFunctions.linkOutsideModal))(win, el, '\(PageFunctions.linkSelector)');
            })()
            """
        return try #require(context.evaluateScript(script)).toBool()
    }

    private static let latePopup = """
        return Win(1000, 600, [
          El('a', {rect: [10, 10, 100, 30], attrs: {href: '/', id: 'logo'}}),
          El('div', {rect: [0, 0, 1000, 600], attrs: {id: 'layer'}, style: {position: 'fixed'}}, [
            El('div', {rect: [300, 150, 400, 300], attrs: {id: 'panel'}}, [
              El('button', {rect: [320, 400, 100, 30], attrs: {id: 'accept'}}),
            ]),
          ]),
        ]);
        """

    @Test("A modal that came up over the ring's element is found; inside it, or with no modal, it is not")
    func outsideModal() throws {
        #expect(try outside(Self.latePopup, ring: "logo"), "the logo lies under the popup's backdrop")
        #expect(try !outside(Self.latePopup, ring: "accept"))
        #expect(
            try !outside(
                "return Win(1000, 600, [El('a', {rect: [10, 10, 100, 30], attrs: {href: '/', id: 'logo'}})]);",
                ring: "logo"))
        // A fixed background that holds nothing to reach is no modal.
        #expect(
            try !outside(
                """
                return Win(1000, 600, [
                  El('div', {rect: [0, 0, 1000, 600], style: {position: 'fixed'}}),
                  El('a', {rect: [10, 10, 100, 30], attrs: {href: '/', id: 'logo'}}),
                ]);
                """, ring: "logo"))
    }

    @Test("A player's name: its frame's title, else its video's label or title, else none")
    func playerNames() throws {
        let context = try context()
        func name(_ setup: String) -> String {
            context.evaluateScript(
                "(function(){ var el = (function(){ \(setup) })(); return (\(PageFunctions.playerName))(el); })()")?
                .toString() ?? "?"
        }
        #expect(
            name(
                """
                var top = Win(1000, 600, []), frame = El('iframe', {rect: [0, 0, 800, 450]});
                var layer = El('div', {rect: [0, 0, 800, 450]}), inner = Win(800, 450, [layer]);
                attach(top, frame, inner, true);
                inner.document.title = 'Film  frame';
                return layer;
                """) == "Film frame")
        #expect(
            name(
                """
                var v = El('video', {rect: [0, 0, 800, 450], attrs: {'aria-label': 'Trailer'}});
                var box = El('div', {rect: [0, 0, 800, 450]}, [v]);
                Win(1000, 600, [box]);
                return box;
                """) == "Trailer")
        #expect(name("var box = El('div', {rect: [0, 0, 800, 450]}); Win(1000, 600, [box]); return box;") == "")
    }
}
