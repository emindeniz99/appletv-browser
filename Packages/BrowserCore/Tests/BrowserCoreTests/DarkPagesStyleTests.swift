//
//  DarkPagesStyleTests.swift
//  BrowserCoreTests
//
//  How Dark Pages darkens a page (`DarkPagesStyle`). Its rules sit in every web view for every
//  page, so each must apply only to a page the browser marked dark; the page's own colours must
//  win over the browser's defaults; Reader keeps its own colours.
//

import Foundation
import JavaScriptCore
import Testing

@testable import BrowserCore

struct DarkPagesStyleTests {
    /// The selectors of each rule in `css` (the text before each `{`), a layer around them left out.
    private func selectors(_ css: String) -> [String] {
        css.replacingOccurrences(of: "@layer {", with: "").components(separatedBy: "}").compactMap { rule in
            let parts = rule.components(separatedBy: "{")
            guard parts.count == 2 else { return nil }
            let selector = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
            return selector.isEmpty ? nil : selector
        }
    }

    @Test func everyRuleAppliesOnlyToAPageMarkedDark() {
        // A rule without the mark would darken every page in every web view, Dark Pages off or not,
        // and pages dark by themselves (marked `own`) too.
        for css in [DarkPagesStyle.colorFilterCSS, DarkPagesStyle.defaultColorsCSS, DarkPagesStyle.invertCSS] {
            let all = selectors(css)
            #expect(!all.isEmpty)
            for selector in all {
                #expect(selector.contains("[data-wb-dark=\"on\"]"), "not gated: \(selector)")
            }
        }
    }

    @Test func readerKeepsItsOwnColours() {
        // Reader draws Dark colours itself when Dark Pages would darken the page; filtered again,
        // they would come out light.
        let rootRules = selectors(DarkPagesStyle.colorFilterCSS + DarkPagesStyle.invertCSS)
        for selector in rootRules {
            #expect(selector.contains(":not(:has(> div[data-wb-reader]))"), "Reader would be darkened: \(selector)")
        }
    }

    @Test func thePagesOwnColoursWinOverTheBrowsersDefaults() {
        // The defaults only stand in for colours the page left to the browser; with any
        // specificity they would beat the page's own `a { color }` or `body { background }`.
        for selector in selectors(DarkPagesStyle.defaultColorsCSS) {
            #expect(selector.hasPrefix(":where("), "has specificity: \(selector)")
        }
        // Outside a layer they would beat a page that keeps its colours in one (`@layer base`),
        // whatever the specificity; `/dark-syntax?case=layer-dark` checks the order in WebKit.
        #expect(DarkPagesStyle.defaultColorsCSS.hasPrefix("@layer {"))
        #expect(selectors(DarkPagesStyle.defaultColorsCSS).count == 2)
        let sheets = DarkPagesStyle.styleSheets
        #expect(sheets.first { $0.source == DarkPagesStyle.defaultColorsCSS }?.level == .author)
    }

    @Test func theFilterIsOutOfThePagesReach() {
        // At the user level its `!important` beats the page's own; as a user style sheet the page
        // cannot read it (PageStyleSheet). Every page gets it; the mark decides.
        let filter = DarkPagesStyle.styleSheets.first { $0.source == DarkPagesStyle.colorFilterCSS }
        #expect(filter?.level == .user)
        #expect(filter?.patterns == ["*://*/*"])
        #expect(DarkPagesStyle.colorFilterCSS.contains("-apple-color-filter: apple-invert-lightness()"))
        #expect(DarkPagesStyle.colorFilterCSS.contains("!important"))
    }

    @Test func theInversionTurnsBackPicturesInInlineStylesAndShadowRoots() {
        // Found 2026-11-16: a picture set by the `background:` shorthand came out as a negative
        // (the old selector matched `background-image` only), and so did pictures inside shadow
        // roots, which the document's rules do not reach.
        #expect(DarkPagesStyle.turnedBack.contains("[style*=\"url(\"]"))
        #expect(DarkPagesStyle.invertShadowCSS.contains(DarkPagesStyle.turnedBack))
        let script = DarkPagesStyle.script(on: true, fallback: true, atDocumentStart: true)
        #expect(script.contains("shadow.appendChild"))
    }

    @Test func theScriptCarriesTheCSSIntact() throws {
        // The CSS travels inside the script as a string literal; quotes in its selectors must not
        // end it early.
        let literal = DarkPagesStyle.jsString(DarkPagesStyle.invertCSS)
        let decoded = try JSONSerialization.jsonObject(with: Data("[\(literal)]".utf8)) as? [String]
        #expect(decoded == [DarkPagesStyle.invertCSS])
        #expect(DarkPagesStyle.script(on: true, fallback: true, atDocumentStart: false).contains(literal))
    }

    @Test func turningOffTakesEverythingAway() {
        let off = DarkPagesStyle.script(on: false, fallback: true, atDocumentStart: false)
        #expect(off.hasSuffix("})(false, true, false);"))
        #expect(off.contains("root.removeAttribute(attr)"))
        #expect(off.contains("getElementById('__wb-dark')"))
    }

    // MARK: Which pages are dark already

    /// A stand-in page for the script: `getComputedStyle` gives each element's `bg` as WebKit
    /// serialises it, the root's with the browser's default under the mark, and the 1×1 canvas
    /// converts a colour the way WebKit's does, through `srgb`, a table of what the real canvas
    /// reads back. `elementsFromPoint` answers `stack`, topmost first. `writes` counts the changes
    /// of the mark, and `passes` how often the page is styled: once by the first read or frame, and
    /// once more by the first read or frame after the filter went on or off, as WebKit does (the
    /// filter is inherited).
    private func page(
        body: String, root: String = "rgba(0, 0, 0, 0)", stack: [String] = [], loading: Bool = false,
        fallback: Bool = false, rootClass: String = "", scheme: String? = nil, prefersDark: Bool = true
    ) throws -> JSContext {
        let context = try #require(JSContext())
        context.evaluateScript(
            """
            var srgb = {
              'rgb(255, 255, 255)': [255, 255, 255, 255], 'rgb(17, 17, 17)': [17, 17, 17, 255],
              'rgb(255, 255, 254)': [255, 255, 254, 255],
              'oklch(0.985 0.002 247.8)': [250, 250, 251, 255], 'lab(98 0 0)': [248, 248, 248, 255],
              'color(display-p3 1 1 1)': [255, 255, 255, 255], 'oklch(0.2 0.01 250)': [22, 25, 30, 255],
              'rgba(0, 0, 0, 0)': [0, 0, 0, 0], 'rgba(255, 255, 255, 0.5)': [255, 255, 255, 128]
            };
            var attrs = {}, writes = 0, passes = 0, styled = null, listeners = {}, fallback = \(fallback);
            function filtered() { return attrs['\(DarkPagesStyle.attribute)'] === 'on'; }
            function style() { if (styled !== filtered()) { styled = filtered(); passes++; } }
            function element(bg, w, h) {
              return {bg: bg, getBoundingClientRect: function() { return {width: w, height: h}; }};
            }
            var root = element(\(DarkPagesStyle.jsString(root)), 1920, 1080);
            root.getAttribute = function(n) { return n in attrs ? attrs[n] : null; };
            root.setAttribute = function(n, v) { attrs[n] = v; writes++; };
            root.removeAttribute = function(n) { delete attrs[n]; writes++; };
            root.appendChild = function() {};
            root.attributes = [{value: \(DarkPagesStyle.jsString(rootClass))}];
            var scheme = \(scheme.map { "{content: \(DarkPagesStyle.jsString($0))}" } ?? "null");
            function matchMedia() { return {matches: \(prefersDark)}; }
            var body = element(\(DarkPagesStyle.jsString(body)), 1920, 1080);
            body.attributes = [];
            var stack = \(try String(data: JSONSerialization.data(withJSONObject: stack), encoding: .utf8)!)
              .map(function(s) { var p = s.split('|'); return element(p[0], +p[1], +p[2]); }).concat([body, root]);
            var innerWidth = 1920, innerHeight = 1080, NodeFilter = {SHOW_ELEMENT: 1};
            var window = {addEventListener: function() {}};
            var document = {
              documentElement: root, body: body, readyState: '\(loading ? "loading" : "complete")',
              addEventListener: function(name, run) { listeners[name] = run; },
              getElementById: function() { return null; },
              querySelector: function() { return scheme; },
              elementsFromPoint: function() { return stack; },
              createTreeWalker: function() { return {nextNode: function() { return null; }}; },
              createElement: function(tag) {
                var fill = [0, 0, 0, 0], ctx = {
                  clearRect: function() { fill = [0, 0, 0, 0]; },
                  fillRect: function() { fill = srgb[this.fillStyle] || [0, 0, 0, 0]; },
                  getImageData: function() { return {data: fill}; }
                };
                return {getContext: function() { return ctx; }};
              }
            };
            function getComputedStyle(e) {
              style();
              if (e === root && filtered()) {
                // The fallback's white is `!important`; the filter's default loses to the page's own.
                if (fallback) { return {backgroundColor: 'rgb(255, 255, 255)'}; }
                if (e.bg === 'rgba(0, 0, 0, 0)') {
                  return {backgroundColor: '\(DarkPagesStyle.defaultBackgroundComputed)'};
                }
              }
              return {backgroundColor: e.bg};
            }
            """)
        return context
    }

    /// What the script decides for a page that was not marked yet (Dark Pages turned on for it).
    private func decision(
        body: String, root: String = "rgba(0, 0, 0, 0)", stack: [String] = [], fallback: Bool = false
    ) throws -> String? {
        try page(body: body, root: root, stack: stack, fallback: fallback)
            .evaluateScript(DarkPagesStyle.script(on: true, fallback: fallback, atDocumentStart: false))?.toString()
    }

    /// A whole load as the app runs it: the script at document start, `DOMContentLoaded`, the first
    /// frame, the script again when the load finishes (`BrowserTab.applyDarkPages`), and a frame.
    /// `writes` counts the changes of the mark after document start.
    private func load(
        body: String, root: String = "rgba(0, 0, 0, 0)", stack: [String] = [], fallback: Bool = false,
        rootClass: String = "", scheme: String? = nil, prefersDark: Bool = true
    ) throws -> (mark: String?, writes: Int32, passes: Int32) {
        let context = try page(
            body: body, root: root, stack: stack, loading: true, fallback: fallback, rootClass: rootClass,
            scheme: scheme, prefersDark: prefersDark)
        context.evaluateScript(DarkPagesStyle.script(on: true, fallback: fallback, atDocumentStart: true))
        #expect(context.evaluateScript("root.getAttribute('data-wb-dark')")?.toString() == "on")
        context.evaluateScript("writes = 0; listeners.DOMContentLoaded(); document.readyState = 'complete'; style()")
        context.evaluateScript(DarkPagesStyle.script(on: true, fallback: fallback, atDocumentStart: false))
        context.evaluateScript("style()")
        #expect(context.exception == nil)
        return (
            context.evaluateScript("root.getAttribute('data-wb-dark')")?.toString(),
            try #require(context.evaluateScript("writes")).toInt32(),
            try #require(context.evaluateScript("passes")).toInt32()
        )
    }

    /// docs/bugs/2026-12-23-dark-pages-longest-frame-on-a-heavy-page.md: the test took the mark off to
    /// read the page's colours and put it back, once when the page was parsed and once more when it
    /// had loaded. The filter is inherited, so each change styled every element again, and a page of
    /// 5,000 rows was styled four times.
    @Test(
        "A light page is styled once: judging it never takes the filter off",
        arguments: [
            ("rgb(255, 255, 255)", "rgba(0, 0, 0, 0)"), ("rgba(0, 0, 0, 0)", "rgb(255, 255, 255)"),
            ("rgba(0, 0, 0, 0)", "rgba(0, 0, 0, 0)"),
        ])
    func lightPageIsStyledOnce(body: String, root: String) throws {
        let light = try load(body: body, root: root)
        #expect(light.mark == "on")
        #expect(light.writes == 0)
        #expect(light.passes == 1)
    }

    /// The filter goes off once and stays off, wherever the page paints its dark background: the look
    /// after the load must not turn a dark page light for a moment.
    @Test(
        "A page dark by itself is unmarked once and never marked again",
        arguments: [
            ("rgb(17, 17, 17)", "rgba(0, 0, 0, 0)", []), ("rgba(0, 0, 0, 0)", "rgb(17, 17, 17)", []),
            ("rgba(0, 0, 0, 0)", "rgba(0, 0, 0, 0)", ["rgb(17, 17, 17)|1920|1080"]),
        ])
    func darkPageIsUnmarkedOnce(body: String, root: String, stack: [String]) throws {
        let dark = try load(body: body, root: root, stack: stack)
        #expect(dark.mark == "own")
        #expect(dark.writes == 1)
    }

    /// A dark page whose document is parsed before anything styled it was styled once by the old test,
    /// which read it without the filter. One that calls itself dark still is.
    @Test func aPageThatCallsItselfDarkIsStyledOnce() throws {
        let dark = "rgb(17, 17, 17)"
        for page in [
            try load(body: dark, rootClass: "no-js theme-dark"), try load(body: dark, scheme: "dark"),
            try load(body: dark, scheme: "light dark"),
        ] {
            #expect(page.mark == "own")
            #expect(page.passes == 1)
        }
    }

    /// What a page says of itself only picks the order of reading; its background decides.
    @Test func aLightPageThatCallsItselfDarkIsStillDarkened() throws {
        #expect(try load(body: "rgb(255, 255, 255)", rootClass: "dark").mark == "on")
        // The markup of a page that follows the appearance says nothing while the app is Light, and a
        // word that only holds "dark" is not it.
        #expect(try load(body: "rgb(255, 255, 255)", scheme: "light dark", prefersDark: false).writes == 0)
        #expect(try load(body: "rgb(255, 255, 255)", rootClass: "darkroom").writes == 0)
    }

    /// The browser's default white is told from the page's colours by its value, so the style sheet
    /// and the script must agree on it.
    @Test func theDefaultBackgroundIsTheOneTheScriptKnows() throws {
        #expect(DarkPagesStyle.defaultColorsCSS.contains("background-color: \(DarkPagesStyle.defaultBackground);"))
        let hex = try #require(Int(DarkPagesStyle.defaultBackground.dropFirst(), radix: 16))
        #expect(
            DarkPagesStyle.defaultBackgroundComputed == "rgb(\(hex >> 16), \(hex >> 8 & 255), \(hex & 255))")
        // A body that inherits the default from the root paints nothing of its own either.
        #expect(
            try load(body: DarkPagesStyle.defaultBackgroundComputed, stack: ["rgb(17, 17, 17)|1920|1080"]).mark
                == "own")
    }

    /// The inversion's white is `!important`, so the root's own colour shows only without the mark;
    /// a page that paints its body needs no such look.
    @Test func theFallbackStillSeesTheRootsOwnColour() throws {
        #expect(try load(body: "rgba(0, 0, 0, 0)", root: "rgb(17, 17, 17)", fallback: true).mark == "own")
        #expect(try load(body: "rgba(0, 0, 0, 0)", fallback: true).mark == "on")
        #expect(try load(body: "rgb(255, 255, 255)", fallback: true).writes == 0)
    }

    /// docs/bugs/2026-12-07-dark-pages-misreads-modern-colours.md: WebKit gives `oklch()`, `lab()` and
    /// `color()` backgrounds in their own syntax, and reading their first three numbers as sRGB found
    /// every light one dark, so Tailwind 4 pages stayed white with Dark Pages on.
    @Test(
        "A light background in any colour syntax is darkened; a dark one is the page's own",
        arguments: [
            ("rgb(255, 255, 255)", "on"), ("oklch(0.985 0.002 247.8)", "on"), ("lab(98 0 0)", "on"),
            ("color(display-p3 1 1 1)", "on"), ("rgb(17, 17, 17)", "own"), ("oklch(0.2 0.01 250)", "own"),
        ])
    func colourSyntax(background: String, expected: String) throws {
        #expect(try decision(body: background) == expected)
    }

    /// The same bug's other half: a dark site that paints a full-page wrapper over a transparent body
    /// and root was taken for a light page and turned light.
    @Test("With a transparent body and root, a dark wrapper over the screen makes the page its own")
    func darkWrapper() throws {
        let clear = "rgba(0, 0, 0, 0)"
        #expect(try decision(body: clear, stack: ["rgb(17, 17, 17)|1920|1080"]) == "own")
        // A text box with a light background on the dark wrapper does not decide.
        #expect(try decision(body: clear, stack: ["rgb(255, 255, 255)|300|80", "rgb(17, 17, 17)|1920|4000"]) == "own")
        // A dark card in the middle of a page with no background is not the page.
        #expect(try decision(body: clear, stack: ["rgb(17, 17, 17)|600|400"]) == "on")
        // Nothing painted at all: the canvas's white.
        #expect(try decision(body: clear) == "on")
        // The root's own colour still comes before the wrapper.
        #expect(try decision(body: clear, root: "rgb(255, 255, 255)", stack: ["rgb(17, 17, 17)|1920|1080"]) == "on")
    }

    @Test("A half-transparent background counts by its colour, as before; a fully transparent one does not count")
    func transparency() throws {
        #expect(try decision(body: "rgba(255, 255, 255, 0.5)") == "on")
        #expect(try decision(body: "rgba(0, 0, 0, 0)", root: "rgb(17, 17, 17)") == "own")
    }
}
