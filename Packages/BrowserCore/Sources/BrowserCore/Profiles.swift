//
//  Profiles.swift
//  BrowserCore
//
//  Browser profiles (docs/design/profiles.md): one person's sign-ins, site storage, history,
//  bookmarks, settings, per-site choices, tabs, userscripts and extensions, kept apart from
//  everyone else's. The default profile is the data the app kept before profiles, in the same
//  places; every other profile has an 8-hex-digit id and its own suite, store file, WebKit
//  folders, cookie file and Keychain items, all named here (`ProfilePaths`). The list of
//  profiles, which one opens at launch and when one locks again are decided here too, so the
//  app only applies them.
//

import Foundation

/// A profile's picture: one of `symbols` on one of `colors`, never colour alone.
public struct ProfileAvatar: Codable, Sendable, Equatable, Hashable {
    /// SF Symbols names, all on tvOS 26.
    public static let symbols = [
        "person.fill", "star.fill", "heart.fill", "leaf.fill", "flame.fill", "bolt.fill",
        "moon.fill", "sun.max.fill", "pawprint.fill", "gamecontroller.fill", "music.note", "book.fill",
    ]
    /// `#rrggbb`, each at least 4.5:1 against the white symbol (a test holds them to it).
    public static let colors = [
        "#1F5FBF", "#B3261E", "#1B7A3A", "#7E3BB0", "#A04F00", "#00707A", "#A3195B", "#4A4F57",
    ]
    /// Each colour's name, in `colors`' order: the key VoiceOver's label is localized under
    /// (`profiles.color.<name>`). The swatches had no label at all (first-time walkthrough,
    /// 2026-12-16); a test holds each name to its colour's hue.
    public static let colorNames = ["blue", "red", "green", "purple", "orange", "teal", "pink", "gray"]

    public var symbol: Int
    public var color: Int

    public init(symbol: Int, color: Int) {
        self.symbol = min(max(symbol, 0), Self.symbols.count - 1)
        self.color = min(max(color, 0), Self.colors.count - 1)
    }

    public var symbolName: String { Self.symbols[symbol] }
    public var colorHex: String { Self.colors[color] }

    /// The picture a new profile gets: the first colour no profile has yet.
    public static func next(after used: [ProfileAvatar]) -> ProfileAvatar {
        let colours = Set(used.map(\.color))
        let colour = colors.indices.first { !colours.contains($0) } ?? used.count % colors.count
        return ProfileAvatar(symbol: used.count % symbols.count, color: colour)
    }

    private enum CodingKeys: String, CodingKey {
        case symbol = "s"
        case color = "c"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            symbol: try container.decode(Int.self, forKey: .symbol),
            color: try container.decode(Int.self, forKey: .color))
    }
}

public struct Profile: Codable, Sendable, Hashable, Identifiable {
    /// The default profile's id; it never comes from `ProfileList.newID`.
    public static let defaultID = "default"
    /// Guest's id: a session of private tabs, never in the list and never stored as the last one.
    public static let guestID = "guest"

    public var id: String
    public var name: String
    public var avatar: ProfileAvatar
    /// Whether a PIN locks it. The PIN's verifier is in the Keychain; this only says one exists.
    public var hasPIN: Bool

    public init(id: String, name: String, avatar: ProfileAvatar, hasPIN: Bool = false) {
        self.id = id
        self.name = name
        self.avatar = avatar
        self.hasPIN = hasPIN
    }

    public var isDefault: Bool { id == Self.defaultID }

    private enum CodingKeys: String, CodingKey {
        case id = "i"
        case name = "n"
        case avatar = "a"
        case hasPIN = "p"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        avatar = try container.decode(ProfileAvatar.self, forKey: .avatar)
        hasPIN = try container.decodeIfPresent(Bool.self, forKey: .hasPIN) ?? false
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(avatar, forKey: .avatar)
        if hasPIN { try container.encode(true, forKey: .hasPIN) }
    }
}

/// The profiles, the default one first, then the others in the order they were added. Kept in
/// the standard suite as `profiles.list`, about 80 bytes a profile.
public struct ProfileList: Sendable, Equatable {
    /// Profiles besides the default one (Guest is not counted).
    public static let maxOthers = 4
    public static let maxNameLength = 20

    public internal(set) var profiles: [Profile]

    /// A list with the default profile only, named `defaultName` ("Me" until renamed).
    public init(defaultName: String) {
        profiles = [Profile(id: Profile.defaultID, name: defaultName, avatar: ProfileAvatar(symbol: 0, color: 0))]
    }

    /// The stored list; a missing or damaged one is the default profile alone. Ids that are not
    /// valid and duplicates are dropped, and the default profile always comes first.
    public static func decoded(_ data: Data?, defaultName: String) -> ProfileList {
        var list = ProfileList(defaultName: defaultName)
        guard let data, let stored = try? JSONDecoder().decode([Profile].self, from: data) else { return list }
        var seen: Set<String> = []
        var others: [Profile] = []
        for profile in stored where seen.insert(profile.id).inserted {
            if profile.isDefault {
                list.profiles[0] = profile
            } else if ProfileList.isValidID(profile.id) && others.count < maxOthers {
                others.append(profile)
            }
        }
        list.profiles += others
        return list
    }

    public func encoded() -> Data { (try? JSONEncoder().encode(profiles)) ?? Data() }

    public var defaultProfile: Profile { profiles[0] }
    public var others: [Profile] { Array(profiles.dropFirst()) }
    public var canAdd: Bool { others.count < Self.maxOthers }

    public func profile(_ id: String?) -> Profile? { profiles.first { $0.id == id } }

    /// Its place in the list, 1 for the default profile: what the diagnostics log names instead
    /// of the name. Guest is 0.
    public func number(of id: String) -> Int? {
        if id == Profile.guestID { return 0 }
        return profiles.firstIndex { $0.id == id }.map { $0 + 1 }
    }

    // MARK: Ids

    /// 8 lowercase hex digits. Never "default" or "guest", and never one of the names the
    /// feasibility probe left on the TV (`ProfilePaths.probeFolders`), which are not hex.
    public static func isValidID(_ id: String) -> Bool {
        id.count == 8 && id.allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) }
    }

    /// A random id no profile has, nor one waiting to be deleted.
    public func newID<G: RandomNumberGenerator>(avoiding pending: [String] = [], using generator: inout G) -> String {
        while true {
            let id = String(format: "%08x", UInt32.random(in: 0...UInt32.max, using: &generator))
            if profile(id) == nil && !pending.contains(id) { return id }
        }
    }

    // MARK: Names

    public enum NameProblem: Error, Equatable, Sendable {
        case empty
        /// Another profile has it, ignoring case.
        case taken
    }

    /// The name as it is kept: trimmed and at most 20 characters.
    public static func cleaned(_ name: String) -> String {
        String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxNameLength))
    }

    /// What is wrong with `name` for the profile `id` (nil for a new one), or nil when it is fine.
    public func problem(with name: String, for id: String? = nil) -> NameProblem? {
        let cleaned = Self.cleaned(name)
        if cleaned.isEmpty { return .empty }
        let taken = profiles.contains {
            $0.id != id && $0.name.compare(cleaned, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
        return taken ? .taken : nil
    }

    // MARK: Changes

    public enum AddProblem: Error, Equatable, Sendable {
        case limit
        case name(NameProblem)
    }

    /// Adds a profile at the end, with the first picture colour not in use.
    public mutating func add(name: String, id: String, avatar: ProfileAvatar? = nil) -> Result<Profile, AddProblem> {
        guard canAdd else { return .failure(.limit) }
        if let problem = problem(with: name) { return .failure(.name(problem)) }
        guard Self.isValidID(id), profile(id) == nil else { return .failure(.limit) }
        let profile = Profile(
            id: id, name: Self.cleaned(name), avatar: avatar ?? ProfileAvatar.next(after: profiles.map(\.avatar)))
        profiles.append(profile)
        return .success(profile)
    }

    @discardableResult
    public mutating func rename(_ id: String, to name: String) -> NameProblem? {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return nil }
        if let problem = problem(with: name, for: id) { return problem }
        profiles[index].name = Self.cleaned(name)
        return nil
    }

    public mutating func setAvatar(_ avatar: ProfileAvatar, for id: String) {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[index].avatar = avatar
    }

    public mutating func setHasPIN(_ hasPIN: Bool, for id: String) {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[index].hasPIN = hasPIN
    }

    /// Takes a profile out of the list. The default profile cannot go.
    @discardableResult
    public mutating func remove(_ id: String) -> Bool {
        guard id != Profile.defaultID, let index = profiles.firstIndex(where: { $0.id == id }) else { return false }
        profiles.remove(at: index)
        return true
    }
}

/// Where a profile's data lives. Every profile, the default one included, has the same layout
/// named after its id (owner, 2026-11-08: the app is unreleased, so the data of builds before
/// profiles was not kept in place): three UserDefaults suites split by role (docs/storage.md,
/// Files), the add-on copy's suites, one folder under `Library/Caches` for everything that may be
/// lost, and a cookie file. Paths are relative: `caches…` to `Library/Caches`, `library…` to
/// `Library`.
public struct ProfilePaths: Sendable, Equatable {
    public let id: String

    public init(id: String) { self.id = id }

    /// The default profile is never deleted.
    public var isDefault: Bool { id == Profile.defaultID }

    /// The stem the profile's suites are named after. Builds before the keep suite kept the
    /// settings in a suite of exactly this name; it is deleted at launch.
    public func suiteName(bundleID: String) -> String { "\(bundleID).p.\(id)" }

    /// The keep suite: settings, bookmarks, per-site lists, block list choices, installed
    /// add-ons' records, fallback tabs. Written rarely, never trimmed.
    public func keepSuiteName(bundleID: String) -> String { suiteName(bundleID: bundleID) + ".keep" }

    /// The churn suite: history, the tab session, video positions, subtitle delays and files.
    public func churnSuiteName(bundleID: String) -> String { suiteName(bundleID: bundleID) + ".churn" }

    /// The hot suite: history's pages visited since the last merge, written a second after a visit.
    public func hotSuiteName(bundleID: String) -> String { suiteName(bundleID: bundleID) + ".hot" }

    /// The add-on data suite: what userscripts and extensions store.
    public func addOnDataSuiteName(bundleID: String) -> String { suiteName(bundleID: bundleID) + ".addondata" }

    /// The keep suite's last good copy (docs/storage.md, Last good copy).
    public var cachesKeepCopy: String { cachesFolder + "/keep-copy.plist" }

    /// The device's suite: the profiles list, the phone remote's switches and paired phones, the
    /// block lists' fetch state.
    public static func deviceSuiteName(bundleID: String) -> String { "\(bundleID).device" }

    /// The device suite's last good copy.
    public static let cachesDeviceKeepCopy = "Device/keep-copy.plist"

    /// Everything of the profile under Caches, which tvOS may empty.
    public var cachesFolder: String { "Profiles/\(id)" }

    /// The suites of the SwiftData store of builds before 2026-11-12, deleted once at the format
    /// change (docs/storage.md, Format change), not read.
    public func swiftDataSuiteNames(bundleID: String) -> [String] {
        (0..<4).map { "\(suiteName(bundleID: bundleID)).store\($0)" }
    }

    /// The device's suites of the SwiftData store, deleted with the profiles'.
    public static func swiftDataDeviceSuiteNames(bundleID: String) -> [String] {
        (0..<4).map { "\(bundleID).device.store\($0)" }
    }

    /// The suites of the copy of the profile's add-on code (`FileVault`).
    public func addOnSuiteNames(bundleID: String, count: Int) -> [String] {
        (0..<count).map { "\(suiteName(bundleID: bundleID)).addons\($0)" }
    }

    /// Whether `suite` is one this layout keeps for some profile: the sweep of earlier layouts
    /// (`LayoutSweep`) removes every other `<bundle id>.p.` suite, so a new suite that is not named
    /// here is deleted by the next sweep (and logged as back by every launch after it). `.store` suites are the
    /// SwiftData store's, which the format change removes on its own.
    public static func isCurrentSuite(_ suite: String, bundleID: String) -> Bool {
        guard suite.hasPrefix(bundleID + ".p.") else { return false }
        return [".keep", ".churn", ".hot", ".addondata", ".addons", ".store"].contains { suite.contains($0) }
    }

    /// Where the SwiftData store of builds before the compact storage lived; deleted at launch,
    /// not read (owner, 2026-11-10).
    public var cachesOldStoreFolder: String { cachesFolder + "/Store" }

    /// The folder of the profile's WebKit store (`initWithDirectory:`): every folder WebKit keeps
    /// for it lies in here, the cookie file apart (`StoreFolders`).
    public var cachesWebKit: String { cachesFolder + "/WebKit" }

    /// localStorage, IndexedDB and service workers (`WebsiteData` in the app).
    public var cachesSiteData: String { cachesWebKit + "/WebsiteData" }

    /// WebKit's HTTP cache and Cache API for the store.
    public var cachesNetworkCache: String { cachesWebKit + "/NetworkCache" }
    public var cachesCacheStorage: String { cachesWebKit + "/CacheStorage" }

    /// The store's own cookie file. Without one, a configured store shares WebKit's default
    /// cookie storage with every other store (measured, research note), so a profile store is
    /// never made without it. In `Library/Cookies`, next to WebKit's own file and outside what a
    /// purge of Caches takes; it worked on the TV.
    public var libraryCookieFile: String { "Cookies/\(id).binarycookies" }

    /// Installed userscripts' and extensions' code, and the extensions' compiled network rules:
    /// a rule list store per profile, so one profile's clean-up of unused lists never takes
    /// another's.
    public var cachesUserscripts: String { cachesFolder + "/AddOns/Userscripts" }
    public var cachesExtensions: String { cachesFolder + "/AddOns/Extensions" }
    public var cachesExtensionRuleLists: String { cachesFolder + "/ExtensionRuleLists" }

    /// Tab History's page snapshots of normal tabs, and each one's latest picture (`PageSnapshots`);
    /// private tabs keep theirs in memory.
    public var cachesTabSnapshots: String { cachesFolder + "/TabSnapshots" }

    /// The Keychain service of the cookie copy (`CookieVault`).
    public func cookieBackupService(bundleID: String) -> String { "\(bundleID).cookie-backup.\(id)" }

    /// The Keychain service of every profile's PIN verifier; the account is the profile's id.
    public static func pinService(bundleID: String) -> String { "\(bundleID).profile-pin" }

    /// What deleting the profile removes from Caches, after its store is closed. Nothing for the
    /// default profile, which is never deleted.
    public var cachesDeletion: [String] { isDefault ? [] : [cachesFolder] }

    /// What it removes from Library: the cookie file.
    public var libraryDeletion: [String] { isDefault ? [] : [libraryCookieFile] }

    /// The probe's identifier store, removed through WebKit once WebKit lists it.
    public static let probeIdentifierStore = "6F1D2C3B-4A59-4E6F-8A7B-9C0D1E2F3A4B"
    /// The cookie copy of builds before profiles.
    public static func oldCookieBackupService(bundleID: String) -> String { "\(bundleID).cookie-backup" }
}

/// Settings > Profiles > Lock After: how long the app may be away before a profile with a PIN
/// asks for it again.
public enum LockAfter: Int, CaseIterable, Sendable {
    case never = 0
    case fiveMinutes = 300
    case thirtyMinutes = 1800
    case fourHours = 14400

    /// The owner's choice, 2026-11-08.
    public static let `default` = LockAfter.thirtyMinutes

    public var seconds: TimeInterval? { self == .never ? nil : TimeInterval(rawValue) }
}

/// What the app opens at launch: a profile, or the picker with a card focused.
public enum ProfileLaunch: Equatable, Sendable {
    case open(String)
    case picker(focus: String)

    /// `forced` is `-WBProfile <id>` (tests); `last` the profile used last. `stillUnlocked` says
    /// whether a profile's last unlock still holds (`ProfileRelaunch`).
    public static func choice(
        list: ProfileList, last: String?, askAtLaunch: Bool, forced: String? = nil,
        stillUnlocked: (String) -> Bool = { _ in false }
    ) -> ProfileLaunch {
        if let forced, forced == Profile.guestID || list.profile(forced) != nil { return .open(forced) }
        let profile = list.profile(last) ?? list.defaultProfile
        if askAtLaunch && !list.others.isEmpty { return .picker(focus: profile.id) }
        // A PIN asks, whatever Ask at Launch says, unless it was typed within Lock After and the
        // TV has neither restarted nor slept since.
        if profile.hasPIN && !stillUnlocked(profile.id) { return .picker(focus: profile.id) }
        return .open(profile.id)
    }
}

/// Whether coming back to the front locks the profile again (the picker over its pages).
public enum ProfileLock {
    /// How much longer the continuous clock ran than the system's uptime for the TV to count as
    /// having slept: uptime stops while the device sleeps (`UnlockStamp`).
    public static let sleepGap: TimeInterval = 60

    /// Whether the TV slept between `left` and `now`, by the clocks a cold launch reads
    /// (`ProfileRelaunch`). The wall clock plays no part: it can be set.
    public static func slept(from left: UnlockStamp, to now: UnlockStamp) -> Bool {
        now.asleep(since: left) >= sleepGap
    }

    /// Whether the profile locks as the app comes back to the front. `left` is the moment the app
    /// went to the background. A profile with a PIN (or a pattern) locks after the TV slept,
    /// whatever Lock After and Ask at Launch say (owner, 2026-11-15): a TV sleeps when it is
    /// turned off or left alone, which is when the person at it may change, and a cold launch
    /// after a sleep already asked. Without a sleep, Lock After on the wall clock, as before.
    /// `scale` is 1, or a test launch's time scale (`TestTimeScale`), which shortens Lock After;
    /// the sleep gap measures a real sleep and stays.
    public static func locksOnReturn(
        hasPIN: Bool, lockAfter: LockAfter, left: UnlockStamp, now: UnlockStamp, scale: Double = 1
    ) -> Bool {
        guard hasPIN else { return false }
        if slept(from: left, to: now) { return true }
        guard let limit = lockAfter.seconds else { return false }
        return now.wall.timeIntervalSince(left.wall) >= limit * scale
    }
}

/// The order deleting a profile must keep. Deleting a store's folders while WebKit still has the
/// store open crashed the app on the TV (WebKit's WebsiteDataStoreIO thread, research note), so
/// its web views close first, WebKit removes the data, the store is released, and only a store
/// that is really gone has its folders deleted; otherwise they wait for the next launch.
///
/// WebKit takes a second or more. The profile leaves the lists before that wait: its card was still on
/// the picker, somebody could open it, and what they did was written into new files that nothing removed
/// (docs/bugs/2026-12-23-profile-opens-while-it-is-deleted.md). It waits for the next launch from then
/// on too, or an app ended during the wait would keep the files of a profile in no list. That stays so
/// once its files are gone: WebKit writes from a process of its own and could make one again
/// (docs/bugs/2026-12-24-deleted-profiles-folder-comes-back.md).
@MainActor
public protocol ProfileRemovalHost: AnyObject {
    /// Takes the profile off the list and out of Recently Deleted, so nothing can open or restore it
    /// from here on.
    func takeOffLists(_ id: String)
    /// Closes every web view that uses the profile's store.
    func closeWebViews(of id: String)
    /// Removes every kind of website data through WebKit and drops the app's reference to the
    /// store. Returns true when no reference to the store is left.
    func removeWebsiteDataAndReleaseStore(of id: String) async -> Bool
    /// Deletes the folders and files (`ProfilePaths`), the suite and the Keychain items.
    func deleteFiles(of id: String)
    /// Puts the id on `profiles.pendingDelete`, for the next launch, before any store is made.
    func deleteAtNextLaunch(_ id: String)
}

public enum ProfileRemoval {
    public enum Outcome: Equatable, Sendable {
        case deleted
        /// The store was still referenced; the files go at the next launch.
        case deferred
        /// The default profile, Guest, or the active profile (switch away first).
        case refused
    }

    @MainActor
    public static func run(_ id: String, active: String, host: any ProfileRemovalHost) async -> Outcome {
        guard ProfileList.isValidID(id), id != active else { return .refused }
        host.takeOffLists(id)
        host.deleteAtNextLaunch(id)
        host.closeWebViews(of: id)
        guard await host.removeWebsiteDataAndReleaseStore(of: id) else { return .deferred }
        host.deleteFiles(of: id)
        return .deleted
    }
}
