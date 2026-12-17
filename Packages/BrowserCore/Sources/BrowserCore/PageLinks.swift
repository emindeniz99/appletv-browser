//
//  PageLinks.swift
//  BrowserCore
//
//  JavaScript functions for smart focus (`LinkNavigation`): what the ring can reach on a page, and
//  bringing the element it moved onto into view inside the page's own scrolling boxes. Like
//  `PageFunctions`, each is the source of one function expression, and the tests run them in
//  JavaScriptCore against stand-in elements.
//

import Foundation

extension PageFunctions {
    /// What the ring can always reach: links, buttons, fields, players, and elements with a
    /// role that clicks. Kept free of selector features the tests' stand-in cannot read (it
    /// reads `editableSelector`'s one `:not()`); `linkTargets` applies the finer rules itself.
    /// `kind` asks an editable element's `isContentEditable`.
    public static let linkSelector =
        "a[href],button,input,select,textarea,summary,label,video,audio[controls],\(editableSelector),"
        + "[role=button],[role=link],[role=tab],[role=menuitem],[role=option],[role=checkbox],[role=switch],"
        + "[role=radio],[role=treeitem]"

    /// What the ring reaches when it is not too large: elements with an `onclick` attribute or a
    /// `tabindex` of 0 or more. Elements with only a pointer cursor count too (`linkTargets`).
    public static let linkWeakSelector = "[onclick],[tabindex]"

    /// `function(element, stopView) -> {l, t, r, b} | null`: the box the ring draws for `element`,
    /// in the viewport of `stopView`, or of the topmost frame its script can reach when
    /// `stopView` is null. The box is the element's first line box with some size (a wrapped
    /// inline link gives one per line; the ring and the click go to its first line), else its
    /// bounding box. It is mapped out of same-origin frames through each frame's offset, border,
    /// padding and scale, as `deepElement` maps in; a frame from another origin has no
    /// `frameElement`, so the walk ends there and the box is in that frame's own viewport.
    public static let linkBox = """
        function(el, stop) {
          var rects = el.getClientRects ? el.getClientRects() : [], b = null;
          for (var i = 0; i < rects.length && i < 8; i++) {
            if (rects[i].width >= 2 && rects[i].height >= 2) { b = rects[i]; break; }
          }
          if (!b) { b = el.getBoundingClientRect(); }
          if (!b || !(b.width > 0) || !(b.height > 0)) { return null; }
          var l = b.left, t = b.top, r = b.right, bt = b.bottom;
          var view = el.ownerDocument && el.ownerDocument.defaultView;
          for (var d = 0; view && view !== stop && d < 16; d++) {
            var fe = null;
            try { fe = view.frameElement; } catch (err) { fe = null; }
            if (!fe) { break; }
            var fr = fe.getBoundingClientRect(), left = 0, top = 0, wide = 0;
            try {
              var st = fe.ownerDocument.defaultView.getComputedStyle(fe);
              left = (parseFloat(st.borderLeftWidth) || 0) + (parseFloat(st.paddingLeft) || 0);
              top = (parseFloat(st.borderTopWidth) || 0) + (parseFloat(st.paddingTop) || 0);
              wide = left + (parseFloat(st.borderRightWidth) || 0) + (parseFloat(st.paddingRight) || 0);
            } catch (err) {}
            var z = view.innerWidth > 0 && fr.width > 0 ? fr.width / (view.innerWidth + wide) : 1;
            if (!(z > 0.05 && z < 20)) { z = 1; }
            l = fr.left + (left + l) * z; r = fr.left + (left + r) * z;
            t = fr.top + (top + t) * z; bt = fr.top + (top + bt) * z;
            view = fe.ownerDocument.defaultView;
          }
          return {l: l, t: t, r: r, b: bt};
        }
        """

    /// `function(document, element) -> bool`: takes the page's focus off a text field, a select or
    /// an editable element that is not `element`, the highlight's new element, and answers
    /// whether it did. WebKit draws its own focus ring on a focused field, so a field the page
    /// focused by itself (a sign-in page's `autofocus`) kept a second ring while the highlight
    /// was on the button below it (stage 6c review). Buttons and links keep their focus: WebKit
    /// draws no ring on them. The walk follows open shadow roots' focus.
    public static let leaveField = """
        function(doc, el) {
          var a = doc && doc.activeElement;
          for (var d = 0; a && a.shadowRoot && a.shadowRoot.activeElement && d < 16; d++) { a = a.shadowRoot.activeElement; }
          if (!a || a === el || !a.blur) { return false; }
          var type = String(a.type || '').toLowerCase();
          var text = a.tagName === 'TEXTAREA' || a.tagName === 'SELECT' || a.isContentEditable === true
            || (a.tagName === 'INPUT' && !/^(button|submit|reset|image|checkbox|radio|range|color|file)$/.test(type));
          if (!text) { return false; }
          a.blur();
          return true;
        }
        """

    /// `function(element) -> number`: the element's top-left corner radius as a share of the
    /// shorter side of its first line box (else its bounding box), 0 to 0.5, so the browser can
    /// draw the highlight in the element's shape at any zoom (`LinkNavigation.ringCorner`). A
    /// percentage is of that side; an elliptical corner ("10px 20px") takes its first value. A
    /// button the page left to WebKit's own look (`appearance` not `none`) reports no radius, yet
    /// tvOS draws it as a capsule (a sign-in page's submit button, stage 6c review): it counts as
    /// one.
    public static let linkCorner = """
        function(el) {
          var st = null;
          try { var v = el.ownerDocument && el.ownerDocument.defaultView; st = v ? v.getComputedStyle(el) : null; } catch (err) {}
          if (!st) { return 0; }
          var rects = el.getClientRects ? el.getClientRects() : [], b = rects.length ? rects[0] : el.getBoundingClientRect();
          var side = b ? Math.min(b.width, b.height) : 0;
          if (!(side > 0)) { return 0; }
          var raw = String(st.borderTopLeftRadius || '0').trim().split(/\\s+/)[0];
          var px = raw.indexOf('%') >= 0 ? parseFloat(raw) / 100 * side : parseFloat(raw);
          if (!(px > 0)) {
            var look = String(st.appearance || st.webkitAppearance || 'none');
            var button = el.tagName === 'BUTTON' || (el.tagName === 'INPUT' && /^(button|submit|reset)$/i.test(String(el.type || '')));
            return button && look !== 'none' ? 0.5 : 0;
          }
          return Math.min(px / side, 0.5);
        }
        """

    /// `function(window, strong, weak, framePath) -> {vw, vh, items, els, frames}`: every
    /// element of `window`'s page the ring can reach, in its viewport's CSS pixels: what matches
    /// `strong` (`linkSelector`); what matches `weak` (`linkWeakSelector`) unless its `tabindex` is
    /// negative; and the outermost element with a pointer cursor. Open shadow roots (closed ones
    /// too in the pointer world, entered under `deepElement`'s rule; Reader's closed one also in
    /// the client world, through `window.__wbReader`) and same-origin frames are walked; a frame
    /// from another origin is listed in `frames` with its path and content box, and answers for
    /// itself. `els` holds the elements, one per item.
    ///
    /// Left out: disabled elements (`disabled`, `aria-disabled=true`, inside `inert`); elements
    /// not drawn (no box of 2 × 2 pixels, `visibility: hidden`, an opacity under 0.05 on them or
    /// an ancestor); elements clipped away entirely by an `overflow: hidden` or `clip` ancestor (a
    /// closed menu, a carousel's hidden slides) unless a `position: fixed` element between them
    /// escapes the clip; a `<label>` whose control is drawn (the control is the target); elements
    /// with `pointer-events: none`, except a `<video>`; weak and pointer-cursor elements covering
    /// more than 60% of the screen that hold other targets or a frame (a page wrapper with a click
    /// handler; one that holds none is a play surface and is kept); and elements on screen
    /// covered by something else, unless what covers them is a fixed or sticky bar under 40% of
    /// the screen's height (a header, a cookie bar), or, for a `<video>`, a layer within its own
    /// box (its controls). Under a bar they are kept with `o: 1`, as are elements off screen,
    /// since a scroll brings them out. Under a modal (`modalLayer`) only what the modal holds is
    /// listed, frames included: the page round it is covered, and the page below would scroll
    /// under it. Only elements within two screens above and three below are listed, and at most
    /// 6,000 elements are looked at, so a long page costs about the same as a short one; a
    /// `display: none` subtree counts as one, since it draws nothing (a hidden menu of thousands
    /// of items used up the budget before the content, owner's trial, 2026-11-14).
    ///
    /// Each item has a kind (`k`): "f" a field, "l" a link, "m" a player (a `<video>` or
    /// `<audio controls>`, a box that clicks and holds a `<video>`, or a play surface), "b"
    /// anything else. `af: 1` marks the element with `autofocus` or the document's focus; `fo: 1`
    /// only the page's focus, in its document or its shadow root.
    ///
    /// `pics` lists, apart from the items, up to 24 drawn surfaces on screen at least 40 × 16
    /// pixels: `<canvas>`, `<img>`, `<svg>`, `<video>`, `<embed>` and `<object>` elements that are
    /// drawn (`shown`), covered or not. Their text is pictures, which only the Vision fallback can
    /// read (`VisionText.targets`); under a modal, only the modal's.
    public static let linkTargets = """
        function(win, strong, weak, framePath) {
          var doc = win.document, vw = win.innerWidth || 0, vh = win.innerHeight || 0;
          var items = [], els = [], frames = [], frameEls = [], bigs = [], pics = [], picEls = [], seen = 0, limit = 6000;
          var hosts = /^(ARTICLE|ASIDE|BLOCKQUOTE|BODY|DIV|FOOTER|H[1-6]|HEADER|MAIN|NAV|P|SECTION|SPAN)$/;
          var drawn = /^(CANVAS|IMG|SVG|VIDEO|EMBED|OBJECT)$/;
          var clipping = /^(hidden|clip)$/, scrolling = /^(auto|scroll|overlay)$/;
          var cache = new Map();
          function style(el) {
            var s = cache.get(el);
            if (s === undefined) {
              s = null;
              try { var v = el.ownerDocument && el.ownerDocument.defaultView; s = v ? v.getComputedStyle(el) : null; } catch (err) {}
              cache.set(el, s);
            }
            return s;
          }
          function parentOf(el) {
            var p = el.assignedSlot || el.parentNode;
            if (p && p.nodeType === 11) { p = p.host || null; }
            return p && p.nodeType === 1 ? p : null;
          }
          function firstBox(el) {
            var rects = el.getClientRects ? el.getClientRects() : [];
            for (var i = 0; i < rects.length && i < 8; i++) {
              if (rects[i].width >= 2 && rects[i].height >= 2) { return rects[i]; }
            }
            return null;
          }
          function attr(el, name) { return el.getAttribute ? el.getAttribute(name) : null; }
          // Reader's article sits in a closed shadow root that only the client world holds
          // (`ReaderScript.show`); a WebKit without the pointer world runs this there.
          function readerRoot(w, el) {
            var R = null;
            try { R = w.__wbReader; } catch (err) {}
            return R && R.host === el ? R.root : null;
          }
          function disabled(el) { return el.disabled === true || attr(el, 'aria-disabled') === 'true'; }
          // The part of box b of el that its ancestors let show: null when it is not drawn at all
          // (hidden, transparent, inert, or clipped away by overflow hidden), else a box that is
          // empty when a scrolling ancestor has scrolled it out of sight (a scroll brings it back).
          function shown(el, b) {
            var st = style(el);
            if (st && (st.visibility === 'hidden' || st.visibility === 'collapse' || parseFloat(st.opacity) < 0.05)) { return null; }
            if (attr(el, 'inert') !== null) { return null; }
            var v = {l: b.left, t: b.top, r: b.right, b: b.bottom};
            var escaped = !!(st && st.position === 'fixed');
            for (var p = parentOf(el), d = 0; p && d < 64; p = parentOf(p), d++) {
              if (attr(p, 'inert') !== null) { return null; }
              var ps = style(p);
              if (!ps) { continue; }
              if (parseFloat(ps.opacity) < 0.05) { return null; }
              if (!escaped) {
                var hideX = clipping.test(ps.overflowX), hideY = clipping.test(ps.overflowY);
                var rollX = scrolling.test(ps.overflowX), rollY = scrolling.test(ps.overflowY);
                if (hideX || hideY || rollX || rollY) {
                  var r = p.getBoundingClientRect();
                  if (hideX && (b.right <= r.left + 1 || b.left >= r.right - 1)) { return null; }
                  if (hideY && (b.bottom <= r.top + 1 || b.top >= r.bottom - 1)) { return null; }
                  if (hideX || rollX) { v.l = Math.max(v.l, r.left); v.r = Math.min(v.r, r.right); }
                  if (hideY || rollY) { v.t = Math.max(v.t, r.top); v.b = Math.min(v.b, r.bottom); }
                }
              }
              if (ps.position === 'fixed') { escaped = true; }
            }
            return v;
          }
          // '' when the middle of the visible part v of el is el's own, 'off' when none of it is on
          // screen, 'bar' under a fixed or sticky bar, 'gone' under anything else.
          function covered(el, v, lvw, lvh, own) {
            var x0 = Math.max(v.l, 0), x1 = Math.min(v.r, lvw), y0 = Math.max(v.t, 0), y1 = Math.min(v.b, lvh);
            if (x1 - x0 < 1 || y1 - y0 < 1) { return 'off'; }
            var root = el.getRootNode ? el.getRootNode() : null;
            if (!root || !root.elementFromPoint) { root = el.ownerDocument; }
            var hit = null;
            try { hit = root.elementFromPoint((x0 + x1) / 2, (y0 + y1) / 2); } catch (err) { hit = null; }
            if (!hit || hit === el || el.contains(hit) || hit.contains(el)) { return ''; }
            // A video's own controls layer lies within the video's box: the video shows through it,
            // and a click on its middle reaches the layer, which plays it.
            if (own) {
              var hb = hit.getBoundingClientRect();
              if (hb.left >= own.left - 2 && hb.top >= own.top - 2 && hb.right <= own.right + 2 && hb.bottom <= own.bottom + 2) { return ''; }
            }
            for (var p = hit, d = 0; p && d < 32; p = parentOf(p), d++) {
              var ps = style(p);
              if (ps && (ps.position === 'fixed' || ps.position === 'sticky')) {
                return p.getBoundingClientRect().height < lvh * 0.4 ? 'bar' : 'gone';
              }
            }
            return 'gone';
          }
          function kind(el, tag) {
            if (tag === 'A') { return 'l'; }
            if (tag === 'VIDEO' || tag === 'AUDIO') { return 'm'; }
            if (tag === 'SELECT' || tag === 'TEXTAREA' || el.isContentEditable === true) { return 'f'; }
            if (tag === 'INPUT') {
              var type = (attr(el, 'type') || 'text').toLowerCase();
              return /^(button|submit|reset|image|checkbox|radio|range|color|file)$/.test(type) ? 'b' : 'f';
            }
            return 'b';
          }
          function frame(el, w, ox, oy, s, depth) {
            var r = el.getBoundingClientRect();
            if (!(r.width >= 20 && r.height >= 20)) { return; }
            var ml = ox + r.left * s, mt = oy + r.top * s, mr = ox + r.right * s, mb = oy + r.bottom * s;
            if (mb < -vh || mt > vh * 2 || mr < 0 || ml > vw) { return; }
            if (!shown(el, r)) { return; }
            var sub = null;
            try { sub = el.contentDocument; } catch (err) { sub = null; }
            var st = style(el), bl = 0, bt = 0, bw = 0, bh = 0;
            if (st) {
              bl = (parseFloat(st.borderLeftWidth) || 0) + (parseFloat(st.paddingLeft) || 0);
              bt = (parseFloat(st.borderTopWidth) || 0) + (parseFloat(st.paddingTop) || 0);
              bw = bl + (parseFloat(st.borderRightWidth) || 0) + (parseFloat(st.paddingRight) || 0);
              bh = bt + (parseFloat(st.borderBottomWidth) || 0) + (parseFloat(st.paddingBottom) || 0);
            }
            if (sub && sub.defaultView && sub.querySelectorAll) {
              if (depth >= 8) { return; }
              var view = sub.defaultView, z = view.innerWidth > 0 ? r.width / (view.innerWidth + bw) : 1;
              if (!(z > 0.05 && z < 20)) { z = 1; }
              walk(sub, view, ox + s * (r.left + bl * z), oy + s * (r.top + bt * z), s * z, depth + 1);
              return;
            }
            var child = el.contentWindow, index = -1;
            try { for (var k = 0; k < w.length; k++) { if (w[k] === child) { index = k; break; } } } catch (err) {}
            if (index < 0) { return; }
            var z2 = el.offsetWidth > 0 ? r.width / el.offsetWidth : 1;
            if (!(z2 > 0.05 && z2 < 20)) { z2 = 1; }
            var base = framePath(w);
            frames.push({path: (base ? base + '.' : '') + index, l: ox + (r.left + bl * z2) * s, t: oy + (r.top + bt * z2) * s,
                         w: (r.width - bw * z2) * s, h: (r.height - bh * z2) * s});
            frameEls.push(el);
          }
          function walk(root, w, ox, oy, s, depth) {
            var lvw = w.innerWidth || vw, lvh = w.innerHeight || vh;
            var stack = [], kids = root.children || [], j;
            for (j = kids.length - 1; j >= 0; j--) { stack.push(kids[j]); }
            while (stack.length && seen < limit) {
              var el = stack.pop(), tag = (el.tagName || '').toUpperCase();
              seen++;
              // A display: none subtree draws nothing, however large (a hidden menu of thousands
              // of items): it is skipped whole. display: contents has no box either but draws
              // its children, so only the style says which.
              var rects = el.getClientRects ? el.getClientRects() : [];
              if (!rects.length) { var ds = style(el); if (ds && ds.display === 'none') { continue; } }
              var sub = el.children;
              if (sub) { for (j = sub.length - 1; j >= 0; j--) { stack.push(sub[j]); } }
              var sr = el.shadowRoot || readerRoot(w, el);
              if (sr && sr.querySelectorAll && depth < 8 && (tag.indexOf('-') > 0 || hosts.test(tag))) {
                walk(sr, w, ox, oy, s, depth + 1);
              }
              if (tag === 'IFRAME' || tag === 'FRAME') { frame(el, w, ox, oy, s, depth); continue; }
              if (pics.length < 24 && drawn.test(tag)) {
                var pb = firstBox(el);
                if (pb && pb.width >= 40 && pb.height >= 16) {
                  var pm = {l: ox + pb.left * s, t: oy + pb.top * s, r: ox + pb.right * s, b: oy + pb.bottom * s};
                  if (pm.r > 0 && pm.l < vw && pm.b > 0 && pm.t < vh && shown(el, pb)) { pics.push(pm); picEls.push(el); }
                }
              }
              var isStrong = el.matches(strong), isWeak = false;
              if (!isStrong && el.matches(weak)) {
                var ti = attr(el, 'tabindex');
                isWeak = attr(el, 'onclick') !== null || ti === null || !(parseInt(ti, 10) < 0);
              }
              var b = firstBox(el);
              if (!b) { continue; }
              var m = {l: ox + b.left * s, t: oy + b.top * s, r: ox + b.right * s, b: oy + b.bottom * s};
              if (m.b < -vh * 2 || m.t > vh * 3 || m.r < -vw || m.l > vw * 2) { continue; }
              if (!isStrong && !isWeak) {
                var cs = style(el), parent = parentOf(el), ps = parent ? style(parent) : null;
                if (!cs || cs.cursor !== 'pointer' || (ps && ps.cursor === 'pointer')) { continue; }
              }
              var big = !isStrong && (m.r - m.l) * (m.b - m.t) > vw * vh * 0.6;
              if (tag === 'LABEL' && el.control && firstBox(el.control)) { continue; }
              if (disabled(el)) { continue; }
              // pointer-events: none (inherited) lets a click through to what lies under: such an
              // element is no target. A video is, whatever its own: its controls layer takes the click.
              var es = style(el);
              if (es && es.pointerEvents === 'none' && tag !== 'VIDEO') { continue; }
              var v = shown(el, b);
              if (!v) { continue; }
              var c = m.r > 0 && m.l < vw && m.b > 0 && m.t < vh ? covered(el, v, lvw, lvh, tag === 'VIDEO' ? b : null) : 'off';
              if (c === 'gone') { continue; }
              if (c) { m.o = 1; }
              m.k = kind(el, tag);
              // A player: a box that clicks and holds a <video> (its picture under its own layers).
              if (m.k === 'b' && !isStrong && el.querySelector && el.querySelector('video')) { m.k = 'm'; }
              // The element the page asked to have focus first: where the ring starts in a modal.
              if (attr(el, 'autofocus') !== null || (el.ownerDocument && el.ownerDocument.activeElement === el)) { m.af = 1; }
              // The page's focus now, in its document or its shadow root: after a click took the
              // clicked element away, the ring follows the field the page focused.
              var root = el.getRootNode ? el.getRootNode() : null;
              if ((root && root.activeElement === el) || (el.ownerDocument && el.ownerDocument.activeElement === el)) { m.fo = 1; }
              if (big) { bigs.push({m: m, el: el}); continue; }
              items.push(m);
              els.push(el);
            }
          }
          // Whether element a holds el, through shadow roots and out of same-origin frames.
          function within(a, el) {
            for (var p = el, d = 0; p && d < 256; d++) {
              if (p === a) { return true; }
              var q = parentOf(p);
              if (!q && p.ownerDocument) {
                var pv = p.ownerDocument.defaultView;
                try { q = pv && pv !== win ? pv.frameElement : null; } catch (err) { q = null; }
              }
              p = q;
            }
            return false;
          }
          function holdsAny(a, list) {
            for (var k = 0; k < list.length; k++) { if (list[k] !== a && within(a, list[k])) { return true; } }
            return false;
          }
          // The modal on screen, if any (`linkModal`).
          function modalLayer() { return (\(linkModal))(doc, vw, vh); }
          walk(doc, win, 0, 0, 1, 0);
          // An element larger than 60% of the screen that holds other targets is a page wrapper
          // with a click handler, and stays out; one that holds none is a play surface (a poster
          // over a player, a frame's whole-frame play layer) and is a target.
          var bigEls = bigs.map(function(g) { return g.el; });
          for (var g = 0; g < bigs.length; g++) {
            var gel = bigs[g].el;
            if (holdsAny(gel, els) || holdsAny(gel, bigEls) || holdsAny(gel, frameEls)) { continue; }
            bigs[g].m.k = 'm';
            items.push(bigs[g].m);
            els.push(gel);
          }
          // Under a modal, only what it holds can be used: the page round it, on screen or below,
          // is under the modal or would scroll under it. A fixed layer holding nothing is no modal.
          var modal = modalLayer();
          if (modal && (modal.sure || holdsAny(modal.el, els) || holdsAny(modal.el, frameEls))) {
            var keptItems = [], keptEls = [], keptFrames = [], keptPics = [];
            for (var n = 0; n < els.length; n++) {
              if (within(modal.el, els[n])) { keptItems.push(items[n]); keptEls.push(els[n]); }
            }
            for (var f = 0; f < frames.length; f++) { if (within(modal.el, frameEls[f])) { keptFrames.push(frames[f]); } }
            for (var q = 0; q < pics.length; q++) { if (within(modal.el, picEls[q])) { keptPics.push(pics[q]); } }
            items = keptItems; els = keptEls; frames = keptFrames; pics = keptPics;
          }
          return {vw: vw, vh: vh, items: items, els: els, frames: frames, pics: pics};
        }
        """

    /// `function(window, items, els, focus, base) -> number`: the bookkeeping for Select's hover
    /// (`LinkHover`), run on each `linkTargets` answer (`items`, with `els` one element per item).
    /// With `base` true, just before the hover, `els` are kept on `window` as what was there and
    /// `focus`, the ring's element, as the hover's trigger. On every later answer, an item whose
    /// element was not there gets `a: 1`: the targets the hover brought out, a menu's items and a
    /// nested menu's too. Answers the trigger's index in `els`, or -1. Nothing is marked before
    /// the first `base`; the next one starts again.
    public static let linkHoverMarks = """
        function(win, items, els, focus, base) {
          if (base) { win.__wbHoverBase = new WeakSet(els); win.__wbHoverTrigger = focus || null; }
          var before = win.__wbHoverBase;
          if (!base && before) {
            for (var i = 0; i < els.length; i++) { if (!before.has(els[i])) { items[i].a = 1; } }
          }
          return win.__wbHoverTrigger ? els.indexOf(win.__wbHoverTrigger) : -1;
        }
        """

    /// `function(document, vw, vh) -> {el, sure} | null`: the modal on screen, if any: an open
    /// modal `<dialog>` (`sure`: the rest of the page is inert), else the nearest fixed element
    /// round the screen's middle that covers 85% of the screen (a dialog's layer), or a third of
    /// it clear of every edge (a dialog's panel; a sheet fixed to the bottom edge, such as a large
    /// cookie bar, is not one). Hit-tested, so a layer the page draws under its content (a fixed
    /// background) is not taken; one that lets clicks through still is, by what the middle hit
    /// inside it. A fixed layer counts only when it holds something to reach, which the caller
    /// checks (`linkTargets`, `linkOutsideModal`).
    public static let linkModal = """
        function(doc, vw, vh) {
          function parentOf(el) {
            var p = el.assignedSlot || el.parentNode;
            if (p && p.nodeType === 11) { p = p.host || null; }
            return p && p.nodeType === 1 ? p : null;
          }
          function style(el) {
            try { var v = el.ownerDocument && el.ownerDocument.defaultView; return v ? v.getComputedStyle(el) : null; } catch (err) { return null; }
          }
          var dlg = null;
          try { dlg = doc.querySelector ? doc.querySelector('dialog:modal') : null; } catch (err) { dlg = null; }
          if (dlg) { return {el: dlg, sure: true}; }
          var hit = null;
          try { hit = doc.elementFromPoint(vw / 2, vh / 2); } catch (err) { hit = null; }
          for (var p = hit, d = 0; p && d < 64; p = parentOf(p), d++) {
            var ps = style(p);
            if (!ps || ps.position !== 'fixed') { continue; }
            var r = p.getBoundingClientRect();
            var w0 = Math.min(r.right, vw) - Math.max(r.left, 0), h0 = Math.min(r.bottom, vh) - Math.max(r.top, 0);
            var area = w0 > 0 && h0 > 0 ? w0 * h0 : 0;
            var floats = r.left > 1 && r.top > 1 && r.right < vw - 1 && r.bottom < vh - 1;
            if (area >= vw * vh * 0.85 || (floats && area >= vw * vh / 3)) { return {el: p, sure: false}; }
          }
          return null;
        }
        """

    /// `function(window, element, strong) -> bool`: whether a modal is on screen in `window`
    /// (`linkModal`; a fixed layer only when it holds an element matching `strong`) and
    /// `element`, the ring's, lies outside it, through shadow roots and out of same-origin
    /// frames. A popup that opens after the ring has landed then covers the ring's element.
    public static let linkOutsideModal = """
        function(win, el, strong) {
          var doc = win.document, m = (\(linkModal))(doc, win.innerWidth || 0, win.innerHeight || 0);
          if (!m) { return false; }
          if (!m.sure) {
            var any = null;
            try { any = m.el.querySelector(strong); } catch (err) { any = null; }
            if (!any) { return false; }
          }
          for (var p = el, d = 0; p && d < 256; d++) {
            if (p === m.el) { return false; }
            var q = p.assignedSlot || p.parentNode;
            if (q && q.nodeType === 11) { q = q.host || null; }
            if (q && q.nodeType === 9) {
              var fv = q.defaultView;
              try { q = q !== doc && fv ? fv.frameElement : null; } catch (err) { q = null; }
            }
            p = q;
          }
          return true;
        }
        """

    /// `function(element) -> string`: a name for a player the ring is on that has none of its own
    /// (`linkName`): the title of the frame it is in, else the `aria-label` or `title` of its
    /// `<video>` (itself or inside it), else '' (the browser then says "Video").
    public static let playerName = """
        function(el) {
          function clean(s) { return String(s || '').replace(/\\s+/g, ' ').trim(); }
          var doc = el.ownerDocument, view = doc && doc.defaultView, name = '';
          try { if (view && view.top !== view) { name = clean(doc.title); } } catch (err) { name = ''; }
          if (!name) {
            var v = el.tagName === 'VIDEO' ? el : (el.querySelector ? el.querySelector('video') : null);
            if (v && v.getAttribute) { name = clean(v.getAttribute('aria-label')) || clean(v.getAttribute('title')); }
          }
          return name.slice(0, 80);
        }
        """

    /// `function(scrollChain, linkBox, element, margin)`: scrolls every box that scrolls around
    /// `element` (`scrollChain`: overflow `auto` or `scroll`, and the pages of same-origin frames;
    /// not the top page, which the browser scrolls itself) just enough that `element`'s box sits
    /// at least `margin` pixels inside it, nearest box first. A long list in its own scrolling
    /// panel follows the ring this way. Scrolls are `instant`, so the box the browser reads next
    /// is where the element ends up.
    public static let revealInside = """
        function(scrollChain, linkBox, el, margin) {
          var chain = scrollChain(el, 1);
          for (var i = 0; i < chain.length; i++) {
            var c = chain[i], se = c.el, doc = se.ownerDocument, view = doc && doc.defaultView;
            if (!view) { continue; }
            var isRoot = se === (doc.scrollingElement || doc.documentElement);
            var box;
            if (isRoot) {
              box = {left: 0, top: 0, right: view.innerWidth, bottom: view.innerHeight};
            } else {
              var sr = se.getBoundingClientRect(), cl = se.clientLeft || 0, ct = se.clientTop || 0;
              box = {left: sr.left + cl, top: sr.top + ct, right: sr.left + cl + se.clientWidth, bottom: sr.top + ct + se.clientHeight};
            }
            var r = linkBox(el, view);
            if (!r) { return; }
            var dx = 0, dy = 0;
            var my = Math.min(margin, (box.bottom - box.top) / 4), mx = Math.min(margin, (box.right - box.left) / 4);
            if (c.y) {
              if (r.t < box.top + my) { dy = r.t - box.top - my; }
              else if (r.b > box.bottom - my) { dy = Math.min(r.b - box.bottom + my, r.t - box.top - my); }
            }
            if (c.x) {
              if (r.l < box.left + mx) { dx = r.l - box.left - mx; }
              else if (r.r > box.right - mx) { dx = Math.min(r.r - box.right + mx, r.l - box.left - mx); }
            }
            if (dx || dy) { se.scrollBy({left: dx, top: dy, behavior: 'instant'}); }
          }
        }
        """

    /// `function(element) -> string`: a short name for the element the ring is on, for VoiceOver
    /// and the ring's accessibility label: its `aria-label`, its text, its `title`, an image's
    /// `alt`, a field's `placeholder` or a button's `value`, with spaces collapsed, at most 80
    /// characters.
    public static let linkName = """
        function(el) {
          function clean(s) { return String(s || '').replace(/\\s+/g, ' ').trim(); }
          var get = function(n) { return el.getAttribute ? el.getAttribute(n) : null; };
          var text = el.innerText || el.textContent;
          if (el.tagName === 'SELECT') {
            var opt = el.options && el.selectedIndex >= 0 ? el.options[el.selectedIndex] : null;
            text = opt ? opt.text : '';
          }
          var name = clean(get('aria-label')) || clean(text) || clean(get('title'));
          if (!name && el.querySelector) { var img = el.querySelector('img[alt]'); if (img) { name = clean(img.getAttribute('alt')); } }
          if (!name) { name = clean(get('placeholder')) || clean(get('value')) || clean(get('name')); }
          return name.slice(0, 80);
        }
        """
}
