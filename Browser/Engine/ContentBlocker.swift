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

    /// True when this WebKit has a content rule list store.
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
        guard let storeClass = WebKitRuntime.contentRuleListStore else { return }
        storeClass.defaultStore().compileContentRuleList(
            forIdentifier: identifier, encodedContentRuleList: ContentRuleList.json()
        ) { list, error in
            if let error { Diagnostics.log(.engine, "Compiling the block list failed: \(error.localizedDescription)") }
            guard let list else { return }
            ruleList = list
            NotificationCenter.default.post(name: .contentBlockerDidChange, object: nil)
        }
    }
}
