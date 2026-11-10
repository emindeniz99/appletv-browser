//
//  ElementPicker.swift
//  BrowserCore
//
//  "Hide an Element": the scripts behind the picker. They run in WebKit's client world, which
//  shares the page's DOM but not its JavaScript, so the page cannot read or steer the picker's
//  state. The element under the pointer is outlined; Up and Down move to its parent and back to
//  the child; the selection becomes a CSS selector that the browser keeps as a cosmetic rule
//  (`site##selector`, `SiteStyleRules`).
//

import Foundation

public enum ElementPicker {
    /// Points the picker at the element under page point (`x`, `y`) of the main document (an
    /// element inside a frame counts as its frame), outlines it and answers its description.
    public static func point(x: Double, y: Double) -> String {
        """
        (function(x, y){
          \(state)
          var hit = (\(PageFunctions.deepElement))(document, x - window.scrollX, y - window.scrollY);
          var el = hit && hit.el;
          while (el && el.ownerDocument !== document) {
            var view = el.ownerDocument.defaultView;
            el = view && view.frameElement;
          }
          if (!el) { return ''; }
          if (el.getRootNode && el.getRootNode() !== document && el.getRootNode().host) { el = el.getRootNode().host; }
          if (el === document.documentElement || el === document.body) { el = null; }
          P.x = x - window.scrollX; P.y = y - window.scrollY;
          // Over nothing but the page itself: a backdrop that hit testing goes through is what shows.
          if (!el) { el = (\(passThroughLayer))(document, P.x, P.y, null, [P.box]); }
          // Nothing outlined is nothing selected, so a click does not offer a stale element.
          if (!el) { P.pointed = null; P.target = null; P.hide(); return ''; }
          // The pointer moved to another element: start from it. Asked again over the same one
          // (a hover refresh after the page changed, the outline included), keep a parent that
          // Up chose.
          if (el !== P.pointed) { P.pointed = el; P.target = el; P.trail = []; }
          return P.show();
        })(\(x), \(y));
        """
    }

    /// Up: the selected element's parent (never `body` or `html`); from the top, a layer over the
    /// point that hit testing goes through (`passThroughLayer`). Answers the description.
    public static let parent = """
        (function(){
          \(state)
          var el = P.target;
          if (!el) { return ''; }
          var up = el.parentElement;
          if (!up || up === document.body || up === document.documentElement) {
            up = (\(passThroughLayer))(document, P.x, P.y, el, P.trail.concat([P.box]));
            if (!up) { return P.show(); }
          }
          P.trail.push(el);
          P.target = up;
          return P.show();
        })();
        """

    /// Down: back to the child Up came from, else the first child element.
    public static let child = """
        (function(){
          \(state)
          var el = P.target;
          if (!el) { return ''; }
          var down = P.trail.pop() || el.firstElementChild;
          if (down) { P.target = down; }
          return P.show();
        })();
        """

    /// `function(document, x, y, element, skip) -> element | null`: the largest layer over viewport
    /// point (`x`, `y`) that lets pointer events through (`pointer-events: none`), drawn
    /// (`display`, `visibility`, opacity above 0), `position: fixed` or `absolute`, covering at
    /// least `ClearOverlays.minimumCover` of the viewport, and neither `element` nor holding it;
    /// `skip` lists what not to offer (the picker's own outline, the elements Up came from). Hit testing never finds such a layer, so pointing
    /// cannot select a dark backdrop made that way; Up from the top reaches it instead.
    public static let passThroughLayer = """
        function(doc, x, y, el, skip) {
          var view = doc.defaultView, vw = view.innerWidth, vh = view.innerHeight, best = null, area = 0;
          var list = doc.body ? doc.body.querySelectorAll('*') : [];
          for (var i = 0; i < list.length; i++) {
            var n = list[i];
            if (n === el || skip.indexOf(n) >= 0 || n.contains(el)) { continue; }
            var st = view.getComputedStyle(n);
            if (st.pointerEvents !== 'none' || (st.position !== 'fixed' && st.position !== 'absolute') ||
                st.display === 'none' || st.visibility === 'hidden' || !(parseFloat(st.opacity) > 0)) { continue; }
            var r = n.getBoundingClientRect();
            if (x < r.left || x >= r.right || y < r.top || y >= r.bottom) { continue; }
            var w = Math.min(r.right, vw) - Math.max(r.left, 0), h = Math.min(r.bottom, vh) - Math.max(r.top, 0);
            if (w <= 0 || h <= 0 || w * h < \(ClearOverlays.minimumCover) * vw * vh || w * h <= area) { continue; }
            best = n; area = w * h;
          }
          return best;
        }
        """

    /// The selection as JSON `{selector, count, label}`, or '' with nothing selected.
    public static let selection = """
        (function(){
          \(state)
          return P.target ? JSON.stringify(P.describe(P.target)) : '';
        })();
        """

    /// Ends the picker: removes the outline and forgets the selection.
    public static let stop = """
        (function(){
          var P = window.__wbPicker;
          if (P) { P.hide(); P.target = null; P.pointed = null; P.trail = []; }
          return '1';
        })();
        """

    /// Hides `selector` on the page now, as the stored rule will from the next load.
    public static func hideNow(_ selector: String) -> String {
        """
        (function(){
          var style = document.createElement('style');
          // Marked as the site rules' sheet is, so a change from the phone replaces it too.
          style.setAttribute('data-wb-site-rules', '');
          style.textContent = \(JavaScript.stringLiteral(selector + " { display: none !important; }"));
          (document.head || document.documentElement).appendChild(style);
          return '1';
        })();
        """
    }

    /// The picker's state on `window` of the client world, made once per document.
    static let state = """
        var P = window.__wbPicker;
        if (!P) {
          P = window.__wbPicker = { target: null, pointed: null, trail: [], box: null };
          P.cssEscape = function (s) { return window.CSS && CSS.escape ? CSS.escape(s) : String(s).replace(/[^a-zA-Z0-9_-]/g, '\\\\$&'); };
          // An id or class that looks generated (long digit runs, hashes) would not match on the next visit.
          P.stable = function (name) { return name && name.length < 40 && !/\\d{4,}|^[a-z0-9]{12,}$|[_-][a-zA-Z0-9]{6,}$|^css-|^sc-/.test(name); };
          P.segment = function (el) {
            var tag = el.tagName.toLowerCase();
            if (el.id && P.stable(el.id)) { return '#' + P.cssEscape(el.id); }
            var classes = Array.prototype.filter.call(el.classList || [], P.stable).slice(0, 3);
            var part = tag + classes.map(function (c) { return '.' + P.cssEscape(c); }).join('');
            var parent = el.parentElement;
            if (parent) {
              var same = Array.prototype.filter.call(parent.children, function (s) { return s.tagName === el.tagName; });
              if (same.length > 1 && classes.length === 0) { part += ':nth-of-type(' + (same.indexOf(el) + 1) + ')'; }
            }
            return part;
          };
          // The shortest selector from the element up that picks it out, at most six parts deep.
          P.selector = function (el) {
            var parts = [], node = el;
            while (node && node !== document.body && node !== document.documentElement && parts.length < 6) {
              parts.unshift(P.segment(node));
              var candidate = parts.join(' > ');
              try {
                var found = document.querySelectorAll(candidate);
                if (found.length === 1 && found[0] === el) { return candidate; }
              } catch (e) {}
              if (parts[0].charAt(0) === '#') { break; }
              node = node.parentElement;
            }
            return parts.join(' > ');
          };
          P.describe = function (el) {
            var selector = P.selector(el), count = 0;
            try { count = document.querySelectorAll(selector).length; } catch (e) {}
            var text = (el.innerText || el.textContent || '').replace(/\\s+/g, ' ').trim().slice(0, 60);
            var r = el.getBoundingClientRect();
            return { selector: selector, count: count, label: el.tagName.toLowerCase() + (text ? ' “' + text + '”' : ''),
              width: Math.round(r.width), height: Math.round(r.height) };
          };
          P.show = function () {
            var el = P.target;
            if (!el || !el.isConnected) { P.hide(); return ''; }
            if (!P.box || !P.box.isConnected) {
              P.box = document.createElement('div');
              P.box.style.cssText = 'position:fixed;z-index:2147483647;pointer-events:none;box-sizing:border-box;' +
                'border:4px solid #ff3b30;background:rgba(255,59,48,0.18);border-radius:4px;transition:all 0.08s;';
              document.documentElement.appendChild(P.box);
            }
            var r = el.getBoundingClientRect();
            P.box.style.left = r.left + 'px'; P.box.style.top = r.top + 'px';
            P.box.style.width = r.width + 'px'; P.box.style.height = r.height + 'px';
            P.box.style.display = 'block';
            return JSON.stringify(P.describe(el));
          };
          P.hide = function () { if (P.box) { P.box.style.display = 'none'; } };
        }
        """

    /// What the picker answers.
    public struct Selection: Codable, Equatable, Sendable {
        public var selector: String
        public var count: Int
        public var label: String

        public init(selector: String, count: Int, label: String) {
            self.selector = selector
            self.count = count
            self.label = label
        }

        public init?(json: String?) {
            guard let json, let data = json.data(using: .utf8),
                let decoded = try? JSONDecoder().decode(Selection.self, from: data), !decoded.selector.isEmpty
            else { return nil }
            self = decoded
        }
    }
}
