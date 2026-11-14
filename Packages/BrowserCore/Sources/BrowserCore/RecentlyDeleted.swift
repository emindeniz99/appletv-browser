//
//  RecentlyDeleted.swift
//  BrowserCore
//
//  Profiles deleted on this Apple TV whose data is kept for 30 days (owner, 2026-11-14;
//  docs/storage.md, Recently Deleted). A deleted profile leaves the list, and its suites, folders,
//  cookie file and Keychain items stay where they were until it is restored or its time is up.
//  The list is the device's (`profiles.deleted` in the device's suite), oldest first.
//
//  The kept data counts against the TV's storage: the store is sized for the default profile and
//  `ProfileList.maxOthers` others (their suites, add-on copies and cookie copies), so profiles
//  in the list and profiles kept here together never pass that; a new profile that would takes
//  the room of the oldest deleted one, whose data then goes for good.
//

import Foundation

/// A profile deleted on this TV, with when it was deleted.
public struct DeletedProfile: Codable, Sendable, Hashable, Identifiable {
    public var profile: Profile
    /// When it was deleted, seconds since 1970 (the unit iCloud's records use).
    public var deleted: Int

    public init(profile: Profile, deleted: Int) {
        self.profile = profile
        self.deleted = deleted
    }

    public var id: String { profile.id }

    /// Whole days left before its data goes for good, at least 0.
    public func daysLeft(now: Int) -> Int {
        max(0, (deleted + RecentlyDeleted.keepSeconds - now + 86_399) / 86_400)
    }

    private enum CodingKeys: String, CodingKey {
        case profile = "p"
        case deleted = "d"
    }
}

public struct RecentlyDeleted: Sendable, Equatable {
    /// 30 days (owner, 2026-11-14).
    public static let keepSeconds = 30 * 24 * 3600

    /// Oldest first.
    public private(set) var entries: [DeletedProfile]

    public init(entries: [DeletedProfile] = []) {
        self.entries = entries.sorted { $0.deleted < $1.deleted }
    }

    /// The stored list; a missing or damaged one is empty. An id that is not a deletable profile's
    /// (the default profile, Guest, anything not 8 hex digits) and a second entry of one id are
    /// dropped.
    public static func decoded(_ data: Data?) -> RecentlyDeleted {
        guard let data, let stored = try? JSONDecoder().decode([DeletedProfile].self, from: data) else {
            return RecentlyDeleted()
        }
        var seen = Set<String>()
        return RecentlyDeleted(
            entries: stored.filter { ProfileList.isValidID($0.id) && seen.insert($0.id).inserted })
    }

    public func encoded() -> Data { (try? JSONEncoder().encode(entries)) ?? Data() }

    public var ids: [String] { entries.map(\.id) }
    public var isEmpty: Bool { entries.isEmpty }

    public func entry(_ id: String) -> DeletedProfile? { entries.first { $0.id == id } }

    /// Keeps `profile`'s data from `time` on. The default profile and Guest are never deleted.
    public mutating func add(_ profile: Profile, at time: Int) {
        guard ProfileList.isValidID(profile.id) else { return }
        entries.removeAll { $0.id == profile.id }
        entries.append(DeletedProfile(profile: profile, deleted: time))
        entries.sort { $0.deleted < $1.deleted }
    }

    public mutating func remove(_ id: String) { entries.removeAll { $0.id == id } }

    /// The profiles kept 30 days or more: their data goes for good now.
    public func expired(now: Int) -> [String] {
        entries.filter { now - $0.deleted >= Self.keepSeconds }.map(\.id)
    }

    /// The oldest kept profiles whose room the list needs: with `liveOthers` profiles besides the
    /// default one in the list, at most `ProfileList.maxOthers - liveOthers` stay kept.
    public func overBudget(liveOthers: Int) -> [String] {
        let room = max(0, ProfileList.maxOthers - liveOthers)
        return Array(entries.dropLast(room).map(\.id))
    }
}

extension ProfileList {
    /// `name` as it is kept, or with a number when another profile has it: "Kids 2", "Kids 3", the
    /// whole still at most 20 characters. For a profile that comes back (Restore) or arrives
    /// (iCloud) with a name taken here.
    public func freeName(for name: String) -> String {
        let cleaned = Self.cleaned(name)
        guard problem(with: cleaned) == .taken else { return cleaned }
        for number in 2... {
            let suffix = " \(number)"
            let base = String(cleaned.prefix(Self.maxNameLength - suffix.count))
                .trimmingCharacters(in: .whitespaces)
            let candidate = base + suffix
            if problem(with: candidate) == nil { return candidate }
        }
        return cleaned
    }

    /// Puts a deleted profile back at the end of the list, with its id, picture and PIN, and a
    /// number after its name when another profile has taken it.
    public mutating func restore(_ entry: DeletedProfile) -> Result<Profile, AddProblem> {
        guard canAdd, Self.isValidID(entry.id), profile(entry.id) == nil else { return .failure(.limit) }
        var restored = entry.profile
        restored.name = freeName(for: restored.name)
        if let problem = problem(with: restored.name) { return .failure(.name(problem)) }
        profiles.append(restored)
        return .success(restored)
    }
}
