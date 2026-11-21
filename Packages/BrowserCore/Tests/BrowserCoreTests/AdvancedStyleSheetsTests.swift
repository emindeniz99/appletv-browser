import BrowserCore
import Foundation
import Testing

/// The block lists' CSS reaches a page as WebKit user style sheets, out of the page's reach
/// (docs/bugs/2026-11-16-page-sees-advanced-css.md). Two things the old `insertRule` gave for free
/// must hold in a sheet: a malformed rule drops only itself, and each document gets the rules the
/// engine picked for it, also while the page before it is still on screen.
@Suite struct AdvancedStyleSheetsTests {
    private let a = URL(string: "https://news.example/a")!
    private let b = URL(string: "https://news.example/b")!
    private let other = URL(string: "https://shop.example/")!

    private func source(_ sheets: [PageStyleSheet], for host: String) -> String? {
        sheets.first { $0.patterns == ["*://\(host)/*"] }?.source
    }

    @Test(
        "A rule that leaves a block, a parenthesis, a bracket, a string or a comment open, or holds more than one rule, is not whole",
        arguments: [
            ".ad { display: none !important;",
            ".ad:not(.x { display: none !important; }",
            ".ad[title { display: none !important; }",
            #".ad[title="x] { display: none !important; }"#,
            ".ad /* { display: none !important; }",
            ".ad } .b { display: none !important; }",
            ".ad { display: none; } .b { color: red; }",
            ".ad { color: red; } /* trailing */",
            "@import \"x.css\";",
            "@import \"x.css\"",
            "@charset \"utf-8\"; .ad { color: red; }",
            ".ad",
            ".ad { color: red; }\u{A0}",
            ".ad { content: \"a\nb\"; }",
            ".ad { color: red; }\\",
            ".ad { color: red; ) }",
        ])
    func notWhole(rule: String) {
        #expect(!AdvancedStyleSheets.isWholeRule(rule))
    }

    @Test(
        "A whole rule passes, braces and quotes in strings, escapes and comments included",
        arguments: [
            ".ad { display: none !important; }",
            "  .ad{display:none!important;}\n",
            #".ad::before { content: "} { /*"; }"#,
            #".ad[title='a ] b'] { display: none; }"#,
            #".a\{ { display: none; }"#,
            ".ad /* a comment { */ { display: none; }",
            "@media (min-width: 1px) { .ad { display: none !important; } }",
            "body:has(> .ad) { overflow: auto !important; }",
            ".ad { color: red; }\n\t ",
        ])
    func whole(rule: String) {
        #expect(AdvancedStyleSheets.isWholeRule(rule))
    }

    @Test("A bare selector hides; rules that are not whole are left out, the rest kept once, in order")
    func sheetRules() {
        #expect(
            AdvancedStyleSheets.sheetRules([
                ".one", ".open { display: none;", "body { overflow: auto !important; }", ".one", " ",
                ".paren:not(.x { color: red; }", ".two",
            ]) == [
                ".one {display:none!important;}", "body { overflow: auto !important; }",
                ".two {display:none!important;}",
            ])
    }

    @Test("Each host's rules are one sheet at the author level, gated to that host alone")
    func oneSheetPerHost() throws {
        var sheets = AdvancedStyleSheets()
        sheets.willLoad(a, css: [".ad"])
        sheets.didCommit(a)
        let sheet = try #require(sheets.sheets.first)
        #expect(sheets.sheets.count == 1)
        #expect(sheet.level == .author)
        #expect(sheet.patterns == ["*://news.example/*"])
        #expect(sheet.source == ".ad {display:none!important;}")
        // A page with no rules adds no sheet; nor does an address WebKit's patterns cannot name.
        sheets.willLoad(URL(string: "https://bare.example/")!, css: [])
        sheets.willLoad(URL(string: "http://[::1]:8000/")!, css: [".ad"])
        sheets.willLoad(URL(string: "file:///tmp/x.html")!, css: [".ad"])
        #expect(sheets.sheets.count == 1)
    }

    /// The bug file's second question: replacing a host's sheet at the next navigation would show
    /// the old page's hidden elements while the new one loads.
    @Test("The page being left keeps its rules until the next document commits; then the new page's alone")
    func pageBeingLeft() {
        var sheets = AdvancedStyleSheets()
        sheets.willLoad(a, css: [".shared", ".only-a"])
        sheets.didCommit(a)
        // Another host: a sheet of its own, and the first host's stays as it was.
        sheets.willLoad(other, css: [".shop"])
        #expect(
            source(sheets.sheets, for: "news.example")
                == ".shared {display:none!important;}\n.only-a {display:none!important;}")
        #expect(source(sheets.sheets, for: "shop.example") == ".shop {display:none!important;}")
        sheets.didCommit(other)
        // The same host at another path, with a rule of its own (a `$path` rule): both pages'
        // rules until the commit, so the page on screen keeps `.only-a`…
        sheets.willLoad(a, css: [".shared", ".only-a"])
        sheets.didCommit(a)
        sheets.willLoad(b, css: [".shared", ".only-b"])
        #expect(
            source(sheets.sheets, for: "news.example")
                == ".shared {display:none!important;}\n.only-a {display:none!important;}\n.only-b {display:none!important;}"
        )
        // …and once b commits, a's path rule no longer reaches b.
        sheets.didCommit(b)
        #expect(
            source(sheets.sheets, for: "news.example")
                == ".shared {display:none!important;}\n.only-b {display:none!important;}")
    }

    @Test("A load that never commits (a redirect's first host, a download, a failure) drops at the next commit")
    func loadsThatNeverCommit() {
        var sheets = AdvancedStyleSheets()
        sheets.willLoad(a, css: [".a"])
        sheets.didCommit(a)
        sheets.willLoad(URL(string: "https://redirect.example/go")!, css: [".hop"])
        sheets.willLoad(other, css: [".shop"])
        sheets.didCommit(other)
        #expect(source(sheets.sheets, for: "redirect.example") == nil)
        #expect(source(sheets.sheets, for: "news.example") == ".a {display:none!important;}")
        // A same-host load that never committed leaves the shown page's rules alone at the next commit.
        sheets.willLoad(b, css: [".b"])
        sheets.willLoad(other, css: [".shop"])
        sheets.didCommit(other)
        #expect(source(sheets.sheets, for: "news.example") == ".a {display:none!important;}")
    }

    @Test("A web view keeps the sheets of its last hosts only")
    func boundedHosts() {
        var sheets = AdvancedStyleSheets()
        for index in 0..<(AdvancedStyleSheets.maximumHosts + 5) {
            let url = URL(string: "https://site\(index).example/")!
            sheets.willLoad(url, css: [".ad"])
            sheets.didCommit(url)
        }
        #expect(sheets.sheets.count == AdvancedStyleSheets.maximumHosts)
        #expect(source(sheets.sheets, for: "site0.example") == nil)
        #expect(source(sheets.sheets, for: "site\(AdvancedStyleSheets.maximumHosts + 4).example") != nil)
    }

    @Test("New rules (another engine, a rule the guard stopped, blocking off) reach every kept page")
    func refresh() {
        var sheets = AdvancedStyleSheets()
        sheets.willLoad(a, css: [".old"])
        sheets.didCommit(a)
        sheets.willLoad(other, css: [".old"])
        sheets.didCommit(other)
        sheets.refresh { $0.host() == "news.example" ? [] : [".new"] }
        #expect(source(sheets.sheets, for: "news.example") == nil)
        #expect(source(sheets.sheets, for: "shop.example") == ".new {display:none!important;}")
    }
}
