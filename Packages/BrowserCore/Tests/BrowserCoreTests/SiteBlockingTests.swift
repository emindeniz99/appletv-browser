import BrowserCore
import Foundation
import Testing

/// "Blocking on This Site" is how a user rescues a page the lists break. It has to cover the site as the user
/// sees it (with or without "www.", its subdomains), never leak to a look-alike host, and stay inside its
/// share of UserDefaults however many sites are added.
@Suite struct BlockingOffSitesTests {
    private func url(_ string: String) -> URL { URL(string: string)! }

    @Test("Off for a site covers www and its subdomains, and nothing else")
    func matching() {
        var sites = BlockingOffSites()
        sites.set(true, for: url("https://www.Example.com/page"))
        #expect(sites.hosts == ["example.com"])
        #expect(sites.isOff(for: url("http://example.com/")))
        #expect(sites.isOff(for: url("https://news.example.com/a")))
        #expect(!sites.isOff(for: url("https://notexample.com/")))
        #expect(!sites.isOff(for: url("https://example.com.evil.test/")))
        #expect(!sites.isOff(for: nil))
        #expect(!sites.isOff(for: url("about:blank")))
    }

    @Test("Turning it back on from a subdomain turns the whole site back on, so the switch always changes")
    func backOn() {
        var sites = BlockingOffSites(hosts: ["example.com", "other.test"])
        sites.set(false, for: url("https://news.example.com/"))
        #expect(sites.hosts == ["other.test"])
        sites.set(true, for: url("https://other.test/"))
        #expect(sites.hosts == ["other.test"])
    }

    @Test("Past its share the site turned off longest ago goes, and the list stays within the share")
    func budget() throws {
        var sites = BlockingOffSites()
        for index in 0..<400 { sites.set(true, for: url("https://site\(index).example.org/")) }
        #expect(sites.hosts.count <= DefaultsBudget.blockingOffSites.maxItems)
        #expect(try JSONEncoder().encode(sites.hosts).count <= DefaultsBudget.blockingOffSites.maxBytes)
        #expect(sites.hosts.first == "site399.example.org")
        #expect(!sites.hosts.contains("site0.example.org"))
    }
}

/// The capsule shows how many loads the blocker stopped on the page. With several compiled lists WebKit
/// reports one load once per list that blocked it, which would double the count for every tracker that
/// EasyPrivacy and Peter Lowe both list.
@Suite struct BlockedLoadCounterTests {
    @Test("One load reported by two lists counts once")
    func sameLoadTwoLists() {
        var counter = BlockedLoadCounter()
        counter.record(url: "https://t.test/p.gif", list: "wb-blocklist-privacy-1")
        counter.record(url: "https://t.test/p.gif", list: "wb-blocklist-ads-2")
        #expect(counter.count == 1)
    }

    @Test("A second load of the same URL counts again, and so does every other URL")
    func repeatsAndOthers() {
        var counter = BlockedLoadCounter()
        counter.record(url: "https://t.test/p.gif", list: "privacy")
        counter.record(url: "https://t.test/p.gif", list: "privacy")
        counter.record(url: "https://ads.test/x.js", list: "ads")
        counter.record(url: "https://t.test/p.gif", list: "ads")
        #expect(counter.count == 4)
        counter.reset()
        #expect(counter.count == 0)
    }
}

/// The block lists' state shares UserDefaults with bookmarks. It must stay inside its share, and what it gives
/// up first must be what costs least: a lost ETag means one full download, a lost choice would silently turn a
/// list back on or off.
@Suite struct BlocklistChoicesTests {
    private func list(_ id: String, isDefault: Bool) -> Blocklist {
        Blocklist(id: id, title: id, url: URL(string: "https://l.test/\(id)")!, kind: .ads, isDefault: isDefault)
    }

    @Test("Only switches away from the default are stored")
    func overrides() {
        var choices = BlocklistChoices()
        let easyList = list("easylist", isDefault: true)
        let germany = list("DEU-0", isDefault: false)
        choices.set(false, for: easyList)
        choices.set(true, for: germany)
        #expect(choices.overrides == ["easylist": false, "DEU-0": true])
        choices.set(true, for: easyList)
        #expect(choices.overrides == ["DEU-0": true])
        #expect(choices.isEnabled(easyList) && choices.isEnabled(germany))
    }

    @Test("Over the share, fetch states of lists that are off go first, then the oldest; choices stay")
    func fitting() throws {
        var choices = BlocklistChoices()
        for index in 0..<40 { choices.set(true, for: list("on\(index)", isDefault: false)) }
        let etag = String(repeating: "e", count: 120)
        for index in 0..<60 {
            choices.fetchStates["l\(index)"] = ListFetchState(
                etag: etag, lastSuccess: Date(timeIntervalSinceReferenceDate: Double(index)))
        }
        let enabled = Set((0..<60).filter { $0 % 2 == 0 }.map { "l\($0)" })
        let fitted = choices.fitted(enabled: enabled)
        #expect(try JSONEncoder().encode(fitted).count <= DefaultsBudget.blocklistState.maxBytes)
        #expect(fitted.overrides == choices.overrides)
        #expect(!fitted.fetchStates.isEmpty)
        // Every kept state of a list that is off means no state of an enabled list was dropped.
        let droppedEnabled = enabled.filter { fitted.fetchStates[$0] == nil }
        let keptDisabled = fitted.fetchStates.keys.filter { !enabled.contains($0) }
        #expect(droppedEnabled.isEmpty || keptDisabled.isEmpty)
        #expect(fitted.fetchStates["l58"] != nil)
    }
}
