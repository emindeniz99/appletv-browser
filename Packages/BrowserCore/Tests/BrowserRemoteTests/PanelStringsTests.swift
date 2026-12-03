import BrowserCore
import BrowserRemote
import Foundation
import Testing

/// The phone's panel shows each string in the phone's language: English (`PhonePanel/src/strings.ts`)
/// or one of `PhonePanel/src/languages`. The type checker holds the tables to the same keys and every
/// `t('key')` to a key that exists; what it cannot see is the keys that come from the TV: each of
/// This Site's settings, the words among their values, and the notice codes. Those must be in the
/// tables, or the phone shows "hideStickyBars" instead of "Hide Sticky Bars". And the panel must
/// hold no list of the reading sizes: the TV sends them.
@Suite struct PanelStringsTests {
    private static let source = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "PhonePanel/src")

    private static func read(_ name: String) throws -> String {
        try String(contentsOf: source.appending(path: name), encoding: .utf8)
    }

    /// The keys of one table in strings.ts (`const en = {` … `};`).
    private static func table(_ opening: String, in text: String) throws -> Set<String> {
        let start = try #require(text.range(of: "\n\(opening)"))
        let rest = text[start.upperBound...]
        let end = try #require(rest.range(of: "\n};"))
        let key = try Regex(#"\n\s+'?([A-Za-z][\w-]*)'?\s*:"#)
        return Set(
            String(rest[..<end.lowerBound]).matches(of: key).compactMap { $0.output[1].substring.map(String.init) })
    }

    /// Each other language's keys, from `languages/<lang>.ts`: one JSON object from the `const` line
    /// to the last `};` (scripts/l10n/l10n.py writes them). A value is a string or a count's forms.
    private static func otherLanguages() throws -> [String: Set<String>] {
        let folder = source.appending(path: "languages")
        var tables: [String: Set<String>] = [:]
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path())
        where name.hasSuffix(".ts") && name != "index.ts" {
            let text = try String(contentsOf: folder.appending(path: name), encoding: .utf8)
            let declaration = try #require(text.range(of: "\nconst "))
            let start = try #require(text.range(of: "= {", range: declaration.upperBound..<text.endIndex))
            let end = try #require(text.range(of: "};", options: .backwards))
            let json = Data(text[text.index(before: start.upperBound)..<text.index(after: end.lowerBound)].utf8)
            let table = try #require(try JSONSerialization.jsonObject(with: json) as? [String: Any])
            tables[String(name.dropLast(3))] = Set(table.keys)
        }
        return tables
    }

    @Test("Every language has English's keys, and each setting and word value the TV sends is in them")
    func everyKeyInEveryLanguage() throws {
        let english = try Self.table("const en = {", in: try Self.read("strings.ts"))
        #expect(english.count > 100, "the English table was not found in strings.ts")
        let others = try Self.otherLanguages()
        #expect(others["tr"] != nil, "no languages/tr.ts")
        for (language, keys) in others {
            #expect(english == keys, "\(language): only in one: \(english.symmetricDifference(keys).sorted())")
        }

        var fromTheTV = Set<String>()
        for setting in SiteSetting.allCases {
            fromTheTV.insert(setting.rawValue)
            fromTheTV.formUnion(setting.choices.filter { Int($0) == nil })
        }
        let missing = fromTheTV.subtracting(english).sorted()
        #expect(missing.isEmpty, "sent by the TV but in neither table: \(missing)")
    }

    /// The tables the TV sends, one per language (`Panel/strings/<lang>.json`, built by
    /// scripts/remote/loader.mts): a phone gets the panel and its own language's table only.
    @Test("The TV holds a table per language, English included, each with English's keys; the panel imports none")
    func builtTables() throws {
        let english = try Self.table("const en = {", in: try Self.read("strings.ts"))
        let tables = RemoteServer.panelTables()
        let others = try Self.otherLanguages()
        #expect(Set(tables.keys) == Set(others.keys).union(["en"]))
        for (language, text) in tables {
            let table = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
            #expect(Set(table.keys) == english, "\(language): only in one: \(english.symmetricDifference(table.keys))")
        }
        // The tables come from the loader, which checked them: no panel file imports one.
        let files = try #require(FileManager.default.enumerator(atPath: Self.source.path()))
        for case let file as String in files where file.hasSuffix(".ts") || file.hasSuffix(".tsx") {
            guard !file.hasPrefix("languages/") else { continue }
            let text = try Self.read(file)
            #expect(!text.contains("from './languages'") && !text.contains("from '../languages'"), "\(file)")
        }
    }

    /// A table comes from the TV. On the secure transport the loader runs it only if its hash is the
    /// one pinned for its language, but whatever a string says, the panel must show it as text: a
    /// string that reached the page as markup would run in the origin that holds every TV's
    /// credential. React writes text and attribute values as text; these are the ways around that.
    @Test("The panel puts strings into the page only as text, never as markup")
    func stringsStayText() throws {
        let sinks = try Regex(
            #"dangerouslySetInnerHTML|\.innerHTML\b|\.outerHTML\b|insertAdjacentHTML|document\.write|createContextualFragment|\bsrcDoc\b|\bsrcdoc\b|DOMParser|new Function\b|\beval\s*\("#
        )
        let files = try #require(FileManager.default.enumerator(atPath: Self.source.path()))
        var read = 0
        for case let file as String in files where file.hasSuffix(".ts") || file.hasSuffix(".tsx") {
            #expect(try Self.read(file).firstMatch(of: sinks) == nil, "\(file) can turn text into markup or code")
            read += 1
        }
        #expect(read > 20, "the panel's files were not found")
    }

    @Test("Every notice code the TV can send has a sentence")
    func everyNotice() throws {
        let english = try Self.table("const en = {", in: try Self.read("strings.ts"))
        let codes = Set([
            "no-prompt", "tab-gone", "favorite-gone", "no-media", "busy", "no-page", "no-site", "dimmed",
            "screen-changed", "disabled", "not-pressed", "nothing-focused", "clear-unsupported", "cleared",
            "reset", "home-set", "opened", ShareNotice.rejected, ShareNotice.timeout, ShareNotice.invalid, "locked",
            "profile-gone",
        ]).union(BookmarkNotice.all).union(LibraryNotice.all).union(BackupNotice.all).union(SettingsNotice.all)
            .union(FiltersNotice.all)
            .union(SubtitleNotice.all)
            .union(AddOnNotice.all).union(DiagnosticsNotice.all).union(ProfileNotice.all)
        #expect(codes.subtracting(english).isEmpty, "\(codes.subtracting(english).sorted())")
    }

    @Test("Profiles on the phone offer the TV editor's twelve symbols and eight colours, in its order, and its limit")
    func profilePictures() throws {
        let source = try Self.read("Profiles.tsx")
        let symbolsStart = try #require(source.range(of: "export const SYMBOLS: Record<string, LucideIcon> = {"))
        let symbolsText = source[symbolsStart.upperBound...]
        let symbolsEnd = try #require(symbolsText.range(of: "};"))
        let symbols = String(symbolsText[..<symbolsEnd.lowerBound]).matches(of: try Regex(#"'([a-z.]+)'\s*:"#))
            .compactMap { $0.output[1].substring.map(String.init) }
        #expect(symbols == ProfileAvatar.symbols)
        let colorsLine = try #require(source.split(separator: "\n").first { $0.hasPrefix("export const COLORS = [") })
        let colors = String(colorsLine).matches(of: try Regex("'(#[0-9A-F]{6})'")).compactMap {
            $0.output[1].substring.map(String.init)
        }
        #expect(colors == ProfileAvatar.colors)
        #expect(source.contains("export const MAX_PROFILES = \(ProfileList.maxOthers + 1);"))
    }

    /// The keys of a `const NAME: Record<string, Key> = { … };` map in a panel file.
    private static func map(_ name: String, in text: String) throws -> Set<String> {
        let start = try #require(text.range(of: "const \(name): Record<string, Key> = {"))
        let rest = text[start.upperBound...]
        let end = try #require(rest.range(of: "};"))
        let key = try Regex(#"(\w+):\s*'"#)
        return Set(
            String(rest[..<end.lowerBound]).matches(of: key).compactMap { $0.output[1].substring.map(String.init) })
    }

    /// The tables hold settings and values under one name each. Pointer Mode's "pointer" is also the
    /// setting's own name, so looked up as itself it reads "Pointer Mode" in the choice list and in
    /// the Library's Websites (found when "cursor" became "pointer", 2026-11-16).
    @Test("A value that is also a setting's name has a word of its own, in This Site and in the Library")
    func valuesDoNotBorrowASettingsWord() throws {
        let settings = Set(SiteSetting.allCases.map(\.rawValue))
        let shared = Set(SiteSetting.allCases.flatMap(\.choices)).intersection(settings)
        #expect(!shared.isEmpty, "no value shares a setting's name; this test no longer guards anything")
        let sheets = try Self.map("VALUE_WORDS", in: try Self.read("Sheets.tsx"))
        let library = try Self.map("VALUE_NAMES", in: try Self.read("LibraryWebsites.tsx"))
        #expect(shared.subtracting(sheets).isEmpty, "This Site names \(shared.subtracting(sheets)) as a setting")
        #expect(shared.subtracting(library).isEmpty, "Websites names \(shared.subtracting(library)) as a setting")
    }

    @Test("Websites in the Library names every kind of setting the TV lists, and every value it sends")
    func everyWebsiteSettingHasWords() throws {
        let english = try Self.table("const en = {", in: try Self.read("strings.ts"))
        let websites = try Self.read("LibraryWebsites.tsx")
        let kinds = try Self.map("KIND_NAMES", in: websites)
        let values = try Self.map("VALUE_NAMES", in: websites)
        let unnamed = WebsiteSettingsIndex.Kind.allCases.map(\.rawValue).filter {
            !english.contains($0) && !kinds.contains($0)
        }
        #expect(unnamed.isEmpty, "kinds with no name on the phone: \(unnamed)")
        // Every word `WebsiteSettingsIndex.Kind.value(in:)` can send; numbers are drawn as numbers.
        let words = Set(
            ["on", "off", "allow", "block"] + UserAgentMode.allCases.map(\.rawValue)
                + PointerMode.allCases.map(\.rawValue)
                + SitePopups.allCases.map(\.rawValue) + SiteReferrer.allCases.map(\.rawValue)
                + TabSwitchMedia.allCases.map(\.rawValue) + FullScreenPlayer.allCases.map(\.rawValue)
                + VideoStart.allCases.map(\.rawValue) + SiteRedirects.allCases.map(\.rawValue))
        let missing = words.filter { !english.contains($0) && !values.contains($0) }.sorted()
        #expect(missing.isEmpty, "values with no word on the phone: \(missing)")
        #expect(
            kinds.isSubset(of: Set(WebsiteSettingsIndex.Kind.allCases.map(\.rawValue))),
            "a name for a kind the TV never sends")
    }

    @Test("The panel holds no list of the numbers the TV owns, so it cannot offer one the TV rejects")
    func panelHasNoNumericLists() throws {
        for setting in SiteSetting.allCases where setting.isNumeric {
            #expect(setting.choices.isEmpty)
        }
        let sheets = try Self.read("Sheets.tsx")
        #expect(sheets.contains("const CHOICES"), "the list of choices moved; this test no longer looks at it")
        #expect(!sheets.contains("textSize: [") && !sheets.contains("minimumFontSize: ["))
    }
}
