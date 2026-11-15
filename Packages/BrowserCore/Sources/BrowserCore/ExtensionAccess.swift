//
//  ExtensionAccess.swift
//  BrowserCore
//
//  Who may answer an extension's pending calls, what `wbext:` answers, and where an extension's
//  background page may go: three holes the 2026-11-15 publishing checks found by reading the code
//  (docs/bugs/2026-11-15-extension-answers-another.md, …-wbext-fingerprint.md,
//  …-background-navigation.md). Rules in docs/engine.md (Extensions).
//

import Foundation

/// Numbers for calls waiting on an answer from a page (a `tabs.sendMessage`, an injected
/// function's promise), each kept with the extension that made it: an answer counts only from that
/// extension, or any extension's content script could answer another's call by guessing its number.
public struct ExtensionPendingCalls: Sendable {
    private var owners: [Int: String] = [:]
    private var next = 1

    public init() {}

    /// A new call made by extension `owner`.
    public mutating func add(owner: String) -> Int {
        let number = next
        next += 1
        owners[number] = owner
        return number
    }

    /// Ends call `number` when `owner` made it; false for another extension's call or one already
    /// ended.
    public mutating func take(_ number: Int, owner: String) -> Bool {
        guard owners[number] == owner else { return false }
        owners[number] = nil
        return true
    }

    /// Whether call `number` is waiting and `owner` made it; for a call that takes several answers.
    public func owns(_ number: Int, owner: String) -> Bool {
        owners[number] == owner
    }

    /// Ends call `number` whoever made it: it was answered in full, or its time ran out.
    public mutating func drop(_ number: Int) {
        owners[number] = nil
    }
}

/// The status `wbext://<host>/<path>` answers with.
public enum ExtensionResourceAccess {
    /// `servingFor`: the extension whose background, popup or options page asks (all its own files,
    /// none of another's), or nil for a tab (only what the extension lists as web-accessible).
    /// `manifest` is nil when no extension with that id is installed, on and loaded. A tab gets the
    /// same 404 for a file it may not have as for an extension that is not there, so a page cannot
    /// list the installed ones (they used to answer 403 and 404).
    public static func status(
        host: String, path: String, servingFor own: String?, manifest: ExtensionManifest?, mainDocument: URL?,
        hasFile: Bool
    ) -> Int {
        guard let manifest, hasFile else { return 404 }
        if let own { return own == host ? 200 : 404 }
        return manifest.isWebAccessible(path, from: mainDocument) ? 200 : 404
    }
}

/// Where an extension's background page may go, and who may post to its handler. It had no
/// navigation policy: its main frame could load a website, which then got the shim at document
/// start and the handler with the extension's API.
public enum ExtensionBackgroundPolicy {
    /// The main frame stays on the extension's own `wbext://` pages; a frame may also load a
    /// website or `about:`, as an extension's pages may hold frames of websites.
    public static func allows(_ url: URL?, isMainFrame: Bool, extensionID: String) -> Bool {
        guard let url, let scheme = url.scheme?.lowercased() else { return false }
        if scheme == ExtensionRuntime.scheme { return url.host()?.lowercased() == extensionID }
        guard !isMainFrame else { return false }
        return ["http", "https", "about"].contains(scheme)
    }

    /// Only the main frame on the extension's own origin posts to the background's handler.
    public static func accepts(scheme: String, host: String, isMainFrame: Bool, extensionID: String) -> Bool {
        isMainFrame && scheme.lowercased() == ExtensionRuntime.scheme && host.lowercased() == extensionID
    }
}
