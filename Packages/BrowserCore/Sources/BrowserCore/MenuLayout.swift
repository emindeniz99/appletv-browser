//
//  MenuLayout.swift
//  BrowserCore
//
//  The rules behind the Play/Pause menu's changing parts. The menu's buttons never move (owner,
//  2026-11-07), so what changes lives in fixed places: one context slot at the top right, and
//  the four tab thumbnails.
//

import Foundation

/// What the menu's context slot offers. The slot keeps its place when it is empty, so nothing
/// else in the menu shifts.
public enum MenuContext: Equatable, Sendable {
    case playVideo
    case sendEnter

    /// A text field the user is typing into wins over the page's video: Enter is what that
    /// field is waiting for, and the video stays one hold of Play/Pause away.
    public static func pick(hasActiveField: Bool, hasVideo: Bool) -> MenuContext? {
        if hasActiveField { return .sendEnter }
        if hasVideo { return .playVideo }
        return nil
    }
}

/// The tabs the menu shows as thumbnails.
public enum RecentTabs {
    /// The menu's TABS row has room for four.
    public static let limit = 4

    /// The current tab first, then the tabs most recently used, then the newest of the rest
    /// (tabs a launch restored have not been used yet). `used` is most recent first and may
    /// name tabs that have closed since; `all` is in tab order, newest last.
    public static func pick<ID: Hashable>(current: ID?, used: [ID], all: [ID], limit: Int = limit) -> [ID] {
        let open = Set(all)
        var picked: [ID] = []
        let candidates = [current].compactMap { $0 } + used + all.reversed()
        for id in candidates where open.contains(id) && !picked.contains(id) {
            picked.append(id)
            if picked.count == limit { break }
        }
        return picked
    }
}
