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
}
