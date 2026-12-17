import BrowserCore
import Foundation
import Testing

/// Settings lists every filter list from uBlock Origin's and AdGuard's catalogs. The owner's defaults must
/// exist with their chosen addresses even when a catalog cannot be read, and a list both catalogs carry must
/// not show up twice (turned on twice, it would be fetched twice and its rules counted twice).
@Suite struct BlocklistCatalogTests {
    private let uBlock = Data(
        """
        {
          "assets.json": { "content": "internal", "contentURL": "https://example.test/assets.json" },
          "easylist": { "content": "filters", "group": "ads", "title": "EasyList",
            "contentURL": ["https://ublockorigin.github.io/uAssets/thirdparties/easylist.txt", "assets/x.txt"] },
          "TUR-0": { "content": "filters", "group": "regions", "title": "AdGuard Turkish", "off": true, "lang": "tr",
            "contentURL": "https://filters.adtidy.org/extension/ublock/filters/13.txt" },
          "DEU-0": { "content": "filters", "group": "regions", "title": "EasyList Germany", "off": true,
            "lang": "de dsb", "contentURL": "https://easylist.to/easylistgermany/easylistgermany.txt" },
          "dpollock-0": { "content": "filters", "group": "multipurpose", "title": "Dan Pollock", "updateAfter": 13,
            "contentURL": ["assets/local.txt", "https://someonewhocares.org/hosts/hosts"] },
          "adguard-cookies": { "content": "filters", "group": "annoyances", "title": "AdGuard – Cookie Notices",
            "contentURL": "https://filters.adtidy.org/extension/ublock/filters/18.txt" }
        }
        """.utf8)

    private let adGuard = Data(
        """
        { "groups": [], "filters": [
          { "filterId": 13, "name": "AdGuard Turkish filter", "groupId": 7, "expires": 432000,
            "subscriptionUrl": "https://filters.adtidy.org/extension/safari/filters/13_optimized.txt", "languages": ["tr"] },
          { "filterId": 101, "name": "EasyList", "groupId": 1,
            "subscriptionUrl": "https://easylist-downloads.adblockplus.org/easylist.txt" },
          { "filterId": 107, "name": "EasyList Germany", "groupId": 7,
            "subscriptionUrl": "https://easylist.to/easylistgermany/easylistgermany.txt" },
          { "filterId": 14, "name": "Old Annoyances", "groupId": 4, "deprecated": true,
            "subscriptionUrl": "https://filters.adtidy.org/extension/safari/filters/14_optimized.txt" },
          { "filterId": 18, "name": "AdGuard Cookie Notices filter", "groupId": 4, "expires": 432000,
            "subscriptionUrl": "https://filters.adtidy.org/extension/safari/filters/18_optimized.txt" },
          { "filterId": 3, "name": "AdGuard Tracking Protection filter", "groupId": 2,
            "subscriptionUrl": "https://filters.adtidy.org/extension/safari/filters/3_optimized.txt" }
        ] }
        """.utf8)

    @Test("Without catalogs the seventeen defaults are there, on, at the owner's addresses")
    func defaultsAlone() {
        let lists = BlocklistCatalog.lists(uBlock: nil, adGuard: Data("not json".utf8))
        #expect(lists.count == 17)
        #expect(lists.allSatisfy { $0.isDefault })
        let easyList = lists.first { $0.id == "easylist" }
        #expect(easyList?.url.absoluteString == "https://easylist.to/easylist/easylist.txt")
        #expect(lists.first { $0.id == "plowe-0" }?.url.query?.contains("hostformat=adblockplus") == true)
        #expect(lists.filter(\.isExceptionList).map(\.id) == ["ublock-unbreak"])
        // The DNS filter's hosts go in a group of their own, pruned against the others.
        #expect(lists.filter { $0.group == HostPruning.group }.map(\.id) == ["adguard-15"])
        // AdGuard's Base, Tracking Protection and Social Media filters, as its Safari app builds them.
        for id in ["adguard-2", "adguard-3", "adguard-4"] {
            let number = id.dropFirst("adguard-".count)
            #expect(
                lists.first { $0.id == id }?.url.absoluteString
                    == "https://filters.adtidy.org/extension/safari/filters/\(number)_optimized.txt")
        }
    }

    @Test("Each list appears once: AdGuard's Safari build beats uBlock's copy, the defaults beat both")
    func noDuplicates() {
        let lists = BlocklistCatalog.lists(uBlock: uBlock, adGuard: adGuard)
        let ids = lists.map(\.id)
        #expect(Set(ids).count == ids.count)
        // uBlock's EasyList entry and AdGuard's (101) are the default one.
        #expect(lists.filter { $0.title == "EasyList" }.count == 1)
        // uBlock's TUR-0 and cookie list point into AdGuard's uBlock folder; AdGuard's Safari builds win.
        #expect(!ids.contains("TUR-0"))
        #expect(!ids.contains("adguard-cookies"))
        #expect(ids.contains("adguard-18"))
        // Germany: the same address in both catalogs, so uBlock's (read first) stays.
        #expect(ids.contains("DEU-0"))
        #expect(!ids.contains("adguard-107"))
        #expect(!ids.contains("adguard-14"))
    }

    @Test("Catalog groups become kinds, languages and intervals, and only the defaults are on")
    func fieldsFromCatalogs() throws {
        let lists = BlocklistCatalog.lists(uBlock: uBlock, adGuard: adGuard)
        let pollock = try #require(lists.first { $0.id == "dpollock-0" })
        #expect(pollock.kind == .privacy)
        #expect(pollock.url.absoluteString == "https://someonewhocares.org/hosts/hosts")
        #expect(pollock.updateInterval == 13.0 * 86_400)
        #expect(!pollock.isDefault)
        let germany = try #require(lists.first { $0.id == "DEU-0" })
        #expect(germany.kind == .regional)
        #expect(germany.group == "ads")
        #expect(germany.languages == ["de", "dsb"])
        let tracking = try #require(lists.first { $0.id == "adguard-3" })
        #expect(tracking.kind == .privacy)
        #expect(lists.first { $0.id == "adguard-18" }?.updateInterval == 432_000)
    }
}
