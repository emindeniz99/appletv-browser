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
    /// The selectors of each rule in `css` (the text before each `{`).
    private func selectors(_ css: String) -> [String] {
        css.components(separatedBy: "}").compactMap { rule in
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

    /// A stand-in page for `decide()`: `getComputedStyle` gives each element's `bg` as WebKit
    /// serialises it, and the 1×1 canvas converts a colour the way WebKit's does, through `srgb`, a
    /// table of what the real canvas reads back. `elementsFromPoint` answers `stack`, topmost first.
    private func decision(body: String, root: String = "rgba(0, 0, 0, 0)", stack: [String] = []) throws -> String? {
        let context = try #require(JSContext())
        context.evaluateScript(
            """
            var srgb = {
              'rgb(255, 255, 255)': [255, 255, 255, 255], 'rgb(17, 17, 17)': [17, 17, 17, 255],
              'oklch(0.985 0.002 247.8)': [250, 250, 251, 255], 'lab(98 0 0)': [248, 248, 248, 255],
              'color(display-p3 1 1 1)': [255, 255, 255, 255], 'oklch(0.2 0.01 250)': [22, 25, 30, 255],
              'rgba(0, 0, 0, 0)': [0, 0, 0, 0], 'rgba(255, 255, 255, 0.5)': [255, 255, 255, 128]
            };
            function element(bg, w, h) {
              return {bg: bg, getBoundingClientRect: function() { return {width: w, height: h}; }};
            }
            var attrs = {};
            var root = element(\(DarkPagesStyle.jsString(root)), 1920, 1080);
            root.getAttribute = function(n) { return n in attrs ? attrs[n] : null; };
            root.setAttribute = function(n, v) { attrs[n] = v; };
            root.removeAttribute = function(n) { delete attrs[n]; };
            var body = element(\(DarkPagesStyle.jsString(body)), 1920, 1080);
            var stack = \(try String(data: JSONSerialization.data(withJSONObject: stack), encoding: .utf8)!)
              .map(function(s) { var p = s.split('|'); return element(p[0], +p[1], +p[2]); }).concat([body, root]);
            var innerWidth = 1920, innerHeight = 1080, NodeFilter = {SHOW_ELEMENT: 1};
            var document = {
              documentElement: root, body: body, readyState: 'complete',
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
            function getComputedStyle(e) { return {backgroundColor: e.bg}; }
            """)
        return context.evaluateScript(DarkPagesStyle.script(on: true, fallback: false, atDocumentStart: false))?
            .toString()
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
