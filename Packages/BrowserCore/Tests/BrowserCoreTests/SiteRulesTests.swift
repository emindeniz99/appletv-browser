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

/// The list's lock: the profile's own, else the owner's, so a child's profile without a PIN is
/// still guarded by the parent's. Turning the fence on never asks; loosening it while on does.
@Suite struct AllowedSitesGateTests {
    @Test func theProfilesOwnLockComesFirstThenTheOwners() {
        let locked: Set<String> = ["default", "kid"]
        #expect(AllowedSitesGate.lockProfile(current: "kid", ownerID: "default", hasLock: locked.contains) == "kid")
        #expect(
            AllowedSitesGate.lockProfile(current: "teen", ownerID: "default", hasLock: locked.contains) == "default")
        #expect(AllowedSitesGate.lockProfile(current: "teen", ownerID: "default", hasLock: { _ in false }) == nil)
        #expect(AllowedSitesGate.lockProfile(current: "default", ownerID: "default", hasLock: { _ in false }) == nil)
    }

    @Test func onlyLooseningWhileOnNeedsTheLock() {
        #expect(AllowedSitesGate.needsLock(isOn: true, turningOff: true, changingList: false))
        #expect(AllowedSitesGate.needsLock(isOn: true, turningOff: false, changingList: true))
        #expect(!AllowedSitesGate.needsLock(isOn: false, turningOff: false, changingList: true))
        #expect(!AllowedSitesGate.needsLock(isOn: false, turningOff: false, changingList: false))
    }
}
