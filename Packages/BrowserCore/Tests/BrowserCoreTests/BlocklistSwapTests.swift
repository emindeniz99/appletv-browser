import BrowserCore
import Foundation
import Testing

/// A new build or a refreshed list changes a group's JSON, and the new compiled list takes seconds
/// to minutes to arrive. On 2026-11-08 a new build left the Apple TV with no list attached for 8
/// minutes, so pages loaded their ads. The old compiled lists were in the store all along. These
/// tests hold the rules that stop that: an old list covers its group until the new one is in,
/// across a relaunch, and a first install compiles the quickest protection first.
@Suite struct BlocklistSwapTests {
    private func digest(_ character: Character) -> String { String(repeating: character, count: 64) }

    private func entry(_ group: String, rules: Int, digest: String) -> BlocklistPlan.Entry {
        let source = GroupSource(group: group, listIDs: [group, "fix"], sha256: digest, rules: rules, origin: .bundled)
        return BlocklistPlan.entries(
            wanted: [BlocklistGroup(name: group, listIDs: [group, "fix"], estimatedRules: rules)], updated: [],
            bundled: [source])[0]
    }

    private func id(_ group: String, _ character: Character) -> String {
        RuleListIdentifier.make(group: group, digest: digest(character))
    }

    @Test("After an update, each group keeps the list the last run compiled until its new one compiles")
    func oldListCoversTheGap() {
        let plan = [
            entry("ads", rules: 118_000, digest: digest("b")), entry("hosts", rules: 34_000, digest: digest("b")),
        ]
        let store: [(identifier: String, modified: Date?)] = [(id("ads", "a"), nil), (id("hosts", "a"), nil)]
        #expect(
            BlocklistPlan.previousLists(for: plan, attached: [], store: store)
                == ["ads": id("ads", "a"), "hosts": id("hosts", "a")])
    }

    @Test("A relaunch in the middle finds the lists it compiled and the old ones for the rest")
    func relaunchMidCompile() {
        // The first run compiled hosts and died during ads; cleanup runs only at the end of an
        // update, so the old ads list is still there.
        let plan = [
            entry("ads", rules: 118_000, digest: digest("b")), entry("hosts", rules: 34_000, digest: digest("b")),
        ]
        let store: [(identifier: String, modified: Date?)] = [
            (id("ads", "a"), nil), (id("hosts", "a"), nil), (id("hosts", "b"), nil),
        ]
        // hosts gets its new list straight from the store; ads stays covered by the old one.
        #expect(BlocklistPlan.previousLists(for: plan, attached: [], store: store) == ["ads": id("ads", "a")])
    }

    @Test("A group already attached in this run keeps what it has; strangers and other groups are never used")
    func onlyOurGroupWhenNothingAttached() {
        let plan = [
            entry("ads", rules: 118_000, digest: digest("b")), entry("privacy", rules: 62_000, digest: digest("b")),
        ]
        let store: [(identifier: String, modified: Date?)] = [
            (id("ads", "a"), nil), (id("privacy-2", "a"), nil), ("wb-block-list", nil), ("someone-else", nil),
        ]
        // ads is attached (a list was turned off mid-run); privacy has no old list of its own:
        // privacy-2's is a different group and must not stand in for it.
        #expect(BlocklistPlan.previousLists(for: plan, attached: ["ads"], store: store).isEmpty)
    }

    @Test("With several old lists for a group, the newest file is the one the last run used")
    func newestOldList() {
        let plan = [entry("ads", rules: 118_000, digest: digest("c"))]
        let store: [(identifier: String, modified: Date?)] = [
            (id("ads", "a"), Date(timeIntervalSince1970: 2_000)), (id("ads", "b"), Date(timeIntervalSince1970: 1_000)),
        ]
        #expect(BlocklistPlan.previousLists(for: plan, attached: [], store: store) == ["ads": id("ads", "a")])
    }

    @Test("Cleanup after the swap removes the old lists and keeps one that still covers a failed compile")
    func cleanupKeepsWhatIsAttached() {
        // ads compiled; privacy's new JSON failed, so its old list is still attached.
        let attached = [id("ads", "b"), id("privacy", "a")]
        let store = [id("ads", "a"), id("ads", "b"), id("privacy", "a")]
        #expect(RuleListIdentifier.stale(store, keeping: Set(attached)) == [id("ads", "a")])
    }

    @Test("A first install compiles the small groups first; groups an old list covers wait for them")
    func compileOrder() {
        let plan = [
            entry("ads", rules: 118_000, digest: digest("b")), entry("privacy", rules: 62_000, digest: digest("b")),
            entry("badware", rules: 6_000, digest: digest("b")), entry("hosts", rules: 34_000, digest: digest("b")),
        ]
        #expect(
            BlocklistPlan.compileOrder(plan, attached: []).map(\.group.name) == ["badware", "hosts", "privacy", "ads"])
        // badware is covered by its old list: the uncovered groups go first.
        #expect(
            BlocklistPlan.compileOrder(plan, attached: ["badware"]).map(\.group.name)
                == ["hosts", "privacy", "ads", "badware"])
    }

    @Test("A gap in the 100 ms ticks is time suspended; ticks on time, in front or in the background, are not")
    func suspendedTime() {
        let start = ContinuousClock.now
        var suspended = SuspendedTime()
        // Running: ticks every 100 ms, some a little late.
        for tick in 0..<50 { suspended.tick(at: start + .milliseconds(tick * 100 + (tick % 3) * 40)) }
        #expect(suspended.total == .zero)
        // Suspended for 468 s, then running again.
        suspended.tick(at: start + .seconds(473))
        suspended.tick(at: start + .milliseconds(473_100))
        #expect(suspended.total > .seconds(467) && suspended.total < .seconds(469))
    }
}
