import Foundation
import Testing

@testable import BrowserCore

/// The iCloud key-value store in memory. `trapsOnUse` stands in for a store that must not be
/// touched (no account): any access fails the test.
final class MemoryICloud: ICloudStore {
    var values: [String: Data] = [:]
    var trapsOnUse = false

    func data(forKey key: String) -> Data? {
        if trapsOnUse { Issue.record("read \(key) while iCloud is unavailable") }
        return values[key]
    }
    func set(_ data: Data, forKey key: String) {
        if trapsOnUse { Issue.record("wrote \(key) while iCloud is unavailable") }
        values[key] = data
    }
    func remove(forKey key: String) {
        if trapsOnUse { Issue.record("removed \(key) while iCloud is unavailable") }
        values[key] = nil
    }
    var keys: [String] {
        if trapsOnUse { Issue.record("listed the keys while iCloud is unavailable") }
        return Array(values.keys)
    }
}

/// One Apple TV: its profiles, each a `MemoryProfile`, and what the engine remembers.
@MainActor final class MemoryTV: ICloudSyncHost {
    var list: [Profile]
    var places: [String: MemoryProfile] = [:]
    var openProfileID: String?
    var state = ICloudSyncState()
    var lines: [String] = []
    var reopened = 0
    var applied: [(ICloudUnit, String)] = []
    var room = ProfileList.maxOthers

    init(profiles: [Profile] = [Profile(id: Profile.defaultID, name: "Me", avatar: ProfileAvatar(symbol: 0, color: 0))])
    {
        list = profiles
        for profile in profiles { places[profile.id] = MemoryProfile() }
    }

    var profiles: [Profile] { list }
    func target(for id: String) -> any BackupSource & BackupSink {
        if let place = places[id] { return place }
        let place = MemoryProfile()
        places[id] = place
        return place
    }
    func unreadableKeys(of id: String) -> Set<String> { [] }
    var restoreContext: RestoreContext { RestoreContext() }
    func addProfile(_ id: String, name: String, avatar: ProfileAvatar) -> Bool {
        guard list.count - 1 < room else { return false }
        list.append(Profile(id: id, name: name, avatar: avatar))
        places[id] = MemoryProfile()
        return true
    }
    func updateProfile(_ id: String, name: String, avatar: ProfileAvatar) {
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        list[index].name = name
        list[index].avatar = avatar
    }
    func didApply(_ unit: ICloudUnit, to id: String, report: SectionReport?) { applied.append((unit, id)) }
    func reopenOpenProfile() { reopened += 1 }
    var recentlyDeleted: [DeletedProfile] = []
    /// What another TV's deletion deleted here.
    var deletedForGood: [String] = []
    func deleteProfile(_ id: String) {
        deletedForGood.append(id)
        list.removeAll { $0.id == id }
        places[id] = nil
    }
    /// Deletes `id` as Settings does: it leaves the list and waits under Recently Deleted.
    func delete(_ id: String, at time: Int) {
        guard let profile = list.first(where: { $0.id == id }) else { return }
        list.removeAll { $0.id == id }
        recentlyDeleted.append(DeletedProfile(profile: profile, deleted: time))
    }
    /// Restore, as Settings does it.
    func restore(_ id: String, sync: ICloudSync) {
        guard let entry = recentlyDeleted.first(where: { $0.id == id }) else { return }
        recentlyDeleted.removeAll { $0.id == id }
        list.append(entry.profile)
        sync.profileRestored(id)
    }
    func loadState() -> ICloudSyncState { state }
    func saveState(_ state: ICloudSyncState) { self.state = state }
    func log(_ line: String) { lines.append(line) }

    var me: MemoryProfile { places[Profile.defaultID]! }
}

private let day = Date(timeIntervalSinceReferenceDate: 800_000_000)

private func bookmark(_ number: Int, _ address: String, favorite: Bool = false) -> BackupBookmark {
    BackupBookmark(
        id: BookmarkID.uuid(number), title: "Page \(number)", url: URL(string: address)!, isFavorite: favorite,
        dateAdded: day)
}

@MainActor private func setBookmarks(_ marks: [BackupBookmark], in profile: MemoryProfile) {
    profile.stored[BackupKeys.bookmarks] = BookmarkRows.encode(marks)
}

@MainActor private func bookmarks(of profile: MemoryProfile) -> [String] {
    (BookmarkRows.decode(profile.stored[BackupKeys.bookmarks] as? Data) ?? []).map(\.url.absoluteString)
}

private let bookmarksKey = ICloudKeys.key(Profile.defaultID, .bookmarks)!

/// A record as another TV would have written it.
private func record(_ content: ICloudContent, key: String, at time: Int) -> Data {
    ICloudRecords.encode(content, key: key, time: time)
}

@MainActor private func engine(_ tv: MemoryTV, _ cloud: MemoryICloud, at time: Int = 1_000) -> ICloudSync {
    let sync = ICloudSync(store: cloud, host: tv)
    sync.now = { time }
    return sync
}

private func problem(_ result: Result<ICloudRecord, ICloudProblem>) -> ICloudProblem? {
    if case .failure(let problem) = result { return problem }
    return nil
}

private func sha(_ text: String) -> String { RuleListIdentifier.sha256(Data(text.utf8)) }

@MainActor
@Suite("iCloud sync of the keep data")
struct ICloudSyncTests {
    // MARK: Keys

    @Test("Every key is under the app's one name, and Guest has none")
    func keys() {
        // Another app given the same App ID later must not meet our keys (owner, 2026-11-12).
        for unit in ICloudUnit.allCases {
            #expect(ICloudKeys.key(Profile.defaultID, unit)?.hasPrefix("webbrowser.") == true)
            #expect(ICloudKeys.key("0000000a", unit).flatMap(ICloudKeys.parse)?.unit == unit)
            #expect(ICloudKeys.key(Profile.guestID, unit) == nil, "Guest writes nothing, iCloud included")
        }
        #expect(ICloudKeys.parse("webbrowser.p.guest.settings") == nil)
        #expect(ICloudKeys.parse("other.p.default.settings") == nil)
        #expect(ICloudKeys.parse("webbrowser.p.default.history") == nil, "history never syncs")
    }

    // MARK: Both directions

    @Test("A bookmark made on one TV reaches the other, its profiles included")
    func roundTrip() {
        let cloud = MemoryICloud()
        let kids = Profile(id: "0000000a", name: "Kids", avatar: ProfileAvatar(symbol: 1, color: 2))
        let first = MemoryTV(profiles: [MemoryTV().list[0], kids])
        setBookmarks([bookmark(1, "https://news.example/")], in: first.me)
        setBookmarks([bookmark(1, "https://cartoons.example/")], in: first.places[kids.id]!)
        engine(first, cloud).sync()

        let second = MemoryTV()
        engine(second, cloud).sync()
        #expect(bookmarks(of: second.me) == ["https://news.example/"])
        #expect(second.list.map(\.name) == ["Me", "Kids"], "a profile only in iCloud is made here, with its id")
        #expect(bookmarks(of: second.places[kids.id]!) == ["https://cartoons.example/"])
    }

    @Test("Joining loses nothing: the first contact merges both sides and writes the merge back")
    func firstContactMerges() {
        let cloud = MemoryICloud()
        let first = MemoryTV()
        setBookmarks([bookmark(1, "https://a.example/")], in: first.me)
        engine(first, cloud).sync()

        let second = MemoryTV()
        setBookmarks([bookmark(1, "https://b.example/")], in: second.me)
        engine(second, cloud).sync()
        #expect(Set(bookmarks(of: second.me)) == ["https://a.example/", "https://b.example/"])

        engine(first, cloud, at: 2_000).sync()
        #expect(
            Set(bookmarks(of: first.me)) == ["https://a.example/", "https://b.example/"],
            "the merge went back to iCloud, so the first TV gets the second's bookmark too")
    }

    @Test("A deletion on one TV reaches the other: after the first contact iCloud's list is the list")
    func replaceAfterFirstContact() {
        let cloud = MemoryICloud()
        let first = MemoryTV()
        setBookmarks([bookmark(1, "https://a.example/"), bookmark(2, "https://b.example/")], in: first.me)
        let firstSync = engine(first, cloud)
        firstSync.sync()
        let second = MemoryTV()
        let secondSync = engine(second, cloud)
        secondSync.sync()
        #expect(bookmarks(of: second.me).count == 2)

        setBookmarks([bookmark(1, "https://a.example/")], in: first.me)
        firstSync.now = { 2_000 }
        firstSync.sync()
        secondSync.now = { 3_000 }
        secondSync.sync()
        #expect(bookmarks(of: second.me) == ["https://a.example/"])
    }

    @Test("When both TVs changed a unit, the later change wins and the earlier is lost")
    func lastWriterWins() {
        let cloud = MemoryICloud()
        let first = MemoryTV()
        setBookmarks([bookmark(1, "https://a.example/")], in: first.me)
        let firstSync = engine(first, cloud)
        firstSync.sync()
        let second = MemoryTV()
        let secondSync = engine(second, cloud)
        secondSync.sync()

        // The first TV writes its change at 2,000; the second TV changed its own at 3,000, later.
        setBookmarks([bookmark(1, "https://a.example/"), bookmark(2, "https://first.example/")], in: first.me)
        firstSync.now = { 2_000 }
        firstSync.sync()
        setBookmarks([bookmark(1, "https://a.example/"), bookmark(2, "https://second.example/")], in: second.me)
        secondSync.now = { 3_000 }
        secondSync.sync()
        #expect(bookmarks(of: second.me).contains("https://second.example/"), "this TV's later change stays")
        firstSync.now = { 4_000 }
        firstSync.sync()
        #expect(
            !bookmarks(of: first.me).contains("https://first.example/"),
            "the earlier change is the one lost: the unit is the last-writer-wins unit")

        // And the other way: a change here older than iCloud's gives way.
        setBookmarks([bookmark(3, "https://old.example/")], in: second.me)
        secondSync.now = { 5_000 }
        secondSync.sync()  // seen at 5,000, written at 5,000
        setBookmarks([bookmark(1, "https://a.example/"), bookmark(4, "https://newer.example/")], in: first.me)
        firstSync.now = { 6_000 }
        firstSync.sync()
        secondSync.now = { 7_000 }
        secondSync.sync()
        #expect(bookmarks(of: second.me).contains("https://newer.example/"))
    }

    // MARK: The open profile

    @Test("A change for the open profile waits for its next opening, then lands before it is read")
    func openProfileWaits() {
        let cloud = MemoryICloud()
        let first = MemoryTV()
        setBookmarks([bookmark(1, "https://a.example/")], in: first.me)
        let firstSync = engine(first, cloud)
        firstSync.sync()
        let second = MemoryTV()
        let secondSync = engine(second, cloud)
        secondSync.sync()

        setBookmarks([bookmark(1, "https://a.example/"), bookmark(2, "https://b.example/")], in: first.me)
        firstSync.now = { 2_000 }
        firstSync.sync()
        second.openProfileID = Profile.defaultID
        let status = secondSync.sync()
        // Its libraries hold the old list in memory and would write it back over a change made
        // under them.
        #expect(status.waiting == [.bookmarks])
        #expect(bookmarks(of: second.me) == ["https://a.example/"])
        #expect(second.reopened == 0, "after the first contact a change waits; it does not reopen the profile")
        secondSync.sync(opening: Profile.defaultID)
        #expect(bookmarks(of: second.me) == ["https://a.example/", "https://b.example/"])
    }

    @Test("The open profile's first contact opens it again at once, so a new TV fills in")
    func openProfileFirstContactReopens() {
        let cloud = MemoryICloud()
        let first = MemoryTV()
        setBookmarks([bookmark(1, "https://a.example/")], in: first.me)
        engine(first, cloud).sync()
        let second = MemoryTV()
        second.openProfileID = Profile.defaultID
        engine(second, cloud).sync()
        #expect(second.reopened == 1)
    }

    // MARK: Damaged and newer

    @Test("A value a newer build wrote is never written over, and never applied")
    func newerNeverOverwritten() {
        let tv = MemoryTV()
        setBookmarks([bookmark(1, "https://mine.example/")], in: tv.me)
        var newer = record(ICloudContent.read(.bookmarks, of: tv.me, profile: tv.list[0]), key: bookmarksKey, at: 9)
        // A blob format version this build does not know.
        newer[4] = 2
        let cloud = MemoryICloud()
        cloud.values[bookmarksKey] = newer
        let status = engine(tv, cloud).sync()
        #expect(cloud.values[bookmarksKey] == newer, "an older build that wrote over it would lose a newer one's data")
        #expect(status.unreadable.contains(.init(profile: Profile.defaultID, unit: .bookmarks)))
        #expect(bookmarks(of: tv.me) == ["https://mine.example/"])
        #expect(tv.lines.contains { $0.contains("newer build") })

        // The record's own `v` above this build's reads as newer too.
        let json = #"{"v":2,"t":1,"d":"x","c":{}}"#
        let blob = CompactBlob.encode(Data(json.utf8), codec: .lzma, key: bookmarksKey)
        #expect(problem(ICloudRecords.decode(blob, key: bookmarksKey)) == .newer)
    }

    @Test("A damaged value is ignored, logged once and left as it is")
    func damagedIgnored() {
        let tv = MemoryTV()
        setBookmarks([bookmark(1, "https://mine.example/")], in: tv.me)
        var damaged = record(ICloudContent(), key: bookmarksKey, at: 9)
        damaged[damaged.count - 1] ^= 0xFF
        let cloud = MemoryICloud()
        cloud.values[bookmarksKey] = damaged
        let sync = engine(tv, cloud)
        sync.sync()
        sync.sync()
        #expect(cloud.values[bookmarksKey] == damaged)
        #expect(bookmarks(of: tv.me) == ["https://mine.example/"])
        #expect(tv.lines.filter { $0.contains("damaged") }.count == 1, "each finding is logged once a run")
        // A value moved under another key fails its checksum: the key is in the CRC.
        let moved = record(
            ICloudContent.read(.settings, of: tv.me, profile: tv.list[0]), key: "webbrowser.p.default.settings", at: 1)
        #expect(problem(ICloudRecords.decode(moved, key: bookmarksKey)) == .damaged)
    }

    @Test("Rows another build wrote differently are dropped one by one, not their unit")
    func lossyRows() throws {
        let json = #"""
            {"v":1,"t":1,"d":"x","c":{"bookmarks":{"v":1,"r":[{"n":1,"u":"https://a.example/","t":"A","d":1},{"n":"two"}]}}}
            """#
        let blob = CompactBlob.encode(Data(json.utf8), codec: .lzma, key: bookmarksKey)
        let read = try ICloudRecords.decode(blob, key: bookmarksKey).get()
        #expect(read.c.bookmarkList?.map(\.url.absoluteString) == ["https://a.example/"])
        #expect(read.c.bookmarks?.dropped == 1)
    }

    // MARK: Add-ons

    @MainActor private func script(_ id: String, code: String, enabled: Bool = true) -> InstalledUserscript {
        InstalledUserscript(
            id: id, name: "Tidy", namespace: "https://scripts.example", version: "1",
            sourceURL: "https://scripts.example/tidy.user.js", sha256: sha(code), bytes: code.utf8.count, requires: [],
            isEnabled: enabled)
    }

    @Test("An add-on record from iCloud is a code install: it waits for the TV's Install")
    func arrivingAddOnHeld() throws {
        let cloud = MemoryICloud()
        let first = MemoryTV()
        let id = UUID().uuidString
        first.me.set([script(id, code: "one()")], BackupKeys.userscripts)
        first.me.files["Userscripts/\(id)/script.user.js"] = Data("one()".utf8)
        engine(first, cloud).sync()
        #expect(
            !cloud.values.values.contains { $0.range(of: Data("one()".utf8)) != nil },
            "add-on code never goes to iCloud")

        let second = MemoryTV()
        engine(second, cloud).sync()
        let records = try #require(
            ListJSON.decode([InstalledUserscript].self, from: second.me.stored[BackupKeys.userscripts] as? Data))
        let arrived = try #require(records.first)
        // Code that came from elsewhere runs only once someone on this TV said yes, as for a restore.
        #expect(arrived.isEnabled == false)
        #expect(arrived.held == true, "the other TV's switch waits beside it for Install")
        #expect(second.me.files.isEmpty, "only the record travels; the code is fetched again and checked")
        #expect(RestoredAddOns.release(arrived).isEnabled)
    }

    /// Another TV's "Run Among the Page's Scripts" is that TV's choice, made after its warning there.
    @Test("A userscript from iCloud arrives with Run Among the Page's Scripts off; the one here keeps its own")
    func pageWorldSwitchStaysOnItsTV() throws {
        let id = UUID().uuidString
        var theirs = script(id, code: "two()", enabled: true)
        theirs.runsAmongPageScripts = true
        var remote = ICloudContent()
        remote.userscripts = [theirs]
        remote.extensions = []
        let empty = ICloudAddOns.Records(userscripts: [], extensions: [], siteRules: [])
        let arrived = try #require(ICloudAddOns.plan(remote, here: empty, firstContact: false))
        #expect(arrived.userscripts.first?.runsAmongPageScripts == nil, "a new script arrived with the switch on")

        var mine = script(id, code: "one()", enabled: true)
        mine.runsAmongPageScripts = nil
        let newCode = try #require(
            ICloudAddOns.plan(
                remote, here: ICloudAddOns.Records(userscripts: [mine], extensions: [], siteRules: []),
                firstContact: false))
        #expect(newCode.userscripts.first?.runsAmongPageScripts == nil, "new code from iCloud turned it on")

        var same = theirs
        same.runsAmongPageScripts = nil
        var local = script(id, code: "two()", enabled: true)
        local.runsAmongPageScripts = true
        remote.userscripts = [same]
        let kept = try #require(
            ICloudAddOns.plan(
                remote, here: ICloudAddOns.Records(userscripts: [local], extensions: [], siteRules: []),
                firstContact: false))
        #expect(kept.userscripts.first?.runsAmongPageScripts == true, "this TV's own choice stays")
    }

    @Test("A record already here with the same code keeps its code; new code is fetched and asked about again")
    func addOnUpdates() throws {
        let id = UUID().uuidString
        let here = ICloudAddOns.Records(
            userscripts: [script(id, code: "one()", enabled: true)], extensions: [], siteRules: [])
        var same = ICloudContent()
        same.userscripts = [script(id, code: "one()", enabled: false)]
        same.extensions = []
        let kept = try #require(ICloudAddOns.plan(same, here: here, firstContact: false))
        #expect(kept.userscripts.first?.held == nil, "approved code here stays approved")
        #expect(kept.userscripts.first?.isEnabled == false, "its switch follows the other TV")
        #expect(kept.newCodeUserscripts.isEmpty && kept.removedUserscripts.isEmpty)

        var updated = same
        updated.userscripts = [script(id, code: "two()", enabled: true)]
        let changed = try #require(ICloudAddOns.plan(updated, here: here, firstContact: false))
        #expect(changed.newCodeUserscripts == [id])
        #expect(changed.userscripts.first?.held == true && changed.userscripts.first?.isEnabled == false)

        var gone = same
        gone.userscripts = []
        #expect(try #require(ICloudAddOns.plan(gone, here: here, firstContact: false)).removedUserscripts == [id])
        #expect(
            try #require(ICloudAddOns.plan(gone, here: here, firstContact: true)).removedUserscripts.isEmpty,
            "a first contact merges: nothing here is removed")
    }

    // MARK: PINs, Guest, private tabs

    @Test("A profile with a PIN never arrives unlocked: it sends nothing, and a record saying PIN is never made")
    func pinProfiles() {
        let cloud = MemoryICloud()
        let locked = Profile(id: "0000000b", name: "Private", avatar: ProfileAvatar(symbol: 0, color: 1), hasPIN: true)
        let tv = MemoryTV(profiles: [MemoryTV().list[0], locked])
        setBookmarks([bookmark(1, "https://secret.example/")], in: tv.places[locked.id]!)
        engine(tv, cloud).sync()
        // Its verifier stays in this TV's Keychain: on another TV it would open with no lock.
        #expect(!cloud.values.keys.contains { ICloudKeys.parse($0)?.id == locked.id })

        // A record that says it has a PIN (another build's) is never made into a profile.
        var header = ICloudContent()
        header.profile = ICloudProfileRecord(name: "Private", avatar: ProfileAvatar(symbol: 0, color: 1), locked: true)
        let key = ICloudKeys.key("0000000c", .profile)!
        cloud.values[key] = record(header, key: key, at: 1)
        let other = MemoryTV()
        engine(other, cloud).sync()
        #expect(other.list.count == 1)
    }

    @Test("Setting a PIN on a synced profile removes its copy from iCloud")
    func pinRemovesCopy() {
        let cloud = MemoryICloud()
        let kids = Profile(id: "0000000a", name: "Kids", avatar: ProfileAvatar(symbol: 1, color: 2))
        let tv = MemoryTV(profiles: [MemoryTV().list[0], kids])
        let sync = engine(tv, cloud)
        sync.sync()
        #expect(cloud.values.keys.contains { ICloudKeys.parse($0)?.id == kids.id })
        tv.list[1].hasPIN = true
        sync.sync()
        #expect(!cloud.values.keys.contains { ICloudKeys.parse($0)?.id == kids.id })
    }

    @Test("Only the allowlisted keep keys reach iCloud: no tabs, cookies, PIN records or paired phones")
    func onlyAllowlisted() throws {
        let profile = fullProfile()
        profile.stored["tabs.fallback"] = Data(#"[{"u":"https://open-tab.example/"}]"#.utf8)
        profile.stored["cookie.backup"] = "wbsession=secret-cookie"
        profile.stored["remote.pairedPhones"] = "paired-phone-credential"
        profile.stored["profiles.pin"] = "pin-verifier-salt"
        let tv = MemoryTV()
        tv.places[Profile.defaultID] = profile
        let cloud = MemoryICloud()
        engine(tv, cloud).sync()
        #expect(cloud.values.count == ICloudUnit.allCases.count)
        for (key, value) in cloud.values {
            let payload = try CompactBlob.decode(value, key: key)
            let text = String(decoding: payload, as: UTF8.self)
            for planted in ["open-tab.example", "secret-cookie", "paired-phone-credential", "pin-verifier-salt"] {
                #expect(!text.contains(planted), "\(planted) reached \(key)")
            }
            #expect(!text.contains("console.log"), "add-on code reached \(key)")
            #expect(!text.contains("night"), "what an extension stored reached \(key)")
        }
    }

    // MARK: Budget

    @Test("Past the budget a unit is refused cleanly, said in the status and the log, and nothing else suffers")
    func budget() {
        let cloud = MemoryICloud()
        // Another TV's profile took nearly all of it: 880 KB of incompressible bytes.
        var random = SystemRandomNumberGenerator()
        let filler = Data((0..<(880 * 1024)).map { _ in UInt8.random(in: 0...255, using: &random) })
        cloud.values["webbrowser.p.0000000f.bookmarks"] = filler
        let tv = MemoryTV()
        setBookmarks(
            (1...2_000).map { bookmark($0, "https://site\($0).example/\(UUID().uuidString)") }, in: tv.me)
        let status = engine(tv, cloud).sync()
        #expect(cloud.values[bookmarksKey] == nil)
        #expect(status.noRoom == [.init(profile: Profile.defaultID, unit: .bookmarks)])
        #expect(tv.lines.contains { $0.contains("no room for profile 1 bookmarks") })
        #expect(cloud.values[ICloudKeys.key(Profile.defaultID, .settings)!] != nil, "the small units still go")
        #expect(ICloudBudget.used(in: cloud) <= ICloudBudget.maxBytes)
        #expect(bookmarks(of: tv.me).count == 2_000, "the local copy is never touched")
    }

    // MARK: Unavailable, off, removed elsewhere

    @Test("With no iCloud account nothing is read or written, and it says so once")
    func signedOut() {
        let cloud = MemoryICloud()
        cloud.trapsOnUse = true
        let tv = MemoryTV()
        setBookmarks([bookmark(1, "https://mine.example/")], in: tv.me)
        let sync = engine(tv, cloud)
        sync.availability = ICloudAvailability.check(hasAccount: false, storeAnswers: true)
        sync.sync()
        sync.sync()
        #expect(tv.lines.count == 1)
        #expect(bookmarks(of: tv.me) == ["https://mine.example/"])
        #expect(ICloudAvailability.check(hasAccount: true, storeAnswers: false) == .noEntitlement)
    }

    /// Settings' iCloud row read "On" with no account signed in, though nothing was copied
    /// (first-time walkthrough, 2026-12-16).
    @Test("Settings' iCloud row says Not Signed In with no account, and On only when it copies")
    func rowValue() {
        #expect(ICloudRowValue(isOn: true, availability: .noAccount) == .notSignedIn)
        #expect(ICloudRowValue(isOn: true, availability: .noEntitlement) == .unavailable)
        #expect(ICloudRowValue(isOn: true, availability: .available) == .on)
        #expect(ICloudRowValue(isOn: false, availability: .noAccount) == .off, "the user's Off says Off")
    }

    @Test("A profile another TV removed from iCloud stays here with its data, on this TV only")
    func removedElsewhere() {
        let cloud = MemoryICloud()
        let tv = MemoryTV()
        setBookmarks([bookmark(1, "https://mine.example/")], in: tv.me)
        let sync = engine(tv, cloud)
        sync.sync()
        // Remove from iCloud on another TV.
        cloud.values = [:]
        let status = sync.sync()
        #expect(status.localOnly == [Profile.defaultID])
        #expect(cloud.values.isEmpty, "it is not copied back, or the other TV's removal would undo itself")
        #expect(bookmarks(of: tv.me) == ["https://mine.example/"], "iCloud is never the only copy")
        // Turning sync off and on copies it again.
        sync.forget()
        sync.sync()
        #expect(cloud.values[bookmarksKey] != nil)
    }

    @Test("Remove from iCloud deletes only the app's own keys")
    func removeAll() {
        let cloud = MemoryICloud()
        cloud.values["another.app.key"] = Data([1])
        let tv = MemoryTV()
        let sync = engine(tv, cloud)
        sync.sync()
        #expect(sync.removeAll() == ICloudUnit.allCases.count)
        #expect(cloud.values.keys.sorted() == ["another.app.key"])
    }

    @Test("A profile deleted on this TV takes its copy out of iCloud and leaves only a marker without its name")
    func deletedHere() throws {
        let cloud = MemoryICloud()
        let kids = Profile(id: "0000000a", name: "Kids", avatar: ProfileAvatar(symbol: 1, color: 2))
        let tv = MemoryTV(profiles: [MemoryTV().list[0], kids])
        let sync = engine(tv, cloud)
        sync.sync()
        tv.list.removeLast()
        sync.sync()
        let left = cloud.values.keys.filter { ICloudKeys.parse($0)?.id == kids.id }
        // The units go: the data must not outlive the profile in iCloud. Only the marker stays,
        // so the other TVs learn of the deletion; it must not carry the name either.
        #expect(left == [ICloudKeys.key(kids.id, .profile)!])
        let key = left[0]
        let text = String(decoding: try CompactBlob.decode(cloud.values[key]!, key: key), as: UTF8.self)
        #expect(!text.contains("Kids"))
    }

    // MARK: Deleting everywhere, Recently Deleted

    private static let kids = Profile(id: "0000000a", name: "Kids", avatar: ProfileAvatar(symbol: 1, color: 2))

    /// Two TVs that both have Kids, synced.
    private func twoTVs() -> (MemoryICloud, MemoryTV, ICloudSync, MemoryTV, ICloudSync) {
        let cloud = MemoryICloud()
        let first = MemoryTV(profiles: [MemoryTV().list[0], Self.kids])
        setBookmarks([bookmark(1, "https://cartoons.example/")], in: first.places[Self.kids.id]!)
        let one = engine(first, cloud, at: 1_000)
        one.sync()
        let second = MemoryTV()
        let two = engine(second, cloud, at: 1_000)
        two.sync()
        return (cloud, first, one, second, two)
    }

    @Test("Deleting a synced profile deletes it on every Apple TV that syncs, keeping nothing there")
    func deletedEverywhere() {
        let (_, first, one, second, two) = twoTVs()
        #expect(second.list.map(\.id).contains(Self.kids.id))
        first.delete(Self.kids.id, at: 2_000)
        one.sync()
        two.sync()
        // The owner's rule (2026-11-13): the profile goes from every TV, not "only on this TV".
        #expect(second.deletedForGood == [Self.kids.id])
        #expect(!second.list.contains { $0.id == Self.kids.id })
        #expect(second.state.localOnly.isEmpty, "it is deleted, not kept on that TV alone")
        // And it does not come back from iCloud at the next pass.
        two.sync()
        #expect(!second.list.contains { $0.id == Self.kids.id })
    }

    @Test("A profile deleted while sync was off still goes from the other TVs once sync is on again")
    func deletedWhileOff() {
        let (_, first, one, second, two) = twoTVs()
        one.forget()  // Sync with iCloud off
        first.delete(Self.kids.id, at: 2_000)
        one.sync()  // on again: a first contact
        two.sync()
        #expect(second.deletedForGood == [Self.kids.id])
        #expect(!first.list.contains { $0.id == Self.kids.id }, "iCloud's copy does not make it again here")
    }

    @Test("The deleting TV keeps the data; Restore brings the profile back and it syncs again everywhere")
    func restoreSyncsAgain() {
        let (cloud, first, one, second, two) = twoTVs()
        first.delete(Self.kids.id, at: 2_000)
        one.sync()
        two.sync()
        #expect(bookmarks(of: first.places[Self.kids.id]!) == ["https://cartoons.example/"], "kept for 30 days")
        first.restore(Self.kids.id, sync: one)
        one.sync()
        #expect(cloud.values[ICloudKeys.key(Self.kids.id, .bookmarks)!] != nil, "its units are copied again")
        #expect(first.list.contains { $0.id == Self.kids.id }, "its own marker never deletes it")
        two.sync()
        #expect(second.list.contains { $0.id == Self.kids.id }, "the other TV makes it again")
        #expect(bookmarks(of: second.places[Self.kids.id]!) == ["https://cartoons.example/"])
    }

    @Test("A Restore made while sync is off wins once sync is on again, over its own marker")
    func restoreWhileOff() {
        let (_, first, one, _, _) = twoTVs()
        first.delete(Self.kids.id, at: 2_000)
        one.sync()
        one.forget()  // off
        first.restore(Self.kids.id, sync: one)
        one.forget()  // on again: a first contact, and the marker is still in iCloud
        one.sync()
        #expect(first.list.contains { $0.id == Self.kids.id })
        #expect(first.deletedForGood.isEmpty)
    }

    @Test("Profiles with a PIN never sync, so a deletion never reaches them and leaves no marker")
    func pinUntouched() {
        let (cloud, first, one, second, two) = twoTVs()
        // The second TV locks its copy: it stops syncing it.
        second.list[1].hasPIN = true
        two.sync()
        first.delete(Self.kids.id, at: 2_000)
        one.sync()
        two.sync()
        #expect(second.deletedForGood.isEmpty)
        #expect(second.list.contains { $0.id == Self.kids.id })

        // A locked profile deleted here sends nothing at all.
        let locked = Profile(id: "0000000b", name: "Mine", avatar: ProfileAvatar(symbol: 0, color: 1), hasPIN: true)
        first.list.append(locked)
        one.sync()
        first.delete(locked.id, at: 3_000)
        one.sync()
        #expect(!cloud.values.keys.contains { ICloudKeys.parse($0)?.id == locked.id })
    }

    @Test("A marker is never made into a profile, and a profile this TV keeps deleted is not made again")
    func markerNotAProfile() {
        // A TV joining later finds only the marker: no profile is made of it.
        let store = MemoryICloud()
        let key = ICloudKeys.key(Self.kids.id, .profile)!
        store.values[key] = ICloudRecords.tombstone(key: key, time: 2_000)
        let joining = MemoryTV()
        engine(joining, store).sync()
        #expect(joining.list.count == 1)

        // The other TV renamed Kids after this TV deleted it with sync off: its record is newer
        // than the deletion, so it stays in iCloud, and this TV, which keeps Kids under Recently
        // Deleted, does not make a second Kids from it.
        let (cloud, first, one, second, _) = twoTVs()
        one.forget()
        first.delete(Self.kids.id, at: 2_000)
        second.list[1].name = "Kids Room"
        engine(second, cloud, at: 3_000).sync()
        one.sync()
        #expect(!first.list.contains { $0.id == Self.kids.id })
        #expect(second.deletedForGood.isEmpty)
    }

    @Test("A profile in iCloud without room in this TV's list waits")
    func noRoomInList() {
        let cloud = MemoryICloud()
        let kids = Profile(id: "0000000a", name: "Kids", avatar: ProfileAvatar(symbol: 1, color: 2))
        engine(MemoryTV(profiles: [MemoryTV().list[0], kids]), cloud).sync()
        let full = MemoryTV()
        full.room = 0
        let status = engine(full, cloud).sync()
        #expect(status.profilesWaiting == 1)
        #expect(full.list.count == 1)
    }
}
