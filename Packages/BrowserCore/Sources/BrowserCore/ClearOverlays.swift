//
//  ClearOverlays.swift
//  BrowserCore
//
//  "Clear Overlays" in the menu: a one-shot cleanup for a page left unusable by a layer over it,
//  typically a pop-up that a block list hid while its backdrop (a dark, mostly empty layer fixed
//  over the whole viewport) stayed, with the page's scrolling still locked. The script hides such
//  layers and unlocks scrolling on `html` and `body`. Nothing is remembered: This Site > Hide an
//  Element keeps a rule for good. It runs in the main frame only; a layer inside a frame from
//  another origin is out of its reach. The rules are plain functions, so tests run them in
//  JavaScriptCore.
//

import Foundation

public enum ClearOverlays {
    /// The share of the viewport a layer must cover to count: a banner or a corner player stays.
    public static let minimumCover = 0.6

    /// `function(c) -> {hide, why}`: whether one measured layer is an overlay to hide. `c` holds
    /// `cover` (the share of the viewport it covers, 0 to 1), `inFullscreen` (it is, holds or sits
    /// in the page's full-screen element), `holdsVideo` (it holds the page's largest video),
    /// `onVideo` (it lies on that video, like a player's own controls), `textLength` (its
    /// rendered characters), `textShare` (its share of the page's text), `onTop` (it, or what it
    /// holds, is what a hit test finds inside it), `z` (the z-index of its stacking context),
    /// `overContent` (something of the page that is not its ancestor lies under it), `dialog`
    /// (`<dialog open>`, `role=dialog`, `aria-modal`, or a name such as modal, overlay, backdrop or
    /// popup), `translucent` (opacity, a see-through background or a backdrop filter), `invisible`
    /// (opacity 0) and `blocksClicks` (pointer events reach it). `why` names the rule that decided.
    public static let verdict = """
        function(c) {
          function keep(why) { return {hide: false, why: why}; }
          function hide(why) { return {hide: true, why: why}; }
          if (!(c.cover >= \(minimumCover))) { return keep('small'); }
          if (c.inFullscreen) { return keep('fullscreen'); }
          if (c.holdsVideo || c.onVideo) { return keep('video'); }
          if (c.textShare >= 0.5 && c.textLength >= 200) { return keep('content'); }
          if (!c.onTop && !(c.z > 0)) { return keep('below'); }
          if (!c.overContent) { return keep('nothing-under'); }
          if (c.invisible && !c.blocksClicks) { return keep('invisible'); }
          if (c.dialog) { return hide('dialog'); }
          if (c.textLength < 100) { return hide('backdrop'); }
          if (c.translucent) { return hide('backdrop'); }
          return keep('opaque');
        }
        """

    /// `function(html, body) -> {html, body, fixed, y}`: how the page locked its scrolling, from
    /// the computed `overflowY` and `position` of `html` and of `body` (with `top`, and `scrolls`:
    /// body is a scroll container whose content is taller than it). `html` and `body` say whose
    /// `overflow-y: hidden` or `clip` to lift, `fixed` that body was pinned with `position: fixed`,
    /// and `y` the scroll position to go back to: a pinned body's negative `top` is where the page
    /// stood, else null to stay put.
    public static let scrollLock = """
        function(h, b) {
          function locks(o) { return o === 'hidden' || o === 'clip'; }
          var fixed = b.position === 'fixed';
          var bodyScrolls = !fixed && (b.overflowY === 'auto' || b.overflowY === 'scroll') && b.scrolls === true;
          var top = parseFloat(b.top);
          return {html: locks(h.overflowY) && !bodyScrolls, body: locks(b.overflowY), fixed: fixed,
                  y: fixed && top < 0 ? -top : null};
        }
        """

    /// The action: measures every `position: fixed`, `absolute` or `sticky` element of the main
    /// document and its open shadow roots (and every modal `<dialog>`), hides those `verdict`
    /// picks (inline `display: none !important`; a modal dialog is closed; a backdrop drawn as
    /// `html`'s or `body`'s `::before` or `::after` gets a style rule), unless one holds another,
    /// and lifts the scroll lock (`scrollLock`) with inline styles removed and a
    /// high-specificity `!important` override. With an overlay hidden, `inert` comes off body's
    /// children too, as modal libraries set it there. Answers JSON for `Result`.
    public static let script = """
        (function(){
          var verdict = (\(verdict)), scrollLock = (\(scrollLock));
          var doc = document, root = doc.documentElement, body = doc.body;
          if (!root || !body) { return JSON.stringify({hidden: 0, unlocked: false, reasons: []}); }
          // The hosts a page may give a shadow root, as in PageFunctions.deepElement: the user
          // agent's own roots (inside <video>, <input>) are not the page's.
          var hosts = /^(ARTICLE|ASIDE|BLOCKQUOTE|BODY|DIV|FOOTER|H[1-6]|HEADER|MAIN|NAV|P|SECTION|SPAN)$/;
          function host(el) { var t = el.tagName || ''; return t.indexOf('-') > 0 || hosts.test(t); }
          function inside(a, b) { for (var n = b; n; n = n.parentNode || n.host) { if (n === a) { return true; } } return false; }
          function chars(el) { return (el.innerText || '').replace(/\\s+/g, ' ').trim().length; }
          function alpha(color) {
            if (!color || color === 'transparent') { return 0; }
            var m = /rgba?\\(([^)]*)\\)/.exec(color);
            if (!m) { return 1; }
            var p = m[1].split(/[\\s,\\/]+/).filter(Boolean);
            if (p.length < 4) { return 1; }
            return p[3].indexOf('%') > 0 ? parseFloat(p[3]) / 100 : parseFloat(p[3]);
          }
          var all = [];
          (function collect(r, depth) {
            var list = r.querySelectorAll('*');
            for (var i = 0; i < list.length; i++) {
              all.push(list[i]);
              var sr = list[i].shadowRoot;
              if (sr && depth < 8 && host(list[i])) { collect(sr, depth + 1); }
            }
          })(doc, 0);
          // The viewport in the coordinates boxes are measured in, page zoom included.
          var probe = doc.createElement('div');
          probe.style.cssText = 'position:fixed;top:0;left:0;right:0;bottom:0;visibility:hidden;pointer-events:none';
          root.appendChild(probe);
          var vp = probe.getBoundingClientRect();
          root.removeChild(probe);
          var vl = vp.left, vt = vp.top, vw = vp.width || window.innerWidth, vh = vp.height || window.innerHeight;
          var fs = doc.fullscreenElement || doc.webkitFullscreenElement || null;
          var video = null, videoBox = null, area = 0;
          all.forEach(function(el) {
            if (el.tagName !== 'VIDEO') { return; }
            var r = el.getBoundingClientRect();
            if (r.width >= 200 && r.height >= 112 && r.width * r.height > area) { video = el; videoBox = r; area = r.width * r.height; }
          });
          var pageText = Math.max(chars(body), 1);
          function deepHit(x, y) {
            var el = doc.elementFromPoint(x, y);
            for (var d = 0; el && el.shadowRoot && host(el) && d < 8; d++) {
              var inner = el.shadowRoot.elementFromPoint ? el.shadowRoot.elementFromPoint(x, y) : null;
              if (!inner || inner === el) { break; }
              el = inner;
            }
            return el;
          }
          function stack(scope, x, y) {
            try { return Array.prototype.slice.call((scope.elementsFromPoint ? scope : doc).elementsFromPoint(x, y)); }
            catch (err) { return []; }
          }
          function zOf(el) {
            for (var n = el; n && n !== body && n !== root; n = n.parentNode || n.host) {
              if (n.nodeType !== 1) { continue; }
              var z = parseInt(getComputedStyle(n).zIndex, 10);
              if (!isNaN(z)) { return z; }
            }
            return 0;
          }
          var found = [];
          all.forEach(function(el) {
            if (el === root || el === body) { return; }
            var modal = false;
            try { modal = el.tagName === 'DIALOG' && el.matches(':modal'); } catch (err) {}
            var st = getComputedStyle(el);
            if (!modal) {
              if (st.position !== 'fixed' && st.position !== 'absolute' && st.position !== 'sticky') { return; }
              if (st.display === 'none' || st.visibility === 'hidden') { return; }
            }
            var r = el.getBoundingClientRect();
            var l = Math.max(r.left, vl), t = Math.max(r.top, vt);
            var rr = Math.min(r.right, vl + vw), b = Math.min(r.bottom, vt + vh);
            // A modal dialog's ::backdrop covers the viewport and the rest of the page is inert.
            var cover = modal ? 1 : (rr > l && b > t ? (rr - l) * (b - t) / (vw * vh) : 0);
            if (cover < \(minimumCover)) { return; }
            var onTop = modal, under = modal, scope = el.getRootNode ? el.getRootNode() : doc;
            if (!modal) {
              [[0.5, 0.5], [0.25, 0.25], [0.75, 0.25], [0.25, 0.75], [0.75, 0.75]].forEach(function(p) {
                var x = l + (rr - l) * p[0], y = t + (b - t) * p[1];
                var hit = deepHit(x, y);
                if (hit && inside(el, hit)) { onTop = true; }
                // Under it: what comes after it (or what it holds) in the hit stack; all of the
                // stack when pointer events go through it. Its ancestors and the root do not count.
                var list = stack(scope, x, y), self = list.some(function(n) { return inside(el, n); }), past = !self;
                for (var k = 0; k < list.length && !under; k++) {
                  var n = list[k];
                  if (inside(el, n)) { past = true; continue; }
                  if (past && n !== root && n !== body && !inside(n, el)) { under = true; }
                }
              });
            }
            var text = chars(el), opacity = parseFloat(st.opacity);
            var image = st.backgroundImage && st.backgroundImage !== 'none';
            var filter = (st.backdropFilter || st.webkitBackdropFilter || 'none') !== 'none';
            var role = (el.getAttribute('role') || '').toLowerCase();
            var name = ((typeof el.className === 'string' ? el.className : '') + ' ' + (el.id || '')).toLowerCase();
            var c = {
              cover: cover,
              inFullscreen: !!fs && (inside(fs, el) || inside(el, fs)),
              holdsVideo: !!video && inside(el, video),
              onVideo: !!videoBox && !modal && l >= videoBox.left - videoBox.width * 0.1 &&
                rr <= videoBox.right + videoBox.width * 0.1 && t >= videoBox.top - videoBox.height * 0.1 &&
                b <= videoBox.bottom + videoBox.height * 0.1,
              textLength: text, textShare: text / pageText,
              onTop: onTop, z: zOf(el), overContent: under,
              dialog: modal || (el.tagName === 'DIALOG' && el.open) || role === 'dialog' || role === 'alertdialog' ||
                el.getAttribute('aria-modal') === 'true' ||
                /(^|[^a-z])(modal|overlay|backdrop|popup|pop-up|lightbox|interstitial)/.test(name),
              translucent: opacity < 1 || (alpha(st.backgroundColor) < 1 && !image) || filter,
              invisible: opacity === 0, blocksClicks: st.pointerEvents !== 'none'
            };
            var v = verdict(c);
            if (v.hide) { found.push({el: el, modal: modal, why: v.why}); }
          });
          // A wrapper and the backdrop inside it are one overlay.
          var hide = found.filter(function(a) { return !found.some(function(b) { return b !== a && inside(b.el, a.el); }); });
          var reasons = hide.map(function(o) { return o.why; });
          hide.forEach(function(o) {
            if (o.modal) { try { o.el.close(); } catch (err) {} }
            else { o.el.style.setProperty('display', 'none', 'important'); }
          });
          // :not(#…) twice outranks the page's own selectors, also its !important ones.
          var not = ':not(#__wb_unlock):not(#__wb_unlock)', css = '';
          // A backdrop drawn as html's or body's ::before or ::after, which no element stands for
          // (a positioned one paints over the page's unpositioned content unless its z-index is
          // negative).
          [root, body].forEach(function(el) {
            ['::before', '::after'].forEach(function(which) {
              var ps = null;
              try { ps = getComputedStyle(el, which); } catch (err) {}
              if (!ps || ps.content === 'none' || ps.content === 'normal' || ps.position !== 'fixed' || ps.display === 'none') { return; }
              var w = parseFloat(ps.width), h = parseFloat(ps.height), insets = ps.top === '0px' && ps.left === '0px' &&
                ps.right === '0px' && ps.bottom === '0px';
              var cover = w > 0 && h > 0 ? Math.min(w / vw, 1) * Math.min(h / vh, 1) : (insets ? 1 : 0);
              var opacity = parseFloat(ps.opacity), z = parseInt(ps.zIndex, 10) || 0;
              var v = verdict({cover: cover, inFullscreen: !!fs, holdsVideo: false, onVideo: false, textLength: 0,
                textShare: 0, onTop: z >= 0, z: z, overContent: true, dialog: false,
                translucent: opacity < 1 || alpha(ps.backgroundColor) < 1, invisible: opacity === 0,
                blocksClicks: ps.pointerEvents !== 'none'});
              if (!v.hide) { return; }
              css += (el === root ? 'html' : 'html body') + not + which + '{display:none!important}';
              reasons.push(v.why);
            });
          });
          var unlocked = false;
          if (reasons.length) {
            Array.prototype.forEach.call(body.children, function(el) {
              if (el.hasAttribute('inert')) { el.removeAttribute('inert'); unlocked = true; }
            });
          }
          var hs = getComputedStyle(root), bs = getComputedStyle(body);
          var plan = scrollLock({overflowY: hs.overflowY, position: hs.position},
            {overflowY: bs.overflowY, position: bs.position, top: bs.top, scrolls: body.scrollHeight > body.clientHeight + 1});
          if (plan.html) {
            root.style.removeProperty('overflow'); root.style.removeProperty('overflow-y');
            css += 'html' + not + '{overflow-y:visible!important}';
          }
          if (plan.body || plan.fixed) {
            if (plan.body) { body.style.removeProperty('overflow'); body.style.removeProperty('overflow-y'); }
            if (plan.fixed) { body.style.removeProperty('position'); body.style.removeProperty('top'); }
            css += 'html body' + not + '{' + (plan.body ? 'overflow-y:visible!important;' : '') +
              (plan.fixed ? 'position:static!important;top:auto!important;' : '') + '}';
          }
          unlocked = unlocked || plan.html || plan.body || plan.fixed;
          if (css) {
            var style = doc.createElement('style');
            style.textContent = css;
            (doc.head || root).appendChild(style);
          }
          if (plan.y !== null) {
            try { window.scrollTo({top: plan.y, left: window.scrollX, behavior: 'instant'}); }
            catch (err) { window.scrollTo(window.scrollX, plan.y); }
          }
          return JSON.stringify({hidden: reasons.length, unlocked: unlocked, reasons: reasons});
        })();
        """

    /// What the action did.
    public struct Result: Decodable, Equatable, Sendable {
        /// Overlays hidden (a wrapper with a backdrop inside counts once).
        public var hidden: Int
        /// Scrolling was locked and is free again, or `inert` came off the page's content.
        public var unlocked: Bool
        /// The `verdict` rule behind each hidden overlay, for the diagnostics log.
        public var reasons: [String]

        public init(hidden: Int, unlocked: Bool, reasons: [String] = []) {
            self.hidden = hidden
            self.unlocked = unlocked
            self.reasons = reasons
        }

        public init?(json: String?) {
            guard let json, let data = json.data(using: .utf8),
                let decoded = try? JSONDecoder().decode(Result.self, from: data)
            else { return nil }
            self = decoded
        }
    }
}
