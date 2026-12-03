import BrowserBlocking
import BrowserCore
import Foundation
import Testing

/// A list's CSS rule must never make a page fetch an address. The app applies a site's CSS rules
/// to every page of it: `#$#` rules as WebKit user style sheets (`AdvancedStyleSheets`), Extended
/// CSS style blocks through `node.style`. A style that loads something (`url()`, `image-set()`,
/// `-webkit-image-set()`, `@import`) would then report every visit to a host the list's author
/// picked, like a tracking pixel nobody on the page asked for. Lists added by address are anyone's.
///
/// SafariConverterLib 4.3.1 rejected only a literal, lowercase `url(` in a CSS rule and never read
/// an Extended CSS rule's style block, so `URL(`, a CSS escape, `image-set()` and `@import` got
/// through (GHSA-m8p4-xghg-8g4c, fixed in 4.3.2). WebKit loads `image-set("…")`,
/// `-webkit-image-set("…")` and an escaped `url(` from a user style sheet
/// (docs/bugs/2026-11-16-page-sees-advanced-css.md).
///
/// Each case has a twin that differs only by an `x` at the end of the function's or at-rule's name,
/// so it calls nothing: the twin must reach the page, which shows the rule's shape converts and
/// that the name alone is what keeps the real rule out.
@Suite struct CSSAddressTests {
    private let folder = FileManager.default.temporaryDirectory.appending(
        path: "CSSAddressTests-\(UUID().uuidString)")

    /// The host every loading form names; nothing the pipeline produces may contain it.
    static let host = "tracker.example"

    /// A style, with `^` where its twin gets the `x` that makes the name harmless.
    struct Style: Sendable, CustomTestStringConvertible {
        let template: String
        var loads: String { template.replacingOccurrences(of: "^", with: "") }
        var twin: String { template.replacingOccurrences(of: "^", with: "x") }
        var testDescription: String { loads }
    }

    /// The advisory's forms in a declaration, plus the plain `url(` that 4.3.1 missed in an
    /// Extended CSS style block.
    static let declarations: [Style] = [
        Style(template: "background: URL^(https://tracker.example/1.png)"),
        Style(template: "background: Url^(https://tracker.example/2.png)"),
        Style(template: #"background: \75 rl^(https://tracker.example/3.png)"#),
        Style(template: #"background: u\72 l^(https://tracker.example/4.png)"#),
        Style(template: #"background-image: image-set^("https://tracker.example/5.png" 1x)"#),
        Style(template: #"background-image: IMAGE-SET^("https://tracker.example/6.png" 1x)"#),
        Style(template: #"background-image: -webkit-image-set^("https://tracker.example/7.png" 1x)"#),
        Style(template: "background: url^(https://tracker.example/8.png)"),
    ]

    /// Every place a list can put a declaration, each read the way the pipeline reads it:
    /// Adblock Plus's `##selector { style }` and uBO's `:style()` (both become CSS rules), an
    /// AdGuard CSS rule and its Extended CSS form, and Extended CSS hiding rules with a style block.
    static let places = [
        "example.com##.ad { STYLE }",
        "example.com##.ad:style(STYLE)",
        "example.com#$#.ad { STYLE }",
        "example.com#$?#div:has-text(Sponsored) { STYLE }",
        "example.com#?#div:has-text(Sponsored) { STYLE }",
        "example.com##div:has-text(Sponsored) { STYLE }",
    ]

    /// `@import` takes a whole sheet, so it is the rule's content, not a declaration.
    static let imports: [Style] = [
        Style(template: #"example.com#$#@import^ "https://tracker.example/9.css"; .ad { color: red }"#),
        Style(template: #"example.com#$#@IMPORT^ "https://tracker.example/10.css"; .ad { color: red }"#),
        Style(template: #"example.com#$#@\69 mport^ "https://tracker.example/11.css"; .ad { color: red }"#),
        Style(template: #"example.com#$?#@import^ "https://tracker.example/12.css"; .ad { color: red }"#),
    ]

    /// Everything the pipeline makes of `rule` that a page of example.com could get: the WebKit
    /// JSON, the advanced rules' text, and the CSS and Extended CSS the engine picks for the page.
    private func output(_ rule: String) async throws -> (text: String, page: [String]) {
        let converted = SafariListConverter.convertNow(rule, library: nil)
        var page: [String] = []
        if !converted.advanced.isEmpty {
            let engine = try await AdvancedRulesEngine.make(rules: converted.advanced, in: folder).engine
            let rules = engine.rules(for: try #require(URL(string: "https://example.com/")))
            page = rules.css + rules.extendedCSS
        }
        return (converted.json + "\n" + converted.advanced, page)
    }

    private func expectRejected(_ rule: String, twin: String) async throws {
        let harmless = try await output(twin)
        #expect(
            harmless.page.contains { $0.contains(Self.host) },
            "the twin \(twin) did not reach the page, so this case proves nothing: \(harmless)")
        let loading = try await output(rule)
        #expect(!loading.text.contains(Self.host), "\(rule) was converted: \(loading.text)")
        #expect(!loading.page.contains { $0.contains(Self.host) }, "\(rule) reached the page: \(loading.page)")
    }

    @Test(
        "A style that loads an address is rejected in every place a list can put one",
        arguments: places, declarations)
    func declarationRejected(place: String, style: Style) async throws {
        try await expectRejected(
            place.replacingOccurrences(of: "STYLE", with: style.loads),
            twin: place.replacingOccurrences(of: "STYLE", with: style.twin))
    }

    /// The user's own site CSS has a check of its own (`SiteStyleRules.loadsAddress`): a phone can
    /// write it and it applies on every visit (docs/bugs/2026-12-03-site-css-loads-addresses.md).
    /// Every form this corpus holds must be refused there too, so a form added here for the lists
    /// is checked against site CSS as well.
    @Test("Site CSS refuses every loading form the lists' check refuses", arguments: declarations + imports)
    func siteCSSRefusesTheSameForms(style: Style) {
        #expect(SiteStyleRules.loadsAddress(style.loads), "site CSS would load: \(style.loads)")
    }

    @Test("A twin that calls nothing is not a loading function for site CSS either", arguments: declarations)
    func siteCSSTwinPasses(style: Style) {
        #expect(!SiteStyleRules.loadsAddress(style.twin), "site CSS refused a harmless twin: \(style.twin)")
    }

    @Test("@import is rejected in any case and through a CSS escape", arguments: imports)
    func importRejected(rule: Style) async throws {
        try await expectRejected(rule.loads, twin: rule.twin)
    }
}
