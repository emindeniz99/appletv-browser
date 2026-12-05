//
//  HistoryLimit.swift
//  BrowserCore
//
//  Settings > Privacy > Remove History Items (owner, 2026-12-05), with the choices of Safari on the
//  Mac. A page whose last visit is older than the limit leaves history, Frequently Visited is
//  counted from what is left, and a video's place in Continue Watching, its subtitle delay and a
//  subtitle file sent from the phone for it go once last saved before the limit. Manually keeps
//  everything but the 5,000-page cap, which holds under every choice. `BrowserStore` applies it (docs/storage.md, Remove History Items).
//

import Foundation

public enum HistoryLimit: String, CaseIterable, Sendable {
    case oneDay, oneWeek, twoWeeks, oneMonth, oneYear, manually

    /// What a profile that never chose has, new or not (owner, 2026-12-05).
    public static let `default` = HistoryLimit.oneYear

    /// The stored choice, or the default for none or one this build does not know.
    public init(stored: String?) {
        self = stored.flatMap(HistoryLimit.init(rawValue:)) ?? .default
    }

    /// Safari's own day counts for these choices (its `HistoryAgeInDaysLimit`: 1, 7, 14, 31,
    /// 365); nil for Manually.
    public var days: Int? {
        switch self {
        case .oneDay: 1
        case .oneWeek: 7
        case .twoWeeks: 14
        case .oneMonth: 31
        case .oneYear: 365
        case .manually: nil
        }
    }

    /// The oldest last visit kept at `now`, in `StoredTime` seconds: a row last visited before it
    /// goes, one visited at it stays. Nil under Manually. Counted from the start of the hour `now`
    /// is in, so it moves once an hour: a page goes within the hour after it passes the limit, and
    /// a long run writes history's large blob for pages aging out at most once an hour, not after
    /// every visit (docs/storage.md, Remove History Items).
    public func cutoff(now: Date) -> Int? {
        guard let days else { return nil }
        let hour = Int((now.timeIntervalSinceReferenceDate / 3_600).rounded(.down)) * 3_600
        return hour - days * 86_400
    }
}
