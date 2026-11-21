import BrowserCore
import Foundation
import Synchronization
import Testing

@testable import BrowserStore

/// A change of a stored format runs once per scope at launch (docs/storage.md, Migrations). It must keep
/// what it migrates, delete only what it names, never run twice, and never lose the old data when it
/// does not finish: the person's bookmarks and settings live nowhere else. The fixtures are written by
/// today's code (`KeepDefaults`, `BrowserStore`) into suites of their own.
@MainActor @Suite(.serialized) struct StoreMigrationsTests {
    /// A bundle id of the test's own, so every suite and number it makes is its own.
    private final class Place {
        let bundleID = "BrowserTests.migrations.\(UUID().uuidString)"
        let access = TestAccess()
        var profile: ProfilePaths { ProfilePaths(id: Profile.defaultID) }
        var keep: String { profile.keepSuiteName(bundleID: bundleID) }
        var churn: String { profile.churnSuiteName(bundleID: bundleID) }
        var hot: String { profile.hotSuiteName(bundleID: bundleID) }
        var addOnData: String { profile.addOnDataSuiteName(bundleID: bundleID) }
        var device: String { ProfilePaths.deviceSuiteName(bundleID: bundleID) }
        var lines: [String] = []

        /// Every suite a test here may make.
        var all: [String] {
            [keep, churn, hot, addOnData, device, profile.suiteName(bundleID: bundleID)]
                + profile.swiftDataSuiteNames(bundleID: bundleID)
                + ProfilePaths.swiftDataDeviceSuiteNames(bundleID: bundleID)
        }

        /// The suites that exist, as the launch lists `Library/Preferences`.
        var existing: Set<String> { Set(all.filter { access.domain($0)?.isEmpty == false }) }

        func domain(_ suite: String) -> [String: Any]? { access.domain(suite) }

        /// Whether `suite` holds nothing: a removed suite reads as empty in the process that removed it.
        func isGone(_ suite: String) -> Bool { access.domain(suite)?.isEmpty != false }

        func launch(_ format: StoreFormat = .app) -> [StoreScope: StoreMigrations.Outcome] {
            StoreMigrations.runAtLaunch(
                suites: existing, bundleID: bundleID, format: format, access: access
            ) { lines.append($0) }
        }

        /// Today's keep suite: two bookmarks and a setting, as the app's `KeepDefaults` writes them.
        func writeKeep() throws -> [BackupBookmark] {
            let keep = try #require(KeepDefaults(suite: keep, copyFile: nil))
            let bookmarks = [
                BackupBookmark(
                    id: BookmarkID.uuid(1), title: "A", url: URL(string: "https://a.example/")!, isFavorite: true,
                    dateAdded: Date(timeIntervalSinceReferenceDate: 800_000_000)),
                BackupBookmark(
                    id: BookmarkID.uuid(2), title: "B", url: URL(string: "https://b.example/")!, isFavorite: false,
                    dateAdded: Date(timeIntervalSinceReferenceDate: 800_000_100)),
            ]
            #expect(keep.save(try #require(BookmarkRows.encode(bookmarks)), forKey: StoreStepTemplate.oldList))
            #expect(keep.save(true, forKey: StoreStepTemplate.oldSetting))
            #expect(keep.save(false, forKey: "settings.blockAds"))
            return bookmarks
        }

        /// Today's churn and hot suites: three visits and a tab, as the app's store writes them.
        @MainActor func writeChurn() {
            let store = BrowserStore.open(suites: .init(churn: churn, hot: hot, addOnData: addOnData))
            for n in 1...3 {
                store.recordVisit(title: "Page \(n)", url: URL(string: "https://a.example/\(n)")!)
            }
            let tab = SavedSession.Tab(id: UUID(), url: URL(string: "https://a.example/1")!, title: "Page 1", opened: 0)
            store.saveSession(SavedSession(tabs: [tab], selected: tab.id))
            store.flush()
        }

        deinit {
            for suite in all { UserDefaults.standard.removePersistentDomain(forName: suite) }
        }
    }

    /// A step's suites: a profile's keep suite, nothing of the device.
    private let keepOfProfile: @Sendable (StoreScope, String) -> [String] = { scope, bundle in
        guard case .profile(let id) = scope else { return [] }
        return [ProfilePaths(id: id).keepSuiteName(bundleID: bundle)]
    }

    /// This build's number, which the template and the made-up steps below start from.
    private let today = StoreFormat.app.current

    /// A format of a later build: today's steps, then `step` from today's number to the next.
    private func later(_ step: StoreStep) -> StoreFormat {
        StoreFormat(current: today + 1, steps: StoreFormat.app.steps + [step])
    }

    @Test("The app's format has a step for every number up to its current one")
    func appFormatIsWhole() {
        #expect(StoreFormat.app.isWhole)
        #expect(
            !StoreFormat(current: today + 1, steps: StoreFormat.app.steps).isWhole, "the next step would be missing")
    }

    @Test("The scopes are the device and each profile with a suite, by id; nothing else is taken for one")
    func scopesFound() {
        let bundle = "b"
        let suites: Set<String> = [
            "b.device", "b.p.default.keep", "b.p.0000000a.churn", "b.p.0000000a.addons3", "b.p.0000000b.store1",
            "b.p.guest.keep", "b.p.nothex12.keep", "other.p.0000000c.keep", "b.probe.1",
        ]
        #expect(
            StoreScope.found(in: suites, bundleID: bundle)
                == [.device, .profile("0000000a"), .profile("0000000b"), .profile("default")])
        #expect(StoreScope.profile("0000000a").hasData(in: suites, bundleID: bundle))
        #expect(!StoreScope.profile("0000000c").hasData(in: suites, bundleID: bundle))
        #expect(!StoreScope.profile("0000000").hasData(in: ["b.p.0000000a.keep"], bundleID: bundle))
    }

    // MARK: The real steps

    @Test("A fresh install has no data: each scope gets this build's number and nothing runs")
    func freshInstall() {
        let place = Place()
        #expect(place.launch() == [.device: .new])
        #expect(place.access.format(forKey: StoreScope.device.formatKey) == StoreFormat.app.current)
        #expect(place.lines.isEmpty)
    }

    @Test("An install of the SwiftData builds (format 1, no number) drops their suites and keeps today's")
    func swiftDataInstall() throws {
        let place = Place()
        let bookmarks = try place.writeKeep()
        let keepBefore = try #require(place.domain(place.keep))
        for suite in place.profile.swiftDataSuiteNames(bundleID: place.bundleID).prefix(2)
            + ProfilePaths.swiftDataDeviceSuiteNames(bundleID: place.bundleID).prefix(1)
        {
            place.access.setDomain(["segment": Data([1, 2, 3])], forSuite: suite)
        }
        let outcomes = place.launch()
        #expect(
            outcomes == [.device: .migrated(from: 1, to: today), .profile("default"): .migrated(from: 1, to: today)])
        for suite in place.profile.swiftDataSuiteNames(bundleID: place.bundleID)
            + ProfilePaths.swiftDataDeviceSuiteNames(bundleID: place.bundleID)
        {
            #expect(place.isGone(suite), "the SwiftData store's suites go")
        }
        #expect((place.domain(place.keep) as NSDictionary?)?.isEqual(to: keepBefore) == true, "a drop names its suites")
        let reopened = try #require(KeepDefaults(suite: place.keep, copyFile: nil))
        #expect(reopened.storedList(forKey: StoreStepTemplate.oldList, decode: BookmarkRows.decode) == bookmarks)
        #expect(place.access.format(forKey: "storage.format.p.default") == today)
        #expect(place.lines.contains { $0.contains("format 1 to 2, dropped, starting empty") })
    }

    @Test("An install at today's number on the device, profiles without one, only records each profile's number")
    func todaysInstall() throws {
        let place = Place()
        _ = try place.writeKeep()
        place.writeChurn()
        place.access.setFormat(today, forKey: StoreScope.device.formatKey)
        let before = place.all.map { place.domain($0) as NSDictionary? }
        #expect(place.launch() == [.device: .current, .profile("default"): .current])
        #expect(place.access.format(forKey: StoreScope.profile("default").formatKey) == today)
        #expect(place.all.map { place.domain($0) as NSDictionary? } == before, "nothing of the data changes")
        #expect(place.lines.isEmpty)
    }

    /// What a build before 2026-11-16 wrote: Touch Surface set to Move Pointer, and two sites, one
    /// with Pointer stored as "cursor". Today's code can no longer write either, so the old JSON is
    /// written as it was, through today's `KeepDefaults`.
    private func writeOldPointerChoices(_ place: Place) throws {
        let keep = try #require(KeepDefaults(suite: place.keep, copyFile: nil))
        #expect(keep.save("movePointer", forKey: "settings.touchSurface"))
        let sites = #"{"entries":[{"p":"cursor","s":"a.example","t":150},{"p":"smartFocus","s":"b.example"}]}"#
        #expect(keep.save(Data(sites.utf8), forKey: "settings.sitePreferences"))
        #expect(keep.save(false, forKey: "settings.blockAds"))
    }

    @Test("Pointer Mode's rename (2 to 3) keeps the profile's choice and each site's; the new code reads them")
    func pointerModeRenamed() throws {
        let place = Place()
        try writeOldPointerChoices(place)
        place.access.setFormat(2, forKey: StoreScope.device.formatKey)
        #expect(place.launch()[.profile("default")] == .migrated(from: 2, to: today))
        let reopened = try #require(KeepDefaults(suite: place.keep, copyFile: nil))
        #expect(reopened.string(forKey: "settings.pointerMode") == PointerMode.pointer.rawValue)
        #expect(reopened.object(forKey: "settings.touchSurface") == nil)
        let sites = try #require(
            reopened.storedList(forKey: "settings.sitePreferences") {
                ListJSON.decode(SitePreferenceList.self, from: $0)
            })
        #expect(
            sites.preferences(forSite: "a.example")
                == SitePreferences(site: "a.example", pointer: .pointer, textSize: 150))
        #expect(sites.preferences(forSite: "b.example").pointer == .smartFocus)
        #expect(reopened.object(forKey: "settings.blockAds") as? Bool == false, "what the step does not name stays")
        #expect(reopened.findings.isEmpty, "the rewritten list passes its checksum")
        #expect(place.lines.contains { $0.contains("profile default: format 2 to 3, migrated") })
    }

    @Test("Pointer Mode's rename maps each Touch Surface value, keeps a Pointer Mode already set, drops an unknown one")
    func pointerModeValues() {
        func renamed(_ domain: [String: Any]) -> [String: Any] {
            var domain = domain
            PointerModeRename.apply(to: &domain)
            return domain
        }
        for (old, new) in ["links": "smartFocus", "movePointer": "pointer", "clicksOnly": "clicksOnly"] {
            #expect(renamed(["settings.touchSurface": old]) as NSDictionary == ["settings.pointerMode": new])
            #expect(PointerMode(rawValue: new) != nil, "\(new) is a Pointer Mode this build reads")
        }
        #expect(
            renamed(["settings.touchSurface": "links", "settings.pointerMode": "clicksOnly"]) as NSDictionary
                == ["settings.pointerMode": "clicksOnly"], "a halfway run's value, or a newer choice, stays")
        #expect(renamed(["settings.touchSurface": "scroll"]).isEmpty, "unknown: the default, as it read before")
        #expect(renamed(["settings.blockAds": true]) as NSDictionary == ["settings.blockAds": true])
    }

    @Test("Pointer Mode's rename gives the same result run again, halfway, and leaves a damaged list alone")
    func pointerModeRenameIsIdempotent() throws {
        let place = Place()
        try writeOldPointerChoices(place)
        let original = try #require(place.domain(place.keep))
        var once = original
        PointerModeRename.apply(to: &once)
        #expect(once["settings.sitePreferences"] as? Data != original["settings.sitePreferences"] as? Data)
        var twice = once
        PointerModeRename.apply(to: &twice)
        #expect(twice as NSDictionary == once as NSDictionary)
        var halfway = original.merging(once) { old, _ in old }
        PointerModeRename.apply(to: &halfway)
        #expect(halfway as NSDictionary == once as NSDictionary)
        var damaged = try #require(original["settings.sitePreferences"] as? Data)
        damaged[damaged.count - 1] ^= 0xFF
        var broken = original
        broken["settings.sitePreferences"] = damaged
        PointerModeRename.apply(to: &broken)
        #expect(broken["settings.sitePreferences"] as? Data == damaged, "never replaced by an empty or partial list")
        #expect(broken["settings.pointerMode"] as? String == "pointer")
    }

    /// What a build before 2026-11-21 wrote: two rules the guard stopped, as the old
    /// `DisabledAdvancedRules` encoded them, beside a setting. Today's code writes no such list.
    private func writeOldGuardStops(_ place: Place) throws {
        let keep = try #require(KeepDefaults(suite: place.keep, copyFile: nil))
        let stops =
            #"{"entries":[{"rule":"0123456789abcdef","site":"a.example"},{"rule":"fedcba9876543210","site":"b.example"}]}"#
        #expect(keep.save(Data(stops.utf8), forKey: "blocking.disabledAdvancedRules"))
        #expect(keep.save(false, forKey: "settings.blockAds"))
    }

    /// A stop was a page's verdict, which the page can arrange: kept, it would hold a rule off on
    /// that site after the update too.
    @Test("The guard's stored stops (3 to 4) go, unread, the same run once or twice; the rest stays")
    func guardStopsDropped() throws {
        let place = Place()
        try writeOldGuardStops(place)
        place.access.setFormat(3, forKey: StoreScope.device.formatKey)
        #expect(place.launch()[.profile("default")] == .migrated(from: 3, to: 4))
        let reopened = try #require(KeepDefaults(suite: place.keep, copyFile: nil))
        #expect(reopened.object(forKey: "blocking.disabledAdvancedRules") == nil, "the stored verdicts are gone")
        #expect(reopened.object(forKey: "settings.blockAds") as? Bool == false, "what the step does not name stays")
        #expect(place.lines.contains { $0.contains("profile default: format 3 to 4, migrated") })
        guard case .migrate(let change) = StoreStep.guardStopsDropped.change else {
            Issue.record("the step should remove one key, not drop the keep suite")
            return
        }
        let once = try #require(place.domain(place.keep))
        var again = [place.keep: once]
        try change(&again)
        #expect(again[place.keep] as NSDictionary? == once as NSDictionary, "run again, it changes nothing")
    }

    // MARK: The template

    @Test("Template: a migrate step moves today's list and setting; the new code reads what the old code wrote")
    func templateMigrates() throws {
        let place = Place()
        let bookmarks = try place.writeKeep()
        place.writeChurn()
        place.access.setFormat(today, forKey: StoreScope.device.formatKey)
        let churnBefore = place.domain(place.churn) as NSDictionary?
        let format = later(StoreStepTemplate.migrate)
        #expect(
            place.launch(format) == [
                .device: .migrated(from: today, to: today + 1),
                .profile("default"): .migrated(from: today, to: today + 1),
            ])
        let reopened = try #require(KeepDefaults(suite: place.keep, copyFile: nil))
        #expect(reopened.storedList(forKey: StoreStepTemplate.newList, decode: BookmarkRows.decode) == bookmarks)
        #expect(reopened.object(forKey: StoreStepTemplate.oldList) == nil)
        #expect(reopened.bool(forKey: StoreStepTemplate.newSetting))
        #expect(reopened.object(forKey: StoreStepTemplate.oldSetting) == nil)
        #expect(reopened.object(forKey: "settings.blockAds") as? Bool == false, "what the step does not name stays")
        #expect(reopened.findings.isEmpty, "the moved blob passes its checksum under its new key")
        #expect(
            place.domain(place.churn) as NSDictionary? == churnBefore, "a suite the step does not name is not touched")
        #expect(place.access.format(forKey: StoreScope.profile("default").formatKey) == today + 1)
        #expect(place.lines.contains { $0.contains("profile default: format \(today) to \(today + 1), migrated") })
    }

    @Test("Template: the step gives the same result run again on its own result and on a halfway state")
    func templateIsIdempotent() throws {
        let place = Place()
        _ = try place.writeKeep()
        guard case .migrate(let change) = StoreStepTemplate.migrate.change else {
            Issue.record("the template migrates")
            return
        }
        let original = try #require(place.domain(place.keep))
        var once = [place.keep: original]
        try change(&once)
        var twice = once
        try change(&twice)
        #expect((twice[place.keep] as NSDictionary?) == (once[place.keep] as NSDictionary?))
        // A kill after the write and before the number: the old keys and the new ones both there.
        var halfway = [place.keep: original.merging(once[place.keep] ?? [:]) { old, _ in old }]
        try change(&halfway)
        #expect((halfway[place.keep] as NSDictionary?) == (once[place.keep] as NSDictionary?))
    }

    @Test("Template: a list that does not open stays where it is, for the stores to keep, and the rest moves")
    func templateKeepsDamaged() throws {
        let place = Place()
        _ = try place.writeKeep()
        place.access.setFormat(today, forKey: StoreScope.device.formatKey)
        var domain = try #require(place.domain(place.keep))
        var damaged = try #require(domain[StoreStepTemplate.oldList] as? Data)
        damaged[damaged.count - 1] ^= 0xFF
        domain[StoreStepTemplate.oldList] = damaged
        place.access.setDomain(domain, forSuite: place.keep)
        #expect(
            place.launch(later(StoreStepTemplate.migrate))[.profile("default")] == .migrated(from: today, to: today + 1)
        )
        let after = try #require(place.domain(place.keep))
        #expect(after[StoreStepTemplate.oldList] as? Data == damaged, "never replaced by an empty or partial list")
        #expect(after[StoreStepTemplate.newList] == nil)
        #expect(after[StoreStepTemplate.newSetting] as? Bool == true)
    }

    @Test("Template: a drop step empties what it names and keeps the rest; the store then opens empty")
    func templateDrops() throws {
        let place = Place()
        let bookmarks = try place.writeKeep()
        place.writeChurn()
        place.access.setFormat(today, forKey: StoreScope.device.formatKey)
        #expect(
            place.launch(later(StoreStepTemplate.drop))[.profile("default")] == .migrated(from: today, to: today + 1))
        #expect(place.isGone(place.churn))
        #expect(place.isGone(place.hot))
        let store = BrowserStore.open(suites: .init(churn: place.churn, hot: place.hot, addOnData: place.addOnData))
        #expect(store.historyCount() == 0)
        #expect(store.session() == nil)
        let keep = try #require(KeepDefaults(suite: place.keep, copyFile: nil))
        #expect(keep.storedList(forKey: StoreStepTemplate.oldList, decode: BookmarkRows.decode) == bookmarks)
        #expect(
            place.lines.contains { $0.contains("dropped, starting empty (the churn lists changed shape; not kept)") })
    }

    // MARK: Once, and safe when it does not finish

    private final class Count: Sendable {
        let value = Mutex(0)
    }

    @Test("A step runs once: the next launch finds the new number and runs nothing")
    func runsOnce() throws {
        let place = Place()
        _ = try place.writeKeep()
        place.access.setFormat(today, forKey: StoreScope.device.formatKey)
        let count = Count()
        let step = StoreStep(
            from: today, why: "counted",
            suites: keepOfProfile,
            change: .migrate { suites in
                count.value.withLock { $0 += 1 }
                for name in suites.keys { suites[name]?["settings.counted"] = true }
            })
        #expect(place.launch(later(step))[.profile("default")] == .migrated(from: today, to: today + 1))
        #expect(place.launch(later(step)) == [.device: .current, .profile("default"): .current])
        #expect(count.value.withLock { $0 } == 1)
    }

    @Test("A step that throws keeps the old data and the number, and the next launch tries again")
    func throwingStepKeepsData() throws {
        struct Unreadable: Error {}
        let place = Place()
        _ = try place.writeKeep()
        place.access.setFormat(today, forKey: StoreScope.device.formatKey)
        place.access.setFormat(today, forKey: StoreScope.profile("default").formatKey)
        let before = try #require(place.domain(place.keep))
        let step = StoreStep(
            from: today, why: "throws",
            suites: keepOfProfile,
            change: .migrate { suites in
                suites.removeAll()
                throw Unreadable()
            })
        guard case .failed(at: today, _) = place.launch(later(step))[.profile("default")] else {
            Issue.record("the step did not finish")
            return
        }
        #expect((place.domain(place.keep) as NSDictionary?)?.isEqual(to: before) == true)
        #expect(place.access.format(forKey: StoreScope.profile("default").formatKey) == today)
        #expect(place.lines.contains { $0.contains("did not finish") && $0.contains("data and number stay") })
        // Fixed in the next build: the same data migrates.
        #expect(
            place.launch(later(StoreStepTemplate.migrate))[.profile("default")] == .migrated(from: today, to: today + 1)
        )
    }

    @Test("A write that does not read back puts the old data back and leaves the number")
    func writeNotReadBack() throws {
        let place = Place()
        _ = try place.writeKeep()
        place.access.setFormat(today, forKey: StoreScope.device.formatKey)
        let before = try #require(place.domain(place.keep))
        // The keep suite's write is lost; a suite the step adds lands.
        place.access.losesWrites = [place.keep]
        let moved = place.profile.suiteName(bundleID: place.bundleID)
        let step = StoreStep(
            from: today, why: "split",
            suites: { scope, bundle in
                guard case .profile(let id) = scope else { return [] }
                let paths = ProfilePaths(id: id)
                return [paths.keepSuiteName(bundleID: bundle), paths.suiteName(bundleID: bundle)]
            },
            change: .migrate { suites in
                let keep = suites.keys.first { $0.hasSuffix(".keep") } ?? ""
                suites[moved] = ["settings.blockAds": suites[keep]?["settings.blockAds"] ?? true]
                suites[keep]?["settings.blockAds"] = nil
            })
        guard case .failed(at: today, let reason) = place.launch(later(step))[.profile("default")] else {
            Issue.record("the step did not finish")
            return
        }
        #expect(reason.contains("read back"))
        #expect((place.domain(place.keep) as NSDictionary?)?.isEqual(to: before) == true)
        #expect(place.isGone(moved), "what the step had written goes again")
        #expect(place.access.format(forKey: StoreScope.profile("default").formatKey) == today)
    }

    @Test("A step's result past a suite's cap is not written; a step may not write a suite it does not name")
    func capAndStrays() throws {
        let place = Place()
        _ = try place.writeKeep()
        place.access.setFormat(today, forKey: StoreScope.device.formatKey)
        let before = try #require(place.domain(place.keep))
        let keepOnly = keepOfProfile
        let large = StoreStep(
            from: today, why: "too large", suites: keepOnly,
            change: .migrate { suites in
                for name in suites.keys { suites[name]?["blob"] = Data(count: StoreMigrations.maxSuiteBytes) }
            })
        guard case .failed(_, let reason) = place.launch(later(large))[.profile("default")] else {
            Issue.record("a suite past its cap would end the app at 1 MB")
            return
        }
        #expect(reason.contains("cap"))
        let stray = StoreStep(
            from: today, why: "stray", suites: keepOnly,
            change: .migrate { suites in suites["elsewhere"] = ["x": 1] })
        guard case .failed(_, let why) = place.launch(later(stray))[.profile("default")] else {
            Issue.record("a step must stay inside the suites it names")
            return
        }
        #expect(why.contains("does not name"))
        #expect((place.domain(place.keep) as NSDictionary?)?.isEqual(to: before) == true)
        #expect(UserDefaults.standard.persistentDomain(forName: "elsewhere") == nil)
    }

    @Test("A newer build's number is left as it is, with its data, and never lowered")
    func newerLeftAlone() throws {
        let place = Place()
        _ = try place.writeKeep()
        place.access.setFormat(today, forKey: StoreScope.device.formatKey)
        place.access.setFormat(5, forKey: StoreScope.profile("default").formatKey)
        let before = try #require(place.domain(place.keep))
        #expect(place.launch()[.profile("default")] == .newer(5))
        #expect(place.access.format(forKey: StoreScope.profile("default").formatKey) == 5)
        #expect((place.domain(place.keep) as NSDictionary?)?.isEqual(to: before) == true)
        #expect(place.lines.contains { $0.contains("newer than this build's") })
    }

    @Test("A profile made in this run gets this build's number, and a deleted one's number goes")
    func stampAndForget() {
        let place = Place()
        let scope = StoreScope.profile("0000000a")
        StoreMigrations.stampIfNew(scope, access: place.access)
        #expect(place.access.format(forKey: scope.formatKey) == StoreFormat.app.current)
        place.access.setFormat(1, forKey: scope.formatKey)
        StoreMigrations.stampIfNew(scope, access: place.access)
        #expect(place.access.format(forKey: scope.formatKey) == 1, "a number already there is the data's own")
        StoreMigrations.forget(scope, access: place.access)
        #expect(place.access.format(forKey: scope.formatKey) == nil)
    }
}

/// The suites through `UserDefaults`, as the app has them, with the numbers kept apart from the test
/// process's standard suite; `losesWrites` drops the writes to those suites, as a write that does
/// not reach the disk would.
final class TestAccess: StoreAccess {
    private let defaults = DefaultsAccess()
    var numbers: [String: Int] = [:]
    var losesWrites: Set<String> = []

    func domain(_ suite: String) -> [String: Any]? { defaults.domain(suite) }
    func setDomain(_ domain: [String: Any], forSuite suite: String) {
        guard !losesWrites.contains(suite) else { return }
        defaults.setDomain(domain, forSuite: suite)
    }
    func removeDomain(_ suite: String) { defaults.removeDomain(suite) }
    func format(forKey key: String) -> Int? { numbers[key] }
    func setFormat(_ format: Int?, forKey key: String) { numbers[key] = format }
}
