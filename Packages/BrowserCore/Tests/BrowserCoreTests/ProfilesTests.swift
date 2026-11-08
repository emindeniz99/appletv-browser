import Foundation
import Testing

@testable import BrowserCore

/// Profiles keep one person's browsing apart from everyone else's (docs/design/profiles.md).
@Suite struct ProfilesTests {
    private struct Counter: RandomNumberGenerator {
        var values: [UInt64]
        mutating func next() -> UInt64 { values.isEmpty ? 0 : values.removeFirst() }
    }

    private func list(_ names: String...) -> ProfileList {
        var list = ProfileList(defaultName: "Me")
        for (index, name) in names.enumerated() {
            _ = list.add(name: name, id: String(format: "%08x", index + 1))
        }
        return list
    }

    @Test("The default profile always comes first and cannot be removed; the list keeps four others at most")
    func limits() {
        var profiles = list("Ayşe", "Kids", "Emin", "Guest Room")
        #expect(profiles.profiles.first?.isDefault == true)
        #expect(!profiles.canAdd)
        let fifth = profiles.add(name: "Fifth", id: "0000000f")
        #expect(fifth == .failure(.limit))
        let removedDefault = profiles.remove(Profile.defaultID)
        #expect(!removedDefault)
        let removed = profiles.remove("00000002")
        #expect(removed)
        #expect(profiles.others.map(\.name) == ["Ayşe", "Emin", "Guest Room"])
        #expect(profiles.canAdd)
    }

    @Test("Names are trimmed to 20 characters and unique ignoring case and accents")
    func names() {
        var profiles = list("Ayşe")
        #expect(profiles.problem(with: "   ") == .empty)
        #expect(profiles.problem(with: "ayse") == .taken, "Ayşe and ayse would read as one person")
        #expect(profiles.problem(with: "ME") == .taken, "the default profile's name counts too")
        #expect(profiles.problem(with: "Ayşe", for: "00000001") == nil, "a profile may keep its own name")
        guard case .success(let added) = profiles.add(name: "  " + String(repeating: "x", count: 30), id: "000000aa")
        else {
            Issue.record("a long name is shortened, not refused")
            return
        }
        #expect(added.name.count == 20)
        let clash = profiles.rename("000000aa", to: "Ayşe")
        #expect(clash == .taken)
        let renamed = profiles.rename("000000aa", to: "Kids")
        #expect(renamed == nil)
        #expect(profiles.profile("000000aa")?.name == "Kids")
    }

    @Test("Ids are 8 hex digits, so they never clash with the default, Guest or the probe's folders")
    func ids() {
        #expect(ProfileList.isValidID("0a1b2c3d"))
        for bad in ["default", "guest", "cfgA", "cfgB", "libC", "0A1B2C3D", "0a1b2c3", "../../x"] {
            #expect(!ProfileList.isValidID(bad), "\(bad)")
        }
        let profiles = list("Ayşe")
        // The first random value collides with the existing profile, the second with a pending
        // delete; the third is free.
        var random = Counter(values: [1, 2, 3])
        #expect(profiles.newID(avoiding: ["00000002"], using: &random) == "00000003")
    }

    @Test("The stored list survives the round trip; a damaged entry or a bad id is dropped, not the list")
    func storage() throws {
        var profiles = list("Ayşe", "Kids")
        profiles.setHasPIN(true, for: "00000002")
        profiles.setAvatar(ProfileAvatar(symbol: 3, color: 5), for: "00000001")
        let decoded = ProfileList.decoded(profiles.encoded(), defaultName: "Me")
        #expect(decoded == profiles)
        // About 80 bytes a profile: six take well under the 1 KB the budget gives the list.
        #expect(profiles.encoded().count < 200)

        let planted = Data(
            #"[{"i":"../x","n":"Bad","a":{"s":0,"c":0}},{"i":"00000009","n":"Ok","a":{"s":99,"c":-3}},{"i":"00000009","n":"Twice","a":{"s":0,"c":0}}]"#
                .utf8)
        let cleaned = ProfileList.decoded(planted, defaultName: "Me")
        #expect(cleaned.profiles.map(\.id) == [Profile.defaultID, "00000009"])
        #expect(cleaned.profiles[1].avatar == ProfileAvatar(symbol: 11, color: 0), "out-of-range pictures clamp")
        #expect(ProfileList.decoded(Data("nonsense".utf8), defaultName: "Me").profiles.count == 1)
    }

    @Test("The log names a profile by its place, never its name; Guest is 0")
    func numbers() {
        let profiles = list("Ayşe", "Kids")
        #expect(profiles.number(of: Profile.defaultID) == 1)
        #expect(profiles.number(of: "00000002") == 3)
        #expect(profiles.number(of: Profile.guestID) == 0)
    }

    @Test("A new profile gets a colour no other profile has")
    func avatars() {
        let used = [ProfileAvatar(symbol: 0, color: 0), ProfileAvatar(symbol: 1, color: 1)]
        #expect(ProfileAvatar.next(after: used).color == 2)
    }

    @Test("Every picture colour keeps 4.5:1 against the white symbol (WCAG AA)")
    func contrast() {
        func luminance(_ hex: String) -> Double {
            let value = Int(hex.dropFirst(), radix: 16) ?? 0
            let channels = [(value >> 16) & 0xff, (value >> 8) & 0xff, value & 0xff].map { Double($0) / 255 }
            let linear = channels.map { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
        }
        for colour in ProfileAvatar.colors {
            let ratio = 1.05 / (luminance(colour) + 0.05)
            #expect(ratio >= 4.5, "\(colour): \(ratio)")
        }
        #expect(ProfileAvatar.symbols.count == 12 && ProfileAvatar.colors.count == 8)
    }

    @Test("The default profile keeps today's places, so the owner's data stays where it is")
    func defaultPaths() {
        let paths = ProfilePaths(id: Profile.defaultID)
        #expect(paths.suiteName(bundleID: "local.app") == nil)
        #expect(paths.cachesStoreFile == "Store/wb.store")
        #expect(paths.cachesSiteData == "WebKit/WebsiteData")
        #expect(paths.libraryCookieFile == nil)
        #expect(paths.cachesUserscripts == "AddOns/Userscripts")
        #expect(paths.cachesExtensions == "AddOns/Extensions")
        #expect(paths.cachesExtensionRuleLists == "ExtensionRuleLists")
        #expect(paths.cookieBackupService(bundleID: "local.app") == "local.app.cookie-backup")
        #expect(paths.cachesDeletion.isEmpty && paths.libraryDeletion.isEmpty, "nothing of it is ever deleted")
    }

    @Test("Another profile's places are its own, and deleting it reaches none of another's")
    func profilePaths() {
        let a = ProfilePaths(id: "0000000a")
        let b = ProfilePaths(id: "0000000b")
        let base = ProfilePaths(id: Profile.defaultID)
        #expect(a.suiteName(bundleID: "local.app") == "local.app.p.0000000a")
        #expect(a.libraryCookieFile == "Cookies/0000000a.binarycookies", "a profile store always has its own cookies")
        #expect(a.cookieBackupService(bundleID: "local.app") == "local.app.cookie-backup.0000000a")
        let mine = a.cachesDeletion + a.libraryDeletion
        let theirs = [
            b.cachesStoreFile, b.cachesSiteData, b.cachesNetworkCache, b.cachesCacheStorage, b.cachesUserscripts,
            b.cachesExtensions, b.cachesExtensionRuleLists, base.cachesStoreFile, base.cachesSiteData,
            base.cachesNetworkCache, base.cachesCacheStorage, base.cachesUserscripts, base.cachesExtensions,
            base.cachesExtensionRuleLists,
        ]
        for path in mine {
            #expect(path.contains("0000000a"), "\(path) is named after the profile")
            for other in theirs {
                #expect(!other.hasPrefix(path) && !path.hasPrefix(other + "/"), "\(path) vs \(other)")
            }
        }
        // Everything of the profile is under what the deletion removes.
        for path in [
            a.cachesSiteData, a.cachesNetworkCache, a.cachesCacheStorage, a.cachesUserscripts, a.cachesExtensions,
            a.cachesStoreFile,
        ] {
            #expect(a.cachesDeletion.contains { path == $0 || path.hasPrefix($0 + "/") }, "\(path)")
        }
        // The probe's folders are none of a real profile's.
        for folder in ProfilePaths.probeCachesFolders {
            #expect(!mine.contains { $0.hasPrefix(folder) })
        }
    }

    @Test("At launch: the last profile, the picker when asked or when the profile has a PIN, the test flag first")
    func launch() {
        var profiles = list("Kids")
        #expect(ProfileLaunch.choice(list: profiles, last: nil, askAtLaunch: false) == .open(Profile.defaultID))
        #expect(ProfileLaunch.choice(list: profiles, last: "00000001", askAtLaunch: false) == .open("00000001"))
        #expect(
            ProfileLaunch.choice(list: profiles, last: "00000001", askAtLaunch: true) == .picker(focus: "00000001"))
        #expect(
            ProfileLaunch.choice(list: profiles, last: "deleted0", askAtLaunch: false) == .open(Profile.defaultID),
            "a deleted last profile falls back to the default one")
        profiles.setHasPIN(true, for: "00000001")
        #expect(
            ProfileLaunch.choice(list: profiles, last: "00000001", askAtLaunch: false) == .picker(focus: "00000001"),
            "a PIN always asks")
        #expect(
            ProfileLaunch.choice(list: profiles, last: "00000001", askAtLaunch: false, forced: Profile.defaultID)
                == .open(Profile.defaultID))
        #expect(
            ProfileLaunch.choice(list: ProfileList(defaultName: "Me"), last: nil, askAtLaunch: true)
                == .open(Profile.defaultID), "Ask at Launch needs a second profile")
    }

    @Test("Lock After locks only a profile with a PIN; after the TV slept only with Ask at Launch on")
    func lock() {
        func locks(_ pin: Bool, _ after: LockAfter, ask: Bool = false, wall: TimeInterval, uptime: TimeInterval? = nil)
            -> Bool
        {
            ProfileLock.locksOnReturn(
                hasPIN: pin, lockAfter: after, askAtLaunch: ask, awayWall: wall, awayUptime: uptime ?? wall)
        }
        #expect(LockAfter.default == .thirtyMinutes)
        #expect(!locks(false, .fiveMinutes, wall: 3600), "no PIN, no lock")
        #expect(!locks(true, .thirtyMinutes, wall: 1799))
        #expect(locks(true, .thirtyMinutes, wall: 1800))
        #expect(!locks(true, .never, wall: 100_000))
        // The TV slept: an hour on the wall clock, a minute of uptime.
        #expect(locks(true, .never, ask: true, wall: 3600, uptime: 60))
        #expect(!locks(true, .never, ask: false, wall: 3600, uptime: 60))
        #expect(!locks(false, .never, ask: true, wall: 3600, uptime: 60))
    }

    @MainActor
    private final class Host: ProfileRemovalHost {
        var steps: [String] = []
        var storeOpen = true
        var webViews = 2
        var releases = true

        func closeWebViews(of id: String) {
            webViews = 0
            steps.append("close")
        }
        func removeWebsiteDataAndReleaseStore(of id: String) async -> Bool {
            #expect(webViews == 0, "WebKit removes the data only after the web views are gone")
            steps.append("remove")
            if releases { storeOpen = false }
            return releases
        }
        func deleteFiles(of id: String) {
            #expect(!storeOpen, "deleting an open store's folders crashed WebKit on the TV")
            steps.append("delete")
        }
        func deleteAtNextLaunch(_ id: String) { steps.append("pending") }
    }

    @MainActor
    @Test("Deleting a profile closes its web views and its store before any folder goes")
    func removal() async {
        let host = Host()
        #expect(await ProfileRemoval.run("0000000a", active: Profile.defaultID, host: host) == .deleted)
        #expect(host.steps == ["close", "remove", "delete"])

        let held = Host()
        held.releases = false
        #expect(await ProfileRemoval.run("0000000a", active: Profile.defaultID, host: held) == .deferred)
        #expect(held.steps == ["close", "remove", "pending"], "a store still referenced keeps its folders")

        let refused = Host()
        #expect(await ProfileRemoval.run("0000000a", active: "0000000a", host: refused) == .refused)
        #expect(await ProfileRemoval.run(Profile.defaultID, active: "0000000a", host: refused) == .refused)
        #expect(await ProfileRemoval.run(Profile.guestID, active: Profile.defaultID, host: refused) == .refused)
        #expect(refused.steps.isEmpty)
    }
}
