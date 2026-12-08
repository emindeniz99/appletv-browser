//
//  TabAfterClose.swift
//  BrowserCore
//
//  Which tab shows after the tab on screen closes. A close never moves the viewer to the other side
//  of the "N Tabs | Private N" switch while their own side has a tab: a private tab that closed and
//  left a normal tab on screen sent the next pages into history
//  (docs/bugs/2026-12-07-close-tab-switches-side.md). Webby showed the tab that took the closed
//  one's place in the list, private or not.
//

import Foundation

public enum TabAfterClose {
    /// What to show once the tabs have closed.
    public enum Next: Equatable, Sendable {
        /// This open tab.
        case tab(UUID)
        /// A new normal tab: no tab is left that may show.
        case newTab
    }

    /// What to show after `closing` close, or nil when the tab on screen stays open.
    ///
    /// - Parameters:
    ///   - order: every tab before the close, in order (`TabOrder`).
    ///   - shown: the tab on screen.
    ///   - recentlyUsed: tabs by most recent use, newest first (`LiveEngines.order`).
    ///   - wholeSide: Close All Tabs on one side. On the normal side it opens a new normal tab rather
    ///     than show a private one. On the private side it is the viewer leaving private browsing, which
    ///     leaks nothing, so the normal side shows as after the last private tab closes.
    ///
    /// In turn: the tab after the shown one on its side, the most recently used tab on its side, the
    /// tab before it on its side; then the most recently used tab on the other side and that side's
    /// first tab (never a private one for `wholeSide`). With no tab to show, a new normal tab.
    public static func next(
        closing: Set<UUID>, order: TabOrder, shown: UUID?, recentlyUsed: [UUID], wholeSide: Bool = false
    ) -> Next? {
        let side = shown.flatMap(order.side(of:)) ?? .normal
        let open = order.entries.filter { !closing.contains($0.id) }
        if open.isEmpty { return .newTab }
        guard let shown, closing.contains(shown) else { return nil }
        let sameSide = order.ids(on: side)
        if let at = sameSide.firstIndex(of: shown),
            let after = sameSide[(at + 1)...].first(where: { !closing.contains($0) })
        {
            return .tab(after)
        }
        let left = open.filter { ($0.isPrivate ? TabSide.private : .normal) == side }.map(\.id)
        if let recent = recentlyUsed.first(where: left.contains) { return .tab(recent) }
        // Nothing after the shown tab is open, so what is left on its side came before it.
        if let before = left.last { return .tab(before) }
        if wholeSide, side == .normal { return .newTab }
        let other = open.map(\.id)
        if let recent = recentlyUsed.first(where: other.contains) { return .tab(recent) }
        return other.first.map(Next.tab)
    }
}
