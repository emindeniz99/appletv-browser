import BrowserBlocking
import BrowserCore
import Foundation
import Testing

/// My Filters are the owner's rules in the lists' own syntax, converted by the same converter, so a
/// rule means there what it means in a list. WebKit applies an exception only within its compiled
/// list, so the `@@` rules also go after every other group's rules (`ExceptionTail`); a rule the
/// converter cannot read must stop the save and say which line, or the owner's rule silently does
/// nothing.
@Suite struct MyFiltersTests {
    private let converter = SafariListConverter(library: nil)

    private func rules(_ json: String) throws -> [[String: Any]] {
        try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]])
    }

    private func type(_ rule: [String: Any]) -> String? { (rule["action"] as? [String: Any])?["type"] as? String }
    private func filter(_ rule: [String: Any]) -> String? {
        (rule["trigger"] as? [String: Any])?["url-filter"] as? String
    }

    @Test("Block, hide, exception and scriptlet rules convert; the @@ exceptions come out for the other groups")
    func convertsAndHandsOutExceptions() async throws {
        let text = """
            ! My rules
            ||tracker.example^

            @@||cdn.example/lib.js
            example.com##.ad
            example.org##+js(set-constant, adsAllowed, true)
            """
        let output = try await MyFiltersCheck.convert(text, with: converter)
        let own = try rules(output.converted.json)
        #expect(own.contains { type($0) == "block" && filter($0)?.contains("tracker\\.example") == true })
        #expect(own.contains { type($0) == "css-display-none" })
        #expect(output.converted.advanced.contains("set-constant"))
        let exceptions = try #require(output.exceptions)
        #expect(exceptions.rules == 1)
        let tail = try rules(exceptions.json)
        #expect(tail.count == 1)
        #expect(type(tail[0]) == "ignore-previous-rules")
        #expect(filter(tail[0])?.contains("cdn\\.example") == true)
    }

    /// The point of the tail: in the same compiled list, an exception after a list's block undoes
    /// it (WebKit's rule), so the list's rules must come first and the owner's exceptions last.
    @Test("A list's JSON with the tail keeps the list's rules first and the owner's exceptions last")
    func tailGoesLast() async throws {
        let list = try await converter.convert("||cdn.example^\nexample.net##.banner")
        let mine = try await MyFiltersCheck.convert("@@||cdn.example/lib.js", with: converter)
        let tail = try #require(mine.exceptions)
        let combined = try rules(ExceptionTail.append(tail.json, to: list.json))
        #expect(combined.count == list.rules + 1)
        #expect(type(combined.last ?? [:]) == "ignore-previous-rules")
        #expect(filter(combined.last ?? [:])?.contains("cdn\\.example") == true)
        #expect(Array(combined.prefix(list.rules)).map(type) == (try rules(list.json)).map(type))
    }

    @Test("Rules without exceptions hand the lists nothing, and neither does an empty text's placeholder")
    func noExceptionsNoTail() async throws {
        #expect(
            try await MyFiltersCheck.convert("||tracker.example^\nexample.com##.ad", with: converter).exceptions == nil)
        // The converter writes one do-nothing exception for a text without WebKit rules.
        let empty = try await converter.convert("! nothing here")
        #expect(empty.rules == 0)
        #expect(ExceptionTail.exceptions(in: empty.json) == nil)
    }

    @Test("A rule the converter cannot read stops the conversion and names its line as the owner wrote it")
    func badRuleNamesItsLine() async throws {
        let text = "! comment\n||good.example^\n||bad.example^$no-such-option\n||also-bad.example^$domain="
        await #expect(throws: MyFiltersFailure.self) { try await MyFiltersCheck.convert(text, with: converter) }
        let problems = MyFiltersCheck.problems(in: text)
        #expect(problems.map(\.line) == [3, 4])
        #expect(problems.first?.text == "||bad.example^$no-such-option")
        do {
            _ = try await MyFiltersCheck.convert(text, with: converter)
        } catch {
            guard case .badRule(let first, let more) = error else {
                Issue.record("\(error)")
                return
            }
            #expect(first.line == 3)
            #expect(more == 1)
            #expect(error.code == "filters-bad-rule")
            #expect(!error.message.contains("bad.example"), "the log names the line, never the rule")
        }
    }

    @Test("Comments, blank lines and every kind of rule the lists use pass the check")
    func supportedRulesPass() {
        let text = """
            ! comment
            # also a comment
            [Adblock Plus 2.0]

            ||ads.example^$third-party,important
            @@||ads.example/ok.js$script
            example.com##.ad
            example.com#@#.ad
            example.com##+js(set-constant, x, 1)
            example.com#@#+js(set-constant, x, 1)
            example.com#%#//scriptlet('set-constant', 'x', '1')
            example.com#?#div:has-text(Sponsored)
            @@||example.com^$elemhide
            """
        #expect(MyFiltersCheck.problems(in: text).isEmpty, "\(MyFiltersCheck.problems(in: text))")
    }

    @Test("A $removeparam rule for pages passes; one that would do nothing is named with why")
    func removeparam() {
        let problems = MyFiltersCheck.problems(
            in: "$removeparam=s\n||cdn.example^$xhr,removeparam=ad\n$removeparam=x,denyallow=a.example")
        #expect(problems.map(\.line) == [2, 3])
        #expect(problems.first?.reason.contains("address of a page") == true)
        #expect(problems.last?.reason.contains("denyallow") == true)
    }

    @Test("Raw JavaScript and uBO-only filters are named: the app would never apply them")
    func unsupportedRulesAreNamed() {
        let problems = MyFiltersCheck.problems(in: "example.com#%#alert(1)\nexample.com##^script:has-text(ads)")
        #expect(problems.map(\.line) == [1, 2])
    }

    /// uBO and AdGuard turn a list's scriptlet off with an exception of the same call. The engine
    /// pairs them by text over every group's advanced rules, so an exception in My Filters must
    /// reach the advanced rules in the same form as the list's rule.
    @Test("The owner's scriptlet exception turns a list's scriptlet off in the engine")
    func scriptletExceptionReachesListRules() async throws {
        let list = try await converter.convert("example.com##+js(set-constant, adsAllowed, true)")
        let mine = try await MyFiltersCheck.convert(
            "example.com#@#+js(set-constant, adsAllowed, true)", with: converter)
        let folder = FileManager.default.temporaryDirectory.appending(path: "my-filters-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = try #require(URL(string: "https://example.com/"))
        let alone = try await AdvancedRulesEngine.make(rules: list.advanced, in: folder).engine
        #expect(alone.rules(for: url).scriptlets.count == 1)
        let both = try await AdvancedRulesEngine.make(
            rules: list.advanced + "\n" + mine.converted.advanced, in: folder
        ).engine
        #expect(both.rules(for: url).scriptlets.isEmpty, "\(mine.converted.advanced)")
    }

    /// The blocked page names the owner's rule that stopped it (C25). WebKit names only the
    /// compiled list, so the line is found by converting each rule alone with the real converter
    /// and reading its JSON as WebKit would for a main document: the rules that only hide, only
    /// block scripts, or name another site must not be named.
    @Test("The line that blocked a page is found among rules that hide, except or name other loads")
    func blockingRuleIsNamed() async throws {
        let text = """
            ! My rules
            example.com##.ad
            @@||ads.example/ok
            ||ads.example^$script
            ||other.example^
            /landing/*$document,domain=ads.example
            ||ads.example^
            """
        let page = try #require(URL(string: "https://www.ads.example/landing/1"))
        #expect(await MyFiltersCheck.blockingRule(for: page, in: text) == "/landing/*$document,domain=ads.example")
        let home = try #require(URL(string: "https://ads.example/"))
        #expect(await MyFiltersCheck.blockingRule(for: home, in: text) == "||ads.example^")
        let elsewhere = try #require(URL(string: "https://news.example/"))
        #expect(await MyFiltersCheck.blockingRule(for: elsewhere, in: text) == nil)
        // A plain path rule blocks a page too, as it did the test server's page in the simulator.
        let local = try #require(URL(string: "http://127.0.0.1:8200/blocked-page/target"))
        #expect(await MyFiltersCheck.blockingRule(for: local, in: "/blocked-page/target") == "/blocked-page/target")
    }
}
