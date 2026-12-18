//
//  Reader.swift
//  BrowserCore
//
//  Reader (DESIGN.md, The page menu; docs/engine.md, Reader): the page's article as a clean page,
//  found by Mozilla's Readability (Browser/Resources/Readability, Apache-2.0), drawn in the same web
//  view over the page. The page stays underneath, hidden, where it was: Hide Reader and Back put it
//  back at the same place without a reload, and nothing goes into the tab's history. Per tab, never
//  stored: a private tab keeps nothing of it.
//
//  Here: when the menu offers it, when it opens by itself (Website Settings' Use Reader
//  Automatically), its looks and text sizes, its style sheet, and the scripts that show and hide it.
//  The scripts run in WebKit's default client world, as the app's other page scripts do, so the page
//  cannot see the reader's state or forge its answers; the library itself is the app's to pass in.
//  The article goes into a closed shadow root that only the client world holds, on a built-in
//  element the page cannot define, so the page shares the DOM with it and still cannot read its
//  style sheet or change what it shows and what Read Aloud reads
//  (docs/bugs/2026-11-16-reader-open-shadow-root.md).
//

import Foundation

// MARK: Looks

/// Reader's look: Automatic, then Light, Sepia, Grey and Dark, as Safari's Reader has them.
public enum ReaderTheme: String, CaseIterable, Codable, Sendable {
    case automatic, light, sepia, grey, dark

    /// What Automatic gives, as Dark Pages decides a page's look: Dark when the page would be
    /// darkened (Dark Pages On, or Automatic while the app is drawn Dark) or the app is drawn Dark,
    /// else Light. The other choices are themselves.
    public func resolved(pageIsDark: Bool, appearance: DesignAppearance) -> ReaderTheme {
        guard self == .automatic else { return self }
        return pageIsDark || appearance == .dark ? .dark : .light
    }

    /// Whether the look is a dark one: the accent then takes its Dark value, as it does on the
    /// app's Dark backdrops.
    public var isDark: Bool { self == .grey || self == .dark }

    /// The look's colours. Automatic has none of its own: resolve it first.
    public var palette: ReaderPalette {
        switch self {
        case .automatic, .light:
            ReaderPalette(
                background: DesignColor(hex: 0xFFFFFF), text: DesignColor(hex: 0x1D1D1F),
                secondary: DesignColor(hex: 0x5C5C61), link: DesignColor(hex: 0x0050B8))
        case .sepia:
            ReaderPalette(
                background: DesignColor(hex: 0xF6EEDB), text: DesignColor(hex: 0x3A2A1A),
                secondary: DesignColor(hex: 0x6A5640), link: DesignColor(hex: 0x8A3B00))
        case .grey:
            ReaderPalette(
                background: DesignColor(hex: 0x3A3A3C), text: DesignColor(hex: 0xEEEEF0),
                secondary: DesignColor(hex: 0xC4C4C9), link: DesignColor(hex: 0x9CCBFF))
        case .dark:
            ReaderPalette(
                background: DesignColor(hex: 0x0B0B0D), text: DesignColor(hex: 0xE6E6EB),
                secondary: DesignColor(hex: 0xA3A3AB), link: DesignColor(hex: 0x6CB4FF))
        }
    }
}

/// A look's colours. They are the article page's own, like a web page's, not the app's tokens: the
/// page under the chrome keeps its colours in both appearances (DESIGN.md, Colors). Dark's
/// background is `neutral`'s Dark value, so a Dark Reader sits on the app's own black.
public struct ReaderPalette: Equatable, Sendable {
    public var background: DesignColor
    public var text: DesignColor
    /// The byline, the site's name, captions.
    public var secondary: DesignColor
    public var link: DesignColor

    /// How much of the accent washes the paragraph Read Aloud is reading: DESIGN.md's selected
    /// wash ("the accent at 18%"), the paragraph being the current one.
    public static let markAlpha = 0.18
}

/// Reader's text size, in percent of its standard size: its own, apart from the page's zoom, as in
/// Safari's Reader. The page menu's Zoom row steps it while Reader shows.
public enum ReaderTextSize {
    public static let standard = 100
    public static let levels = [70, 80, 90, 100, 115, 130, 150, 175, 200]

    /// The next level up (`direction` 1) or down (-1) from `size`, or nil past either end.
    public static func step(from size: Int, direction: Int) -> Int? {
        let current = nearest(size)
        guard let index = levels.firstIndex(of: current) else { return nil }
        let next = index + (direction > 0 ? 1 : -1)
        return levels.indices.contains(next) ? levels[next] : nil
    }

    /// The level closest to `size` (a stored value from a build with other levels, a backup).
    public static func nearest(_ size: Int) -> Int {
        levels.min { abs($0 - size) < abs($1 - size) } ?? standard
    }
}

/// Reader's typeface (C49): the app's own, or a serif for long reading, as Safari's Reader offers
/// a choice of faces. Each is a CSS font stack of faces the Apple TV has: `ui-serif` is the
/// system's serif (New York where WebKit has it), and Georgia and Times come after it for a
/// WebKit that does not.
public enum ReaderFont: String, CaseIterable, Codable, Sendable {
    case system, serif

    /// The stack the article is set in.
    public var cssFamily: String {
        switch self {
        case .system: "-apple-system, system-ui, sans-serif"
        case .serif: "ui-serif, 'New York', Georgia, 'Times New Roman', serif"
        }
    }
}

/// What Reader looks like: kept for the profile in Settings' defaults, and for private tabs in
/// memory only (`PrivateSession`).
public struct ReaderAppearance: Equatable, Sendable {
    public var theme: ReaderTheme
    public var textSize: Int
    public var font: ReaderFont

    public init(theme: ReaderTheme = .automatic, textSize: Int = ReaderTextSize.standard, font: ReaderFont = .system) {
        self.theme = theme
        self.textSize = ReaderTextSize.nearest(textSize)
        self.font = font
    }

    public static let standard = ReaderAppearance()
}

// MARK: When Reader is offered

/// The page menu's Reader row and whether Reader opens by itself.
public enum ReaderOffer {
    /// What the row says, and whether it can be pressed.
    public enum Row: Equatable, Sendable {
        /// Readability found no article: Show Reader, dimmed in its place (rows never move).
        case unavailable
        case show
        case hide
    }

    /// Hide Reader while it shows; Show Reader when Readability's `isProbablyReaderable` said yes
    /// for the page on screen; else Show Reader, dimmed.
    public static func row(isActive: Bool, isReaderable: Bool) -> Row {
        if isActive { return .hide }
        return isReaderable ? .show : .unavailable
    }

    /// Whether Reader opens by itself on the page that just loaded: the site asks for it (Use
    /// Reader Automatically), the page has an article, Reader does not show yet, and the viewer has
    /// not left Reader on this page. Safari keeps a page out of Reader once it was left the same way,
    /// so Hide Reader is never undone behind the viewer's back.
    public static func opensAutomatically(
        siteAsks: Bool, isReaderable: Bool, isActive: Bool, closedOnThisPage: Bool
    ) -> Bool {
        siteAsks && isReaderable && !isActive && !closedOnThisPage
    }
}

// MARK: The style sheet

/// The reader page's style sheet, in its shadow root. Sizes are the app's text styles (DESIGN.md,
/// Typography): the article's text in Headline's size, its title in Title 2, headings in Title 3
/// and Headline, the byline in Body and captions in Caption 1, each times the text size and the
/// system's Larger Text, never under Caption 2. The column is 32 ems of its text, about 70 letters, the
/// width a line is read at comfortably, and never wider than the safe area (1760 points).
public enum ReaderStyle {
    /// The column's width in ems of the article's text.
    public static let columnEms = 32.0

    /// The attribute on the reader's element, a `div` under `<html>`: a built-in element, since the
    /// page's own definition of a custom element's name reaches an element the client world makes,
    /// and its `ElementInternals` hand out the element's shadow root, closed or not (measured in the
    /// tvOS 27.2 simulator with `wb-reader`, the name before).
    public static let hostAttribute = "data-wb-reader"

    /// The reader's element, as a selector of the page's root (Dark Pages leaves a root showing it
    /// alone).
    static let host = "div[\(hostAttribute)]"

    /// What every length in `css` is written in, one point: the scripts put the CSS length of a
    /// point on screen in its place as the sheet goes in (`ReaderScript.pointScript`). The sheet
    /// keeps no custom property the page could set on the element or register for the document.
    public static let point = "var(--wb-pt, 1px)"

    /// The style sheet. `textSize` is in percent; `largerText` is the system's text size over its
    /// standard one (1 at the standard size); `accent` is the profile's accent for the look's
    /// appearance; `font` the typeface of the article, its title and headings (code stays
    /// monospaced). Every length is in points (`point`), measured on the page
    /// (`ReaderScript.pointScript`): a page is drawn larger than its CSS pixels by the site's zoom
    /// and by its own viewport (Wikipedia lays out at 1,120 pixels and is drawn over 1,920 points),
    /// and Reader keeps its points through both. `:host` is `!important`, which inside a shadow
    /// root wins over every style of the page, inline `!important` ones too: the page's rules for
    /// `div` (or ones aimed at the reader) do not reach the element.
    public static func css(
        palette: ReaderPalette, accent: DesignColor, textSize: Int, largerText: Double, font: ReaderFont = .system
    ) -> String {
        let scale = Double(ReaderTextSize.nearest(textSize)) / 100 * max(largerText, 0.5)
        func px(_ points: Double) -> String { String(format: "calc(%.2f * \(point))", points) }
        func size(_ style: TextStyleToken) -> String { px(max(style.size * scale, TextStyleToken.smallestSize)) }
        let mark = accent.withAlpha(ReaderPalette.markAlpha)
        let safeWidth = SpacingToken.canvasWidth.value - 2 * SpacingToken.safeSide.value
        return """
            :host { all: initial !important; display: block !important; width: 100% !important; \
            min-height: 100vh !important; background: \(palette.background.css) !important; \
            color: \(palette.text.css) !important; }
            main { box-sizing: border-box; width: min(\(columnEms)em, \(px(safeWidth))); margin: 0 auto; \
            padding: \(px(150)) 0 \(px(220)); font: 400 \(size(.headline))/1.5 \(font.cssFamily); \
            overflow-wrap: break-word; }
            header { margin-bottom: \(px(56)); }
            .site { font-size: \(size(.callout)); font-weight: 500; color: \(palette.secondary.css); }
            h1.title { font-size: \(size(.title2)); line-height: 1.16; font-weight: 700; margin: \(px(12)) 0; }
            .byline { font-size: \(size(.body)); font-weight: 500; color: \(palette.secondary.css); }
            h1, h2, h3, h4, h5, h6 { line-height: 1.2; font-weight: 700; margin: 1.4em 0 0.5em; }
            h2 { font-size: \(size(.title3)); }
            h3, h4, h5, h6 { font-size: \(size(.headline)); }
            p, ul, ol, dl, blockquote, pre, figure, table { margin: 0 0 0.9em; }
            ul, ol { padding-left: 1.4em; }
            li { margin-bottom: 0.3em; }
            a { color: \(palette.link.css); text-decoration: underline; text-underline-offset: 0.15em; }
            img, picture, video, svg { display: block; max-width: 100%; height: auto; margin: 0 auto; \
            border-radius: \(px(RadiusToken.md.value)); }
            img { max-height: 80vh; object-fit: contain; }
            figure { margin-left: 0; margin-right: 0; }
            figcaption, .caption { font-size: \(size(.caption1)); color: \(palette.secondary.css); \
            margin-top: \(px(12)); text-align: center; }
            blockquote { margin-left: 0; padding-left: 0.8em; border-left: \(px(6)) solid \(palette.secondary.css); }
            pre, code { font-family: ui-monospace, Menlo, monospace; font-size: 0.8em; }
            pre { white-space: pre-wrap; }
            table { border-collapse: collapse; font-size: 0.85em; }
            td, th { border: 1px solid \(palette.secondary.css); padding: 0.2em 0.5em; }
            .wb-reading { background: \(mark.css); border-radius: \(px(RadiusToken.sm.value)); \
            box-shadow: 0 0 0 \(px(10)) \(mark.css); }
            .body > article { margin-bottom: \(px(48)); }
            .body > article > header > h2 { margin-bottom: \(px(6)); }
            .body > article > header > time { display: block; font-size: \(size(.caption1)); \
            color: \(palette.secondary.css); margin-bottom: \(px(12)); }
            """
    }

    /// The page's root while Reader shows: the page underneath is out of the way, and the root's
    /// background is the reader's, so no edge of another colour shows past the article. `html` twice
    /// outweighs the page's own rules and Dark Pages' inversion, whatever their order. The reader's
    /// own element is styled from inside its root (`css`).
    public static func pageCSS(palette: ReaderPalette) -> String {
        """
        html:root > body, html:root > :not(head):not(\(host)) { display: none !important; }
        html:root { background: \(palette.background.css) !important; filter: none !important; \
        overflow: auto !important; height: auto !important; display: block !important; }
        """
    }
}

extension DesignColor {
    /// The colour as CSS writes it.
    public var css: String {
        alpha >= 1
            ? String(format: "#%02X%02X%02X", red, green, blue)
            : "rgba(\(red), \(green), \(blue), \(String(format: "%.3f", alpha)))"
    }

    func withAlpha(_ alpha: Double) -> DesignColor {
        DesignColor(red: red, green: green, blue: blue, alpha: alpha)
    }
}

// MARK: The scripts

/// The scripts that find the article, show it, restyle it, hide it, and read it out paragraph by
/// paragraph. Each returns a string, as the app's page scripts do; the state lives on the client
/// world's `window.__wbReader`, out of the page's reach, and so does the article's shadow root:
/// it is closed, so `__wbReader.root` is the only way to it.
public enum ReaderScript {
    /// What `show` answers: `ok` false when Readability found no article.
    public struct Shown: Decodable, Equatable, Sendable {
        public var ok: Bool
        public var title: String?
        public var lang: String?
    }

    /// What `paragraphs` answers: the text of each block Read Aloud reads, in order, and the
    /// article's language as the page declares it (`lang`), if it does.
    public struct Paragraphs: Decodable, Equatable, Sendable {
        public var lang: String?
        public var texts: [String]
    }

    /// One point of the screen, `viewWidth` points wide, in the page's CSS pixels, through the
    /// page's viewport and the root's CSS zoom: a JavaScript expression ("0.5833px") that takes
    /// `ReaderStyle.point`'s place in the style sheet.
    public static func pointScript(viewWidth: Double) -> String {
        """
        (function(){
          var z = parseFloat(getComputedStyle(document.documentElement).zoom) || 1;
          var pt = window.innerWidth / \(viewWidth > 0 ? viewWidth : 1920) / z;
          if (!(pt > 0) || !isFinite(pt)) { pt = 1; }
          return pt.toFixed(4) + 'px';
        })()
        """
    }

    /// `css` with the point measured on the page in `ReaderStyle.point`'s place, as JavaScript.
    static func measured(_ css: String, viewWidth: Double) -> String {
        "\(css).split(\(jsString(ReaderStyle.point))).join(\(pointScript(viewWidth: viewWidth)))"
    }

    /// Readability's `isProbablyReaderable` on the page: "1" or "0". `library` is
    /// `Readability-readerable.js`.
    public static func readerable(library: String) -> String {
        library + "\n" + """
            ;(function(){
              try {
                if (window.__wbReader && window.__wbReader.host && window.__wbReader.host.isConnected) { return '1'; }
                return isProbablyReaderable(document) ? '1' : '0';
              } catch (e) { return '0'; }
            })();
            """
    }

    /// Finds the article in a copy of the document (Readability changes what it reads) and shows it
    /// over the page, which is hidden in place: its scroll position is kept and put back by `hide`.
    /// `library` is `Readability.js`; `css` and `pageCSS` come from `ReaderStyle`. Answers `Shown`
    /// as JSON.
    public static func show(library: String, css: String, pageCSS: String, viewWidth: Double) -> String {
        library + "\n" + """
            ;(function(css, pageCSS, mount){
              var R = window.__wbReader;
              if (R && R.host && R.host.isConnected) { return JSON.stringify({ok: true, title: R.title, lang: R.lang}); }
              var article = null;
              try { article = new Readability(document.cloneNode(true)).parse(); } catch (e) { article = null; }
              if (!article || !article.content) { return JSON.stringify({ok: false}); }
              return mount(article, css, pageCSS);
            })(\(jsString(css)), \(jsString(pageCSS)), \(mount(viewWidth: viewWidth)));
            """
    }

    /// Shows a feed's items (`FeedPage.article`) in Reader, as `show` shows an article: the same
    /// view, look, links and Read Aloud. "ok" false while Reader already shows: the app hides it
    /// first. Answers `Shown` as JSON.
    public static func showFeed(_ article: FeedPage.Article, css: String, pageCSS: String, viewWidth: Double)
        -> String
    {
        let json = (try? JSONEncoder().encode(article)).map { String(decoding: $0, as: UTF8.self) } ?? "null"
        return """
            (function(article, css, pageCSS, mount){
              var R = window.__wbReader;
              if (!article || (R && R.host && R.host.isConnected)) { return JSON.stringify({ok: false}); }
              return mount(article, css, pageCSS);
            })(\(json.replacingOccurrences(of: "\u{2028}", with: "\\u2028").replacingOccurrences(of: "\u{2029}", with: "\\u2029")), \(jsString(css)), \(jsString(pageCSS)), \(mount(viewWidth: viewWidth)));
            """
    }

    /// `function(article, css, pageCSS)`: draws `article` (Readability's shape: `title`,
    /// `content`, and `byline`, `siteName`, `lang`, `dir` when known) over the page. The markup is
    /// cleaned of scripts, frames, forms, styles and event handlers before it goes in, and goes into
    /// a closed shadow root. A page that takes the element away or moves it into its hidden body
    /// gets it back where it was, and so its marking attribute.
    static func mount(viewWidth: Double) -> String {
        """
        (function(article, css, pageCSS){
          var host = document.createElement('div');
          host.setAttribute(\(jsString(ReaderStyle.hostAttribute)), '');
          var root = host.attachShadow({mode: 'closed'});
          var style = document.createElement('style');
          root.appendChild(style);
          var main = document.createElement('main');
          var lang = article.lang || document.documentElement.getAttribute('lang') || '';
          if (lang) { main.setAttribute('lang', lang); }
          if (article.dir) { main.setAttribute('dir', article.dir); }
          var header = document.createElement('header');
          var site = article.siteName || location.hostname.replace(/^www\\./, '');
          if (site) { var s = document.createElement('div'); s.className = 'site'; s.textContent = site; header.appendChild(s); }
          var title = article.title || document.title || '';
          var h = document.createElement('h1'); h.className = 'title'; h.textContent = title; header.appendChild(h);
          if (article.byline) { var b = document.createElement('div'); b.className = 'byline'; b.textContent = article.byline; header.appendChild(b); }
          main.appendChild(header);
          var t = document.createElement('template');
          t.innerHTML = article.content;
          var junk = t.content.querySelectorAll('script,style,link,meta,base,iframe,frame,object,embed,form,input,button,select,textarea,noscript');
          for (var j = 0; j < junk.length; j++) { junk[j].remove(); }
          var all = t.content.querySelectorAll('*');
          for (var i = 0; i < all.length; i++) {
            var el = all[i];
            for (var k = el.attributes.length - 1; k >= 0; k--) {
              var name = el.attributes[k].name.toLowerCase(), value = el.attributes[k].value;
              if (name.indexOf('on') === 0 || name === 'style' || name === 'class' && el.className !== 'page') { el.removeAttribute(el.attributes[k].name); continue; }
              if ((name === 'href' || name === 'src' || name === 'xlink:href' || name === 'action') && /^\\s*javascript:/i.test(value)) { el.removeAttribute(el.attributes[k].name); }
            }
            if (el.tagName === 'IMG' && !el.getAttribute('alt')) { el.setAttribute('alt', ''); }
          }
          var body = document.createElement('div');
          body.className = 'body';
          body.appendChild(t.content);
          main.appendChild(body);
          root.appendChild(main);
          var hide = document.createElement('style');
          hide.textContent = pageCSS;
          var R = window.__wbReader = {host: host, root: root, style: style, hide: hide, title: title, lang: lang,
            scroll: [window.scrollX || 0, window.scrollY || 0], blocks: [], marked: null, observer: null};
          document.documentElement.appendChild(hide);
          document.documentElement.appendChild(host);
          // Measured with the page hidden, as `restyle` measures it.
          style.textContent = \(measured("css", viewWidth: viewWidth));
          window.scrollTo(0, 0);
          // A page that empties or rebuilds the root, moves the reader into its hidden body, or
          // takes the attribute that marks it while Reader shows gets them back.
          R.observer = new MutationObserver(function(){
            if (window.__wbReader !== R) { return; }
            var html = document.documentElement;
            if (R.host.parentNode !== html) { html.appendChild(R.host); }
            if (R.hide.parentNode !== html) { html.appendChild(R.hide); }
            if (!R.host.hasAttribute(\(jsString(ReaderStyle.hostAttribute)))) { R.host.setAttribute(\(jsString(ReaderStyle.hostAttribute)), ''); }
          });
          R.observer.observe(document.documentElement, {childList: true});
          R.observer.observe(host, {attributes: true, attributeFilter: [\(jsString(ReaderStyle.hostAttribute))]});
          return JSON.stringify({ok: true, title: title, lang: lang});
        })
        """
    }

    /// New looks for the reader on screen, without finding the article again: "1", or "0" when
    /// Reader does not show.
    public static func restyle(css: String, pageCSS: String, viewWidth: Double) -> String {
        """
        (function(css, pageCSS){
          var R = window.__wbReader;
          if (!R || !R.host || !R.host.isConnected) { return '0'; }
          R.style.textContent = \(measured("css", viewWidth: viewWidth));
          R.hide.textContent = pageCSS;
          return '1';
        })(\(jsString(css)), \(jsString(pageCSS)));
        """
    }

    /// Takes the reader away and shows the page where it was: "1", or "0" when it was not there.
    public static let hide = """
        (function(){
          var R = window.__wbReader;
          window.__wbReader = null;
          if (!R || !R.host) { return '0'; }
          if (R.observer) { R.observer.disconnect(); }
          R.host.remove();
          R.hide.remove();
          window.scrollTo(R.scroll[0], R.scroll[1]);
          return '1';
        })();
        """

    /// The blocks Read Aloud reads, in order (`Paragraphs` as JSON), or "" when Reader does not
    /// show: the title, then each heading, paragraph, list item, quotation and caption, innermost
    /// first, so a list item holding paragraphs is read as those paragraphs. Code is skipped.
    public static let paragraphs = """
        (function(){
          var R = window.__wbReader;
          if (!R || !R.host || !R.host.isConnected) { return ''; }
          var selector = 'h1,h2,h3,h4,h5,h6,p,li,blockquote,figcaption,dt,dd';
          var found = R.root.querySelectorAll(selector), blocks = [], texts = [];
          for (var i = 0; i < found.length; i++) {
            var el = found[i];
            if (el.querySelector(selector)) { continue; }
            var text = (el.textContent || '').replace(/\\s+/g, ' ').trim();
            if (!text) { continue; }
            blocks.push(el);
            texts.push(text);
          }
          R.blocks = blocks;
          return JSON.stringify({lang: R.lang || null, texts: texts});
        })();
        """

    /// Marks block `index` of the last `paragraphs` as the one being read, and scrolls it into view
    /// when it is not on screen in full; -1 takes the mark away. "1", or "0" when there is no such
    /// block.
    public static func mark(_ index: Int) -> String {
        """
        (function(i){
          var R = window.__wbReader;
          if (!R || !R.host || !R.host.isConnected) { return '0'; }
          if (R.marked) { R.marked.classList.remove('wb-reading'); R.marked = null; }
          var el = R.blocks[i];
          if (!el) { return '0'; }
          el.classList.add('wb-reading');
          R.marked = el;
          var r = el.getBoundingClientRect();
          if (r.top < window.innerHeight * 0.12 || r.bottom > window.innerHeight * 0.88) {
            el.scrollIntoView({block: 'center', behavior: 'smooth'});
          }
          return '1';
        })(\(index));
        """
    }

    /// `text` as a JavaScript string literal.
    static func jsString(_ text: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [text]),
            let array = String(data: data, encoding: .utf8)
        else { return "''" }
        // `["…"]` without its brackets. U+2028 and U+2029 end a line in older JavaScript.
        return String(array.dropFirst().dropLast())
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }
}
