import BrowserBlocking
import BrowserCore
import Foundation
import Testing

/// The TV converts lists with the same code and options the build uses, so a list refreshed on the TV
/// blocks what the bundled one did. Safari 26 matters: under the library's default (Safari 13) `:has()`
/// is not native and a group may hold 50,000 rules instead of 150,000.
@Suite struct SafariListConverterTests {
    private func rules(_ json: String) throws -> [[String: Any]] {
        try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]])
    }

    @Test("A network rule and a cosmetic rule become WebKit rules")
    func converts() async throws {
        let result = try await SafariListConverter().convert("||ads.example.com^\nexample.com##.banner")
        let rules = try rules(result.json)
        #expect(result.rules == 2)
        #expect(rules.count == 2)
        let types = rules.compactMap { ($0["action"] as? [String: Any])?["type"] as? String }
        #expect(Set(types) == ["block", "css-display-none"])
    }

    @Test("Rules are written for Safari 26: :has() is a native selector there")
    func safariVersion() throws {
        let result = SafariListConverter.convertNow("example.com##div:has(> a.sponsored)")
        #expect(result.rules == 1)
        let selector = try rules(result.json).first.flatMap { ($0["action"] as? [String: Any])?["selector"] as? String }
        #expect(selector == "div:has(> a.sponsored)")
    }

    @Test("The lines that crash the converter are dropped, and the rest still convert")
    func crashLinesDropped() throws {
        let text = "[##.x\nexample.com#%#//scriptlet(\n||ads.example.com^"
        let result = SafariListConverter.convertNow(text)
        #expect(result.rules == 1)
    }
}
