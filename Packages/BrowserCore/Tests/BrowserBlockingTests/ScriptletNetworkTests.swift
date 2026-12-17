import BrowserCore
import Foundation
import Testing

/// A scriptlet runs inside every page its rules match, with the page's origin and cookies. The
/// library is there to change what a page does, not to make requests of its own: one that fetches
/// by itself (`google-ima3-dai` from Google's ad hosts, `cxense` from cxense.com) contacts hosts
/// the user's block lists may block, and `ScriptletLibrary.excluded` leaves it out. Until
/// Scriptlets 3.0.0 only an audit's read caught such a scriptlet. This test reads every scriptlet
/// the app keeps in the file it ships, so the next one that phones home fails here first.
///
/// It finds the APIs by name in the function's source, so it is a tripwire, not a sandbox: code
/// that builds the name at run time would pass. AdGuard's library has none.
@Suite struct ScriptletNetworkTests {
    /// The kept scriptlets whose code names a network API, how often it names each, and why that
    /// is allowed. Each wraps the page's own requests: it lets them through, changes their address
    /// or response, answers them without the network, or repeats the page's request to the same
    /// address to read the response, in place of the page's own. A count that changes means the
    /// code around those calls changed: read it again, then update the count here, or add the
    /// scriptlet to `ScriptletLibrary.excluded` if it now makes requests of its own.
    private static let reviewed: [String: (mentions: [String: Int], reason: String)] = [
        "json-prune-fetch-response": (
            ["fetch": 4], "wraps fetch; passes the page's call on and prunes the JSON it returns"
        ),
        "json-prune-xhr-response": (
            ["XMLHttpRequest": 16],
            "wraps XMLHttpRequest; repeats the page's request to its own address and prunes the JSON"
        ),
        "m3u-prune": (
            ["fetch": 5, "XMLHttpRequest": 8],
            "wraps fetch and XMLHttpRequest; changes the playlists the page loads, at the page's addresses"
        ),
        "prevent-fetch": (["fetch": 4], "wraps fetch; answers a matching call itself, passes the others on"),
        "prevent-xhr": (
            ["XMLHttpRequest": 12],
            "wraps XMLHttpRequest; answers a matching request itself (its own request is opened, never sent)"
        ),
        "remove-request-query-parameter": (
            ["fetch": 2, "XMLHttpRequest": 2], "wraps fetch and open; removes parameters from the page's address"
        ),
        "trusted-json-set-fetch-response": (
            ["fetch": 4], "wraps fetch; sets a value in the JSON the page's call returns (trusted lists only)"
        ),
        "trusted-json-set-xhr-response": (
            ["XMLHttpRequest": 16],
            "as json-prune-xhr-response, setting a value instead of pruning (trusted lists only)"
        ),
        "trusted-prevent-xhr": (["XMLHttpRequest": 12], "as prevent-xhr (trusted lists only)"),
        "trusted-replace-fetch-response": (
            ["fetch": 5], "wraps fetch; replaces text in the response of the page's call (trusted lists only)"
        ),
        "trusted-replace-xhr-response": (
            ["XMLHttpRequest": 7],
            "wraps XMLHttpRequest; repeats the page's request to its own address and replaces text (trusted lists only)"
        ),
        "xml-prune": (
            ["fetch": 5, "XMLHttpRequest": 8],
            "wraps fetch and XMLHttpRequest; prunes the XML the page loads, at the page's addresses"
        ),
    ]

    /// The shipped file, and the library the app makes of it.
    private static func shipped() throws -> (entries: [[String: Any]], library: ScriptletLibrary) {
        let url = URL(filePath: #filePath).deletingLastPathComponent().appending(
            path: "../../../../Browser/Resources/AdGuard/scriptlets/scriptlets.corelibs.json")
        let data = try Data(contentsOf: url.standardized)
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let entries = try #require(root["scriptlets"] as? [[String: Any]])
        return (entries, try #require(ScriptletLibrary(corelibsJSON: data)))
    }

    /// How often the code names each network API a scriptlet could reach a host with by itself.
    private static func mentions(in code: String) -> [String: Int] {
        // Simple word boundaries: the default, Unicode's, reads `window.fetch` as one word.
        let names = #/\b(fetch|XMLHttpRequest|sendBeacon|WebSocket|EventSource)\b/#.wordBoundaryKind(.simple)
        var counts: [String: Int] = [:]
        for match in code.matches(of: names) {
            counts[String(match.1), default: 0] += 1
        }
        return counts
    }

    @Test("Every scriptlet the app keeps that names a network API has been read and allowed, at that count")
    func keptScriptletsMakeNoRequestsOfTheirOwn() throws {
        let (entries, library) = try Self.shipped()
        var found: [String: [String: Int]] = [:]
        for entry in entries {
            guard let name = (entry["names"] as? [String])?.first, let code = library.function(named: name) else {
                continue
            }
            let counts = Self.mentions(in: code)
            if !counts.isEmpty { found[name] = counts }
        }
        for (name, counts) in found.sorted(by: { $0.key < $1.key }) {
            #expect(
                Self.reviewed[name]?.mentions == counts,
                """
                \(name) names \(counts.sorted { $0.key < $1.key }) and is \
                \(Self.reviewed[name] == nil ? "not on the reviewed list" : "reviewed with other counts"): \
                read what it requests; leave it out in ScriptletLibrary.excluded or add it here with the reason
                """)
        }
        for name in Set(Self.reviewed.keys).subtracting(found.keys).sorted() {
            Issue.record("\(name) is reviewed but no kept scriptlet by that name names a network API any more")
        }
    }
}
