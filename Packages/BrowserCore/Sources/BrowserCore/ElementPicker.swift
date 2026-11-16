//
//  ElementPicker.swift
//  BrowserCore
//
//  "Hide an Element": the scripts behind the picker. They run in WebKit's client world, which
//  shares the page's DOM but not its JavaScript, so the page cannot read or change the picker's
//  state or its answer (it can see the outline, which is in the DOM). The element under the pointer is outlined; Up and Down move to its parent and back to
//  the child; the selection becomes a CSS selector that the browser keeps as a cosmetic rule
//  (`site##selector`, `SiteStyleRules`).
//
//  The page writes every name the selector is made of (tag, id, classes), so each one is escaped
//  where it is read and the whole answer is checked again here (`isSelector`): what the browser
//  keeps is one line holding one plain selector, whatever the page put in its markup. The check
//  was added after uBlock Origin's advisory GHSA-cmqw-9r2w-6wv2, where a page got a second
//  filter into the line its element picker wrote (docs/bugs/2026-11-16-picker-selector-from-page.md).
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
          while (el && P.documentOf(el) !== document) {
            var view = P.documentOf(el).defaultView;
            el = view && view.frameElement;
          }
          if (!el) { return ''; }
          if (P.rootOf(el) !== document && P.rootOf(el).host) { el = P.rootOf(el).host; }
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
          var up = P.parentOf(el);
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
            var n = list[i], st, r;
            // A form whose control is named `contains` or `getBoundingClientRect` throws here: skip it.
            try {
              if (n === el || skip.indexOf(n) >= 0 || n.contains(el)) { continue; }
              st = view.getComputedStyle(n);
              if (st.pointerEvents !== 'none' || (st.position !== 'fixed' && st.position !== 'absolute') ||
                  st.display === 'none' || st.visibility === 'hidden' || !(parseFloat(st.opacity) > 0)) { continue; }
              r = n.getBoundingClientRect();
            } catch (e) { continue; }
            if (x < r.left || x >= r.right || y < r.top || y >= r.bottom) { continue; }
            var w = Math.min(r.right, vw) - Math.max(r.left, 0), h = Math.min(r.bottom, vh) - Math.max(r.top, 0);
            if (w <= 0 || h <= 0 || w * h < \(ClearOverlays.minimumCover) * vw * vh || w * h <= area) { continue; }
            best = n; area = w * h;
          }
          return best;
        }
        """

    /// The selection as JSON `{selector, count, label, page}`, or '' with nothing selected.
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
        guard isSelector(selector) else { return "'0';" }
        return """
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
          // A name outside [a-zA-Z0-9_-] goes in as a CSS escape; a newline or another control
          // character as its code point (`\\a `), never as itself.
          P.cssEscape = function (s) {
            if (window.CSS && CSS.escape) { return CSS.escape(s); }
            return String(s).replace(/[^a-zA-Z0-9_-]/g, function (c) { return '\\\\' + c.codePointAt(0).toString(16) + ' '; });
          };
          // Read through the prototype: a form control named `id`, `tagName`, `classList` or
          // `parentElement` replaces the property on its form, and the picker would read the
          // control where it expects a name, or throw and leave the form unselectable.
          P.read = function (proto, name) {
            var get = Object.getOwnPropertyDescriptor(proto, name).get;
            return function (el) { return get.call(el); };
          };
          P.tagOf = P.read(Element.prototype, 'tagName');
          P.idOf = P.read(Element.prototype, 'id');
          P.classesOf = P.read(Element.prototype, 'classList');
          P.parentOf = P.read(Node.prototype, 'parentElement');
          P.childrenOf = P.read(Element.prototype, 'children');
          P.documentOf = P.read(Node.prototype, 'ownerDocument');
          P.connected = P.read(Node.prototype, 'isConnected');
          P.rootOf = function (el) { return Node.prototype.getRootNode.call(el); };
          P.rectOf = function (el) { return Element.prototype.getBoundingClientRect.call(el); };
          // An id or class that looks generated (long digit runs, hashes) would not match on the next visit.
          // One with an invisible character or a line separator past ASCII, which `CSS.escape`
          // leaves as it is, would be refused by the app (`isSelector`): the element gets a
          // selector without it.
          P.stable = function (name) {
            return name && name.length < 40 && !/\\d{4,}|^[a-z0-9]{12,}$|[_-][a-zA-Z0-9]{6,}$|^css-|^sc-/.test(name) &&
              !/[\\u0080-\\u009f\\u00ad\\u061c\\u200b-\\u200f\\u2028-\\u202e\\u2060-\\u206f\\ufeff]/.test(name);
          };
          P.segment = function (el) {
            // The tag is the page's text too: `<x,*>` is an element, and unescaped its name would
            // make the selector a list that also names `*`.
            var id = P.idOf(el), name = P.tagOf(el), tag = P.cssEscape(name.toLowerCase());
            if (id && P.stable(id)) { return '#' + P.cssEscape(id); }
            var classes = Array.prototype.filter.call(P.classesOf(el), P.stable).slice(0, 3);
            var part = tag + classes.map(function (c) { return '.' + P.cssEscape(c); }).join('');
            var parent = P.parentOf(el);
            if (parent) {
              var same = Array.prototype.filter.call(P.childrenOf(parent), function (s) { return P.tagOf(s) === name; });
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
              node = P.parentOf(node);
            }
            return parts.join(' > ');
          };
          P.describe = function (el) {
            var selector = P.selector(el), count = 0;
            try { count = document.querySelectorAll(selector).length; } catch (e) {}
            var raw = el.innerText || el.textContent;
            var text = (typeof raw === 'string' ? raw : '').replace(/\\s+/g, ' ').trim().slice(0, 60);
            var r = P.rectOf(el);
            return { selector: selector, count: count, label: P.tagOf(el).toLowerCase().slice(0, 30) + (text ? ' “' + text + '”' : ''),
              width: Math.round(r.width), height: Math.round(r.height), page: location.href };
          };
          P.show = function () {
            var el = P.target;
            if (!el || !P.connected(el)) { P.hide(); return ''; }
            if (!P.box || !P.box.isConnected) {
              P.box = document.createElement('div');
              P.box.style.cssText = 'position:fixed;z-index:2147483647;pointer-events:none;box-sizing:border-box;' +
                'border:4px solid #ff3b30;background:rgba(255,59,48,0.18);border-radius:4px;transition:all 0.08s;';
              document.documentElement.appendChild(P.box);
            }
            var r = P.rectOf(el);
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
        /// The address of the document the picker read (`location.href` in the client world).
        public var page: String?

        public init(selector: String, count: Int, label: String, page: String? = nil) {
            self.selector = selector
            self.count = count
            self.label = label
            self.page = page
        }

        /// The site the rule is for, or nil when the tab is not showing the document the picker
        /// read. The tab's address moves to a navigation's target before the new document is
        /// there, so a page under the picker could start one to another site and have its own
        /// element kept as a rule for that site.
        public func site(inTabAt url: URL?) -> String? {
            guard let site = BlockingOffSites.site(of: url), let page,
                BlockingOffSites.site(of: URL(string: page)) == site
            else { return nil }
            return site
        }

        public init?(json: String?) {
            guard let json, let data = json.data(using: .utf8),
                let decoded = try? JSONDecoder().decode(Selection.self, from: data),
                ElementPicker.isSelector(decoded.selector)
            else { return nil }
            self = decoded
            // The label is the page's text and goes into the question: one line, and short, so
            // it cannot push the selector and the site out of the alert or pass for them.
            label = String(
                decoded.label.unicodeScalars.map { ElementPicker.isLineBreakOrControl($0) ? " " : Character($0) }
                    .prefix(ElementPicker.maxLabelLength))
        }
    }

    static let maxLabelLength = 100
    static let maxSelectorLength = 1_000
    static let maxSelectorParts = 6

    /// Whether `text` is one selector as the picker writes them, and nothing else: up to six
    /// parts joined by ` > `, each `#id` or `tag.class.class:nth-of-type(n)`, on one line. A name
    /// is letters, digits, `_`, `-`, characters past ASCII and CSS escapes, so a comma (a second
    /// selector), a brace (a second rule), `@`, `;`, a quote, a bracket, a line break or a second
    /// line of any kind is refused. The picker's answer and every stored rule pass through here
    /// before the selector reaches a style sheet.
    public static func isSelector(_ text: String) -> Bool {
        guard !text.isEmpty, text.unicodeScalars.count <= maxSelectorLength else { return false }
        let parts = text.components(separatedBy: " > ")
        return parts.count <= maxSelectorParts && parts.allSatisfy { isSelectorPart(Array($0.unicodeScalars)) }
    }

    private static func isSelectorPart(_ part: [Unicode.Scalar]) -> Bool {
        var at = 0
        /// Reads one name at `at`; false when there is none.
        func name() -> Bool {
            let start = at
            while at < part.count {
                let scalar = part[at]
                if scalar == "\\" {
                    guard at + 1 < part.count else { return false }
                    let next = part[at + 1]
                    if next.properties.isASCIIHexDigit {
                        // `\a `, `\31 `: up to six hex digits, then the one space that ends them.
                        var end = at + 1
                        while end < part.count, end - at <= 6, part[end].properties.isASCIIHexDigit { end += 1 }
                        if end < part.count, part[end] == " " { end += 1 }
                        at = end
                    } else {
                        guard !isLineBreakOrControl(next) else { return false }
                        at += 2
                    }
                } else if isNameCharacter(scalar) {
                    at += 1
                } else {
                    break
                }
            }
            return at > start
        }
        if part.first == "#" {
            at = 1
            return name() && at == part.count
        }
        let hasTag = name()
        var classes = 0
        while at < part.count, part[at] == "." {
            at += 1
            guard name() else { return false }
            classes += 1
        }
        guard hasTag || classes > 0 else { return false }
        if at == part.count { return true }
        // `:nth-of-type(12)` and nothing after it.
        let rest = String(String.UnicodeScalarView(part[at...]))
        guard rest.hasPrefix(":nth-of-type("), rest.hasSuffix(")") else { return false }
        let digits = rest.dropFirst(":nth-of-type(".count).dropLast()
        return (1...6).contains(digits.count) && digits.allSatisfy { $0.isASCII && $0.isNumber }
    }

    private static func isNameCharacter(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar {
        case "a"..."z", "A"..."Z", "0"..."9", "_", "-": true
        default: scalar.value >= 0xA0 && !isLineBreakOrControl(scalar)
        }
    }

    /// A character that ends a line somewhere (CSS, JavaScript, a filter list) or cannot be seen.
    static func isLineBreakOrControl(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator, .surrogate, .unassigned: true
        default: false
        }
    }
}
