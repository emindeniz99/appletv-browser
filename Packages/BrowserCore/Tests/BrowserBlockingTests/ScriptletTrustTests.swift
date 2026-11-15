import BrowserBlocking
import BrowserCore
import Foundation
import Testing

/// `trusted-` scriptlets can put any element, cookie or response body into a page: from a list nobody
/// vouched for, `trusted-create-element` is arbitrary JavaScript on every site the rule names. So the
/// gate must judge a rule by the scriptlet the converter and the engine will actually call, not by how
/// its text looks (docs/bugs/2026-11-15-trusted-scriptlet-comma.md).
@Suite struct ScriptletTrustTests {
    private func list(_ id: String, trusted: Bool) -> Blocklist {
        Blocklist(id: id, title: id, url: URL(string: "https://example.com/\(id).txt")!, kind: .ads, isTrusted: trusted)
    }

    private let folder = FileManager.default.temporaryDirectory.appending(
        path: "ScriptletTrustTests-\(UUID().uuidString)")

    /// The scriptlets `rules` from a list that is or is not trusted run on `example.com`, after the gate,
    /// the conversion and the engine, as the app picks them for a page: the ones the library has a
    /// function for (a call it lacks is skipped, `AdvancedRulesScript.pageWorld`).
    private func scriptlets(_ rules: [String], trusted: Bool) async throws -> [Scriptlet] {
        let library = try #require(AdvancedRulesEngineTests.library)
        let text = ScriptletTrust.filter(rules.joined(separator: "\n"), for: list("list", trusted: trusted))
        let converted = SafariListConverter.convertNow(text, library: library)
        let engine = try await AdvancedRulesEngine.make(rules: converted.advanced, in: folder).engine
        return engine.rules(for: URL(string: "https://example.com/watch")!).scriptlets.filter {
            library.function(named: $0.name) != nil
        }
    }

    /// The parser skips commas and spaces between arguments, so each of these calls the scriptlet the
    /// rule names; the old gate looked for `//scriptlet('trusted-` in the text and missed them.
    static let bypasses = [
        "example.com#%#//scriptlet(,'trusted-create-element', 'body', 'script', '', 'window.wbPwned = 1')",
        "example.com#%#//scriptlet(,,'trusted-set-cookie', 'wbCookie', 'yes')",
        "example.com#%#//scriptlet( , 'trusted-set-constant', 'wbTrusted', '42')",
        #"[$path=/watch]example.com#%#//scriptlet(,"trusted-click-element", "button")"#,
    ]

    @Test("A trusted scriptlet behind a leading comma never runs from an untrusted list", arguments: bypasses)
    func leadingCommaIsCaught(rule: String) async throws {
        // From a trusted list the rule does run: the shape is one the parser and the engine accept.
        let fromTrusted = try await scriptlets([rule], trusted: true)
        #expect(fromTrusted.map(\.name).contains { $0.hasPrefix("trusted-") }, "the bypass shape runs as written")
        let fromUntrusted = try await scriptlets([rule], trusted: false)
        #expect(fromUntrusted.isEmpty, "\(fromUntrusted.map(\.name))")
        #expect(ScriptletTrust.count(in: rule) == 1, "the TV's question names it")
    }

    @Test("An exception for a trusted scriptlet, written with a leading comma, goes with the rules it pairs with")
    func exceptionWithComma() {
        let text = "example.com#@%#//scriptlet(,'trusted-set-constant', 'wbTrusted', '42')"
        #expect(ScriptletTrust.filter(text, for: list("list", trusted: false)).isEmpty)
        #expect(ScriptletTrust.count(in: text) == 1)
    }

    @Test("A rule after another kind of newline inside one line is judged as the converter splits it")
    func otherNewlines() async throws {
        for separator in ["\r", "\u{2028}", "\u{85}"] {
            let line =
                "example.com##.ad\(separator)example.com#%#//scriptlet(,'trusted-set-constant', 'wbTrusted', '42')"
            #expect(ScriptletTrust.filter(line, for: list("list", trusted: false)).isEmpty)
            #expect(try await scriptlets([line], trusted: false).isEmpty)
        }
    }

    @Test(
        "Shapes that call no trusted function are dropped anyway when the converted name says trusted",
        arguments: [
            // A tab between arguments: the parser refuses the line, so it never runs, from any list.
            // The rest reach the engine under names the library lacks today; a later library may not.
            ("example.com#%#//scriptlet(\t'trusted-set-constant', 'wbTrusted', '42')", false),
            // uBO's syntax, quoted or spaced: the converter names it `ubo-trusted-…`.
            ("example.com##+js('trusted-set-constant', wbTrusted, 42)", true),
            ("example.com##+js( trusted-set-constant , wbTrusted, 42)", true),
            ("example.com#@#+js(trusted-set-constant, wbTrusted, 42)", true),
            // Another case: no library has that name, but it says what it is.
            ("example.com#%#//scriptlet('Trusted-Set-Constant', 'wbTrusted', '42')", true),
            // Adblock Plus's snippet syntax becomes `abp-trusted-…`.
            ("example.com#$#trusted-set-constant wbTrusted 42", true),
        ])
    func otherShapes(rule: String, dropped: Bool) async throws {
        #expect(try await scriptlets([rule], trusted: false).isEmpty)
        #expect(ScriptletTrust.filter(rule, for: list("list", trusted: false)).isEmpty == dropped)
    }

    @Test("A plain scriptlet with a leading comma, and the word trusted in an argument, still run")
    func plainScriptletsKept() async throws {
        let rules = [
            "example.com#%#//scriptlet(,'set-constant', 'wbPlain', 'true')",
            "example.com##+js(set-constant, trusted-banner, false)",
            "example.com##.trusted-sponsor",
        ]
        let text = rules.joined(separator: "\n")
        #expect(ScriptletTrust.filter(text, for: list("list", trusted: false)) == text)
        #expect(ScriptletTrust.count(in: text) == 0)
        #expect(try await scriptlets(rules, trusted: false).count == 2)
    }

    @Test("Trusted scriptlets are dropped from a list its publisher does not vouch for, in both syntaxes")
    func untrustedListsLoseTrustedScriptlets() {
        let text = """
            example.com##+js(trusted-set-constant, ads, {"a":1})
            example.com##+js( trusted-replace-xhr-response, x, y)
            example.com#%#//scriptlet('trusted-click-element', 'button')
            example.com#%#//scriptlet("trusted-set-cookie", "a", "b")
            example.com##+js(set-constant, ads, false)
            ||ads.example.com^
            """
        let kept = ScriptletTrust.filter(text, for: list("third-party", trusted: false))
        #expect(kept == "example.com##+js(set-constant, ads, false)\n||ads.example.com^")
        #expect(ScriptletTrust.filter(text, for: list("ublock-filters", trusted: true)) == text)
    }

    @Test("uBlock Origin's own lists and AdGuard's lists of full trust are the trusted ones")
    func trustComesFromThePublisher() throws {
        #expect(
            BlocklistCatalog.defaults.filter(\.isTrusted).map(\.id).sorted() == [
                "adguard-11", "adguard-13", "adguard-15", "adguard-2", "adguard-3", "adguard-4", "ublock-badware",
                "ublock-filters", "ublock-privacy", "ublock-quick-fixes", "ublock-unbreak",
            ])
        let adGuard = Data(
            #"""
            {"filters": [
              {"filterId": 2, "name": "Base", "subscriptionUrl": "https://filters.adtidy.org/2.txt", "groupId": 1, "trustLevel": "full"},
              {"filterId": 250, "name": "Someone's", "subscriptionUrl": "https://example.org/250.txt", "groupId": 1, "trustLevel": "low"}
            ]}
            """#.utf8)
        #expect(BlocklistCatalog.parseAdGuard(adGuard).map(\.isTrusted) == [true, false])
        let uBlock = Data(
            #"""
            {"ublock-annoyances": {"content": "filters", "group": "annoyances", "title": "uBO annoyances", "contentURL": "https://ublockorigin.github.io/uAssets/filters/annoyances.txt"},
             "fanboy-social": {"content": "filters", "group": "social", "title": "Fanboy", "contentURL": "https://secure.fanboy.co.nz/fanboy-social.txt"}}
            """#.utf8)
        #expect(
            BlocklistCatalog.parseUBlock(uBlock).map { "\($0.id) \($0.isTrusted)" } == [
                "fanboy-social false", "ublock-annoyances true",
            ])
    }

    /// The gate judges names, and the engine runs a rule under its library entry's first name
    /// (`ScriptletNames`). An alias without `trusted-` for a trusted entry would turn the one into
    /// the other; this fails when a library update brings one.
    @Test("Every name of a trusted scriptlet in the bundled library is judged trusted, in uBO's form too")
    func libraryAliases() throws {
        let corelibs = URL(filePath: #filePath).deletingLastPathComponent().appending(
            path: "../../../../Browser/Resources/AdGuard/scriptlets/scriptlets.corelibs.json")
        let root = try #require(
            try JSONSerialization.jsonObject(with: Data(contentsOf: corelibs.standardized)) as? [String: Any])
        let entries = try #require(root["scriptlets"] as? [[String: Any]])
        let names = entries.compactMap { $0["names"] as? [String] }
        let trusted = names.filter { ScriptletTrust.isTrusted(name: $0[0]) }
        #expect(trusted.count >= 20, "the library has its trusted scriptlets")
        for entry in trusted {
            for name in entry { #expect(ScriptletTrust.isTrusted(name: name), "\(name), an alias of \(entry[0])") }
        }
        for entry in names where !ScriptletTrust.isTrusted(name: entry[0]) {
            for name in entry { #expect(!ScriptletTrust.isTrusted(name: name), "\(name) is not trusted") }
        }
        #expect(ScriptletTrust.isTrusted(name: "ubo-trusted-set-constant.js"))
        #expect(ScriptletTrust.isTrusted(name: "abp-Trusted-click-element"))
        #expect(!ScriptletTrust.isTrusted(name: "set-constant"))
    }
}
