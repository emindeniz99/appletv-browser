import BrowserCore
import Testing

/// AdGuard's DNS filter has about 190,000 host rules; WebKit takes 150,000 in one compiled list. Dropping
/// the hosts the other groups already block makes it fit, but only a host another group really blocks
/// may go, or the TV would block less than before.
@Suite struct HostPruningTests {
    @Test("A host blocked by a plain rule elsewhere goes, with its subdomains; other lines stay")
    func prunesCoveredHosts() {
        let dns = """
            ! Title: DNS
            ||ads.example.com^
            ||cdn.ads.example.com^
            ||tracker.example.net^
            ||example.org^$third-party
            @@||ads.example.com^
            """
        let pruned = HostPruning.prune(dns, covered: ["ads.example.com"])
        #expect(
            pruned
                == "! Title: DNS\n||tracker.example.net^\n||example.org^$third-party\n@@||ads.example.com^")
        #expect(HostPruning.prune(dns, covered: []) == dns)
        // A parent of a covered host is not covered.
        #expect(HostPruning.prune("||example.com^", covered: ["ads.example.com"]) == "||example.com^")
    }

    @Test("Only plain host rules cover a host: one with options or a path blocks it only in part")
    func onlyPlainRulesCover() {
        let text = """
            ||ads.example.com^
            ||cdn.example.com^$script
            ||example.net/ads/^
            ||*.example.org^
            example.com##.ad
            """
        #expect(HostPruning.coveredHosts(in: text) == ["ads.example.com"])
    }

    @Test("A host its own list excepts in any way is not covered: the converter drops the rule")
    func exceptionsUncover() {
        let text = """
            ||ads.tiktok.com^
            @@||ads.tiktok.com^$popup
            ||ads.pinterest.com^
            @@||ads.pinterest.com/static/$image
            ||tracker.example.com^
            """
        #expect(HostPruning.coveredHosts(in: text) == ["tracker.example.com"])
    }
}
