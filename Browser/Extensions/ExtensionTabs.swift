//
//  ExtensionTabs.swift
//  Browser
//
//  The tabs' numbers for extensions (`sender.tab.id`, `tabs.*`), and the only way to reach a tab
//  by its number. The list is private here: every lookup for an extension goes through
//  `view(_:for:)`, `active(for:)` or `all(for:)`, which leave out a private tab unless the
//  extension runs in private tabs. Each API used to look tabs up itself and some forgot the check,
//  so an extension off in private tabs could read, reload and navigate one
//  (docs/bugs/2026-11-15-extension-reaches-private-tab.md).
//

import BrowserCore
import Foundation

@MainActor
enum ExtensionTabs {
    private final class WeakView {
        weak var view: BrowserWebView?
        init(_ view: BrowserWebView) { self.view = view }
    }

    private static var views: [Int: WeakView] = [:]
    private static var next = 1

    /// The web view's tab number, made on first use.
    static func id(for view: BrowserWebView) -> Int {
        if let number = existingID(for: view) { return number }
        views = views.filter { $0.value.view != nil }
        let number = next
        next += 1
        views[number] = WeakView(view)
        return number
    }

    /// The web view's number, if it has one yet.
    static func existingID(for view: BrowserWebView) -> Int? {
        views.first { $0.value.view === view }?.key
    }

    /// The tab's web view went away.
    static func remove(_ number: Int) {
        views[number] = nil
    }

    /// Tab `number` as `record` may reach it: nil when there is no such tab, or it is private and
    /// the extension is off in private tabs.
    static func view(_ number: Int, for record: InstalledExtension) -> BrowserWebView? {
        guard let view = views[number]?.view, !view.isPrivate || record.runsInPrivateTabs else { return nil }
        return view
    }

    /// The tab on screen, when `record` may reach it.
    static func active(for record: InstalledExtension) -> (id: Int, view: BrowserWebView)? {
        guard let view = ExtensionAPIState.browser?.currentTab?.webView else { return nil }
        let number = id(for: view)
        return self.view(number, for: record).map { (number, $0) }
    }

    /// Every tab `record` may reach, by number.
    static func all(for record: InstalledExtension) -> [(id: Int, view: BrowserWebView)] {
        views.keys.sorted().compactMap { number in view(number, for: record).map { (number, $0) } }
    }
}
