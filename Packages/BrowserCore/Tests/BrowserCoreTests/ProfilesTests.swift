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

    /// VoiceOver reads each swatch by its name (`colorNames`); the swatches had no label
    /// (first-time walkthrough, 2026-12-16). A colour changed in the palette must not keep the
    /// old colour's name.
    @Test("Every picture colour has a name, and the name fits the colour's hue")
    func colourNames() {
        #expect(ProfileAvatar.colorNames.count == ProfileAvatar.colors.count)
        #expect(Set(ProfileAvatar.colorNames).count == ProfileAvatar.colorNames.count, "two colours share a name")
        // Hue in degrees, and saturation, of `#rrggbb`.
        func hueAndSaturation(_ hex: String) -> (hue: Double, saturation: Double) {
            let value = Int(hex.dropFirst(), radix: 16) ?? 0
            let r = Double((value >> 16) & 0xff) / 255
            let g = Double((value >> 8) & 0xff) / 255
            let b = Double(value & 0xff) / 255
            let high = max(r, g, b)
            let low = min(r, g, b)
            let range = high - low
            guard range > 0 else { return (0, 0) }
            var hue: Double
            if high == r {
                hue = (g - b) / range
            } else if high == g {
                hue = (b - r) / range + 2
            } else {
                hue = (r - g) / range + 4
            }
            hue = (hue * 60).truncatingRemainder(dividingBy: 360)
            return (hue < 0 ? hue + 360 : hue, range / high)
        }
        let hues: [String: ClosedRange<Double>] = [
            "orange": 20...45, "green": 90...160, "teal": 165...195, "blue": 200...250, "purple": 260...300,
            "pink": 300...345,
        ]
        for (name, colour) in zip(ProfileAvatar.colorNames, ProfileAvatar.colors) {
            let (hue, saturation) = hueAndSaturation(colour)
            switch name {
            case "gray": #expect(saturation < 0.2, "\(colour) is not gray")
            case "red": #expect(hue >= 345 || hue <= 15, "\(colour) is not red: \(hue)")
            default:
                #expect(hues[name]?.contains(hue) == true, "\(colour) is not \(name): \(hue)")
            }
        }
    }

    @Test("Every profile, the default one included, has the same layout named after its id")
    func uniformPaths() {
        for id in [Profile.defaultID, "0000000a"] {
            let paths = ProfilePaths(id: id)
            #expect(paths.suiteName(bundleID: "local.app") == "local.app.p.\(id)")
            #expect(
                paths.libraryCookieFile == "Cookies/\(id).binarycookies", "a profile store always has its own cookies")
            #expect(paths.cookieBackupService(bundleID: "local.app") == "local.app.cookie-backup.\(id)")
            // Three suites split by how often they are written (docs/storage.md, Files), named after the
            // profile, so deleting a profile finds them all.
            #expect(paths.keepSuiteName(bundleID: "local.app") == "local.app.p.\(id).keep")
            #expect(paths.churnSuiteName(bundleID: "local.app") == "local.app.p.\(id).churn")
            #expect(paths.addOnDataSuiteName(bundleID: "local.app") == "local.app.p.\(id).addondata")
            #expect(paths.swiftDataSuiteNames(bundleID: "local.app").first == "local.app.p.\(id).store0")
            for path in [
                paths.cachesOldStoreFolder, paths.cachesKeepCopy, paths.cachesSiteData, paths.cachesNetworkCache,
                paths.cachesCacheStorage,
                paths.cachesUserscripts, paths.cachesExtensions, paths.cachesExtensionRuleLists,
                paths.cachesTabSnapshots,
            ] {
                #expect(path.hasPrefix("Profiles/\(id)/"), "\(path) is under the profile's one folder")
            }
        }
        let base = ProfilePaths(id: Profile.defaultID)
        #expect(base.cachesDeletion.isEmpty && base.libraryDeletion.isEmpty, "the default profile is never deleted")
    }

    @Test("Deleting a profile removes its one folder and its cookie file, and reaches nothing of another's")
    func deletionPaths() {
        let a = ProfilePaths(id: "0000000a")
        #expect(a.cachesDeletion == ["Profiles/0000000a"])
        #expect(a.libraryDeletion == ["Cookies/0000000a.binarycookies"])
        for other in [ProfilePaths(id: "0000000b"), ProfilePaths(id: Profile.defaultID)] {
            for path in [other.cachesFolder, other.cachesOldStoreFolder, other.cachesSiteData] {
                #expect(!a.cachesDeletion.contains { path == $0 || path.hasPrefix($0 + "/") }, "\(path)")
            }
            #expect(!a.libraryDeletion.contains(other.libraryCookieFile))
        }
        // "Profiles/0000000a" is not a prefix of "Profiles/0000000ab…": ids are all 8 digits.
        #expect(ProfileList.isValidID("0000000a") && !ProfileList.isValidID("0000000ab"))
    }

    @Test("The clean-up of the old layout takes the probe's leftovers")
    func oldLayout() {
        let caches = LayoutSweep.cachesPlaces(bundleID: "example.app")
        for probe in ["WebKit/Profiles/cfgA", "WebKit/Profiles/cfgB", "WebKit/Profiles/libC"] {
            #expect(caches.contains { probe.hasPrefix($0 + "/") })
        }
        #expect(LayoutSweep.libraryPlaces(bundleID: "example.app").contains("Cookies/probe-libC.binarycookies"))
    }

    /// The sweep of earlier layouts removes every profile suite it does not know: the hot suite was
    /// deleted at each launch, with the pages visited since the last merge, until it was named here.
    @Test("The clean-up of the old layout keeps every suite this layout names, for every profile")
    func currentSuitesKept() {
        let bundleID = "example.app"
        for id in [Profile.defaultID, "0000000a"] {
            let paths = ProfilePaths(id: id)
            let suites =
                [
                    paths.keepSuiteName(bundleID: bundleID), paths.churnSuiteName(bundleID: bundleID),
                    paths.hotSuiteName(bundleID: bundleID), paths.addOnDataSuiteName(bundleID: bundleID),
                ] + paths.addOnSuiteNames(bundleID: bundleID, count: 10)
            for suite in suites {
                #expect(ProfilePaths.isCurrentSuite(suite, bundleID: bundleID), "\(suite) would be deleted at launch")
            }
            // The profile's own suite of the builds before the keep suite still goes.
            #expect(!ProfilePaths.isCurrentSuite(paths.suiteName(bundleID: bundleID), bundleID: bundleID))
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

    @Test("A return locks a profile with a PIN after Lock After away, and after any sleep whatever Lock After says")
    func lock() {
        // The app went to the background 10 minutes into a boot.
        let left = UnlockStamp(wall: Date(timeIntervalSinceReferenceDate: 784_000_000), running: 600, awake: 600)
        /// Back after `seconds` on every clock, `asleep` of them asleep.
        func back(_ seconds: TimeInterval, asleep: TimeInterval = 0) -> UnlockStamp {
            UnlockStamp(
                wall: left.wall + seconds, running: left.running + seconds, awake: left.awake + seconds - asleep)
        }
        func locks(_ after: LockAfter, _ now: UnlockStamp, pin: Bool = true, scale: Double = 1) -> Bool {
            ProfileLock.locksOnReturn(hasPIN: pin, lockAfter: after, left: left, now: now, scale: scale)
        }
        #expect(LockAfter.default == .thirtyMinutes)
        // Ask at Launch is not an input: a return locks the same with it on or off (owner,
        // 2026-11-15). Before, a sleep locked only with it on.
        for after in LockAfter.allCases {
            // Without a sleep, Lock After alone, as before.
            if let limit = after.seconds {
                #expect(!locks(after, back(limit - 1)), "\(after): not yet")
                #expect(locks(after, back(limit)), "\(after): reached")
            } else {
                #expect(!locks(after, back(100_000)), "Never: no lock however long away, awake")
            }
            // After a sleep: always, even a few minutes away and with Never.
            #expect(locks(after, back(180, asleep: 120)), "\(after): 2 of 3 minutes asleep")
            #expect(!locks(after, back(3600, asleep: 3000), pin: false), "\(after): no PIN, no lock")
        }
        // A minute asleep tells a sleep apart, as at a cold launch.
        #expect(!locks(.never, back(180, asleep: 59)))
        #expect(locks(.never, back(180, asleep: 60)))
        // The wall clock is no witness of a sleep: set an hour forward while the app was away and
        // the TV awake, it is no sleep (with Never, nothing locks). The wall clock against the
        // uptime, the old measure, counted it as one.
        var adjusted = back(120)
        adjusted.wall += 3600
        #expect(!ProfileLock.slept(from: left, to: adjusted))
        #expect(!locks(.never, adjusted))
        // A test launch's time scale shortens Lock After, never the gap that tells a sleep apart.
        #expect(!locks(.fiveMinutes, back(74.9), scale: 0.25) && locks(.fiveMinutes, back(75), scale: 0.25))
        #expect(!locks(.never, back(30, asleep: 20), scale: 0.25), "20 s asleep is no sleep, whatever the scale")
        #expect(locks(.never, back(3600, asleep: 3540), scale: 0.25))
    }

    @MainActor
    private final class Host: ProfileRemovalHost {
        var steps: [String] = []
        var storeOpen = true
        var webViews = 2
        var releases = true
        /// On the list or in Recently Deleted, where somebody can choose it.
        var isListed = true
        var isPending = false

        func takeOffLists(_ id: String) {
            isListed = false
            steps.append("off")
        }
        func closeWebViews(of id: String) {
            webViews = 0
            steps.append("close")
        }
        func removeWebsiteDataAndReleaseStore(of id: String) async -> Bool {
            #expect(webViews == 0, "WebKit removes the data only after the web views are gone")
            #expect(!isListed, "somebody could open the profile while its data goes")
            #expect(isPending, "an app ended here would keep the files of a profile in no list")
            steps.append("remove")
            if releases { storeOpen = false }
            return releases
        }
        func deleteFiles(of id: String) {
            #expect(!storeOpen, "deleting an open store's folders crashed WebKit on the TV")
            steps.append("delete")
        }
        func deleteAtNextLaunch(_ id: String) {
            isPending = true
            steps.append("pending")
        }
        func deletionEnded(_ id: String) {
            #expect(steps.last == "delete")
            isPending = false
        }
    }

    @MainActor
    @Test("Deleting a profile closes its web views and its store before any folder goes")
    func removal() async {
        let host = Host()
        #expect(await ProfileRemoval.run("0000000a", active: Profile.defaultID, host: host) == .deleted)
        #expect(host.steps == ["off", "pending", "close", "remove", "delete"])
        #expect(!host.isPending, "the next launch has nothing left to delete")

        let held = Host()
        held.releases = false
        #expect(await ProfileRemoval.run("0000000a", active: Profile.defaultID, host: held) == .deferred)
        #expect(held.steps == ["off", "pending", "close", "remove"], "a store still referenced keeps its folders")
        #expect(held.isPending, "the next launch deletes them")

        let refused = Host()
        #expect(await ProfileRemoval.run("0000000a", active: "0000000a", host: refused) == .refused)
        #expect(await ProfileRemoval.run(Profile.defaultID, active: "0000000a", host: refused) == .refused)
        #expect(await ProfileRemoval.run(Profile.guestID, active: Profile.defaultID, host: refused) == .refused)
        #expect(refused.steps.isEmpty)
    }
}
