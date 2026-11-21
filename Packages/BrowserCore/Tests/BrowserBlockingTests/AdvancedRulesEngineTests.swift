import BrowserBlocking
import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// The engine picks the advanced rules for one page out of tens of thousands: the page's own rules and
/// generic ones, minus what an exception (often from uBlock's Unbreak list) turns off. Picking wrong
/// either leaves ads in or breaks a site.
@Suite struct AdvancedRulesEngineTests {
    private let folder = FileManager.default.temporaryDirectory.appending(
        path: "AdvancedRulesEngineTests-\(UUID().uuidString)")

    /// AdGuard's real library, as the app ships it: its aliases are what the converter's output
    /// is written with.
    static let library: ScriptletLibrary? = {
        let corelibs = URL(filePath: #filePath).deletingLastPathComponent().appending(
            path: "../../../../Browser/Resources/AdGuard/scriptlets/scriptlets.corelibs.json")
        return (try? Data(contentsOf: corelibs.standardized)).flatMap { ScriptletLibrary(corelibsJSON: $0) }
    }()

    private func engine(_ lines: [String]) async throws -> AdvancedRulesEngine {
        let library = try #require(Self.library)
        let converted = SafariListConverter.convertNow(lines.joined(separator: "\n"), library: library)
        return try await AdvancedRulesEngine.make(rules: converted.advanced, in: folder).engine
    }

    @Test("A site gets its scriptlets, CSS and extended CSS; another site gets none of them")
    func rulesForAPage() async throws {
        let engine = try await engine([
            "example.com##+js(set-constant, ads, false)",
            "example.com#$#body { overflow: auto !important; }",
            "example.com#?#div:has-text(Sponsored)",
            "||ads.example.com^",
        ])
        let page = engine.rules(for: URL(string: "https://www.example.com/watch")!)
        #expect(page.scriptlets.count == 1)
        #expect(page.scriptlets.first?.name.contains("set-constant") == true)
        #expect(page.scriptlets.first?.args == ["ads", "false"])
        #expect(page.css == ["body { overflow: auto !important; }"])
        #expect(page.extendedCSS == ["div:has-text(Sponsored)"])
        #expect(engine.rules(for: URL(string: "https://example.org/")!).isEmpty)
    }

    @Test("An exception in another list of the same group turns a scriptlet off")
    func exceptions() async throws {
        let engine = try await engine([
            "example.com##+js(set-constant, ads, false)",
            "example.com#@#+js(set-constant, ads, false)",
            "example.com##+js(abort-on-property-read, tracker)",
        ])
        let names = engine.rules(for: URL(string: "https://example.com/")!).scriptlets.map(\.name)
        #expect(names.count == 1)
        #expect(names.first?.contains("abort-on-property-read") == true)
    }

    /// uBO and AdGuard pair an exception with its rule by the scriptlet and its arguments, whatever
    /// name either side uses (docs/bugs/2026-11-08-scriptlet-exception-alias.md). The engine pairs
    /// them by text, so each alias must reach it written one way.
    @Test(
        "An exception written with another alias of the scriptlet turns the rule off",
        arguments: [
            ("set-constant", "set"), ("set", "set-constant.js"), ("abort-on-property-read", "aopr"),
            ("abort-current-script", "acis"), ("google-ima.js", "google-ima"), ("no-fetch-if", "prevent-fetch"),
        ])
    func exceptionByAlias(rule: String, exception: String) async throws {
        let engine = try await engine([
            "example.com##+js(\(rule), ads, false)",
            "example.com#@#+js(\(exception), ads, false)",
        ])
        #expect(engine.rules(for: URL(string: "https://example.com/")!).scriptlets.isEmpty)
    }

    @Test("An exception in AdGuard's syntax turns off a uBO rule for the same scriptlet and arguments")
    func exceptionAcrossSyntaxes() async throws {
        let engine = try await engine([
            "example.com##+js(acis, atob)",
            "example.com#@%#//scriptlet('ubo-acis.js', 'atob')",
        ])
        #expect(engine.rules(for: URL(string: "https://example.com/")!).scriptlets.isEmpty)
    }

    @Test("An exception with other arguments leaves the rule on, whichever alias it uses")
    func exceptionWithOtherArguments() async throws {
        let engine = try await engine([
            "example.com##+js(set-constant, ads, false)",
            "example.com#@#+js(set, ads, true)",
            "example.com#@#+js(set-constant, ads, true)",
            "example.com#@%#//scriptlet('set-constant', 'ads')",
        ])
        let page = engine.rules(for: URL(string: "https://example.com/")!)
        #expect(page.scriptlets.count == 1)
        #expect(page.scriptlets.first?.args == ["ads", "false"])
    }

    /// What the user style sheets get (`AdvancedStyleSheets`): the converter passes a `#$#` rule
    /// that leaves a block open, the engine keeps the lists' order, and a `$path` rule comes only
    /// for its path. PageIsolationTests list well-formed test rules after malformed ones and count
    /// on that order: a sheet that let one rule take the next with it would show it there.
    @Test("CSS rules come in the lists' order, a malformed one as written and a path's only on that path")
    func cssRulesForTheSheets() async throws {
        let engine = try await engine([
            "example.com#$#.one { display: none !important; }",
            // The converter takes a `#$#` rule only when it ends with `}`; this one still leaves
            // its first block open.
            "example.com#$#.open { display: none !important; .x { }",
            "example.com#$#.two { display: none !important; }",
            "[$path=/a]example.com#$#.path { display: none !important; }",
            "example.com#$#.three { display: none !important; }",
        ])
        let onA = engine.rules(for: URL(string: "https://example.com/a?x=1")!).css
        let names = onA.map { $0.split(separator: " ").first.map(String.init) ?? "" }
        #expect(names == [".one", ".open", ".two", ".path", ".three"])
        #expect(!engine.rules(for: URL(string: "https://example.com/b")!).css.contains { $0.hasPrefix(".path") })
        #expect(
            AdvancedStyleSheets.sheetRules(onA).map { $0.split(separator: " ").first.map(String.init) ?? "" } == [
                ".one", ".two", ".path", ".three",
            ])
    }

    @Test("Raw JavaScript rules match but are not run, only counted")
    func rawScriptsSkipped() async throws {
        let engine = try await engine(["example.com#%#window.adsAllowed = true;"])
        let page = engine.rules(for: URL(string: "https://example.com/")!)
        #expect(page.scriptlets.isEmpty)
        #expect(page.skippedScripts == 1)
    }

    @Test("A second launch loads the saved engine; a file that no longer matches its checksum is rebuilt, not read")
    func savedEngine() async throws {
        let rules = SafariListConverter.convertNow(
            "example.com##+js(set-constant, ads, false)", library: try #require(Self.library)
        ).advanced
        let page = URL(string: "https://example.com/")!
        let first = try await AdvancedRulesEngine.make(rules: rules, in: folder)
        #expect(!first.loaded)
        let second = try await AdvancedRulesEngine.make(rules: rules, in: folder)
        #expect(second.loaded)
        #expect(second.engine.rules(for: page) == first.engine.rules(for: page))
        // An index changed on disk must not reach the engine's unchecked reads. Same length, so
        // only the checksum can tell.
        let index = folder.appending(path: AdvancedRulesEngine.fileNames(digest: first.engine.digest)[1])
        var data = try Data(contentsOf: index)
        data[data.count / 2] ^= 0xFF
        try data.write(to: index)
        let third = try await AdvancedRulesEngine.make(rules: rules, in: folder)
        #expect(!third.loaded)
        #expect(third.engine.rules(for: page).scriptlets.count == 1)
    }

    @Test("A very long shortcut builds on the engine's own thread instead of overflowing the stack")
    func deepRecursion() async throws {
        let host = String(repeating: "a", count: 30_000) + ".example"
        let engine = try await engine(["\(host)##+js(set-constant, ads, false)"])
        #expect(engine.ruleCount == 1)
    }

    @Test("YouTube's player response is pruned by uBlock's json-prune rule, with AdGuard's real library")
    func youTubeJSONPrune() async throws {
        let library = try #require(Self.library)
        let engine = try await engine([
            "m.youtube.com##+js(json-prune, playerResponse.adPlacements playerResponse.playerAds adPlacements playerAds)"
        ])
        let rules = engine.rules(for: URL(string: "https://m.youtube.com/watch?v=x")!)
        let script = try #require(AdvancedRulesScript.pageWorld(rules, library: library))
        let context = try #require(JSContext())
        context.evaluateScript("var window = this; window.Window = function () {}; window.location = { href: '' };")
        context.evaluateScript(script)
        let result = context.evaluateScript(
            #"JSON.stringify(JSON.parse('{"playerAds":[1],"adPlacements":[2],"videoDetails":{"id":"x"}}'))"#)
        #expect(result?.toString() == #"{"videoDetails":{"id":"x"}}"#)
    }
}
