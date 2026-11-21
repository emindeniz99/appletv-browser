//
//  DarkPagesStyleTests.swift
//  BrowserCoreTests
//
//  How Dark Pages darkens a page (`DarkPagesStyle`). Its rules sit in every web view for every
//  page, so each must apply only to a page the browser marked dark; the page's own colours must
//  win over the browser's defaults; Reader and the find highlight keep their own colours.
//

import Foundation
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
            .filter { !$0.contains("mark.__wb-find") }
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

    @Test func theFindHighlightKeepsItsColours() {
        #expect(DarkPagesStyle.colorFilterCSS.contains("mark.__wb-find { -apple-color-filter: none !important; }"))
        #expect(DarkPagesStyle.turnedBack.contains("mark.__wb-find"))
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
}
