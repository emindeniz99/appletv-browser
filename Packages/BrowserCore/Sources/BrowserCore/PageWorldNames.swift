//
//  PageWorldNames.swift
//  BrowserCore
//
//  The random names the browser's scripts in a page's own world carry, made anew for each
//  main-frame navigation (docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md).
//
//  A page can read whatever such a script holds. It can prepare a frame's window before the
//  frame's first document comes: WebKit gives that first empty document no user scripts and keeps
//  its window for the document that comes, so the browser's script finds the page's own `Event`,
//  `addEventListener` and `messageHandlers` getter there. Until 2026-12-04 these names were made
//  once per launch, the same in every tab, private tab and profile, so two sites compared them.
//  Made per navigation, a name names one page load, which the page knows anyway. What a name may
//  never do is stand for the user: the browser's worlds take no act of the user's from the page's
//  world (`PageFunctions.mediaSessionChain`).
//

import Foundation

public struct PageWorldNames: Equatable, Sendable {
    /// The start of the event types the video shim and the media session chain tell the browser's
    /// worlds with (`PageFunctions.videoRequests`, `PageFunctions.mediaSessionChain`).
    public var channel: String
    /// The token in each userscript handler's name (`UserscriptRuntime.handlerName`).
    public var userscripts: String
    /// The event the page-value helper answers (`UserscriptRuntime.pageValueHelper`).
    public var pageValues: String

    public init(channel: String, userscripts: String, pageValues: String) {
        self.channel = channel
        self.userscripts = userscripts
        self.pageValues = pageValues
    }

    /// New names, each 128 random bits in lowercase hex, none derived from another.
    public static func random() -> PageWorldNames {
        PageWorldNames(channel: hex(), userscripts: hex(), pageValues: "wbpv" + hex())
    }

    private static func hex() -> String { UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased() }

    /// Whether a main-frame navigation from `current` to `next` stays in the document: only the
    /// fragment changes, as WebKit scrolls within the page, and it is neither a reload nor a form.
    /// The document's frames keep the names their scripts were made with, so new names would only
    /// cost another copy of the scripts and more userscript handlers that nothing uses.
    public static func staysInDocument(from current: URL?, to next: URL?, kind: NavigationKind) -> Bool {
        guard kind != .reload, kind != .formSubmitted, kind != .formResubmitted, let current, let next else {
            return false
        }
        let to = next.absoluteString
        guard let hash = to.firstIndex(of: "#") else { return false }
        let from = current.absoluteString
        return from.prefix { $0 != "#" } == to[..<hash]
    }
}
