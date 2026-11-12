import Foundation
import Testing

@testable import BrowserCore

/// Clear Cookies & Website Data must also forget the hosts that sent HSTS, the HTTP/3 hints and
/// tracking prevention's records, which tell which sites were visited, and WebKit has them only
/// under private names that a tvOS release may drop. The owner's rule (2026-11-12): use them when this WebKit has them, skip them
/// with a log line when not, and never crash.
@Suite struct PrivateWebsiteDataTypesTests {
    let hsts = "_WKWebsiteDataTypeHSTSCache"
    let http3 = "_WKWebsiteDataTypeAlternativeServices"
    let tracking = "_WKWebsiteDataTypeResourceLoadStatistics"
    var all: Set<String> { [hsts, http3, tracking] }

    @Test("A WebKit that exports and lists every name gets them all, and nothing is logged")
    func allAvailable() {
        let found = PrivateWebsiteDataTypes.resolve(
            isExported: { _ in true }, listed: all.union(["WKWebsiteDataTypeCookies"]))
        #expect(found.types == all)
        #expect(found.missing.isEmpty)
        #expect(found.unavailableLine(system: "tvOS 27.2") == nil)
    }

    @Test("Without WebKit's private list, an exported constant is enough")
    func exportedOnly() {
        let found = PrivateWebsiteDataTypes.resolve(isExported: { _ in true }, listed: nil)
        #expect(found.types == all)
    }

    @Test("A tvOS without the constants: no private type is sent, and one line names each and the release")
    func noneAvailable() throws {
        let found = PrivateWebsiteDataTypes.resolve(isExported: { _ in false }, listed: nil)
        #expect(found.types.isEmpty, "a name WebKit no longer exports is not passed to it")
        let line = try #require(found.unavailableLine(system: "tvOS 28.0"))
        #expect(line.contains("tvOS 28.0"))
        #expect(line.contains(hsts) && line.contains(http3) && line.contains(tracking))
        #expect(line.contains("HSTS hosts") && line.contains("HTTP/3 hints"))
        #expect(line.contains("tracking prevention records"))
    }

    @Test("A WebKit that dropped only tracking prevention's name keeps the other two and names the missing one")
    func trackingPreventionMissing() throws {
        let found = PrivateWebsiteDataTypes.resolve(isExported: { $0 != tracking }, listed: nil)
        #expect(found.types == [hsts, http3])
        let line = try #require(found.unavailableLine(system: "tvOS 28.0"))
        #expect(line.contains("tracking prevention records (\(tracking))"))
        #expect(!line.contains(hsts) && !line.contains(http3))
    }

    @Test("The clear's log line names what each wanted type holds")
    func heldNamesEveryType() {
        #expect(PrivateWebsiteDataTypes.held == "HSTS hosts, HTTP/3 hints and tracking prevention records")
    }

    @Test("A name WebKit exports but no longer lists is skipped: WebKit would not act on it")
    func exportedButNotListed() throws {
        let found = PrivateWebsiteDataTypes.resolve(isExported: { _ in true }, listed: [hsts])
        #expect(found.types == [hsts])
        let line = try #require(found.unavailableLine(system: "tvOS 27.2"))
        #expect(line.contains(http3) && line.contains(tracking) && !line.contains(hsts))
    }

    @Test("Clear Cache keeps them: they protect connections and privacy, they do not make pages load faster")
    func clearCacheKeepsThem() {
        let types = all.union(["WKWebsiteDataTypeDiskCache", "WKWebsiteDataTypeCookies"])
        #expect(WebsiteCaches.types(in: types) == ["WKWebsiteDataTypeDiskCache"])
    }
}
