import BrowserCore
import Foundation
import Testing

/// The TV refreshes its block lists on its own. A failed or odd fetch (no network, a captive portal's HTML,
/// a truncated or huge body) must never take blocking away, a list must not be fetched more often than it
/// asks, and a list that did not change must not cost a multi-second recompile.
@Suite struct BlocklistRefreshTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let day: TimeInterval = 86_400

    @Test("A list is fetched once its own expiry has passed, and not before")
    func dueByExpiry() {
        let state = ListFetchState(etag: "\"e1\"", lastSuccess: now - 3 * day, expires: 4 * day)
        #expect(
            BlocklistRefresh.decide(state, baseline: nil, hasCachedText: true, catalogInterval: nil, now: now) == .keep)
        #expect(
            BlocklistRefresh.decide(state, baseline: nil, hasCachedText: true, catalogInterval: nil, now: now + day)
                == .fetch(ifNoneMatch: "\"e1\"", ifModifiedSince: nil))
    }

    @Test("A list never fetched here counts from the build that bundled it, with the catalog's interval")
    func bundledBaseline() {
        #expect(
            BlocklistRefresh.decide(nil, baseline: now - day, hasCachedText: false, catalogInterval: 5 * day, now: now)
                == .keep)
        #expect(
            BlocklistRefresh.decide(
                nil, baseline: now - 6 * day, hasCachedText: false, catalogInterval: 5 * day, now: now)
                == .fetch(ifNoneMatch: nil, ifModifiedSince: nil))
        #expect(
            BlocklistRefresh.decide(nil, baseline: nil, hasCachedText: false, catalogInterval: nil, now: now)
                == .fetch(ifNoneMatch: nil, ifModifiedSince: nil))
    }

    @Test("Validators are sent only when there is a cached copy a 304 can point at")
    func validatorsNeedACopy() {
        let state = ListFetchState(
            etag: "\"e1\"", lastModified: "Sat, 07 Nov 2026 08:32:39 GMT", lastSuccess: now - 9 * day)
        #expect(
            BlocklistRefresh.decide(state, baseline: nil, hasCachedText: false, catalogInterval: nil, now: now)
                == .fetch(ifNoneMatch: nil, ifModifiedSince: nil))
        #expect(
            BlocklistRefresh.decide(state, baseline: nil, hasCachedText: true, catalogInterval: nil, now: now)
                == .fetch(ifNoneMatch: "\"e1\"", ifModifiedSince: "Sat, 07 Nov 2026 08:32:39 GMT"))
    }

    @Test("After a failure the next try waits an hour, however overdue the list is")
    func backsOffAfterFailure() {
        let state = ListFetchState(lastSuccess: now - 30 * day, lastAttempt: now - 600, expires: 4 * day)
        #expect(
            BlocklistRefresh.decide(state, baseline: nil, hasCachedText: true, catalogInterval: nil, now: now) == .keep)
        #expect(
            BlocklistRefresh.decide(state, baseline: nil, hasCachedText: true, catalogInterval: nil, now: now + 3_600)
                != .keep)
    }

    @Test("The debug override shortens every interval")
    func override() {
        let state = ListFetchState(lastSuccess: now - 120, expires: 4 * day)
        #expect(
            BlocklistRefresh.decide(
                state, baseline: nil, hasCachedText: true, catalogInterval: nil, override: 60, now: now)
                == .fetch(ifNoneMatch: nil, ifModifiedSince: nil))
    }

    private let list = Data("[Adblock Plus 2.0]\n! Version: 7\n! Expires: 5 days\n||ads.test^\n".utf8)

    @Test("New bytes are a change to convert, with the new validators, version and expiry kept")
    func newContent() {
        let (state, result) = BlocklistRefresh.apply(
            .ok(body: list, etag: "\"e2\"", lastModified: "x"), to: ListFetchState(etag: "\"e1\""),
            cachedDigest: "old", now: now)
        #expect(result == .changed(String(decoding: list, as: UTF8.self)))
        #expect(
            state
                == ListFetchState(
                    etag: "\"e2\"", lastModified: "x", version: "7", lastSuccess: now, lastAttempt: now,
                    expires: 5 * day))
    }

    @Test("The same bytes again, or a 304, change nothing and cost no compile")
    func unchanged() {
        let digest = RuleListIdentifier.sha256(list)
        #expect(
            BlocklistRefresh.apply(
                .ok(body: list, etag: nil, lastModified: nil), to: nil, cachedDigest: digest, now: now
            )
            .result == .unchanged)
        let (state, result) = BlocklistRefresh.apply(
            .notModified, to: ListFetchState(etag: "\"e1\""), cachedDigest: digest, now: now)
        #expect(result == .unchanged)
        #expect(state.lastSuccess == now)
    }

    @Test(
        "Failures keep the last good list, only note the attempt, and say why for the log",
        arguments: [
            (BlocklistRefresh.Response.failed("HTTP 404"), "HTTP 404"),
            (
                .ok(body: Data("<!doctype html><title>Wi-Fi login</title>".utf8), etag: nil, lastModified: nil),
                "not a filter list (41 bytes)"
            ),
            (.ok(body: Data("! only comments\n".utf8), etag: nil, lastModified: nil), "not a filter list (16 bytes)"),
            (.ok(body: Data([0xFF, 0xFE, 0x00]), etag: nil, lastModified: nil), "not UTF-8"),
            (.ok(body: Data(count: 2_048), etag: nil, lastModified: nil), "2 KB, over the 1 KB cap"),
        ])
    func failures(response: BlocklistRefresh.Response, reason: String) {
        let before = ListFetchState(etag: "\"e1\"", lastSuccess: now - 9 * day)
        let (state, result) = BlocklistRefresh.apply(response, to: before, cachedDigest: "d", maxBytes: 1_024, now: now)
        #expect(result == .failed(reason))
        #expect(state.etag == "\"e1\"")
        #expect(state.lastSuccess == now - 9 * day)
        #expect(state.lastAttempt == now)
    }

    @Test("A 304 with nothing cached (Caches was emptied) is a failure, not a success")
    func notModifiedWithoutCopy() {
        #expect(
            BlocklistRefresh.apply(.notModified, to: nil, cachedDigest: nil, now: now).result
                == .failed("304 with no cached copy"))
    }

    private func source(_ group: String, _ ids: [String], _ origin: GroupSource.Origin, _ digest: String) -> GroupSource
    {
        GroupSource(group: group, listIDs: ids, sha256: digest, rules: 1, origin: origin)
    }

    @Test("Each group uses the JSON converted here from exactly its lists, then the bundled one, in that order")
    func planPrefersExactUpdated() {
        let wanted = [BlocklistGroup(name: "ads", listIDs: ["a", "fix"], estimatedRules: 2)]
        let updated = source("ads", ["a", "fix"], .updated, "11")
        let bundled = source("ads", ["a", "fix"], .bundled, "22")
        let entries = BlocklistPlan.entries(wanted: wanted, updated: [updated], bundled: [bundled])
        #expect(entries.first?.candidates == [updated, bundled])
        #expect(entries.first?.isApproximate == false)
    }

    @Test("With a list turned off and no converter, the group falls back to the bundled JSON and says so")
    func planFallsBackToBundled() {
        let wanted = [
            BlocklistGroup(name: "privacy", listIDs: ["ep", "fix"], estimatedRules: 2),
            BlocklistGroup(name: "annoyances", listIDs: ["cookies", "fix"], estimatedRules: 2),
        ]
        let bundled = source("privacy", ["ep", "pl", "fix"], .bundled, "33")
        let stale = source("privacy", ["ep", "pl", "fix"], .updated, "44")
        let entries = BlocklistPlan.entries(wanted: wanted, updated: [stale], bundled: [bundled])
        #expect(entries[0].candidates == [bundled])
        #expect(entries[0].isApproximate)
        // Nothing bundled for a group of lists never built: it waits for a converter.
        #expect(entries[1].candidates.isEmpty)
        #expect(!entries[1].isApproximate)
    }

    @Test("A group the build already made from exactly its lists is not converted again on the TV")
    func bundledGroupNeedsNoConversion() {
        let group = BlocklistGroup(name: "ads", listIDs: ["a", "fix"], estimatedRules: 2)
        let bundled = source("ads", ["a", "fix"], .bundled, "22")
        #expect(!BlocklistPlan.needsConversion(group, updated: [], bundled: [bundled], unconverted: []))
    }

    @Test("Turning a list on or off makes a set of lists nothing was built from, so the TV converts it")
    func changedSetNeedsConversion() {
        let bundled = source("ads", ["a", "fix"], .bundled, "22")
        let withB = BlocklistGroup(name: "ads", listIDs: ["a", "b", "fix"], estimatedRules: 3)
        let withoutA = BlocklistGroup(name: "ads", listIDs: ["fix"], estimatedRules: 1)
        #expect(BlocklistPlan.needsConversion(withB, updated: [], bundled: [bundled], unconverted: []))
        #expect(BlocklistPlan.needsConversion(withoutA, updated: [], bundled: [bundled], unconverted: []))
        let converted = source("ads", ["a", "b", "fix"], .updated, "33")
        #expect(!BlocklistPlan.needsConversion(withB, updated: [converted], bundled: [bundled], unconverted: []))
    }

    @Test("New text for a list converts every group it is in, until a conversion takes it in")
    func newTextNeedsConversion() {
        let ads = BlocklistGroup(name: "ads", listIDs: ["a", "fix"], estimatedRules: 2)
        let privacy = BlocklistGroup(name: "privacy", listIDs: ["p", "fix"], estimatedRules: 2)
        let bundled = [source("ads", ["a", "fix"], .bundled, "22"), source("privacy", ["p", "fix"], .bundled, "44")]
        #expect(BlocklistPlan.needsConversion(ads, updated: [], bundled: bundled, unconverted: ["fix"]))
        #expect(BlocklistPlan.needsConversion(privacy, updated: [], bundled: bundled, unconverted: ["fix"]))
        #expect(!BlocklistPlan.needsConversion(privacy, updated: [], bundled: bundled, unconverted: ["a"]))
    }

    @Test("Lists waiting for conversion survive a save, and choices saved before they existed still load")
    func unconvertedListsPersist() throws {
        var choices = BlocklistChoices()
        choices.unconvertedLists = ["easylist"]
        let data = try JSONEncoder().encode(choices)
        #expect(try JSONDecoder().decode(BlocklistChoices.self, from: data).unconvertedLists == ["easylist"])
        let old = Data(#"{"overrides":{"easylist":false},"fetchStates":{},"compileSeconds":{}}"#.utf8)
        let loaded = try JSONDecoder().decode(BlocklistChoices.self, from: old)
        #expect(loaded.unconvertedLists.isEmpty)
        #expect(loaded.overrides == ["easylist": false])
    }
}
