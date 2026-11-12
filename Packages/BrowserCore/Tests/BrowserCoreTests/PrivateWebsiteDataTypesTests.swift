import Foundation
import Testing

@testable import BrowserCore

/// Clear Cookies & Website Data must also forget the hosts that sent HSTS and the HTTP/3 hints,
/// which tell which sites were visited, and WebKit has them only under private names that a tvOS
/// release may drop. The owner's rule (2026-11-12): use them when this WebKit has them, skip them
/// with a log line when not, and never crash.
@Suite struct PrivateWebsiteDataTypesTests {
    let hsts = "_WKWebsiteDataTypeHSTSCache"
    let http3 = "_WKWebsiteDataTypeAlternativeServices"

    @Test("A WebKit that exports and lists both names gets both, and nothing is logged")
    func bothAvailable() {
        let found = PrivateWebsiteDataTypes.resolve(
            isExported: { _ in true }, listed: [hsts, http3, "WKWebsiteDataTypeCookies"])
        #expect(found.types == [hsts, http3])
        #expect(found.missing.isEmpty)
        #expect(found.unavailableLine(system: "tvOS 27.2") == nil)
    }

    @Test("Without WebKit's private list, an exported constant is enough")
    func exportedOnly() {
        let found = PrivateWebsiteDataTypes.resolve(isExported: { _ in true }, listed: nil)
        #expect(found.types == [hsts, http3])
    }

    @Test("A tvOS without the constants: no private type is sent, and one line names both and the release")
    func noneAvailable() throws {
        let found = PrivateWebsiteDataTypes.resolve(isExported: { _ in false }, listed: nil)
        #expect(found.types.isEmpty, "a name WebKit no longer exports is not passed to it")
        let line = try #require(found.unavailableLine(system: "tvOS 28.0"))
        #expect(line.contains("tvOS 28.0"))
        #expect(line.contains(hsts) && line.contains(http3))
        #expect(line.contains("HSTS hosts") && line.contains("HTTP/3 hints"))
    }

    @Test("A name WebKit exports but no longer lists is skipped: WebKit would not act on it")
    func exportedButNotListed() throws {
        let found = PrivateWebsiteDataTypes.resolve(isExported: { _ in true }, listed: [hsts])
        #expect(found.types == [hsts])
        let line = try #require(found.unavailableLine(system: "tvOS 27.2"))
        #expect(line.contains(http3) && !line.contains(hsts))
    }

    @Test("Clear Cache keeps them: they protect connections, they do not make pages load faster")
    func clearCacheKeepsThem() {
        let all: Set<String> = ["WKWebsiteDataTypeDiskCache", "WKWebsiteDataTypeCookies", hsts, http3]
        #expect(WebsiteCaches.types(in: all) == ["WKWebsiteDataTypeDiskCache"])
    }
}
