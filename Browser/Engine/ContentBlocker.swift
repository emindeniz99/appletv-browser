//
//  ContentBlocker.swift
//  Browser
//
//  Ad and tracker blocking with a WebKit content rule list. WebKit compiles the block list
//  (BrowserCore ContentRuleList) once, and every web view attaches the compiled list while
//  "Block Ads & Trackers" is on, normal and private alike. Blocked loads never leave the TV.
//
//  The tvOS SDK does not list WKContentRuleListStore, so it is looked up at run time. Without
//  it there is no blocking and no fallback: the setting says so instead of pretending.
//

import BrowserCore
import Foundation

extension Notification.Name {
    /// Posted when the compiled list arrives or the setting changes.
    static let contentBlockerDidChange = Notification.Name("ContentBlockerDidChange")
}

enum ContentBlocker {

    /// True when this WebKit has a content rule list store, and web views can take a list.
    static var isSupported: Bool { WebKitRuntime.contentRuleListStore != nil }

    /// Whether web views should attach the list (the user's setting).
    static var isEnabled = true {
        didSet {
            guard isEnabled != oldValue else { return }
            NotificationCenter.default.post(name: .contentBlockerDidChange, object: nil)
        }
    }

    /// The list to attach right now, or nil while it compiles, when blocking is off or when
    /// the store is missing.
    static var activeRuleList: WebKitContentRuleList? { isEnabled ? ruleList : nil }

    private static var ruleList: WebKitContentRuleList?
    private static let identifier = "wb-block-list"

    /// Compiles the block list at launch. Web views made before it is ready attach it when
    /// `contentBlockerDidChange` arrives.
    static func prepare(enabled: Bool) {
        isEnabled = enabled
        guard let storeClass = WebKitRuntime.contentRuleListStore, let url = storeURL else { return }
        storeClass.store(with: url).compileContentRuleList(
            forIdentifier: identifier, encodedContentRuleList: ContentRuleList.json()
        ) { list, error in
            if let error = error as NSError? {
                Diagnostics.log(
                    .engine, "Compiling the block list failed: \(error.domain) \(error.code) \(error.userInfo)")
            }
            guard let list else { return }
            ruleList = list
            NotificationCenter.default.post(name: .contentBlockerDidChange, object: nil)
        }
    }

    /// The compiled list lives in Caches. WebKit's default store (under Library/WebKit) fails
    /// to compile on an Apple TV ("Unspecified error during compile", tvOS 27.2) while it works
    /// in the simulator; a store in Caches works on both. A purge only costs a recompile, which
    /// happens at every launch anyway.
    private static var storeURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("ContentRuleLists", isDirectory: true)
    }
}
