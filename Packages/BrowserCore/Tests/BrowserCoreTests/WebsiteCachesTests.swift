import Foundation
import Testing

@testable import BrowserCore

/// Clear Cache promises that sites stay signed in. Sites keep a sign-in in a cookie or in their
/// own storage, so Clear Cache must never ask WebKit for those types, whatever WebKit lists.
@Suite struct WebsiteCachesTests {
    /// Every type WebKit's WKWebsiteDataRecord.h names, as `allWebsiteDataTypes` returns them.
    let all: Set<String> = [
        "WKWebsiteDataTypeFetchCache", "WKWebsiteDataTypeDiskCache", "WKWebsiteDataTypeMemoryCache",
        "WKWebsiteDataTypeOfflineWebApplicationCache", "WKWebsiteDataTypeCookies",
        "WKWebsiteDataTypeSessionStorage", "WKWebsiteDataTypeLocalStorage", "WKWebsiteDataTypeWebSQLDatabases",
        "WKWebsiteDataTypeIndexedDBDatabases", "WKWebsiteDataTypeServiceWorkerRegistrations",
        "WKWebsiteDataTypeFileSystem", "WKWebsiteDataTypeSearchFieldRecentSearches", "WKWebsiteDataTypeMediaKeys",
        "WKWebsiteDataTypeHashSalt",
    ]

    @Test("Only the caches go")
    func onlyCaches() {
        #expect(
            WebsiteCaches.types(in: all) == [
                "WKWebsiteDataTypeDiskCache", "WKWebsiteDataTypeMemoryCache",
                "WKWebsiteDataTypeOfflineWebApplicationCache", "WKWebsiteDataTypeFetchCache",
            ])
    }

    @Test("Cookies and the storage sites keep sign-ins in are never removed")
    func keepsSignIns() {
        let removed = WebsiteCaches.types(in: all)
        for kept in [
            "WKWebsiteDataTypeCookies", "WKWebsiteDataTypeLocalStorage", "WKWebsiteDataTypeSessionStorage",
            "WKWebsiteDataTypeIndexedDBDatabases", "WKWebsiteDataTypeServiceWorkerRegistrations",
        ] {
            #expect(!removed.contains(kept), "\(kept)")
        }
    }

    @Test("A type this WebKit does not list is not sent")
    func onlyListedTypes() {
        #expect(
            WebsiteCaches.types(in: ["WKWebsiteDataTypeDiskCache", "WKWebsiteDataTypeCookies"]) == [
                "WKWebsiteDataTypeDiskCache"
            ])
        #expect(WebsiteCaches.types(in: []).isEmpty)
    }
}
