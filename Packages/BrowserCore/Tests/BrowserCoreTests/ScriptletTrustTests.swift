import BrowserCore
import Foundation
import Testing

/// `trusted-` scriptlets can put any element, cookie or response body into a page. A list a user turns on
/// from a catalog must not get that power just by naming one; only lists their publisher vouches for do.
@Suite struct ScriptletTrustTests {
    private func list(_ id: String, trusted: Bool) -> Blocklist {
        Blocklist(id: id, title: id, url: URL(string: "https://example.com/\(id).txt")!, kind: .ads, isTrusted: trusted)
    }

    @Test("Trusted scriptlets are dropped from a list its publisher does not vouch for, in both syntaxes")
    func untrustedListsLoseTrustedScriptlets() {
        let text = """
            example.com##+js(trusted-set-constant, ads, {"a":1})
            example.com##+js( trusted-replace-xhr-response, x, y)
            example.com#%#//scriptlet('trusted-click-element', 'button')
            example.com#%#//scriptlet("trusted-set-cookie", "a", "b")
            example.com##+js(set-constant, ads, false)
            ||ads.example.com^
            """
        let kept = ScriptletTrust.filter(text, for: list("third-party", trusted: false))
        #expect(kept == "example.com##+js(set-constant, ads, false)\n||ads.example.com^")
        #expect(ScriptletTrust.filter(text, for: list("ublock-filters", trusted: true)) == text)
    }

    @Test("uBlock Origin's own lists and AdGuard's lists of full trust are the trusted ones")
    func trustComesFromThePublisher() throws {
        #expect(
            BlocklistCatalog.defaults.filter(\.isTrusted).map(\.id).sorted() == [
                "adguard-11", "adguard-13", "adguard-15", "adguard-2", "adguard-3", "adguard-4", "ublock-badware",
                "ublock-filters", "ublock-privacy", "ublock-quick-fixes", "ublock-unbreak",
            ])
        let adGuard = Data(
            #"""
            {"filters": [
              {"filterId": 2, "name": "Base", "subscriptionUrl": "https://filters.adtidy.org/2.txt", "groupId": 1, "trustLevel": "full"},
              {"filterId": 250, "name": "Someone's", "subscriptionUrl": "https://example.org/250.txt", "groupId": 1, "trustLevel": "low"}
            ]}
            """#.utf8)
        #expect(BlocklistCatalog.parseAdGuard(adGuard).map(\.isTrusted) == [true, false])
        let uBlock = Data(
            #"""
            {"ublock-annoyances": {"content": "filters", "group": "annoyances", "title": "uBO annoyances", "contentURL": "https://ublockorigin.github.io/uAssets/filters/annoyances.txt"},
             "fanboy-social": {"content": "filters", "group": "social", "title": "Fanboy", "contentURL": "https://secure.fanboy.co.nz/fanboy-social.txt"}}
            """#.utf8)
        #expect(
            BlocklistCatalog.parseUBlock(uBlock).map { "\($0.id) \($0.isTrusted)" } == [
                "fanboy-social false", "ublock-annoyances true",
            ])
    }
}
