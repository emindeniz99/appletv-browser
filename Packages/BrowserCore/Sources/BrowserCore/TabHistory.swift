//
//  TabHistory.swift
//  BrowserCore
//
//  A tab's back and forward list, kept across a relaunch, a dropped engine (past the four live
//  tabs) and a crashed content process. WebKit hands it out as `WKWebView.interactionState`, an
//  object in its own format (an `NSData` on tvOS 27.2, 1,107 bytes for two pages), and takes it
//  back on a new web view, which then shows the current page with Back and Forward as they were.
//
//  It goes into the store in Caches, which may be lost. It is archived with secure coding and read
//  back only as plain property-list classes, so a damaged or planted file cannot make the app
//  decode arbitrary objects. A state from another WebKit build is dropped rather than trusted, and
//  one past `maxBytes` is not kept: the tab then comes back with its page alone, as before.
//
//  The page's session storage rides along when WebKit can hand it out
//  (`-[WKWebView fetchDataOfTypes:completionHandler:]`, iOS 26), so a half-filled form or a
//  sign-in step can survive; it is website data, so clearing website data drops it.
//

import Foundation

public struct TabHistory: Equatable, Sendable {
    /// `interactionState`, archived with `NSKeyedArchiver` and secure coding.
    public var state: Data
    /// The WebKit build that wrote it (`CFBundleVersion` of WebKit.framework).
    public var webKit: String
    /// The tab's session storage as WebKit serialised it, or nil.
    public var sessionStorage: Data?

    /// The most either blob may take: a state past it is not kept, nor is session storage past it.
    /// A tab with about fifty pages behind it takes some 25 KB; 500 tabs at the limit take 32 MB
    /// of Caches at most.
    public static let maxBytes = 64 * 1024

    public init(state: Data, webKit: String, sessionStorage: Data? = nil) {
        self.state = state
        self.webKit = webKit
        self.sessionStorage = sessionStorage.flatMap { $0.count <= Self.maxBytes ? $0 : nil }
    }

    /// Archives WebKit's `interactionState`. Nil when there is none, when it cannot be archived
    /// with secure coding, or when it is larger than `maxBytes`.
    public init?(interactionState: Any?, webKit: String, sessionStorage: Data? = nil) {
        guard let interactionState,
            let data = try? NSKeyedArchiver.archivedData(withRootObject: interactionState, requiringSecureCoding: true),
            data.count <= Self.maxBytes
        else { return nil }
        self.init(state: data, webKit: webKit, sessionStorage: sessionStorage)
    }

    /// The classes an archived state may contain: WebKit's is an `NSData`; the rest allow a
    /// property list, never an arbitrary class.
    static var allowedClasses: [AnyClass] {
        [NSData.self, NSDictionary.self, NSArray.self, NSString.self, NSNumber.self, NSDate.self]
    }

    /// The object to give `interactionState`, or nil when the state comes from another WebKit
    /// build or does not decode.
    public func interactionState(currentWebKit: String) -> Any? {
        guard webKit == currentWebKit, !webKit.isEmpty else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClasses: Self.allowedClasses, from: state)
    }
}
