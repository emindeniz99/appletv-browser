import BrowserCore
import Foundation
import Testing

/// The block list reaches WebKit as content rule list JSON. A rule that fails to compile turns blocking off
/// entirely, a filter that is too loose breaks ordinary sites, and one that is too tight lets trackers through.
@Suite struct ContentRuleListTests {
    private func rules() throws -> [[String: Any]] {
        let data = try #require(ContentRuleList.json().data(using: .utf8))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [[String: Any]])
    }

    private func matches(_ domain: String, _ url: String) throws -> Bool {
        let regex = try NSRegularExpression(
            pattern: ContentRuleList.urlFilter(for: domain), options: [.caseInsensitive])
        return regex.firstMatch(in: url, range: NSRange(url.startIndex..., in: url)) != nil
    }

    @Test("Every listed domain becomes exactly one blocking rule")
    func oneRulePerDomain() throws {
        let rules = try rules()
        #expect(rules.count == ContentRuleList.blockedDomains.count)
        for rule in rules {
            let action = try #require(rule["action"] as? [String: Any])
            #expect(action["type"] as? String == "block")
        }
    }

    @Test("Rules only fire on third-party loads, so the page the user opened is never blocked")
    func thirdPartyOnly() throws {
        for rule in try rules() {
            let trigger = try #require(rule["trigger"] as? [String: Any])
            #expect(trigger["load-type"] as? [String] == ["third-party"])
        }
    }

    @Test(
        "A tracker's own host and its subdomains are caught on any scheme and port",
        arguments: [
            "https://doubleclick.net/x", "https://ad.doubleclick.net/pixel?x=1", "http://a.b.doubleclick.net:8080/",
            "HTTPS://STATS.G.DOUBLECLICK.NET/j", "wss://doubleclick.net/socket",
        ])
    func catchesTrackerHosts(url: String) throws {
        #expect(try matches("doubleclick.net", url))
    }

    @Test(
        "Look-alike hosts and paths that only mention the tracker still load",
        arguments: [
            "https://notdoubleclick.net/", "https://doubleclick.net.example.com/",
            "https://example.com/doubleclick.net/",
            "https://example.com/?ref=https://doubleclick.net/", "https://doubleclickxnet/",
        ])
    func sparesLookAlikes(url: String) throws {
        #expect(try !matches("doubleclick.net", url))
    }

    @Test("Filters stay inside the regex subset WebKit compiles (no alternation or counted repeats)")
    func webKitRegexSubset() {
        for domain in ContentRuleList.blockedDomains {
            let filter = ContentRuleList.urlFilter(for: domain)
            #expect(!filter.contains("|"), "\(filter)")
            #expect(!filter.contains("{"), "\(filter)")
            // An unescaped dot would match any character, so every dot in the host is escaped.
            #expect(!filter.replacingOccurrences(of: "\\.", with: "").contains("."), "\(filter)")
        }
    }

    @Test("Only the domains asked for get rules")
    func customDomains() throws {
        let data = try #require(ContentRuleList.json(blocking: ["tracker.test"]).data(using: .utf8))
        let rules = try #require(try JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        #expect(rules.count == 1)
        let trigger = try #require(rules.first?["trigger"] as? [String: Any])
        #expect(trigger["url-filter"] as? String == #"^[^:]+://+([^:/]+\.)?tracker\.test[:/]"#)
    }
}
