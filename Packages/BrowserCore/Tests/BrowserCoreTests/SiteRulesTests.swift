import Foundation
import Testing

@testable import BrowserCore

private func url(_ string: String) -> URL { URL(string: string)! }

/// Allowed Websites Only (C36) is a parent's fence: a listed site and its subdomains must open, and
/// nothing else may, including a host that merely ends in the same letters. A scheme or a port the
/// owner typed narrows the entry, so "https://example.com" keeps the http page out.
@Suite struct AllowedSitesTests {
    @Test func aListedSiteAndItsSubdomainsOpen() {
        let sites = AllowedSites(["example.com"])
        #expect(sites.admits(url("https://example.com/")))
        #expect(sites.admits(url("http://example.com/a?b")))
        #expect(sites.admits(url("https://www.example.com/")))
        #expect(sites.admits(url("https://news.example.com/x")))
    }

    @Test func aHostThatOnlyEndsTheSameIsRefused() {
        let sites = AllowedSites(["example.com"])
        #expect(!sites.admits(url("https://badexample.com/")))
        #expect(!sites.admits(url("https://example.com.evil.example/")))
        #expect(!sites.admits(url("https://other.example/?u=example.com")))
    }

    @Test func aSubdomainEntryDoesNotOpenItsParent() {
        let sites = AllowedSites(["kids.example.com"])
        #expect(sites.admits(url("https://kids.example.com/")))
        #expect(!sites.admits(url("https://example.com/")))
        #expect(!sites.admits(url("https://adults.example.com/")))
    }

    @Test func aTypedSchemeOrPortNarrowsTheEntry() {
        let secure = AllowedSites(["https://example.com"])
        #expect(secure.admits(url("https://example.com/")))
        #expect(!secure.admits(url("http://example.com/")))
        let port = AllowedSites(["127.0.0.1:8200"])
        #expect(port.admits(url("http://127.0.0.1:8200/page")))
        #expect(!port.admits(url("http://127.0.0.1:8201/page")))
        let anyPort = AllowedSites(["127.0.0.1"])
        #expect(anyPort.admits(url("http://127.0.0.1:8200/page")))
        #expect(!anyPort.admits(url("http://localhost:8200/page")))
        #expect(AllowedSites(["example.com:443"]).admits(url("https://example.com/")))
    }

    @Test func entriesAreReadAsTypedAndCleaned() {
        let sites = AllowedSites(
            text: "  WWW.Example.COM/path, https://video.example:8443\nexample.com ftp://x.example ;bad host")
        #expect(sites.lines == ["example.com", "https://video.example:8443", "bad", "host"])
        #expect(AllowedSites.entry(from: "") == nil)
        #expect(AllowedSites.entry(from: "ftp://example.com") == nil)
        #expect(AllowedSites.entry(from: "example.com:99999") == nil)
        #expect(AllowedSites.entry(from: "user@example.com") == nil)
    }

    @Test func onlyWebAddressesAreJudged() {
        let sites = AllowedSites(["example.com"])
        #expect(!sites.admits(url("data:text/html,hi")))
        #expect(!sites.admits(url("ftp://example.com/")))
    }
}

/// One decision point for both features: with the setting off nothing is refused, and with it
/// on every web page outside the list is, with its host for the error screen. Search stays on
/// only when its engine's results are on the list.
@Suite struct NavigationRulesTests {
    @Test func offRefusesNothing() {
        let rules = NavigationRules(allowed: nil)
        #expect(rules.admission(of: url("https://anything.example/")) == .allowed)
        #expect(rules.allowsSearch(with: url("https://www.google.com/search?q=x")))
    }

    @Test func onRefusesPagesOutsideTheList() {
        let rules = NavigationRules(allowed: AllowedSites(["kids.example"]))
        #expect(rules.admission(of: url("https://kids.example/a")) == .allowed)
        #expect(rules.admission(of: url("https://other.example/a")) == .notAllowed(host: "other.example"))
        #expect(rules.admission(of: url("data:text/html,<b>x</b>")) == .notAllowed(host: ""))
        #expect(rules.admission(of: url("about:blank")) == .allowed)
        #expect(rules.admission(of: nil) == .allowed)
    }

    @Test func searchNeedsItsEngineOnTheList() {
        let rules = NavigationRules(allowed: AllowedSites(["duckduckgo.com"]))
        #expect(rules.allowsSearch(with: url("https://duckduckgo.com/?q=x")))
        #expect(!rules.allowsSearch(with: url("https://www.google.com/search?q=x")))
    }
}

/// The list's lock is the owner's whenever the owner has one: a parent fences a child's profile,
/// and a child who knows their own PIN must not be able to take the fence down. The profile's own
/// lock guards it only while the owner has none. Turning the fence on never asks; loosening it
/// while on does.
@Suite struct AllowedSitesGateTests {
    @Test func theOwnersLockComesFirstEvenOverTheProfilesOwn() {
        let both: Set<String> = ["default", "kid"]
        #expect(AllowedSitesGate.lockProfile(current: "kid", ownerID: "default", hasLock: both.contains) == "default")
        #expect(
            AllowedSitesGate.lockProfile(current: "teen", ownerID: "default", hasLock: both.contains) == "default")
        #expect(
            AllowedSitesGate.lockProfile(current: "default", ownerID: "default", hasLock: both.contains) == "default")
    }

    @Test func theProfilesOwnLockOnlyWhileTheOwnerHasNone() {
        let kidOnly: Set<String> = ["kid"]
        #expect(AllowedSitesGate.lockProfile(current: "kid", ownerID: "default", hasLock: kidOnly.contains) == "kid")
        #expect(AllowedSitesGate.lockProfile(current: "teen", ownerID: "default", hasLock: kidOnly.contains) == nil)
        #expect(AllowedSitesGate.lockProfile(current: "default", ownerID: "default", hasLock: { _ in false }) == nil)
    }

    @Test func onlyLooseningWhileOnNeedsTheLock() {
        #expect(AllowedSitesGate.needsLock(isOn: true, turningOff: true, changingList: false))
        #expect(AllowedSitesGate.needsLock(isOn: true, turningOff: false, changingList: true))
        #expect(!AllowedSitesGate.needsLock(isOn: false, turningOff: false, changingList: true))
        #expect(!AllowedSitesGate.needsLock(isOn: false, turningOff: false, changingList: false))
    }
}

/// Third-Party Requests (C26) is one small WebKit list per choice. The first rule must block
/// every third-party load but a link's new tab; each allowed host must pass for itself, its
/// subdomains and everything its frame loads, and nothing that only resembles it; the video
/// preset must let media and stream files through. The list's name must never carry the site.
@Suite struct ThirdPartyRulesTests {
    private func rules(_ policy: ThirdPartyPolicy) -> [[String: Any]] {
        let json = ThirdPartyRules.json(for: policy)
        return (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [[String: Any]] ?? []
    }

    private func matches(_ pattern: String, _ address: String) -> Bool {
        let regex = try! NSRegularExpression(pattern: pattern)
        return regex.firstMatch(in: address, range: NSRange(address.startIndex..., in: address)) != nil
    }

    @Test func theFirstRuleBlocksThirdPartyLoadsButNotPopups() {
        let first = rules(ThirdPartyPolicy(mode: .block)).first
        let trigger = first?["trigger"] as? [String: Any]
        #expect((first?["action"] as? [String: String])?["type"] == "block")
        #expect(trigger?["load-type"] as? [String] == ["third-party"])
        let types = trigger?["resource-type"] as? [String] ?? []
        #expect(!types.contains("popup"))
        #expect(types.contains("document") && types.contains("script") && types.contains("fetch"))
        #expect(rules(ThirdPartyPolicy(mode: .block)).count == 1)
    }

    @Test func anAllowedHostPassesWithItsSubdomainsAndItsFrames() {
        let all = rules(ThirdPartyPolicy(mode: .block, allowedHosts: ["player.example"]))
        #expect(all.count == 3)
        let own = (all[1]["trigger"] as? [String: Any])?["url-filter"] as? String ?? ""
        #expect(matches(own, "https://player.example/embed/1"))
        #expect(matches(own, "https://cdn.player.example:8443/a.js"))
        #expect(!matches(own, "https://notplayer.example/a.js"))
        #expect(!matches(own, "https://player.example.evil.example/a.js"))
        #expect(!matches(own, "https://evil.example/?u=https://player.example/"))
        // The allowed host as a user name: these go to evil.example
        // (docs/bugs/2026-12-22-third-party-block-passed-by-address-with-password.md).
        #expect(!matches(own, "http://player.example@evil.example/p.gif"))
        #expect(!matches(own, "http://player.example:x@evil.example/p.gif"))
        #expect(!matches(own, "http://player.example:80@evil.example/p.gif"))
        #expect(!matches(own, "http://cdn.player.example:@evil.example:8080/p.gif"))
        let frame = all[2]["trigger"] as? [String: Any]
        #expect(frame?["if-frame-url"] as? [String] == [own])
        #expect((all[2]["action"] as? [String: String])?["type"] == "ignore-previous-rules")
    }

    @Test func theVideoPresetLetsMediaAndStreamFilesThrough() {
        let all = rules(ThirdPartyPolicy(mode: .video))
        // The rules that let any resource type through by its address alone.
        let filters = all.compactMap { rule -> String? in
            let trigger = rule["trigger"] as? [String: Any] ?? [:]
            return trigger["resource-type"] == nil ? trigger["url-filter"] as? String : nil
        }
        let media = all.contains { ($0["trigger"] as? [String: Any])?["resource-type"] as? [String] == ["media"] }
        #expect(media)
        #expect(filters.contains { matches($0, "https://cdn.example/v/master.m3u8?t=1") })
        #expect(filters.contains { matches($0, "https://cdn.example/v/seg-1.ts") })
        #expect(filters.contains { matches($0, "https://cdn.example/v/seg-1.ts?x=2") })
        #expect(filters.contains { matches($0, "https://cdn.example/v/film.mp4/init-1") })
        #expect(!filters.contains { matches($0, "https://ads.example/track.js") })
        // The film's address told to a tracker, and an ending in the host's name.
        #expect(!filters.contains { matches($0, "https://ads.example/hit?u=https://cdn.example/film.mp4") })
        #expect(!filters.contains { matches($0, "https://ads.example/hit?q=.ts") })
        #expect(!filters.contains { matches($0, "https://a.mp4ads.example/hit") })
    }

    @Test func theNameIsADigestOfTheChoicesNeverTheSite() {
        let one = ThirdPartyRules.identifier(
            for: ThirdPartyPolicy(mode: .block, allowedHosts: ["b.example", "a.example"]))
        let same = ThirdPartyRules.identifier(
            for: ThirdPartyPolicy(mode: .block, allowedHosts: ["A.example", "b.example"]))
        let other = ThirdPartyRules.identifier(for: ThirdPartyPolicy(mode: .video, allowedHosts: ["a.example"]))
        #expect(one == same)
        #expect(one != other)
        #expect(one.hasPrefix(ThirdPartyRules.identifierPrefix))
        #expect(!one.contains("example"))
    }

    @Test func hostsAreCleanedOrRefused() {
        #expect(ThirdPartyRules.host(from: "https://WWW.Cdn.Example:8443/x?y") == "cdn.example")
        #expect(ThirdPartyRules.host(from: "cdn.example.") == "cdn.example")
        #expect(ThirdPartyRules.host(from: "1.2.3.4") == "1.2.3.4")
        #expect(ThirdPartyRules.host(from: "a.*.example") == nil)
        #expect(ThirdPartyRules.host(from: "[::1]") == nil)
        #expect(ThirdPartyRules.host(from: "") == nil)
    }

    @Test func onlyThePagesOwnListApplies() {
        let lists = ["wb-thirdparty-a", "wb-thirdparty-b"]
        let on = ThirdPartyRules.pageLists(
            blocking: true, thirdParty: "wb-thirdparty-a", thirdPartyLists: lists, extensionLists: ["wb-extension-x"])
        #expect(on.enabled && on.exceptions == ["wb-thirdparty-b"])
        let none = ThirdPartyRules.pageLists(
            blocking: true, thirdParty: nil, thirdPartyLists: lists, extensionLists: [])
        #expect(none.exceptions == Set(lists))
        // Blocking off for the site turns the block lists off; its own third-party list and the
        // extensions' lists stay on.
        let off = ThirdPartyRules.pageLists(
            blocking: false, thirdParty: "wb-thirdparty-a", thirdPartyLists: lists, extensionLists: ["wb-extension-x"])
        #expect(!off.enabled && off.exceptions == ["wb-extension-x", "wb-thirdparty-a"])
    }
}

/// The video preset's hosts come from what the page's player did: its streams, the frame that
/// loaded them, a large frame and blocked stream files. The page's own site is never a
/// third-party host, and hosts collapse to their site.
@Suite struct VideoHostInferenceTests {
    @Test func streamsFramesAndBlockedStreamFilesNameTheHosts() {
        let date = Date(timeIntervalSince1970: 0)
        let hosts = VideoHostInference.hosts(
            page: url("https://www.films.example/watch/1"),
            streams: [
                CapturedStream(
                    url: url("https://edge-3.cdn.example.net/a/master.m3u8"), kind: .manifest,
                    frameHost: "embed.player.example", date: date),
                CapturedStream(url: url("https://static.films.example/v.mp4"), kind: .progressive, date: date),
            ],
            frames: [url("https://iframe.other.example/embed")],
            blocked: [url("https://video.host.example/x.mpd"), url("https://ads.example/pixel.gif")])
        #expect(hosts == ["example.net", "host.example", "other.example", "player.example"])
    }
}

/// The two new fields are stored with the record's short keys, resolved field by field like the
/// others, and an unknown mode reads as Default rather than losing the site's other choices.
@Suite struct SitePreferencesThirdPartyTests {
    @Test func theFieldsRoundTripUnderShortKeys() throws {
        let record = SitePreferences(site: "films.example", thirdParty: .video, allowedHosts: ["player.example"])
        let data = try JSONEncoder().encode(record)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(object?["tp"] as? String == "video")
        #expect(object?["ah"] as? [String] == ["player.example"])
        #expect(try JSONDecoder().decode(SitePreferences.self, from: data) == record)
        #expect(record.thirdPartyPolicy == ThirdPartyPolicy(mode: .video, allowedHosts: ["player.example"]))
    }

    @Test func anUnknownModeReadsAsDefault() throws {
        let data = Data(#"{"s":"films.example","tp":"later","d":"on"}"#.utf8)
        let record = try JSONDecoder().decode(SitePreferences.self, from: data)
        #expect(record.thirdParty == nil)
        #expect(record.dark == .on)
    }

    @Test func theMostSpecificSiteWinsAndAnEmptyListIsNothing() {
        let list = SitePreferenceList(entries: [
            SitePreferences(site: "films.example", thirdParty: .block, allowedHosts: ["a.example"]),
            SitePreferences(site: "kids.films.example", thirdParty: .video),
            SitePreferences(site: "empty.example", allowedHosts: []),
        ])
        let child = list.resolved(for: url("https://kids.films.example/"))
        #expect(child.thirdParty == .video)
        #expect(child.allowedHosts == ["a.example"])
        #expect(list.resolved(for: url("https://films.example/")).thirdParty == .block)
        #expect(!list.sites.contains("empty.example"))
    }
}

/// This Site lists what the page's list blocked so a broken player gets its host back in one
/// press: by site, most blocked first, with the newest addresses kept for the video preset.
@Suite struct ThirdPartyBlockedLoadsTests {
    @Test func sitesComeMostBlockedFirst() {
        var loads = ThirdPartyBlockedLoads()
        loads.record(url("https://a.tracker.example/p.gif"))
        loads.record(url("https://cdn.player.example/v.m3u8"))
        loads.record(url("https://b.tracker.example/q.js"))
        #expect(loads.sites == ["tracker.example", "player.example"])
        for index in 0..<60 { loads.record(url("https://x.example/\(index)")) }
        #expect(loads.addresses.count == ThirdPartyBlockedLoads.keptAddresses)
        #expect(loads.addresses.last == url("https://x.example/59"))
    }
}
