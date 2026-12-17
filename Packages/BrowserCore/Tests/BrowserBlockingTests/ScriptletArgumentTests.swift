import BrowserBlocking
import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// A scriptlet's arguments go through four hands: the list's text (uBO's `+js(…)` or AdGuard's
/// `//scriptlet(…)`), the converter's rewrite of uBO rules into AdGuard's syntax, the scriptlet
/// parser, and the JavaScript call the page runs. Each syntax has its own escapes, and a lost
/// backslash changes a regular expression: uBO's `/\/interstitial\?|\\x/` (a literal backslash-x)
/// reached the page as `/\x/` (any "x"), and remove-node-text emptied 38 of a site's 65 inline
/// scripts, its age dialog's among them (2026-11-08).
///
/// What the scriptlet must receive, by each syntax's own reader:
/// - uBO (`arglist-parser.js`): arguments split at commas and trimmed; `\,` is a comma; an
///   argument may be quoted with `'`, `"` or `` ` ``, and then `\` before that quote goes;
///   every other backslash stays.
/// - AdGuard (AGTree's `removeQuotesAndUnescape`): only `\` before the argument's own quote goes;
///   `\\` stays two backslashes.
/// - Adblock Plus snippets (`#$#name arg …`), as the converter reads them: arguments split at
///   spaces, an argument may be wrapped in `'` or `"`, and every backslash stays.
@Suite struct ScriptletArgumentTests {
    private let folder = FileManager.default.temporaryDirectory.appending(
        path: "ScriptletArgumentTests-\(UUID().uuidString)")

    /// A library whose scriptlets only record the arguments they are called with.
    private let library: ScriptletLibrary = {
        let names = [
            ["ubo-rmnt", "ubo-rmnt.js"], ["ubo-rpnt"], ["ubo-set-constant"], ["remove-node-text"], ["set-constant"],
            ["abp-override-property-read"],
        ]
        let entries = names.map { names -> [String: Any] in
            ["names": names, "scriptlet": "function (source, args) { received.push(args); }"]
        }
        let json = try? JSONSerialization.data(withJSONObject: ["version": "test", "scriptlets": entries])
        return ScriptletLibrary(corelibsJSON: json ?? Data())!
    }()

    /// The arguments the scriptlet function gets on a page of example.com, after the whole
    /// pipeline the app runs.
    private func received(_ rule: String) async throws -> [String] {
        let converted = SafariListConverter.convertNow(rule, library: library)
        let engine = try await AdvancedRulesEngine.make(rules: converted.advanced, in: folder).engine
        let rules = engine.rules(for: try #require(URL(string: "https://example.com/")))
        let script = try #require(AdvancedRulesScript.pageWorld(rules, library: library), "no scriptlet for \(rule)")
        let context = try #require(JSContext())
        context.evaluateScript("var received = [];")
        context.evaluateScript(script)
        let value = context.evaluateScript("JSON.stringify(received[0])")?.toString() ?? ""
        return try JSONDecoder().decode([String].self, from: Data(value.utf8))
    }

    @Test("uBO: a double backslash stays two backslashes, so \\\\x matches a backslash-x and not any x")
    func uBODoubleBackslash() async throws {
        #expect(
            try await received(#"example.com##+js(rmnt, script, /\/interstitial\?|\\x/)"#)
                == ["script", #"/\/interstitial\?|\\x/"#])
    }

    @Test("uBO: backslashes before slashes and quotes are part of the argument")
    func uBOOtherBackslashes() async throws {
        #expect(try await received(#"example.com##+js(set-constant, a, \/path\/)"#) == ["a", #"\/path\/"#])
        #expect(
            try await received(#"example.com##+js(rmnt, script, /join\(\"\"\)/)"#) == ["script", #"/join\(\"\"\)/"#])
        #expect(try await received(#"example.com##+js(rmnt, script, it\'s)"#) == ["script", #"it\'s"#])
    }

    @Test("uBO: \\, is a comma inside an argument, and an unescaped comma separates even without a space")
    func uBOCommas() async throws {
        #expect(try await received(#"example.com##+js(rpnt, script, a\, b, c)"#) == ["script", "a, b", "c"])
        #expect(
            try await received(#"example.com##+js(rpnt, script, /x/g,_ , condition)"#) == [
                "script", "/x/g", "_", "condition",
            ])
    }

    @Test("uBO: a quoted argument keeps its commas, and loses only the backslash before its own quote")
    func uBOQuotedArguments() async throws {
        #expect(try await received(#"example.com##+js(rpnt, script, "a, b", c)"#) == ["script", "a, b", "c"])
        #expect(try await received(#"example.com##+js(rpnt, script, 'it\'s', c)"#) == ["script", "it's", "c"])
    }

    @Test("uBO: double quotes, single quotes or both inside an argument arrive unchanged")
    func uBOQuotesInside() async throws {
        #expect(try await received(#"example.com##+js(rpnt, script, /x"y/, z)"#) == ["script", #"/x"y/"#, "z"])
        #expect(try await received(#"example.com##+js(rpnt, script, it's "q", z)"#) == ["script", #"it's "q""#, "z"])
    }

    @Test("AdGuard: \\\\ stays two backslashes; only an escaped quote of the argument's own kind is unescaped")
    func adGuardSyntax() async throws {
        #expect(
            try await received(#"example.com#%#//scriptlet("remove-node-text", "script", "/_0x|\\x|-a0/")"#)
                == ["script", #"/_0x|\\x|-a0/"#])
        #expect(try await received(#"example.com#%#//scriptlet('set-constant', 'a', 'it\'s')"#) == ["a", "it's"])
        #expect(
            try await received(#"example.com#%#//scriptlet("set-constant", "a", "say \"hi\"")"#) == ["a", #"say "hi""#])
        #expect(
            try await received(#"example.com#%#//scriptlet('set-constant', 'a', '\"x\" \/')"#) == ["a", #"\"x\" \/"#])
    }

    /// SafariConverterLib 4.3.4 started doubling every backslash of these arguments for upstream's
    /// parser, which halves them again; ours keeps them, so `/\d+/` would have reached the page
    /// as `/\\d+/` (a literal backslash and a "d"). It also fixed a `"` inside an argument, which
    /// had broken the whole rule.
    @Test("Adblock Plus: backslashes arrive as written, and a double quote inside an argument keeps the rule")
    func adblockPlusSnippets() async throws {
        #expect(try await received(#"example.com#$#override-property-read a /\d+\./"#) == ["a", #"/\d+\./"#])
        #expect(try await received(#"example.com#$#override-property-read a 'say "hi"'"#) == ["a", #"say "hi""#])
        #expect(try await received(#"example.com#$#override-property-read a x"y"#) == ["a", #"x"y"#])
        #expect(try await received(#"example.com#$#override-property-read a x\"y"#) == ["a", #"x\"y"#])
    }
}
