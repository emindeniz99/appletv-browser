//
//  StoreMigrations.swift
//  BrowserStore
//
//  The format numbers of the suites (docs/storage.md, Migrations). The device's suites and each
//  profile's are a scope, and each scope has its own number in the standard suite:
//  `storage.format` for the device (the one number every scope shared before 2026-11-15) and
//  `storage.format.p.<id>` for a profile. A launch runs, before any store or suite of the scope is
//  opened, every step from the scope's number to `StoreFormat.app.current`, in order. A step
//  either migrates (rewrites the suites it names) or drops (deletes them unread, so the scope
//  starts empty there): every breaking change picks one on purpose.
//
//  A step's suites are read whole, changed in memory, written, and read back; only then do the
//  suites it retires go, and only then is the number raised. So a step that throws, a result past
//  the suites' cap, or a write that does not read back leaves the old data and the number as they
//  were, and the next launch tries again. A kill between those moments runs the step again on what
//  it left, which is why every step must give the same result run once or twice.
//
//  The blobs inside keep their own versions (`CompactBlob`'s header, a list's `v`), which protect
//  them from a build that does not know them; a scope's number says which suites and keys the
//  scope is made of.
//

import BrowserCore
import Foundation

/// Whose data a format number covers.
public enum StoreScope: Hashable, Sendable, CustomStringConvertible {
    /// The device's suite (and the SwiftData store's device suites before it).
    case device
    /// One profile's suites, by its id (`default` or 8 hex digits).
    case profile(String)

    /// The standard suite's key with the scope's number.
    public var formatKey: String {
        switch self {
        case .device: "storage.format"
        case .profile(let id): "storage.format.p.\(id)"
        }
    }

    /// For the log: never a profile's name, which the log never holds.
    public var description: String {
        switch self {
        case .device: "the device"
        case .profile(let id): "profile \(id)"
        }
    }

    /// Whether one of `suites` (names in `Library/Preferences` without `.plist`) is the scope's.
    public func hasData(in suites: Set<String>, bundleID: String) -> Bool {
        let stem =
            switch self {
            case .device: ProfilePaths.deviceSuiteName(bundleID: bundleID)
            case .profile(let id): ProfilePaths(id: id).suiteName(bundleID: bundleID)
            }
        return suites.contains { $0 == stem || $0.hasPrefix(stem + ".") }
    }

    /// The device, then every profile with a suite among `suites`, by id.
    public static func found(in suites: Set<String>, bundleID: String) -> [StoreScope] {
        let prefix = bundleID + ".p."
        let ids = Set(
            suites.filter { $0.hasPrefix(prefix) }.compactMap { suite -> String? in
                // `<bundle id>.p.<id>` or `<bundle id>.p.<id>.<role>`: the id is what lies between.
                let id = suite.dropFirst(prefix.count).split(separator: ".").first.map(String.init) ?? ""
                return id == Profile.defaultID || ProfileList.isValidID(id) ? id : nil
            })
        return [.device] + ids.sorted().map { .profile($0) }
    }
}

/// One change of a scope's format, from `from` to `from + 1`.
public struct StoreStep: Sendable {
    public enum Change: Sendable {
        /// The named suites go, unread: the scope starts empty there.
        case drop
        /// The named suites' domains (only those that hold something), changed in place. A suite
        /// left out of the result, or left empty, goes once the rest is written and read back.
        /// Run again on what it left, whole or halfway, it must give the same result.
        case migrate(@Sendable (inout [String: [String: Any]]) throws -> Void)
    }

    public let from: Int
    /// Why the format changed: the commit's reason, in one sentence, for the log and the reader.
    public let why: String
    /// The suites the step reads, writes and retires, for a scope and the bundle id. Nothing else
    /// is touched.
    public let suites: @Sendable (StoreScope, String) -> [String]
    public let change: Change

    public init(
        from: Int, why: String, suites: @escaping @Sendable (StoreScope, String) -> [String], change: Change
    ) {
        self.from = from
        self.why = why
        self.suites = suites
        self.change = change
    }
}

/// The scopes' format: the number this build writes and the steps that reach it.
public struct StoreFormat: Sendable {
    public let current: Int
    /// One per change, in order, the last one from `current - 1`.
    public let steps: [StoreStep]

    public init(current: Int, steps: [StoreStep]) {
        self.current = current
        self.steps = steps
    }

    /// Whether the steps run without a gap from the first to `current`. A test holds the app's
    /// format to it.
    public var isWhole: Bool {
        guard let first = steps.first?.from else { return true }
        return steps.enumerated().allSatisfy { $0.element.from == first + $0.offset } && first + steps.count == current
    }

    /// The app's. 1 is the SwiftData builds, which wrote no number; 2 the plain structs of
    /// 2026-11-12; 3 Pointer Mode under its own name, 2026-11-16; 4 no stored guard stops,
    /// 2026-11-21.
    public static let app = StoreFormat(
        current: 4, steps: [.swiftDataStoreDropped, .pointerModeRenamed, .guardStopsDropped])
}

extension StoreStep {
    /// 1 to 2: the SwiftData store over UserDefaults gave way to plain structs in suites split by
    /// role, and its suites go unread (owner, 2026-11-12: the app was unreleased, its data might be
    /// lost).
    public static let swiftDataStoreDropped = StoreStep(
        from: 1, why: "the SwiftData store gave way to plain structs",
        suites: { scope, bundleID in
            switch scope {
            case .device: ProfilePaths.swiftDataDeviceSuiteNames(bundleID: bundleID)
            case .profile(let id): ProfilePaths(id: id).swiftDataSuiteNames(bundleID: bundleID)
            }
        }, change: .drop)
}

extension StoreStep {
    /// 2 to 3: the profile's Pointer Mode was stored as Touch Surface, under its old key and values
    /// (`settings.touchSurface`: `links`, `movePointer`, `clicksOnly`), and a site's Pointer was
    /// stored as "cursor". Both now use `PointerMode`'s names (`settings.pointerMode`: `smartFocus`,
    /// `pointer`, `clicksOnly`). Migrated, not dropped: it is a rename, and dropping would put the
    /// owner's choices back to Default. Backups and iCloud values keep the old names and are not
    /// stepped: the setting and those sites read as Default from them (`ProfileBackupTests`).
    public static let pointerModeRenamed = StoreStep(
        from: 2, why: "Touch Surface became Pointer Mode, and a site's \"cursor\" became \"pointer\"",
        suites: { scope, bundleID in
            guard case .profile(let id) = scope else { return [] }
            return [ProfilePaths(id: id).keepSuiteName(bundleID: bundleID)]
        },
        change: .migrate { suites in
            for (suite, var domain) in suites {
                PointerModeRename.apply(to: &domain)
                suites[suite] = domain
            }
        })
}

extension StoreStep {
    /// 3 to 4: the advanced rules the block lists' guard stopped on a site were written to the
    /// profile's keep suite (`blocking.disabledAdvancedRules`). A page can arrange the guard's
    /// verdict (docs/bugs/2026-11-16-rule-guard-steered-by-page.md), so stops are kept in memory
    /// now, and the stored list goes, unread: a rule it stopped applies again, and the guard stops
    /// it again for the run on a page it still breaks.
    public static let guardStopsDropped = StoreStep(
        from: 3, why: "the advanced rules the guard stopped are no longer written",
        suites: { scope, bundleID in
            guard case .profile(let id) = scope else { return [] }
            return [ProfilePaths(id: id).keepSuiteName(bundleID: bundleID)]
        },
        change: .migrate { suites in
            for (suite, var domain) in suites where domain[GuardStopsDrop.key] != nil {
                domain[GuardStopsDrop.key] = nil
                suites[suite] = domain
            }
        })
}

/// The key `StoreStep.guardStopsDropped` removes; nothing writes it since.
enum GuardStopsDrop {
    static let key = "blocking.disabledAdvancedRules"
}

/// What `StoreStep.pointerModeRenamed` changes in one keep suite, run once or again on its own
/// result or on a halfway state with the same result.
enum PointerModeRename {
    static let oldSetting = "settings.touchSurface"
    static let newSetting = "settings.pointerMode"
    static let sites = BackupKeys.sitePreferences
    /// Touch Surface's values, by the Pointer Mode each one is.
    static let values = ["links": "smartFocus", "movePointer": "pointer", "clicksOnly": "clicksOnly"]

    static func apply(to domain: inout [String: Any]) {
        // A Pointer Mode already there (a halfway run, or set by this build after a failed run) is
        // kept. A value Touch Surface never had reads as the default anyway, so it goes with the key.
        if let old = domain[oldSetting] {
            if domain[newSetting] == nil, let value = (old as? String).flatMap({ values[$0] }) {
                domain[newSetting] = value
            }
            domain[oldSetting] = nil
        }
        // A list that does not open stays as it is, for the stores to keep read-only.
        guard let blob = domain[sites] as? Data, let json = try? CompactBlob.decode(blob, key: sites),
            var list = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any],
            var entries = list["entries"] as? [[String: Any]]
        else { return }
        var changed = false
        for index in entries.indices where entries[index]["p"] as? String == "cursor" {
            entries[index]["p"] = "pointer"
            changed = true
        }
        guard changed else { return }
        list["entries"] = entries
        guard
            let rewritten = try? JSONSerialization.data(
                withJSONObject: list, options: [.sortedKeys, .withoutEscapingSlashes])
        else { return }
        domain[sites] = CompactBlob.encode(rewritten, codec: .lzma, key: sites)
    }
}

/// Where the runner reads and writes: the suites' domains and the standard suite's numbers.
public protocol StoreAccess {
    func domain(_ suite: String) -> [String: Any]?
    func setDomain(_ domain: [String: Any], forSuite suite: String)
    func removeDomain(_ suite: String)
    func format(forKey key: String) -> Int?
    func setFormat(_ format: Int?, forKey key: String)
}

/// The app's: `UserDefaults.standard`, whose persistent domains are the suites.
public struct DefaultsAccess: StoreAccess {
    public init() {}

    public func domain(_ suite: String) -> [String: Any]? { UserDefaults.standard.persistentDomain(forName: suite) }
    public func setDomain(_ domain: [String: Any], forSuite suite: String) {
        UserDefaults.standard.setPersistentDomain(domain, forName: suite)
    }
    public func removeDomain(_ suite: String) { UserDefaults.standard.removePersistentDomain(forName: suite) }
    public func format(forKey key: String) -> Int? { UserDefaults.standard.optionalInt(forKey: key) }
    public func setFormat(_ format: Int?, forKey key: String) { UserDefaults.standard.set(format, forKey: key) }
}

public enum StoreMigrations {
    /// The most a step may write into one suite: the keep suite's cap, far under the 1 MB at which
    /// tvOS ends the app (docs/storage.md, The size guard).
    public static let maxSuiteBytes = KeepDefaults.defaultCap

    public enum Outcome: Equatable, Sendable {
        /// No data and no number: a new scope, given this build's number.
        case new
        case current
        case migrated(from: Int, to: Int)
        /// A newer build's number: left as it is, never lowered. The blobs' own versions keep
        /// what that build wrote from this one.
        case newer(Int)
        /// The step from `at` did not finish: the old data and the number stay, and the next
        /// launch tries again.
        case failed(at: Int, reason: String)
    }

    /// Every scope with a suite among `suites` (names in `Library/Preferences` without `.plist`),
    /// the device first. A scope with data and no number of its own is what one number for all
    /// scopes said before: a profile is at the device's number as found, the device (and a profile
    /// when the device had none) at 1, the SwiftData builds, which wrote none.
    public static func runAtLaunch(
        suites: Set<String>, bundleID: String, format: StoreFormat = .app, access: some StoreAccess,
        log: (String) -> Void
    ) -> [StoreScope: Outcome] {
        let deviceFound = access.format(forKey: StoreScope.device.formatKey)
        var outcomes: [StoreScope: Outcome] = [:]
        for scope in StoreScope.found(in: suites, bundleID: bundleID) {
            let fallback = scope == .device ? 1 : (deviceFound ?? 1)
            outcomes[scope] = run(
                scope, hasData: scope.hasData(in: suites, bundleID: bundleID), fallback: fallback,
                bundleID: bundleID, format: format, access: access, log: log)
        }
        return outcomes
    }

    /// Gives a scope that has no number this build's: a profile made in this run, opened for the
    /// first time. Every scope with data got its number at launch.
    public static func stampIfNew(_ scope: StoreScope, format: StoreFormat = .app, access: some StoreAccess) {
        guard access.format(forKey: scope.formatKey) == nil else { return }
        access.setFormat(format.current, forKey: scope.formatKey)
    }

    /// Forgets a scope's number, after its data went (a profile deleted for good).
    public static func forget(_ scope: StoreScope, access: some StoreAccess) {
        access.setFormat(nil, forKey: scope.formatKey)
    }

    /// One scope's steps, from its number (or `fallback` when it has data and no number) to
    /// `format.current`, each logged.
    public static func run(
        _ scope: StoreScope, hasData: Bool, fallback: Int, bundleID: String, format: StoreFormat = .app,
        access: some StoreAccess, log: (String) -> Void
    ) -> Outcome {
        let recorded = access.format(forKey: scope.formatKey)
        guard let found = recorded ?? (hasData ? fallback : nil) else {
            access.setFormat(format.current, forKey: scope.formatKey)
            return .new
        }
        if found > format.current {
            log("Storage of \(scope) is format \(found), newer than this build's \(format.current); left as it is")
            return .newer(found)
        }
        // Recorded before any step: a step that does not finish must leave the scope at its own
        // number, not at a fallback that the device's next number would change.
        if recorded == nil { access.setFormat(found, forKey: scope.formatKey) }
        var at = found
        while at < format.current {
            guard let step = format.steps.first(where: { $0.from == at }) else {
                return failed(scope, at: at, reason: "no step from format \(at)", log)
            }
            if let reason = apply(step, to: scope, bundleID: bundleID, access: access, log: log) {
                return failed(scope, at: at, reason: reason, log)
            }
            at += 1
            access.setFormat(at, forKey: scope.formatKey)
        }
        return found == at ? .current : .migrated(from: found, to: at)
    }

    private static func failed(_ scope: StoreScope, at: Int, reason: String, _ log: (String) -> Void) -> Outcome {
        log("Storage of \(scope): format \(at) to \(at + 1) did not finish (\(reason)); its data and number stay")
        return .failed(at: at, reason: reason)
    }

    /// Nil when the step finished: its suites written and read back, the ones it retired gone.
    /// Otherwise why not, with nothing of the old data lost.
    private static func apply(
        _ step: StoreStep, to scope: StoreScope, bundleID: String, access: some StoreAccess, log: (String) -> Void
    ) -> String? {
        let names = step.suites(scope, bundleID)
        var before: [String: [String: Any]] = [:]
        for name in names {
            if let domain = access.domain(name), !domain.isEmpty { before[name] = domain }
        }
        // Nothing of the scope is in the step's suites: nothing to migrate or drop.
        guard !before.isEmpty else { return nil }
        var after: [String: [String: Any]] = [:]
        switch step.change {
        case .drop:
            break
        case .migrate(let change):
            after = before
            do {
                try change(&after)
            } catch {
                return "the step threw: \(error)"
            }
            after = after.filter { !$0.value.isEmpty }
        }
        if let stray = after.keys.sorted().first(where: { !names.contains($0) }) {
            return
                "the step wrote a suite it does not name, \(stray.replacingOccurrences(of: bundleID, with: "<bundle id>"))"
        }
        if let large = after.first(where: { SuiteSize.projected($0.value) > maxSuiteBytes }) {
            return "\(SuiteSize.projected(large.value) / 1024) KB is past a suite's cap"
        }
        let written = after.keys.sorted().filter { !same(before[$0], after[$0]) }
        for name in written { access.setDomain(after[name] ?? [:], forSuite: name) }
        if written.contains(where: { !same(access.domain($0), after[$0]) }) {
            // Put the old data back: the step is tried again at the next launch.
            for name in written {
                if let old = before[name] {
                    access.setDomain(old, forSuite: name)
                } else {
                    access.removeDomain(name)
                }
            }
            return "a suite did not read back as written"
        }
        let retired = before.keys.sorted().filter { after[$0] == nil }
        for name in retired { access.removeDomain(name) }
        if !written.isEmpty || !retired.isEmpty {
            let what =
                switch step.change {
                case .drop: "dropped, starting empty"
                case .migrate: "migrated"
                }
            log(
                "Storage of \(scope): format \(step.from) to \(step.from + 1), \(what) (\(step.why)); "
                    + "wrote \(written.count) suites, removed \(retired.count)")
        }
        return nil
    }

    private static func same(_ a: [String: Any]?, _ b: [String: Any]?) -> Bool {
        switch (a, b) {
        case (nil, nil): true
        case (let a?, let b?): (a as NSDictionary).isEqual(to: b)
        default: false
        }
    }
}
