//
//  DarkPagesStyle.swift
//  BrowserCore
//
//  How Dark Pages darkens a page (docs/research/2026-11-16-dark-pages-alternatives.md; owner,
//  2026-11-16). WebKit's colour filter, the way Apple Mail darkens light mail: the lightness of
//  every CSS colour is inverted as WebKit paints it, its hue kept, and pictures, video and
//  canvases are painted as they are. The rule is a WebKit user style sheet (`PageStyleSheet`), in
//  no element of the page, so the page cannot read or remove it. Where WebKit has no colour filter
//  (or `-WBTestNoColorFilter`), today's inversion takes its place: a style element in the page
//  that inverts it and turns pictures and media back.
//
//  Both apply only while the root carries `data-wb-dark="on"`, which the browser's script sets
//  from document start on a page Dark Pages darkens, and turns to `own` once the document is
//  parsed when the page turns out to be dark already (its own dark theme is left alone).
//

import Foundation

public enum DarkPagesStyle {
    /// The root's attribute: `on` while the page is darkened, `own` when it was found dark itself.
    public static let attribute = "data-wb-dark"

    /// What follows the inversion of lightness: white becomes `#333333` with the inversion alone,
    /// `#202020` with this, and light text stays light.
    static let filter = "apple-invert-lightness() contrast(1.25)"

    /// A darkened root that is not showing Reader: Reader draws its own colours, Dark ones when
    /// Dark Pages would darken the page (`ReaderTheme.resolved`).
    static let darkened = ":root[\(attribute)=\"on\"]:not(:has(> \(ReaderStyle.host)))"

    /// The colour filter, at the user level: the page's own `!important` cannot take it off the
    /// root.
    public static let colorFilterCSS = """
        \(darkened) { -apple-color-filter: \(filter) !important; }
        """

    /// The browser's own white for a root with no background, one step off `#fff` so that `script`
    /// tells it from a page's white (`defaultBackgroundComputed`, as WebKit gives it back) and need
    /// not take the attribute off to read the page's own colours: every change of the attribute
    /// styles the whole page again
    /// (docs/bugs/2026-12-23-dark-pages-longest-frame-on-a-heavy-page.md). It stays an `rgb()` a page
    /// can read as a light colour.
    static let defaultBackground = "#fffffe"
    static let defaultBackgroundComputed = "rgb(255, 255, 254)"

    /// The colours a page leaves to the browser, given as plain colours at the author level with
    /// no specificity, so any colour of the page's own wins: the filter leaves system colours
    /// alone, so a page that sets no background would show the canvas's white, and text and links
    /// left at their defaults would stay black and dark blue (BBC News showed a white page with
    /// light text before this). In a cascade layer, the first one, since any rule outside a layer
    /// beats the page's rules inside one, whatever its specificity: without it these colours would
    /// hide a layered page's own, and `script` would not see its dark background.
    public static let defaultColorsCSS = """
        @layer {
        :where(\(darkened)) { background-color: \(defaultBackground); color: #000; }
        :where(\(darkened)) :where(:any-link) { color: #0000ee; }
        }
        """

    /// The two user style sheets, for every page; each applies only under the attribute.
    public static let styleSheets = [
        PageStyleSheet(source: colorFilterCSS, level: .user, patterns: ["*://*/*"]),
        PageStyleSheet(source: defaultColorsCSS, level: .author, patterns: ["*://*/*"]),
    ]

    /// What the inversion turns back, so it keeps its own colours: pictures, media, frames, an
    /// inline style with a picture in it (also the `background:` shorthand).
    static let turnedBack =
        "img,video,picture,canvas,iframe,embed,object,svg image,[style*=\"url(\"]"

    /// The fallback's inversion, in a style element in the page.
    public static let invertCSS =
        "html[\(attribute)=\"on\"]:not(:has(> \(ReaderStyle.host))){filter:invert(1) hue-rotate(180deg)!important;background:#fff!important}"
        + "html[\(attribute)=\"on\"]:not(:has(> \(ReaderStyle.host))) :is(\(turnedBack)){filter:invert(1) hue-rotate(180deg)!important}"

    /// The same turning back inside a shadow root, which the document's rules do not reach (the
    /// Internet Archive's film pictures came out as negatives without it).
    public static let invertShadowCSS = ":is(\(turnedBack)){filter:invert(1) hue-rotate(180deg)!important}"

    /// The script that darkens the page or takes it back, in the browser's isolated world; it
    /// answers `on`, `own` (the page is dark itself and left alone) or `off`. `atDocumentStart`:
    /// it runs before the page's own content, so the root is marked at once and the page tested
    /// when it is parsed. The test reads the page as it is marked and writes the mark only when it
    /// changes: the filter is inherited, so each change styles every element again. `fallback`:
    /// today's inversion, in a style element of the page and one in each open shadow root, swept
    /// again after the page loads, since a page fills its shadow roots late.
    public static func script(on: Bool, fallback: Bool, atDocumentStart: Bool) -> String {
        """
        (function(on, fallback, early){
          var root = document.documentElement, attr = '\(attribute)';
          if (!root) { return 'off'; }
          var probe;
          // The luminance of a computed colour, 0 to 1, or null when it is fully transparent.
          // WebKit converts any CSS colour (oklch(), lab(), color(display-p3 …)) to sRGB when it
          // fills a 1×1 canvas, which is then read back; the canvas is never in the page.
          function lum(c) {
            if (probe === undefined) {
              var canvas = document.createElement('canvas');
              canvas.width = canvas.height = 1;
              probe = canvas.getContext('2d', {willReadFrequently: true});
            }
            if (!c || !probe) { return null; }
            probe.clearRect(0, 0, 1, 1);
            probe.fillStyle = 'rgba(0, 0, 0, 0)';
            probe.fillStyle = c;
            probe.fillRect(0, 0, 1, 1);
            var d = probe.getImageData(0, 0, 1, 1).data;
            if (!d || d[3] === 0) { return null; }
            return (0.299 * d[0] + 0.587 * d[1] + 0.114 * d[2]) / 255;
          }
          // The luminance of an element's background, or null when the page paints none: the
          // browser's own default for the root (`defaultColorsCSS`) is not the page's.
          function ground(e) {
            var c = getComputedStyle(e).backgroundColor;
            return c === '\(defaultBackgroundComputed)' ? null : lum(c);
          }
          // A page that paints its background on a wrapper over a transparent body and root: the
          // lowest painted element at the screen's centre that covers most of the screen.
          function wrapper() {
            if (!document.elementsFromPoint) { return null; }
            var stack = document.elementsFromPoint(innerWidth / 2, innerHeight / 2);
            for (var i = stack.length - 1; i >= 0; i--) {
              var e = stack[i];
              if (e === root || e === document.body) { continue; }
              var box = e.getBoundingClientRect();
              if (box.width < innerWidth * 0.75 || box.height < innerHeight * 0.75) { continue; }
              var bg = ground(e);
              if (bg !== null) { return bg; }
            }
            return null;
          }
          function ownDark() {
            var bg = document.body ? ground(document.body) : null;
            if (bg === null) {
              // The inversion's `!important` white covers the root's own background.
              if (fallback && root.getAttribute(attr) === 'on') { root.removeAttribute(attr); }
              bg = ground(root);
            }
            if (bg === null) { bg = wrapper(); }
            return bg !== null && bg < 0.4;
          }
          // Whether the page calls itself dark: its colour scheme, or the word in an attribute of the
          // root or the body (`class="dark"`, `data-theme="dark"`). Read from the markup, so nothing is
          // styled for it. It never decides; it only picks how the page is read first.
          function saysDark() {
            var word = /(^|[\\s_-])dark($|[\\s_-])/i, meta = document.querySelector('meta[name="color-scheme"]');
            if (meta && word.test(meta.content)
              && (!/light/i.test(meta.content) || matchMedia('(prefers-color-scheme: dark)').matches)) { return true; }
            return [root, document.body].some(function(e) {
              return !!e && Array.from(e.attributes).some(function(a) { return word.test(a.value); });
            });
          }
          function shadows(each) {
            var walker = document.createTreeWalker(root, NodeFilter.SHOW_ELEMENT), node;
            while ((node = walker.nextNode())) { if (node.shadowRoot) { each(node.shadowRoot); } }
          }
          function sweep() {
            if (!fallback || root.getAttribute(attr) !== 'on') { return; }
            shadows(function(shadow) {
              if (shadow.querySelector('style[data-wb-dark-shadow]')) { return; }
              var s = document.createElement('style');
              s.setAttribute('data-wb-dark-shadow', '');
              s.textContent = \(jsString(invertShadowCSS));
              shadow.appendChild(s);
            });
          }
          if (!on) {
            root.removeAttribute(attr);
            var old = document.getElementById('__wb-dark');
            if (old) { old.remove(); }
            shadows(function(shadow) {
              var s = shadow.querySelector('style[data-wb-dark-shadow]');
              if (s) { s.remove(); }
            });
            return 'off';
          }
          if (fallback && !document.getElementById('__wb-dark')) {
            var style = document.createElement('style');
            style.id = '__wb-dark';
            style.textContent = \(jsString(invertCSS));
            (document.head || root).appendChild(style);
          }
          function decide() {
            // A parsed page may not be styled yet: one that will turn out dark is then styled once,
            // without the filter, instead of with it and again without.
            if (early && saysDark()) { root.removeAttribute(attr); }
            var mark = ownDark() ? 'own' : 'on';
            if (root.getAttribute(attr) !== mark) { root.setAttribute(attr, mark); }
            sweep();
            return mark;
          }
          if (early && document.readyState === 'loading') {
            root.setAttribute(attr, 'on');
            document.addEventListener('DOMContentLoaded', decide, {once: true});
            if (fallback) {
              window.addEventListener('load', function() {
                sweep();
                [1000, 3000, 6000].forEach(function(t) { setTimeout(sweep, t); });
              }, {once: true});
            }
            return 'on';
          }
          return decide();
        })(\(on), \(fallback), \(atDocumentStart));
        """
    }

    /// `text` as a JavaScript string literal.
    static func jsString(_ text: String) -> String {
        let data = try? JSONSerialization.data(withJSONObject: [text], options: [.withoutEscapingSlashes])
        let array = data.flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
        return String(array.dropFirst().dropLast())
    }
}
