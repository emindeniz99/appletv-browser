import BrowserCore
import Foundation
import Testing

/// Each profile chooses its own block lists (owner, 2026-11-08: "someone wants it off"), but a set of
/// compiled lists is 77 MB in Caches and minutes of compiling on the TV. So profiles with the same choices
/// must share one compiled set, a switch must never compile what another profile already has, and cleaning
/// up the store must never remove a list some profile, active or not, still uses.
@Suite struct BlocklistSharingTests {
    private func digest(_ character: Character) -> String { String(repeating: character, count: 64) }

    private func list(_ id: String, _ kind: BlocklistKind, isDefault: Bool = true, group: String? = nil)
        -> Blocklist
    {
        Blocklist(
            id: id, title: id, url: URL(string: "https://lists.test/\(id).txt")!, kind: kind, group: group,
            isExceptionList: id == "fix", isDefault: isDefault)
    }

    private var catalog: [Blocklist] {
        [
            list("easylist", .ads), list("quick-fixes", .ads), list("easyprivacy", .privacy),
            list("dns", .other, group: HostPruning.group), list("fix", .ads),
        ]
    }

    /// The groups a profile's choices make, as `BlocklistLibrary` plans them.
    private func groups(_ choices: BlocklistChoices) -> [BlocklistGroup] {
        BlocklistGrouping.groups(for: catalog.filter(choices.isEnabled).map { ($0, 1_000) })
    }

    private func source(_ group: BlocklistGroup, _ origin: GroupSource.Origin, _ digest: Character) -> GroupSource {
        GroupSource(
            group: group.name, listIDs: group.listIDs, sha256: self.digest(digest), rules: 1, origin: origin,
            advancedSHA256: self.digest(digest), prunedAgainst: group.prunedAgainst)
    }

    /// The plan entry of a group whose candidates have `digests`, in order.
    private func entry(_ group: String, _ digests: Character...) -> BlocklistPlan.Entry {
        let wanted = BlocklistGroup(name: group, listIDs: [group, "fix"], estimatedRules: 1)
        return BlocklistPlan.entries(
            wanted: [wanted], updated: digests.map { source(wanted, .updated, $0) }, bundled: [])[0]
    }

    private func id(_ group: String, _ character: Character) -> String {
        RuleListIdentifier.make(group: group, digest: digest(character))
    }

    private func store(_ identifiers: String...) -> [(identifier: String, modified: Date?)] {
        identifiers.map { ($0, nil) }
    }

    // MARK: What a profile's choices make

    @Test("Two profiles with the same choices want the same groups, so the same compiled lists")
    func sameChoicesShare() {
        var first = BlocklistChoices()
        var second = BlocklistChoices()
        first.set(false, for: list("quick-fixes", .ads))
        second.set(false, for: list("quick-fixes", .ads))
        #expect(groups(first) == groups(second))
        let converted = groups(first).map { source($0, .updated, "a") }
        let identifiers = { (choices: BlocklistChoices) in
            BlocklistPlan.entries(wanted: groups(choices), updated: converted, bundled: [])
                .compactMap(\.candidates.first?.identifier)
        }
        #expect(identifiers(first) == identifiers(second))
        #expect(identifiers(first).count == 3)
    }

    @Test("A list turned off in one profile makes a group the other profile's lists never match")
    func differentChoicesDoNotShare() {
        var withoutFixes = BlocklistChoices()
        withoutFixes.set(false, for: list("quick-fixes", .ads))
        let all = groups(BlocklistChoices())
        let fewer = groups(withoutFixes)
        // The ads group of all lists, converted: never a candidate for the profile without quick fixes.
        let converted = [source(all[0], .updated, "a")]
        let entries = BlocklistPlan.entries(wanted: fewer, updated: converted, bundled: [])
        #expect(entries[0].group.name == "ads")
        #expect(entries[0].candidates.isEmpty)
        #expect(BlocklistPlan.needsConversion(fewer[0], updated: converted, bundled: [], unconverted: []))
    }

    /// The hosts group drops the hosts the other groups block (`HostPruning`), so its JSON depends on
    /// which other lists are on. Before, a profile (or a single user) with EasyPrivacy off kept the hosts
    /// group pruned against EasyPrivacy: hosts only the two lists named went unblocked though the DNS
    /// filter, still on, lists them. docs/bugs/2026-11-08-hosts-group-pruned.md.
    @Test("The hosts group is converted again when the lists it is pruned against change")
    func hostsGroupFollowsItsPruning() {
        var withoutPrivacy = BlocklistChoices()
        withoutPrivacy.set(false, for: list("easyprivacy", .privacy))
        let all = groups(BlocklistChoices())
        let fewer = groups(withoutPrivacy)
        let hostsAll = all.first { $0.name == HostPruning.group }!
        let hostsFewer = fewer.first { $0.name == HostPruning.group }!
        // Same lists in the group itself, pruned against different ones.
        #expect(hostsAll.listIDs == hostsFewer.listIDs)
        #expect(hostsAll.prunedAgainst == ["easylist", "easyprivacy", "quick-fixes"])
        #expect(hostsFewer.prunedAgainst == ["easylist", "quick-fixes"])
        // Only the other groups carry no pruning.
        #expect(all.filter { $0.name != HostPruning.group }.allSatisfy { $0.prunedAgainst.isEmpty })

        let bundled = [source(hostsAll, .bundled, "b")]
        #expect(!BlocklistPlan.needsConversion(hostsAll, updated: [], bundled: bundled, unconverted: []))
        #expect(BlocklistPlan.needsConversion(hostsFewer, updated: [], bundled: bundled, unconverted: []))
        // Until it is converted, the bundled hosts group stands in, and says it is approximate.
        let entry = BlocklistPlan.entries(wanted: [hostsFewer], updated: [], bundled: bundled)[0]
        #expect(entry.candidates == bundled && entry.isApproximate)
    }

    @Test("The pruning a bundled hosts group was built with comes from the other groups in the manifest")
    func bundledPruning() {
        let groups: [(name: String, listIDs: [String])] = [
            ("ads", ["easylist", "fix"]), ("privacy", ["easyprivacy", "fix"]), ("hosts", ["dns", "fix"]),
        ]
        #expect(
            BlocklistGrouping.prunedAgainst(group: "hosts", listIDs: ["dns", "fix"], among: groups)
                == ["easylist", "easyprivacy"])
        #expect(BlocklistGrouping.prunedAgainst(group: "ads", listIDs: ["easylist", "fix"], among: groups).isEmpty)
    }

    // MARK: The store

    @Test("Switching to a profile whose lists another profile compiled compiles nothing")
    func switchCompilesNothing() {
        let shared = [entry("ads", "a"), entry("privacy", "a")]
        let plan = BlocklistSharing.plan(
            profiles: [shared, shared], attached: [], store: store(id("ads", "a"), id("privacy", "a")))
        #expect(plan.compile.isEmpty)
        #expect(plan.remove.isEmpty)
        #expect(plan.chosen[0].map { $0?.identifier } == [id("ads", "a"), id("privacy", "a")])
    }

    @Test("A profile with other choices compiles only the group it does not share")
    func compileOnlyWhatNobodyHas() {
        let first = [entry("ads", "a"), entry("privacy", "a")]
        let second = [entry("ads", "b"), entry("privacy", "a")]
        let plan = BlocklistSharing.plan(
            profiles: [second, first], attached: [], store: store(id("ads", "a"), id("privacy", "a")))
        #expect(plan.compile == [id("ads", "b")])
        // The first profile's ads list stays for it.
        #expect(plan.keep.contains(id("ads", "a")))
        #expect(plan.remove.isEmpty)
    }

    @Test("Cleanup never removes a list the active profile or any other profile uses; it removes the rest")
    func cleanupKeepsEveryProfilesLists() {
        let active = [entry("ads", "a"), entry("privacy", "a")]
        let other = [entry("ads", "b"), entry("annoyances", "c")]
        let third = [entry("ads", "a")]
        let inStore = store(
            id("ads", "a"), id("ads", "b"), id("privacy", "a"), id("annoyances", "c"), id("privacy", "f"),
            "wb-block-list", "someone-else")
        let plan = BlocklistSharing.plan(
            profiles: [active, other, third], attached: [id("ads", "a"), id("privacy", "a")], store: inStore)
        let wanted = [id("ads", "a"), id("ads", "b"), id("privacy", "a"), id("annoyances", "c")]
        #expect(wanted.allSatisfy { !plan.remove.contains($0) })
        #expect(Set(plan.remove) == [id("privacy", "f"), "wb-block-list"])
    }

    @Test("A deleted profile's lists go with it; lists it shared stay")
    func deletedProfile() {
        let stays = [entry("ads", "a"), entry("privacy", "a")]
        let inStore = store(id("ads", "a"), id("ads", "b"), id("privacy", "a"))
        let before = BlocklistSharing.plan(
            profiles: [stays, [entry("ads", "b"), entry("privacy", "a")]], attached: [], store: inStore)
        #expect(before.remove.isEmpty)
        let after = BlocklistSharing.plan(profiles: [stays], attached: [], store: inStore)
        #expect(after.remove == [id("ads", "b")])
    }

    @Test("A list attached now stays, though no current candidate names it: it covers a compile")
    func attachedStays() {
        let plan = BlocklistSharing.plan(
            profiles: [[entry("ads", "b")]], attached: [id("ads", "a")], store: store(id("ads", "a")))
        #expect(plan.keep.contains(id("ads", "a")))
        #expect(plan.compile == [id("ads", "b")])
        #expect(plan.remove.isEmpty)
    }

    /// The swap rule (`BlocklistSwapTests`) for profiles: a profile whose group got new JSON while another
    /// profile was active keeps its own old list in the store, so when it comes back that list blocks until
    /// the new one compiles, rather than another profile's list of the same name.
    @Test("An inactive profile keeps its own old list until its new one compiles, and gets it back first")
    func inactiveProfileKeepsItsBridge() {
        let active = [entry("ads", "a")]
        let other = [entry("ads", "c")]  // its old list was "b"; "c" is not compiled yet
        let inStore: [(identifier: String, modified: Date?)] = [
            (id("ads", "a"), Date(timeIntervalSince1970: 2_000)), (id("ads", "b"), Date(timeIntervalSince1970: 1_000)),
        ]
        let plan = BlocklistSharing.plan(profiles: [active, other], attached: [id("ads", "a")], store: inStore)
        #expect(plan.keep.contains(id("ads", "b")))
        #expect(plan.remove.isEmpty)
        // Back on the other profile: its own old list, though the active one's is newer.
        #expect(
            BlocklistPlan.previousLists(for: other, attached: [], store: inStore, claimed: [id("ads", "a")])
                == ["ads": id("ads", "b")])
        // With no list of its own, any list of the group is better than none.
        #expect(
            BlocklistPlan.previousLists(
                for: other, attached: [], store: [inStore[0]], claimed: [id("ads", "a")]) == ["ads": id("ads", "a")])
    }

    // MARK: The advanced rules

    @Test("The advanced-rule engine is shared by the same groups, and differs when a group differs")
    func engineKey() {
        let ads = source(BlocklistGroup(name: "ads", listIDs: ["easylist", "fix"], estimatedRules: 1), .updated, "a")
        let fewer = source(BlocklistGroup(name: "ads", listIDs: ["fix"], estimatedRules: 1), .updated, "b")
        let privacy = source(
            BlocklistGroup(name: "privacy", listIDs: ["easyprivacy", "fix"], estimatedRules: 1), .updated, "c")
        let key = BlocklistSharing.engineKey(for: [ads, privacy])
        #expect(key == BlocklistSharing.engineKey(for: [ads, privacy]))
        // A list turned off changes its group's advanced rules: its scriptlets must not stay.
        #expect(key != BlocklistSharing.engineKey(for: [fewer, privacy]))
        #expect(key != BlocklistSharing.engineKey(for: [ads]))
        // Test rules given at launch are part of the engine.
        #expect(key != BlocklistSharing.engineKey(for: [ads, privacy], extra: "example.com##.ad"))
        // A group without advanced rules adds nothing to the engine.
        var plain = privacy
        plain.advancedSHA256 = nil
        #expect(BlocklistSharing.engineKey(for: [ads, plain]) == BlocklistSharing.engineKey(for: [ads]))
    }

    @Test("Each profile's engine key comes from the lists it would use; one without them has none yet")
    func engineKeysPerProfile() {
        let plan = BlocklistSharing.plan(
            profiles: [[entry("ads", "a")], [entry("ads", "b")], [entry("ads", "a")]], attached: [],
            store: store(id("ads", "a")))
        let keys = plan.chosen.map { BlocklistSharing.engineKey(chosen: $0) }
        #expect(keys[0] != nil && keys[0] == keys[2])
        #expect(keys[1] == nil)
    }
}
