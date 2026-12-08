//
//  ClickCatchers.swift
//  BrowserCore
//
//  Let Clicks Through (C27): an option, off by default, per profile in Settings and per site in
//  This Site. Some pages lay an invisible layer over the whole screen that takes the first click
//  meant for the page (a play button, a link) and opens an ad in a new window. With the option on,
//  a sweep every 1.5 s gives such a layer `pointer-events: none`, so the click reaches what is
//  under it. Nothing is hidden: the layer paints nothing anyway.
//
//  Only a layer that paints nothing and holds nothing to press is touched. The keep rules come
//  from Clear Overlays (`ClearOverlays.verdict`: small layers, full screen, the page's player, the
//  page's own content, layers below the content or over nothing stay), then a modal (`<dialog
//  open>`, `role=dialog` or `alertdialog`, `aria-modal`), a layer holding a control (a link, a
//  button, a field, a player, a frame) and a layer that draws anything (text, a picture, a
//  background, a border or shadow, in it or in what it holds) stay too. A dimmed backdrop is
//  visible, so it is Clear Overlays' job, not this one.
//
//  The idea is jacknjill1689's Nebula branch `contrib/01-video-playback`
//  (github.com/jacknjill1689/appletv-nebula-browser, no licence, so no code of it is used): a
//  1.5 s sweep that gives `pointer-events: none` to large fixed layers with a high z-index and no
//  controls. Off by default because a page may use such a layer on purpose (a click anywhere to
//  start, a swipe area), and nothing short of trying the pages shows that it is always safe.
//

import Foundation

public enum ClickCatchers {
    /// The message handler the sweep reports to, in WebKit's client world.
    public static let messageName = "__wbClickThrough"

    /// How often the sweep runs, in milliseconds; slower while the system prefers reduced resource
    /// usage (`ReducedResourceUse.clickSweepInterval`).
    public static let sweepInterval = ReducedResourceUse.clickSweepInterval(reduced: false)

    /// `function(c, clear) -> {defuse, why}`: whether one measured layer is a click catcher. `c`
    /// holds what `ClearOverlays.verdict` reads (`clear` is that function) and `modal` (a dialog by
    /// its element or role, not by its name), `controls` (it holds something to press or a player)
    /// and `visible` (it or what it holds draws anything). `why` names the rule that decided.
    public static let verdict = """
        function(c, clear) {
          function keep(why) { return {defuse: false, why: why}; }
          if (!c.blocksClicks) { return keep('passes-clicks'); }
          var v = clear(c);
          if (!v.hide) { return keep(v.why); }
          if (c.modal) { return keep('dialog'); }
          if (c.controls) { return keep('controls'); }
          if (c.visible) { return keep('visible'); }
          return {defuse: true, why: 'catcher'};
        }
        """

    /// What counts as something to press or watch inside a layer.
    public static let controlSelector =
        "a[href],button,input,select,textarea,label,summary,video,audio,iframe,embed,object,"
        + "[onclick],[role=button],[role=link],[role=checkbox],[role=tab],[tabindex],"
        + PageFunctions.editableSelector

    /// Starts the sweep in the main frame (or starts it again after `stopScript`). It looks at
    /// what a hit test finds at five points of the viewport and their ancestors, so a page of
    /// any size costs five hit tests and a few style reads. A defused layer gets an inline
    /// `pointer-events: none !important`; the count of new ones goes to `messageName`. It sweeps
    /// every `interval` milliseconds.
    public static func script(every interval: Int = sweepInterval) -> String {
        """
        (function(){
          if (window.__wbClickThrough) { window.__wbClickThrough.start(); return; }
          var clear = (\(ClearOverlays.verdict)), verdict = (\(verdict));
          var controls = \(JavaScript.stringLiteral(controlSelector));
          var defused = [], timer = null;
          function alpha(color) {
            if (!color || color === 'transparent') { return 0; }
            var m = /rgba?\\(([^)]*)\\)/.exec(color);
            if (!m) { return 1; }
            var p = m[1].split(/[\\s,\\/]+/).filter(Boolean);
            if (p.length < 4) { return 1; }
            return p[3].indexOf('%') > 0 ? parseFloat(p[3]) / 100 : parseFloat(p[3]);
          }
          function inside(a, b) { for (var n = b; n; n = n.parentNode) { if (n === a) { return true; } } return false; }
          // Whether `el` draws anything by its own style.
          function paints(st) {
            if (alpha(st.backgroundColor) > 0 || (st.backgroundImage && st.backgroundImage !== 'none')) { return true; }
            if ((st.backdropFilter || st.webkitBackdropFilter || 'none') !== 'none') { return true; }
            if (st.boxShadow && st.boxShadow !== 'none') { return true; }
            return ['Top', 'Right', 'Bottom', 'Left'].some(function(s) {
              return parseFloat(st['border' + s + 'Width']) > 0 && st['border' + s + 'Style'] !== 'none' &&
                alpha(st['border' + s + 'Color']) > 0;
            });
          }
          // Whether the layer, or one of its first 60 descendants, draws anything.
          function visible(el, st, text) {
            if (parseFloat(st.opacity) === 0) { return false; }
            if (text > 0 || paints(st)) { return true; }
            var all = el.querySelectorAll('*');
            for (var i = 0; i < all.length && i < 60; i++) {
              var n = all[i], r = n.getBoundingClientRect();
              if (r.width < 1 || r.height < 1) { continue; }
              if (/^(IMG|SVG|CANVAS|PICTURE)$/i.test(n.tagName)) { return true; }
              var s = getComputedStyle(n);
              if (s.visibility !== 'hidden' && parseFloat(s.opacity) > 0 && paints(s)) { return true; }
            }
            return false;
          }
          function zOf(el) {
            for (var n = el; n && n.nodeType === 1 && n !== document.body; n = n.parentElement) {
              var z = parseInt(getComputedStyle(n).zIndex, 10);
              if (!isNaN(z)) { return z; }
            }
            return 0;
          }
          function sweep() {
            var doc = document, root = doc.documentElement, body = doc.body;
            if (!root || !body) { return; }
            // The viewport in the coordinates boxes are measured in, page zoom included.
            var probe = doc.createElement('div');
            probe.style.cssText = 'position:fixed;top:0;left:0;right:0;bottom:0;visibility:hidden;pointer-events:none';
            root.appendChild(probe);
            var vp = probe.getBoundingClientRect();
            root.removeChild(probe);
            var vw = vp.width || window.innerWidth, vh = vp.height || window.innerHeight;
            if (!(vw > 0 && vh > 0)) { return; }
            var fs = doc.fullscreenElement || doc.webkitFullscreenElement || null;
            var video = null, videoBox = null, area = 0;
            Array.prototype.forEach.call(doc.querySelectorAll('video'), function(el) {
              var r = el.getBoundingClientRect();
              if (r.width >= 200 && r.height >= 112 && r.width * r.height > area) { video = el; videoBox = r; area = r.width * r.height; }
            });
            var pageText = Math.max((body.innerText || '').length, 1), seen = [], found = 0;
            [[0.5, 0.5], [0.25, 0.25], [0.75, 0.25], [0.25, 0.75], [0.75, 0.75]].forEach(function(p) {
              var x = vp.left + vw * p[0], y = vp.top + vh * p[1];
              for (var n = doc.elementFromPoint(x, y); n && n !== body && n !== root; n = n.parentElement) {
                if (seen.indexOf(n) < 0) { seen.push(n); }
              }
            });
            seen.forEach(function(el) {
              if (defused.some(function(d) { return d.el === el; })) { return; }
              var st = getComputedStyle(el);
              if (st.position !== 'fixed' && st.position !== 'absolute' && st.position !== 'sticky') { return; }
              var r = el.getBoundingClientRect();
              var l = Math.max(r.left, vp.left), t = Math.max(r.top, vp.top);
              var rr = Math.min(r.right, vp.left + vw), b = Math.min(r.bottom, vp.top + vh);
              var cover = rr > l && b > t ? (rr - l) * (b - t) / (vw * vh) : 0;
              if (cover < \(ClearOverlays.minimumCover)) { return; }
              // Under it: something of the page that is neither inside it nor one of its ancestors.
              var cx = (l + rr) / 2, cy = (t + b) / 2, under = false;
              try {
                var stack = doc.elementsFromPoint(cx, cy), past = false;
                for (var k = 0; k < stack.length && !under; k++) {
                  if (inside(el, stack[k])) { past = true; continue; }
                  if (past && stack[k] !== root && stack[k] !== body && !inside(stack[k], el)) { under = true; }
                }
              } catch (err) {}
              var text = (el.innerText || '').replace(/\\s+/g, '').length;
              var role = (el.getAttribute('role') || '').toLowerCase();
              var modal = (el.tagName === 'DIALOG' && el.open) || role === 'dialog' || role === 'alertdialog' ||
                el.getAttribute('aria-modal') === 'true' || !!el.querySelector('dialog[open],[role=dialog],[role=alertdialog],[aria-modal=true]');
              var opacity = parseFloat(st.opacity);
              var c = {
                cover: cover, inFullscreen: !!fs && (inside(fs, el) || inside(el, fs)),
                holdsVideo: !!video && inside(el, video),
                onVideo: !!videoBox && l >= videoBox.left - videoBox.width * 0.1 && rr <= videoBox.right + videoBox.width * 0.1 &&
                  t >= videoBox.top - videoBox.height * 0.1 && b <= videoBox.bottom + videoBox.height * 0.1,
                textLength: text, textShare: text / pageText, onTop: true, z: zOf(el), overContent: under,
                dialog: modal, translucent: opacity < 1 || alpha(st.backgroundColor) < 1, invisible: opacity === 0,
                blocksClicks: st.pointerEvents !== 'none', modal: modal, controls: !!el.querySelector(controls),
                visible: visible(el, st, text)
              };
              var v = verdict(c, clear);
              if (!v.defuse) { return; }
              defused.push({el: el, old: el.style.getPropertyValue('pointer-events'), priority: el.style.getPropertyPriority('pointer-events')});
              el.style.setProperty('pointer-events', 'none', 'important');
              found++;
            });
            if (found) {
              try { window.webkit.messageHandlers.\(messageName).postMessage({defused: found}); } catch (err) {}
            }
          }
          window.__wbClickThrough = {
            start: function() { if (!timer) { sweep(); timer = setInterval(sweep, \(interval)); } },
            // Stops the sweep and gives every defused layer its own pointer-events back.
            stop: function() {
              if (timer) { clearInterval(timer); timer = null; }
              defused.forEach(function(d) {
                if (d.old) { d.el.style.setProperty('pointer-events', d.old, d.priority); }
                else { d.el.style.removeProperty('pointer-events'); }
              });
              defused = [];
            }
          };
          window.__wbClickThrough.start();
        })();
        """
    }

    /// Stops the sweep and gives the defused layers their clicks back (the option turned off).
    public static let stopScript =
        "(function(){ if (window.__wbClickThrough) { window.__wbClickThrough.stop(); } })();"

    /// The sweep's report: how many layers it defused this time.
    public static func defusedCount(message body: Any) -> Int? {
        guard let body = body as? [String: Any], let count = body["defused"] as? Int, count > 0 else { return nil }
        return count
    }
}
