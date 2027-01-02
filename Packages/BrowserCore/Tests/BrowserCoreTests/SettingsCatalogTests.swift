import BrowserCore
import Foundation
import Testing

/// Settings on the phone (docs/remote.md): the phone shows what the TV's description holds, and
/// the description is built from `SettingID`. A setting added to the TV but not to the list would
/// silently never reach the phone, and one listed by mistake (the remote's own switch, a PIN)
/// would let a phone change what only the TV may. So these read the app's sources and hold every
/// key `BrowserSettings` stores, and every row of the Settings screen, to the list: each is a
/// setting the phone changes or is left out with a reason.
@Suite struct SettingsCatalogTests {
    private static let browser = URL(filePath: #filePath).deletingLastPathComponent()
        .appending(path: "../../../../Browser").standardizedFileURL

    private static func source(_ path: String) throws -> String {
        try String(contentsOf: browser.appending(path: path), encoding: .utf8)
    }

    /// The keys in `BrowserSettings.Keys` (`static let x = "settings.x"`), and in the other files
    /// that keep a setting: `LanguageSettings` keeps the TV's languages apart from the profile's.
    private static func storedKeys() throws -> Set<String> {
        let text = try source("Store/BrowserSettings.swift") + source("Store/LanguageSettings.swift")
        let key = try Regex(#"static let \w+ = "(settings\.[A-Za-z]+)""#)
        return Set(text.matches(of: key).compactMap { $0.output[1].substring.map(String.init) })
    }

    /// The Settings screen's rows: `accessibilityIdentifier("settings.<row>")`, without the
    /// `.destructive` the UI tests key on and without an interpolated profile id.
    private static func screenRows() throws -> Set<String> {
        let row = try Regex(#"accessibilityIdentifier\("settings\.([A-Za-z]+)"#)
        var rows = Set<String>()
        for file in [
            "UI/SettingsView.swift", "UI/StartPageShelvesSection.swift", "UI/AdBlockingView.swift",
            "Profiles/ProfilesSection.swift",
            "UI/ICloudSection.swift", "UI/AllowedSitesView.swift",
        ] {
            rows.formUnion(try source(file).matches(of: row).compactMap { $0.output[1].substring.map(String.init) })
        }
        return rows
    }

    @Test("Every key BrowserSettings stores is a setting the phone changes, or left out with a reason")
    func everyStoredKey() throws {
        let stored = try Self.storedKeys()
        #expect(stored.count > 30, "the keys were not found in BrowserSettings.swift")
        let listed = Set(SettingID.allCases.filter(\.isStored).map(\.key))
        let unaccounted = stored.subtracting(listed).subtracting(SettingsCatalog.leftOutKeys.keys).sorted()
        #expect(unaccounted.isEmpty, "add these to SettingID or SettingsCatalog.leftOutKeys: \(unaccounted)")
        #expect(listed.isSubset(of: stored), "listed but not stored: \(listed.subtracting(stored).sorted())")
        let stale = Set(SettingsCatalog.leftOutKeys.keys).subtracting(stored).sorted()
        #expect(stale.isEmpty, "left out, but BrowserSettings no longer stores them: \(stale)")
        #expect(listed.isDisjoint(with: SettingsCatalog.leftOutKeys.keys))
    }

    @Test("Every row of the TV's Settings screen is a setting the phone changes, or left out with a reason")
    func everyScreenRow() throws {
        let rows = try Self.screenRows()
        #expect(rows.count > 40, "the rows were not found in SettingsView.swift")
        let listed = Set(SettingID.allCases.map(\.row))
        let unaccounted = rows.subtracting(listed).subtracting(SettingsCatalog.leftOutRows.keys).sorted()
        #expect(unaccounted.isEmpty, "add these to SettingID or SettingsCatalog.leftOutRows: \(unaccounted)")
        #expect(
            listed.isSubset(of: rows), "listed but not on the Settings screen: \(listed.subtracting(rows).sorted())")
        let stale = Set(SettingsCatalog.leftOutRows.keys).subtracting(rows).sorted()
        #expect(stale.isEmpty, "left out, but the Settings screen no longer has them: \(stale)")
        for reason in Array(SettingsCatalog.leftOutRows.values) + Array(SettingsCatalog.leftOutKeys.values) {
            #expect(reason.count > 10)
        }
    }

    @Test("The phone remote's own security, profiles and destructive actions stay on the TV")
    func tvOnly() {
        let rows = Set(SettingID.allCases.map(\.row))
        for tvOnly in [
            "phoneRemote", "phoneRemoteNetwork", "askBeforeSharedLinks", "pairedPhone", "forgetPairedPhones",
            "clearWebsiteData", "clearHistory", "clearAll", "addProfile", "lockAfter", "askAtLaunch",
        ] {
            #expect(!rows.contains(tvOnly), "\(tvOnly) must stay on the TV")
        }
    }

    @Test("Guest's phone shows exactly what Guest's Settings screen does")
    func guest() throws {
        let text = try Self.source("UI/SettingsView.swift")
        let start = try #require(text.range(of: "private var guestForm: some View {"))
        let end = try #require(text[start.upperBound...].range(of: "private var fullForm"))
        let guestForm = String(text[start.upperBound..<end.lowerBound])
        let bound = try Regex(#"\$settings\.(\w+)"#)
        let properties = Set(guestForm.matches(of: bound).compactMap { $0.output[1].substring.map(String.init) })
        // BrowserSettings' property names; `userAgentMode` is stored as `userAgent`.
        let ids = Set(properties.map { $0 == "userAgentMode" ? "userAgent" : $0 })
        #expect(ids == Set(SettingID.allCases.filter(\.inGuest).map(\.rawValue)))
    }

    @Test("The phone's sections follow the TV's Settings pages, in the TV's order")
    func sectionsFollowThePages() throws {
        // The phone draws a section per page; a page moved or renamed on the TV must move there
        // too, or the phone lists a setting under a page the TV no longer has.
        let text = try Self.source("UI/SettingsView.swift")
        let start = try #require(text.range(of: "enum SettingsPage: String"))
        let end = try #require(text[start.upperBound...].range(of: "var id: String"))
        let cases = try Regex(#"case ([a-zA-Z, ]+)\n"#)
        let pages = String(text[start.upperBound..<end.lowerBound]).matches(of: cases)
            .flatMap {
                ($0.output[1].substring ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            }
        #expect(pages.first == "general" && pages.last == "advanced", "Advanced comes last: \(pages)")
        let onPages = SettingSection.allCases.filter { $0 != .adBlocking }.map(\.rawValue)
        #expect(onPages == pages.filter(onPages.contains), "the sections in the pages' order")
        #expect(Set(onPages).isSubset(of: pages), "every section is a page: \(pages)")
    }

    @Test("Each section has its settings in the Settings screen's order")
    func sections() {
        #expect(
            SettingsCatalog.ids(in: .search, guest: false)
                == [
                    .searchEngine, .searchSuggestions, .homePage, .showContinueWatching, .showFavorites,
                    .showSentFromPhone, .showSuggestedSites, .showFrequentlyVisited, .showSavedForLater,
                    .showRecentlyClosed,
                ])
        #expect(
            SettingsCatalog.ids(in: .reading, guest: true) == [.minimumFontSize, .textSize, .boldText, .hideStickyBars])
        #expect(
            SettingsCatalog.ids(in: .reading, guest: false)
                == [.minimumFontSize, .textSize, .boldText, .hideStickyBars, .textViewer, .readAloudSpeed])
        #expect(SettingsCatalog.ids(in: .privacy, guest: true).isEmpty)
        for id in SettingID.allCases { #expect(SettingsCatalog.ids(in: id.section, guest: false).contains(id)) }
    }
}
