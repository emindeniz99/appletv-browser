import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// Reading exists for sites that are hard to read from the couch. A site's own choice must beat
/// Settings (or a user could never undo a global choice on the one site it breaks), Default must
/// mean Settings, and the record must stay small enough for 200 sites to fit their share.
@Suite struct ReadingResolutionTests {
    private func url(_ string: String) -> URL { URL(string: string)! }

    @Test("Each reading choice of a site beats Settings; the ones it leaves at Default follow Settings")
    func siteBeatsSettings() {
        let settings = ReadingOptions(minimumFontSize: 18, textSize: 125, boldText: true, hideStickyBars: false)
        let site = SitePreferences(site: "news.test", minimumFontSize: 0, hideStickyBars: true)
        let applied = site.reading(settings: settings)
        #expect(applied.minimumFontSize == 0)
        #expect(applied.textSize == 125)
        #expect(applied.boldText)
        #expect(applied.hideStickyBars)
        #expect(SitePreferences(site: "news.test").reading(settings: settings) == settings)
    }

    @Test("A subdomain's own choice wins field by field, and its Default means its site's choice")
    func subdomains() {
        var list = SitePreferenceList()
        list.set(SitePreferences(site: "example.com", textSize: 150, boldText: true))
        list.set(SitePreferences(site: "news.example.com", textSize: 110))
        let page = url("https://news.example.com/a")
        let applied = list.resolved(for: page).reading(settings: .standard)
        #expect(applied.textSize == 110)
        #expect(applied.boldText)
        #expect(list.resolved(for: page, skipping: "news.example.com").textSize == 150)
        #expect(list.resolved(for: url("https://other.test/")).reading(settings: .standard) == .standard)
    }

    @Test("Off chosen for one site is a choice of its own, kept although it equals the default")
    func explicitOffIsKept() {
        var list = SitePreferenceList()
        list.set(SitePreferences(site: "a.test", minimumFontSize: 0, boldText: false))
        #expect(list.entries.count == 1)
        let applied = list.resolved(for: url("https://a.test/")).reading(
            settings: ReadingOptions(minimumFontSize: 24, boldText: true))
        #expect(applied.minimumFontSize == 0)
        #expect(!applied.boldText)
    }

    @Test("A site with every reading choice still fits one record of its share, with one-letter keys")
    func recordSize() throws {
        let record = SitePreferences(
            site: "a-rather-long-subdomain.example-news-site.com", requestAs: .desktop, dark: .on,
            pointer: .smartFocus,
            autoplay: false, popups: .block, javaScript: false, minimumFontSize: 24, textSize: 200, boldText: true,
            hideStickyBars: true)
        let data = try JSONEncoder().encode(record)
        #expect(data.count <= DefaultsBudget.sitePreferences.maxItemBytes)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains("\"f\":24") && text.contains("\"t\":200") && text.contains("\"b\":true"))
        #expect(text.contains("\"h\":true"))
        #expect(try JSONDecoder().decode(SitePreferences.self, from: data) == record)
    }

    @Test("Reset This Site forgets reading choices too, and Website Settings lists them")
    func resetAndIndex() {
        var list = SitePreferenceList()
        list.set(SitePreferences(site: "a.test", textSize: 150, hideStickyBars: true))
        let items = WebsiteSettingsIndex.items(
            preferences: list, zooms: [], blockingOff: [], bannersOff: [], parametersKept: [], siteRules: [])
        #expect(items.first?.kinds == [.textSize, .hideStickyBars])
        list.removeAll(covering: "a.test")
        #expect(list.entries.isEmpty)
    }

    @Test("WebKit's minimum is divided by Text Size, so the script's scaling lands text at the minimum, not past it")
    func engineMinimum() {
        #expect(ReadingOptions(minimumFontSize: 18).engineMinimumFontSize == 18)
        #expect(ReadingOptions(minimumFontSize: 18, textSize: 150).engineMinimumFontSize == 12)
        #expect(ReadingOptions(textSize: 150).engineMinimumFontSize == 0)
        // Below 100%, WebKit draws larger than the minimum, and the script's shrinking lands it there.
        #expect(ReadingOptions(minimumFontSize: 18, textSize: 50).engineMinimumFontSize == 36)
    }

    @Test("Text Size goes from 50% to 800%, with 100% (the page as it is) among the choices")
    func textSizeRange() {
        #expect(ReadingScale.textSizes.first == 50)
        #expect(ReadingScale.textSizes.last == 800)
        #expect(ReadingScale.textSizes.contains(100))
        #expect(!ReadingOptions(textSize: 90).isStandard, "a smaller text size must run the script")
    }

    @Test("Every list is sorted and keeps what older builds offered, so a saved choice still shows")
    func listsKeepOldChoices() {
        #expect(ReadingScale.textSizes == ReadingScale.textSizes.sorted())
        #expect(ReadingScale.minimumFontSizes == ReadingScale.minimumFontSizes.sorted())
        #expect(Set([50, 75, 90, 100, 110, 125, 150, 175, 200]).isSubset(of: ReadingScale.textSizes))
        #expect(Set([0, 14, 16, 18, 20, 24]).isSubset(of: ReadingScale.minimumFontSizes))
        #expect(ReadingScale.minimumFontSizes.first == 0, "Off comes first")
        #expect(ReadingScale.minimumFontSizes.last == 96)
    }

    @Test("A value no list offers maps to the nearest choice, never to nothing")
    func nearest() {
        #expect(ReadingScale.nearest(17, in: ReadingScale.minimumFontSizes) == 16, "a tie goes to the lower")
        #expect(ReadingScale.nearest(1_000, in: ReadingScale.textSizes) == 800)
        #expect(ReadingScale.nearest(0, in: ReadingScale.textSizes) == 50)
        #expect(ReadingScale.nearest(130, in: ReadingScale.textSizes) == 125)
    }

    @Test("The biggest choices make the script scale by their factor, without an engine minimum going wild")
    func extremes() {
        #expect(ReadingScript.source(for: ReadingOptions(textSize: 800)).contains("scale: 8.0"))
        #expect(ReadingOptions(minimumFontSize: 96, textSize: 800).engineMinimumFontSize == 12)
        #expect(ReadingOptions(minimumFontSize: 96, textSize: 50).engineMinimumFontSize == 192)
    }

    @Test("Only options that change something make the page run the script")
    func standard() {
        #expect(ReadingOptions.standard.isStandard)
        #expect(!ReadingOptions(textSize: 110).isStandard)
        #expect(!ReadingOptions(minimumFontSize: 14).isStandard)
        #expect(!ReadingOptions(hideStickyBars: true).isStandard)
        #expect(!ReadingOptions(boldText: true).resizesText)
    }
}

/// The reading script's rules run in WebKit, but they are plain JavaScript; these run them in
/// JavaScriptCore.
@Suite struct ReadingScriptTests {
    private func evaluate(_ script: String, setup: String = "") throws -> JSValue {
        let context = try #require(JSContext())
        context.evaluateScript(setup)
        let value = try #require(context.evaluateScript(script))
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        return value
    }

    private func resized(_ size: Double, _ line: String, min: Int, scale: Double) throws -> [String: Double]? {
        let value = try evaluate("(\(ReadingScript.resized))(\(size), '\(line)', \(min), \(scale))")
        guard !value.isNull else { return nil }
        var result = ["size": value.forProperty("size").toDouble()]
        if let line = value.forProperty("line"), !line.isNull { result["line"] = line.toDouble() }
        return result
    }

    @Test("Minimum Font Size lifts small text to it and leaves larger text alone")
    func minimum() throws {
        #expect(try resized(12, "normal", min: 18, scale: 1)?["size"] == 18)
        #expect(try resized(24, "normal", min: 18, scale: 1) == nil)
        #expect(try resized(18, "normal", min: 18, scale: 1) == nil)
    }

    @Test("Text Size scales every size, and the minimum still holds after scaling")
    func scale() throws {
        #expect(try resized(20, "normal", min: 0, scale: 1.5)?["size"] == 30)
        #expect(try resized(10, "normal", min: 18, scale: 1.5)?["size"] == 18)
        #expect(try resized(14, "normal", min: 0, scale: 1)?["size"] == nil)
    }

    @Test("Below 100% text shrinks, line heights with it, and the minimum still holds")
    func shrink() throws {
        #expect(try resized(32, "normal", min: 0, scale: 0.5)?["size"] == 16)
        let result = try #require(try resized(40, "60px", min: 0, scale: 0.75))
        #expect(result["size"] == 30)
        #expect(result["line"] == 45)
        #expect(try resized(24, "normal", min: 18, scale: 0.5)?["size"] == 18)
    }

    @Test("A line height the page set in pixels grows with the text, so lines do not overlap")
    func lineHeight() throws {
        let result = try #require(try resized(12, "18px", min: 0, scale: 2))
        #expect(result["size"] == 24)
        #expect(result["line"] == 36)
    }

    @Test("Text of size 0 (a common way to hide text) stays hidden")
    func zeroSize() throws {
        #expect(try resized(0, "normal", min: 18, scale: 2) == nil)
    }

    private func stronger(_ text: [Double], _ bg: [Double]) throws -> [Int]? {
        let value = try evaluate("(\(ReadingScript.strongerColor))(\(text), \(bg))")
        return value.isNull ? nil : (value.toArray() as? [NSNumber])?.map(\.intValue)
    }

    /// WCAG's contrast ratio, computed here independently of the script.
    private func ratio(_ a: [Int], _ b: [Int]) -> Double {
        func lum(_ c: [Int]) -> Double {
            let v = c.map { x -> Double in
                let x = Double(x) / 255
                return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2]
        }
        let x = lum(a)
        let y = lum(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    @Test("Light grey text on white is darkened to 4.5:1, not all the way to black")
    func lightGrey() throws {
        let color = try #require(try stronger([170, 170, 170, 1], [255, 255, 255]))
        #expect(ratio(color, [255, 255, 255]) >= 4.5)
        #expect(color[0] > 60)
    }

    @Test("Dim grey text on a dark background is lightened instead")
    func darkBackground() throws {
        let color = try #require(try stronger([80, 80, 80, 1], [20, 20, 20]))
        #expect(color[0] > 80)
        #expect(ratio(color, [20, 20, 20]) >= 4.5)
    }

    @Test("Text that already reads well keeps its colour; translucent text counts as blended")
    func enoughContrast() throws {
        #expect(try stronger([17, 17, 17, 1], [255, 255, 255]) == nil)
        #expect(try stronger([0, 0, 0, 0.3], [255, 255, 255]) != nil)
    }

    private func edge(_ rect: String) throws -> String {
        try evaluate("(\(ReadingScript.barEdge))(\(rect), 1920, 1080)").toString()
    }

    @Test("A full-width bar at the top or bottom is a bar; dialogs, side panels and buttons are not")
    func edges() throws {
        #expect(try edge("{top: 0, bottom: 80, width: 1920, height: 80}") == "top")
        #expect(try edge("{top: 1020, bottom: 1080, width: 1920, height: 60}") == "bottom")
        // A sticky sub-navigation stuck a little below the top.
        #expect(try edge("{top: 80, bottom: 130, width: 1700, height: 50}") == "top")
        // A centred modal, a side menu, a floating button.
        #expect(try edge("{top: 300, bottom: 700, width: 1200, height: 400}") == "")
        #expect(try edge("{top: 0, bottom: 1080, width: 400, height: 1080}") == "")
        #expect(try edge("{top: 980, bottom: 1060, width: 80, height: 80}") == "")
        // A bar scrolled out of view.
        #expect(try edge("{top: -200, bottom: -120, width: 1920, height: 80}") == "")
    }

    private let elements = """
        var document = {activeElement: null, body: {}, fullscreenElement: null};
        function el(props, inside) {
          inside = inside || [];
          var e = {id: '', className: '', tagName: 'DIV', textContent: '', ownerDocument: document, attrs: {}};
          for (var k in props) { e[k] = props[k]; }
          e.getAttribute = function(n) { return this.attrs[n] === undefined ? null : this.attrs[n]; };
          e.querySelector = function(sel) {
            var tags = sel.toLowerCase();
            return inside.filter(function(c) {
              return tags.indexOf(c.tagName.toLowerCase()) >= 0 || (c.attrs.role && tags.indexOf(c.attrs.role) >= 0);
            })[0] || null;
          };
          e.querySelectorAll = function(sel) { return inside.filter(function(c) { return c.tagName === 'IFRAME'; }); };
          e.contains = function(o) { return o === this || inside.indexOf(o) >= 0; };
          return e;
        }
        """

    private func keeps(_ element: String, before: String = "") throws -> Bool {
        try evaluate("\(before) (\(ReadingScript.mustKeep))(\(element))", setup: elements).toBool()
    }

    @Test("A plain site header is not kept: it is what Hide Sticky Bars is for")
    func plainHeader() throws {
        #expect(try !keeps("el({tagName: 'HEADER', className: 'site-header', textContent: 'News Sport Weather'})"))
        // An advert's frame in a sticky footer goes too.
        #expect(try !keeps("el({}, [el({tagName: 'IFRAME', src: 'https://ads.example/slot'})])"))
    }

    @Test("Dialogs and bars with a dialog inside stay, so a question the page asks can be answered")
    func dialogs() throws {
        #expect(try keeps("el({attrs: {role: 'dialog'}})"))
        #expect(try keeps("el({attrs: {'aria-modal': 'true'}})"))
        #expect(try keeps("el({tagName: 'DIALOG'})"))
        #expect(try keeps("el({}, [el({attrs: {role: 'alertdialog'}})])"))
    }

    @Test("Consent banners stay, in English and Turkish, by their name or their text")
    func consent() throws {
        #expect(try keeps("el({id: 'onetrust-banner-sdk'})"))
        #expect(try keeps("el({className: 'cookie-bar'})"))
        #expect(try keeps("el({textContent: 'Sitemizde çerezler kullanılmaktadır. Kabul et'})"))
        #expect(try keeps("el({textContent: 'KVKK aydınlatma metni'})"))
        #expect(try keeps("el({textContent: 'We value your privacy. Agree'})"))
    }

    @Test(
        "A consent banner in another language stays, by its words for cookies or privacy, inflected too",
        arguments: [
            "Wir verwenden Cookies. Datenschutzerklärung", "Datenschutz-Einstellungen", "Politique de confidentialité",
            "Política de privacidad", "Informativa sulla privacy", "Política de Privacidade", "Privacyverklaring",
            "Мы используем файлы cookie", "Политика конфиденциальности", "プライバシーポリシー", "쿠키 설정", "개인정보처리방침",
            "隐私政策", "Gizlilik politikası",
        ])
    func consentInOtherLanguages(text: String) throws {
        #expect(try keeps("el({textContent: \(JavaScript.stringLiteral(text))})"))
    }

    @Test(
        "A site's own bar in those languages is not kept for nothing: it is what Hide Sticky Bars is for",
        arguments: [
            "Startseite Nachrichten Sport", "Accueil Actualités Sport", "Inicio Noticias Deportes",
            "Главная Новости Спорт",
            "ホーム ニュース スポーツ", "홈 뉴스 스포츠", "首页 新闻 体育",
        ])
    func plainBarsInOtherLanguages(text: String) throws {
        #expect(try !keeps("el({tagName: 'HEADER', textContent: \(JavaScript.stringLiteral(text))})"))
    }

    @Test("A video player, a player's frame, a field being typed in and the browser's own elements stay")
    func players() throws {
        #expect(try keeps("el({}, [el({tagName: 'VIDEO'})])"))
        #expect(try keeps("el({}, [el({tagName: 'IFRAME', src: 'https://www.youtube.com/embed/x'})])"))
        #expect(try keeps("el({id: '__wb-picker'})"))
        #expect(
            try keeps(
                "bar",
                before: "var field = el({tagName: 'INPUT'}); var bar = el({}, [field]); document.activeElement = field;"
            ))
    }

    private let page = """
        var listeners = {};
        var window = this;
        function addEventListener(type, f) { listeners[type] = f; }
        var document = {readyState: 'loading', documentElement: null, head: null,
          addEventListener: function(type, f) { listeners['doc-' + type] = f; },
          querySelectorAll: function() { return []; }, getElementById: function() { return null; }};
        function MutationObserver(f) { this.observe = function() {}; this.disconnect = function() {}; }
        """

    @Test("The generated script runs: it waits for the document when it starts with the page")
    func generatedScriptRuns() throws {
        let options = ReadingOptions(minimumFontSize: 18, textSize: 150, boldText: true, hideStickyBars: true)
        let result = try evaluate(ReadingScript.source(for: options), setup: page)
        #expect(result.toString() == "waiting")
        #expect(
            try evaluate(
                "typeof listeners['doc-DOMContentLoaded'] + ' ' + typeof listeners.scroll",
                setup: page + ReadingScript.source(for: options)
            ).toString() == "function function")
    }

    @Test("Standard options leave a page that never had the script untouched")
    func standardIsInert() throws {
        let result = try evaluate(ReadingScript.source(for: .standard) + " typeof window.__wbReading", setup: page)
        #expect(result.toString() == "undefined")
    }

    @Test("The script carries the options as numbers and booleans")
    func options() {
        let source = ReadingScript.source(for: ReadingOptions(minimumFontSize: 20, textSize: 125, hideStickyBars: true))
        #expect(source.hasSuffix("({min: 20, scale: 1.25, bold: false, bars: true});"))
    }
}
