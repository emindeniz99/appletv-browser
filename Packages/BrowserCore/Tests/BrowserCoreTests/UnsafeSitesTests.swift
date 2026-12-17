import BrowserCore
import Foundation
import Testing

/// Block Malware & Phishing Sites (docs/research/2026-12-17-malware-phishing-lists.md): one
/// switch for the lists of malware and phishing sites. It must turn exactly those lists on or off,
/// or it would quietly change what else the profile blocks; it must keep a profile's earlier
/// choices of those lists, since a list someone turned on must not go off by an update; and its
/// lists must be fetched daily when they say nothing, since phishing sites last days, not weeks.
@Suite struct UnsafeSitesTests {
    /// uBlock's catalog as it names the two malware-filter lists today: URLhaus at its 25 MB
    /// build of full addresses, phishing at the build with bare host names. And CERT Polska's
    /// warning list, also of unsafe sites (uBlock files it under regions), which the switch must
    /// leave alone.
    private let uBlock = Data(
        """
        {
          "urlhaus-1": { "content": "filters", "group": "malware", "title": "Online Malicious URL Blocklist",
            "contentURL": ["https://malware-filter.gitlab.io/urlhaus-filter/urlhaus-filter-vivaldi-online.txt",
              "assets/thirdparties/urlhaus-filter/urlhaus-filter-online.txt"] },
          "curben-phishing": { "content": "filters", "group": "malware", "off": true,
            "title": "Phishing URL Blocklist",
            "contentURL": "https://malware-filter.gitlab.io/phishing-filter/phishing-filter.txt" },
          "POL-3": { "content": "filters", "group": "regions", "off": true, "title": "CERT.PL's Warning List",
            "contentURL": "https://hole.cert.pl/domains/v2/domains_ublock.txt" }
        }
        """.utf8)

    private var lists: [Blocklist] { BlocklistCatalog.lists(uBlock: uBlock, adGuard: nil) }

    private func enabledIDs(_ choices: BlocklistChoices) -> Set<String> {
        Set(lists.filter(choices.isEnabled).map(\.id))
    }

    @Test("The switch turns exactly the badware, URLhaus and phishing lists on and off, and nothing else")
    func switchesExactlyItsLists() throws {
        let own: Set = ["ublock-badware", "urlhaus-1", "curben-phishing"]
        #expect(Set(UnsafeSites.lists(among: lists).map(\.id)) == own)
        // Other choices of the profile: a list turned on, a default turned off.
        var choices = BlocklistChoices(overrides: ["POL-3": true, "easylist": false])
        let before = enabledIDs(choices)
        #expect(choices.blocksUnsafeSites(among: lists), "on by default: all three are defaults")

        choices.setBlocksUnsafeSites(false, among: lists)
        #expect(!choices.blocksUnsafeSites(among: lists))
        #expect(before.subtracting(enabledIDs(choices)) == own, "off turns off its three lists only")
        #expect(enabledIDs(choices).contains("POL-3"), "another list of unsafe sites stays as it was")

        choices.setBlocksUnsafeSites(true, among: lists)
        #expect(enabledIDs(choices) == before)
        #expect(choices.overrides == ["POL-3": true, "easylist": false], "back on leaves no trace of its own")
    }

    @Test("A list turned off by hand shows the switch off, and pressing it turns all three on")
    func oneOffShowsOff() {
        var choices = BlocklistChoices()
        let phishing = lists.first { $0.id == "curben-phishing" }!
        choices.set(false, for: phishing)
        #expect(!choices.blocksUnsafeSites(among: lists))
        #expect(choices.isEnabled(lists.first { $0.id == "ublock-badware" }!), "the others stay on")
        choices.setBlocksUnsafeSites(true, among: lists)
        #expect(choices.isEnabled(phishing))
    }

    @Test("A profile's earlier choices of these lists stay, and its lists move to the builds that work")
    func earlierChoicesStay() throws {
        // Choices as an app before the switch stored them: URLhaus and phishing turned on by hand
        // (both were off by default), uBlock's badware list turned off.
        let stored = Data(
            #"{"overrides":{"urlhaus-1":true,"curben-phishing":true,"ublock-badware":false,"POL-3":true}}"#.utf8)
        let choices = try JSONDecoder().decode(BlocklistChoices.self, from: stored)
        let ids = enabledIDs(choices)
        #expect(ids.isSuperset(of: ["urlhaus-1", "curben-phishing", "POL-3"]), "nothing turned on is lost")
        #expect(!ids.contains("ublock-badware"), "nothing turned off comes back by itself")
        #expect(!choices.blocksUnsafeSites(among: lists))
        // The same ids, so the choices hold, at the builds the app can use: URLhaus's domain list
        // (uBlock's address is 25 MB, past `BlocklistRefresh.maxListBytes`) and the phishing build
        // whose `||host^` rules match the host, not any address that contains its name.
        let urlhaus = try #require(lists.first { $0.id == "urlhaus-1" })
        #expect(urlhaus.url.absoluteString.hasSuffix("/urlhaus-filter-agh-online.txt"))
        let phishing = try #require(lists.first { $0.id == "curben-phishing" })
        #expect(phishing.url.absoluteString.hasSuffix("/phishing-filter-ag.txt"))
        #expect(lists.filter { $0.title == "Phishing URL Blocklist" }.count == 1)
    }

    @Test("Its lists are fetched daily when they carry no Expires line; one that does keeps its own")
    func dailyOnlyWithoutExpires() throws {
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let dayAndHourAgo = now.addingTimeInterval(-25 * 3_600)
        func decide(_ list: Blocklist, expires: TimeInterval?) -> BlocklistRefresh.Decision {
            BlocklistRefresh.decide(
                ListFetchState(lastSuccess: dayAndHourAgo, expires: expires), baseline: nil, hasCachedText: true,
                catalogInterval: list.updateInterval, now: now)
        }
        let own = UnsafeSites.lists(among: lists)
        #expect(own.count == 3)
        for list in own {
            #expect(decide(list, expires: nil) == .fetch(ifNoneMatch: nil, ifModifiedSince: nil), "\(list.id)")
            // uBlock's badware list says `Expires: 5 days`; that still holds.
            #expect(decide(list, expires: 5 * 86_400) == .keep, "\(list.id)")
        }
        // Every other list keeps the 4 days of a list that says nothing.
        let easyList = try #require(lists.first { $0.id == "easylist" })
        #expect(decide(easyList, expires: nil) == .keep)
    }

    @Test("A page a badware group blocked is an unsafe site; one the ad lists or My Filters blocked is not")
    func blockedPageSaysUnsafe() {
        #expect(PageBlocker(groups: [.init(name: "badware", lists: ["Phishing URL Blocklist"])]).isUnsafeSite)
        #expect(PageBlocker(groups: [.init(name: "ads", lists: []), .init(name: "badware-2", lists: [])]).isUnsafeSite)
        #expect(!PageBlocker(groups: [.init(name: "ads", lists: ["EasyList"])]).isUnsafeSite)
        #expect(!PageBlocker(groups: [.init(name: MyFilters.groupName, lists: [])]).isUnsafeSite)
        #expect(!PageBlocker().isUnsafeSite)
    }
}
