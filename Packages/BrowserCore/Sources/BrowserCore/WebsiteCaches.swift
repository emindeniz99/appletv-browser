//
//  WebsiteCaches.swift
//  BrowserCore
//
//  Settings > Clear Cache: what it removes from WebKit's store. Only caches: what WebKit keeps
//  to load pages faster. Cookies, local storage, IndexedDB, session storage and service workers
//  stay, because sites keep their sign-ins there. Nebula's Clear Cache (alan-maldonado/
//  appletv-nebula-browser at 0185dba, BrowserWebView.m 1780-1791) removes every type except
//  cookies, which signs out of sites that keep the session in local storage; this keeps those
//  (docs/research/2026-11-07-nebula-settings.md, item 3).
//

import Foundation

public enum WebsiteCaches {
    /// WebKit's names for its cache types (`WKWebsiteDataTypeDiskCache` and the others in
    /// WKWebsiteDataRecord.h; each constant's value is its own name): the HTTP disk and memory
    /// caches, the old offline application cache, and the Cache API's storage.
    public static let types: Set<String> = [
        "WKWebsiteDataTypeDiskCache", "WKWebsiteDataTypeMemoryCache", "WKWebsiteDataTypeOfflineWebApplicationCache",
        "WKWebsiteDataTypeFetchCache",
    ]

    /// The types Clear Cache asks WebKit to remove, out of every type this WebKit has
    /// (`allWebsiteDataTypes`): a name WebKit does not list is not sent.
    public static func types(in all: Set<String>) -> Set<String> {
        all.intersection(types)
    }
}
