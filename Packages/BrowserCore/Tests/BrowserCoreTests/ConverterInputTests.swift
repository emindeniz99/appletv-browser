import BrowserCore
import Testing

/// The converter runs on the TV over lists fetched from the internet. A line that crashes it would crash
/// the app at every refresh, so the three shapes the audit found go before conversion, and every real
/// rule still gets through.
@Suite struct ConverterInputTests {
    @Test("Real rules of every kind pass, comments too (the converter skips those itself)")
    func realRulesPass() {
        let text = """
            ! Title: test
            ||ads.example.com^
            @@||example.com/ok.js$script
            example.com##.banner
            [$path=/news]example.com##.ad
            example.com#%#//scriptlet('set-constant', 'ads', 'false')
            example.com##+js(json-prune, adPlacements)
            example.com#@%#//scriptlet('set-constant', 'ads', 'false')
            """
        #expect(ConverterInput.lines(from: text).count == 8)
    }

    @Test("Lines are split on every newline, empty ones dropped, so no carriage return reaches Punycode")
    func splitsEveryNewline() {
        #expect(ConverterInput.lines(from: "a\r\nb\rc\n\nd") == ["a", "b", "c", "d"])
    }

    @Test("A line past the cap goes: the engine's tries recurse once per character")
    func longLines() {
        let atCap = "||" + String(repeating: "a", count: ConverterInput.maxLineBytes - 2)
        #expect(ConverterInput.isSafe(atCap))
        #expect(!ConverterInput.isSafe(atCap + "a"))
    }

    @Test("A line starting with [ but not [$ goes: `[##.x` reads past the end in the converter")
    func bracketLines() {
        #expect(!ConverterInput.isSafe("[##.x"))
        #expect(!ConverterInput.isSafe("[#?#div"))
        #expect(!ConverterInput.isSafe("[Adblock Plus 2.0]"))
        #expect(ConverterInput.isSafe("[$domain=example.com]##.ad"))
    }

    @Test("A scriptlet rule without its closing bracket goes: a bare prefix makes an inverted range")
    func brokenScriptlets() {
        #expect(!ConverterInput.isSafe("example.com#%#//scriptlet("))
        #expect(!ConverterInput.isSafe("#@%#//scriptlet("))
        #expect(!ConverterInput.isSafe("example.com#%#//scriptlet('abort-on-property-read', 'x'"))
        #expect(ConverterInput.isSafe("example.com#%#//scriptlet()"))
        #expect(ConverterInput.isWellFormedScriptlet("//scriptlet('noeval')"))
        #expect(!ConverterInput.isWellFormedScriptlet("//scriptlet("))
    }

    /// WebKit drops a hiding rule whose selector list it cannot parse, with every selector the
    /// converter joined into it, and the converter sends a `##` rule to WebKit unless it sees an
    /// Extended CSS operator at the top level.
    @Test("An Extended CSS operator, even nested in :has(), marks the rule for Extended CSS")
    func extendedOperatorsGoToExtendedCSS() {
        #expect(
            ConverterInput.hidingRule("example.com##div:has(span:matches-css-before(content: /Ad/))")
                == "example.com#?#div:has(span:matches-css-before(content: /Ad/))")
        #expect(
            ConverterInput.hidingRule("example.com#@#.ad:has-text(Sponsored)")
                == "example.com#@?#.ad:has-text(Sponsored)")
        #expect(
            ConverterInput.hidingRule("[$path=/news]example.com##.ad:upward(2)")
                == "[$path=/news]example.com#?#.ad:upward(2)")
    }

    @Test("A :has() inside a :has() goes to Extended CSS: CSS does not allow the nesting")
    func nestedHasGoesToExtendedCSS() {
        #expect(
            ConverterInput.hidingRule("example.com##div:has(> div:has(> .ad))")
                == "example.com#?#div:has(> div:has(> .ad))")
        #expect(
            ConverterInput.hidingRule("example.com##div:has(> .a):has(> .b)") == "example.com##div:has(> .a):has(> .b)")
    }

    @Test("Adblock Plus's ##selector { style } becomes a CSS rule, as uBO reads it, not a selector with braces")
    func styleBlocksBecomeCSSRules() {
        #expect(ConverterInput.hidingRule("example.com##.nav {top:0;}") == "example.com#$#.nav {top:0;}")
        #expect(ConverterInput.hidingRule("example.com##.ad {remove:true;}") == "example.com#$?#.ad {remove:true;}")
        #expect(ConverterInput.hidingRule("example.com#@#.nav {top:0;}") == "example.com#@$#.nav {top:0;}")
        #expect(
            ConverterInput.hidingRule("example.com##li:has(span:has-text(Ad)) {opacity:0}")
                == "example.com#$?#li:has(span:has-text(Ad)) {opacity:0}")
    }

    @Test("uBO-only operators and uBO's HTML filtering go: neither WebKit nor Extended CSS can apply them")
    func unsupportedOperatorsGo() {
        #expect(ConverterInput.hidingRule("example.com##.a:remove-attr(href)") == nil)
        #expect(ConverterInput.hidingRule("example.com###keep, #other:others()") == nil)
        #expect(ConverterInput.hidingRule("example.com##:matches-path(/x) .ad") == nil)
        #expect(ConverterInput.hidingRule("example.com##^script:has-text(ads)") == nil)
        #expect(ConverterInput.lines(from: "##.ok\n##.a:remove-class(b)") == ["##.ok"])
    }

    @Test("Every other line comes back unchanged: native selectors, strings, scriptlets, styles, addresses")
    func otherLinesUnchanged() {
        for line in [
            "example.com##.ad:has(> img):not(.x)", #"example.com##a[title=":remove-attr("]"#,
            "example.com##+js(set, a, :others())", "example.com##.a:matches-media((min-width: 1px)):style(color: red)",
            "||example.com/#!/a:has-text(", "example.com#?#.ad:remove-attr(x)", "||ads.example.com^",
        ] {
            #expect(ConverterInput.hidingRule(line) == line, "\(line)")
        }
    }
}
