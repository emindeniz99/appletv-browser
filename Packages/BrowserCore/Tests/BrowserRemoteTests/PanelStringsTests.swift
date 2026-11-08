import BrowserRemote
import Foundation
import Testing

/// The phone's panel shows each string in the phone's language, English or Turkish, and falls
/// back to the key itself ("readingGroup") when a language lacks it. Every key the panel uses
/// must be in both tables, and the panel must hold no list of the reading sizes: the TV sends them.
@Suite struct PanelStringsTests {
    private static let panel = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Sources/BrowserRemote/Panel")

    private static func read(_ name: String) throws -> String {
        try String(contentsOf: panel.appending(path: name), encoding: .utf8)
    }

    /// The keys of one language's table in app.js.
    private static func table(_ language: String, in script: String) throws -> Set<String> {
        let start = try #require(script.range(of: "\n    \(language): {"))
        let rest = script[start.upperBound...]
        let end = try #require(rest.range(of: "\n    }"))
        let body = String(rest[..<end.lowerBound])
        let key = try Regex(#"(?:^|,|\{)\s*'?([A-Za-z][\w-]*)'?\s*:\s*['"]"#)
        return Set(body.matches(of: key).compactMap { $0.output[1].substring.map(String.init) })
    }

    private static func strings(_ pattern: String, in text: String) throws -> Set<String> {
        let regex = try Regex(pattern)
        return Set(text.matches(of: regex).compactMap { $0.output[1].substring.map(String.init) })
    }

    @Test("English and Turkish have the same keys, and every key the panel uses is in them")
    func everyKeyInBothLanguages() throws {
        let script = try Self.read("app.js")
        let english = try Self.table("en", in: script)
        let turkish = try Self.table("tr", in: script)
        #expect(english.count > 50, "the tables were not found in app.js")
        #expect(english.subtracting(turkish).isEmpty, "only in English: \(english.subtracting(turkish).sorted())")
        #expect(turkish.subtracting(english).isEmpty, "only in Turkish: \(turkish.subtracting(english).sorted())")

        var used = try Self.strings(#"data-t(?:-placeholder)?="([^"]+)""#, in: try Self.read("panel.html"))
        used.formUnion(try Self.strings(#"\bt\('([^']+)'\)"#, in: script))
        // The section headings of the Page tab (`GROUPS`).
        used.formUnion(try Self.strings(#"'([a-z]+Group)'"#, in: script))
        // Each setting's name, and every value that is a word (numbers are drawn as sizes).
        for setting in SiteSetting.allCases {
            used.insert(setting.rawValue)
            used.formUnion(setting.choices.filter { Int($0) == nil })
        }
        let missing = used.subtracting(english).sorted()
        #expect(missing.isEmpty, "used but in neither table: \(missing)")
    }

    @Test("The panel holds no list of the numbers the TV owns, so it cannot offer one the TV rejects")
    func panelHasNoNumericLists() throws {
        for setting in SiteSetting.allCases where setting.isNumeric {
            #expect(setting.choices.isEmpty)
        }
        let script = try Self.read("app.js")
        #expect(!script.contains("textSize: ["))
        #expect(!script.contains("minimumFontSize: ["))
    }
}
