import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// Reader (docs/engine.md, Reader): when the page menu offers it, when it opens by itself, how it
/// looks and how it reads aloud. The owner reads articles from the couch, three metres from the
/// screen, so the looks must hold their contrast and a Turkish article must never be read with an
/// English voice.
@Suite struct ReaderTests {
    // MARK: Offer

    @Test("Show Reader only where Readability found an article; Hide Reader while it shows; dimmed otherwise")
    func row() {
        #expect(ReaderOffer.row(isActive: false, isReaderable: true) == .show)
        #expect(ReaderOffer.row(isActive: false, isReaderable: false) == .unavailable)
        // A page whose article is drawn by the reader is readerable by definition; Hide must stay pressable.
        #expect(ReaderOffer.row(isActive: true, isReaderable: false) == .hide)
    }

    @Test("Reader opens by itself only on a site that asks, on an article, and never after the viewer left it")
    func automatic() {
        #expect(
            ReaderOffer.opensAutomatically(siteAsks: true, isReaderable: true, isActive: false, closedOnThisPage: false)
        )
        #expect(
            !ReaderOffer.opensAutomatically(
                siteAsks: false, isReaderable: true, isActive: false, closedOnThisPage: false))
        #expect(
            !ReaderOffer.opensAutomatically(
                siteAsks: true, isReaderable: false, isActive: false, closedOnThisPage: false))
        #expect(
            !ReaderOffer.opensAutomatically(siteAsks: true, isReaderable: true, isActive: true, closedOnThisPage: false)
        )
        // Hide Reader is the viewer's choice for this page: the next check must not put Reader back.
        #expect(
            !ReaderOffer.opensAutomatically(siteAsks: true, isReaderable: true, isActive: false, closedOnThisPage: true)
        )
    }

    // MARK: Use Reader Automatically, per site

    @Test("Use Reader Automatically is off for every site until one asks, and Default stores nothing")
    func perSiteDefault() {
        #expect(!SitePreferences(site: "news.example").usesReaderAutomatically)
        var list = SitePreferenceList()
        list.set(SitePreferences(site: "news.example", reader: nil))
        #expect(list.entries.isEmpty, "Default is no record at all")
        list.set(SitePreferences(site: "news.example", reader: true))
        #expect(list.resolved(for: URL(string: "https://news.example/a")).usesReaderAutomatically)
        #expect(!list.resolved(for: URL(string: "https://other.example/a")).usesReaderAutomatically)
    }

    @Test("A subdomain follows its site's Use Reader Automatically, and its own Off wins over the site's On")
    func perSiteInheritance() {
        var list = SitePreferenceList()
        list.set(SitePreferences(site: "example.com", reader: true))
        #expect(list.resolved(for: URL(string: "https://blog.example.com/post")).usesReaderAutomatically)
        list.set(SitePreferences(site: "shop.example.com", reader: false))
        #expect(!list.resolved(for: URL(string: "https://shop.example.com/")).usesReaderAutomatically)
        #expect(list.resolved(for: URL(string: "https://blog.example.com/post")).usesReaderAutomatically)
    }

    @Test("The choice is stored under its own short key and read back; Website Settings lists it")
    func perSiteStored() throws {
        let record = SitePreferences(site: "news.example", reader: true)
        let data = try JSONEncoder().encode(record)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["rd"] as? Bool == true)
        #expect(try JSONDecoder().decode(SitePreferences.self, from: data) == record)
        let items = WebsiteSettingsIndex.items(
            preferences: SitePreferenceList(entries: [record]), zooms: [], blockingOff: [], bannersOff: [],
            parametersKept: [], siteRules: [])
        #expect(items.first?.kinds == [.reader])
        #expect(WebsiteSettingsIndex.Kind.reader.value(in: record) == "on")
    }

    // MARK: Looks

    @Test("Automatic is Dark where Dark Pages would darken the page or the TV is in Dark, else Light")
    func automaticTheme() {
        #expect(ReaderTheme.automatic.resolved(pageIsDark: false, appearance: .light) == .light)
        #expect(ReaderTheme.automatic.resolved(pageIsDark: true, appearance: .light) == .dark)
        #expect(ReaderTheme.automatic.resolved(pageIsDark: false, appearance: .dark) == .dark)
        // A look the viewer chose wins over both.
        #expect(ReaderTheme.sepia.resolved(pageIsDark: true, appearance: .dark) == .sepia)
        #expect(ReaderTheme.light.resolved(pageIsDark: true, appearance: .dark) == .light)
        #expect(ReaderAppearance.standard.theme == .automatic)
    }

    /// Long text from three metres: the body text at least 7:1 (WCAG AAA), the byline, captions and
    /// links at least 4.5:1, and the paragraph Read Aloud marks still at 4.5:1 under every accent.
    @Test("Every look holds its text's contrast, the marked paragraph's included")
    func contrast() {
        for theme in ReaderTheme.allCases where theme != .automatic {
            let p = theme.palette
            #expect(DesignColor.contrast(p.text, p.background) >= 7, "\(theme) text")
            #expect(DesignColor.contrast(p.secondary, p.background) >= 4.5, "\(theme) secondary")
            #expect(DesignColor.contrast(p.link, p.background) >= 4.5, "\(theme) links")
            for accent in AccentTheme.allCases {
                let tint = accent.color(in: theme.isDark ? .dark : .light)
                let wash = DesignColor(
                    red: tint.red, green: tint.green, blue: tint.blue, alpha: ReaderPalette.markAlpha)
                let marked = wash.composited(over: p.background)
                #expect(DesignColor.contrast(p.text, marked) >= 4.5, "\(theme) marked under \(accent)")
            }
        }
    }

    @Test("Text size steps through its levels and stops at both ends")
    func textSizes() {
        #expect(ReaderTextSize.step(from: 100, direction: 1) == 115)
        #expect(ReaderTextSize.step(from: 100, direction: -1) == 90)
        #expect(ReaderTextSize.step(from: 200, direction: 1) == nil)
        #expect(ReaderTextSize.step(from: 70, direction: -1) == nil)
        // A value a backup or another build stored becomes the nearest level.
        #expect(ReaderTextSize.nearest(118) == 115)
        #expect(ReaderAppearance(textSize: 999).textSize == 200)
    }

    @Test("Reader's sizes are the app's text styles in points, never under Caption 2")
    func styleSizes() {
        let palette = ReaderTheme.light.palette
        let accent = AccentTheme.ocean.color(in: .light)
        let atStandard = ReaderStyle.css(palette: palette, accent: accent, textSize: 100, largerText: 1)
        // The article's text is Headline's 38 points.
        #expect(atStandard.contains("400 calc(38.00 * var(--wb-pt, 1px))/1.5"))
        // Captions at 70% would be 17.5 points: they stay at Caption 2's 23.
        let small = ReaderStyle.css(palette: palette, accent: accent, textSize: 70, largerText: 1)
        #expect(small.contains("figcaption, .caption { font-size: calc(23.00 * var(--wb-pt, 1px))"))
        // The system's Larger Text reaches it too.
        let larger = ReaderStyle.css(palette: palette, accent: accent, textSize: 100, largerText: 1.5)
        #expect(larger.contains("400 calc(57.00 * var(--wb-pt, 1px))/1.5"))
    }

    /// Serif is for long reading (C49): the article, its title and its headings change face, code
    /// stays monospaced, and the app's own face stays the default, so nothing changes until chosen.
    @Test("Serif sets the whole article in a serif stack; System is the default and the app's face")
    func typeface() {
        let palette = ReaderTheme.light.palette
        let accent = AccentTheme.ocean.color(in: .light)
        let standard = ReaderStyle.css(palette: palette, accent: accent, textSize: 100, largerText: 1)
        #expect(
            standard == ReaderStyle.css(palette: palette, accent: accent, textSize: 100, largerText: 1, font: .system))
        #expect(standard.contains("/1.5 -apple-system, system-ui, sans-serif;"))
        let serif = ReaderStyle.css(palette: palette, accent: accent, textSize: 100, largerText: 1, font: .serif)
        // On `main`, which the title and headings inherit from: none of them sets a family of its own.
        #expect(
            serif.contains("main { ") && serif.contains("/1.5 ui-serif, 'New York', Georgia, 'Times New Roman', serif;")
        )
        #expect(serif.components(separatedBy: "font-family").count == 2, "only code sets a family of its own")
        #expect(serif.contains("pre, code { font-family: ui-monospace"))
        // The stack ends in a generic family, so a WebKit with none of the named faces still draws serifs.
        #expect(ReaderFont.serif.cssFamily.hasSuffix(", serif"))
        #expect(ReaderAppearance().font == .system)
    }

    /// A point is measured on the page: Wikipedia lays out at 1,120 CSS pixels and is drawn over the
    /// screen's 1,920 points, and a site at 175% reflows to 1,097 pixels. Reader trusted the site's
    /// zoom alone until 2026-11-15, and drew Wikipedia's article 1.7 times too large.
    @Test("One point is the page's width over the screen's, through the root's zoom")
    func pointMeasure() throws {
        func measure(innerWidth: Double, rootZoom: String) throws -> String? {
            let context = try #require(JSContext())
            context.evaluateScript(
                """
                var window = {innerWidth: \(innerWidth)}; var document = {documentElement: {}};
                function getComputedStyle() { return {zoom: '\(rootZoom)'}; }
                """)
            context.evaluateScript("var measured = " + ReaderScript.pointScript(viewWidth: 1920) + ";")
            return context.objectForKeyedSubscript("measured")?.toString()
        }
        #expect(try measure(innerWidth: 1920, rootZoom: "1") == "1.0000px")
        #expect(try measure(innerWidth: 1120, rootZoom: "1") == "0.5833px", "Wikipedia's 1,120-pixel viewport")
        #expect(try measure(innerWidth: 1097.142857, rootZoom: "1") == "0.5714px", "a site at 175%")
        #expect(try measure(innerWidth: 1920, rootZoom: "1.75") == "0.5714px", "175% as the root's CSS zoom")
        #expect(try measure(innerWidth: 0, rootZoom: "normal") == "1.0000px", "a page that measures nothing")
    }

    // MARK: Scripts

    /// The scripts are built from strings, and a quote or a backslash in the wrong place would break
    /// Reader on every page while every test of the parts passed: each must at least compile.
    @Test("Every reader script compiles, with a style sheet full of quotes and line separators")
    func scriptsCompile() throws {
        let context = try #require(JSContext())
        let tricky = "a { content: \"it's\" } /* \\ \u{2028} \u{2029} </style> */"
        let library = "function Readability(){} function isProbablyReaderable(){ return true; }"
        let scripts = [
            ReaderScript.readerable(library: library),
            ReaderScript.show(library: library, css: tricky, pageCSS: tricky, viewWidth: 1920),
            ReaderScript.showFeed(
                FeedPage.Article(title: tricky, siteName: tricky, content: tricky, lang: nil), css: tricky,
                pageCSS: tricky, viewWidth: 1920),
            ReaderScript.restyle(css: tricky, pageCSS: tricky, viewWidth: 1920),
            ReaderScript.hide,
            ReaderScript.paragraphs,
            ReaderScript.mark(3),
        ]
        let compile = try #require(context.objectForKeyedSubscript("Function"))
        for script in scripts {
            context.exception = nil
            _ = compile.construct(withArguments: [script])
            #expect(context.exception == nil, "\(context.exception?.toString() ?? "") in \(script.prefix(80))")
        }
    }

    // MARK: Read Aloud

    @Test("The article is read in the language the page declares, unless the detector is sure of another")
    func language() {
        #expect(ReadAloudVoice.language(declared: "tr", detected: "tr", confidence: 0.99, fallback: "en") == "tr")
        #expect(ReadAloudVoice.language(declared: "en-GB", detected: "en", confidence: 0.99, fallback: "tr") == "en-GB")
        // A Turkish article in a template that kept lang="en".
        #expect(ReadAloudVoice.language(declared: "en", detected: "tr", confidence: 0.95, fallback: "en") == "tr")
        #expect(ReadAloudVoice.language(declared: "en", detected: "tr", confidence: 0.6, fallback: "en") == "en")
        #expect(ReadAloudVoice.language(declared: nil, detected: "tr", confidence: 0.3, fallback: "en") == "tr")
        #expect(ReadAloudVoice.language(declared: "", detected: nil, confidence: 0, fallback: "en_US") == "en-US")
    }

    @Test("A voice of the article's language, the better one first, then its region; none of another language")
    func voice() {
        let voices = [
            ReadAloudVoice.Voice(identifier: "en-us-compact", language: "en-US", quality: 1),
            ReadAloudVoice.Voice(identifier: "en-us-enhanced", language: "en-US", quality: 2),
            ReadAloudVoice.Voice(identifier: "en-gb", language: "en-GB", quality: 1),
            ReadAloudVoice.Voice(identifier: "tr", language: "tr-TR", quality: 1),
        ]
        #expect(ReadAloudVoice.choose(for: "tr", from: voices)?.identifier == "tr")
        #expect(ReadAloudVoice.choose(for: "tr-TR", from: voices)?.identifier == "tr")
        #expect(ReadAloudVoice.choose(for: "en-US", from: voices)?.identifier == "en-us-enhanced")
        // The owner found the default voices poor: a British page gets the enhanced American voice
        // over a compact British one, since quality is what is heard first.
        #expect(ReadAloudVoice.choose(for: "en-GB", from: voices)?.identifier == "en-us-enhanced")
        let compact = voices.filter { $0.quality == 1 }
        #expect(ReadAloudVoice.choose(for: "en-GB", from: compact)?.identifier == "en-gb")
        // English with no region: the viewer's own region first, among equals.
        #expect(ReadAloudVoice.choose(for: "en", from: compact, preferredRegion: "GB")?.identifier == "en-gb")
        // A German article on a TV with no German voice: nothing, rather than English sounds over German words.
        #expect(ReadAloudVoice.choose(for: "de", from: voices) == nil)
        #expect(ReadAloudVoice.choose(for: "tr", from: voices.filter { $0.language != "tr-TR" }) == nil)
    }

    @Test("Play/Pause pauses and resumes the reading; twice in half a second raises the toolbar instead")
    func playPause() {
        var press = ReadAloudPress()
        #expect(press.press(at: 10) == .toggle)
        #expect(press.press(at: 10.3) == .undoAndToolbar)
        // The pair is spent: the next press is a press of its own.
        #expect(press.press(at: 10.5) == .toggle)
        #expect(press.press(at: 11.2) == .toggle, "0.7 s apart is two presses, not a double")
        #expect(ReadAloudPress.window == MediaDoublePress.window, "the same double press as over page media")
    }

    // MARK: The page menu in Reader

    @Test("In Reader, Read Aloud joins under Reader and Theme takes Dark's place; every other row keeps its order")
    func menuRows() {
        let page = PageMenu.rows(inReader: false)
        let reader = PageMenu.rows(inReader: true)
        #expect(page.count == 12)
        #expect(!page.contains(.readAloud) && !page.contains(.readerTheme))
        #expect(Array(reader.prefix(4)) == [.zoom, .reader, .readAloud, .readerTheme])
        #expect(page.filter { $0 != .dark } == reader.filter { $0 != .readAloud && $0 != .readerTheme })
        #expect(PageMenu.dimmedInReader.isSubset(of: Set(reader)))
        #expect(PageMenu.row(of: .readerTheme(.grey)) == .readerTheme)
        // Theme's choices: the looks, then the typefaces.
        #expect(
            PageMenuRow.readerTheme.actions()
                == ReaderTheme.allCases.map(BrowserAction.readerTheme)
                + ReaderFont.allCases.map(BrowserAction.readerFont))
    }
}
