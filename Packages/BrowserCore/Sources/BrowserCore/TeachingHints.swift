//
//  TeachingHints.swift
//  BrowserCore
//
//  The one-time hints (DESIGN.md, Teaching): each is a 6 s toast, shown once per profile the first
//  time its screen opens. There is no tutorial screen; a hold is taught where it applies. This type
//  only decides whether a hint is due; the app keeps the names it has shown in the profile's defaults.
//

import Foundation

public enum TeachingHint: String, CaseIterable, Sendable {
    /// "Hold Select to close a tab": the first time All Tabs opens.
    case holdToCloseInAllTabs
    /// The same words, again the first time the sidebar opens (stage 6).
    case holdToCloseInSidebar
    /// "Press and hold a bookmark for more options": the first time Bookmarks opens, not every time
    /// (design check of stage 4).
    case holdForBookmarkOptions
}

public struct SeenHints: Equatable, Sendable {
    private var names: Set<String>

    /// `stored` is what `stored` returned earlier; nil or a list this build cannot read starts empty.
    public init(stored: [String]? = nil) {
        names = Set(stored ?? [])
    }

    /// True the first time it is asked for `hint`, and marks it shown; false every time after.
    public mutating func takeFirstTime(_ hint: TeachingHint) -> Bool {
        names.insert(hint.rawValue).inserted
    }

    /// What to keep in the defaults, in a stable order.
    public var stored: [String] { names.sorted() }
}
