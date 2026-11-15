import BrowserBlocking
import BrowserCore
import Foundation
import Testing

/// `trusted-` scriptlets act on pages for the user: they click buttons, set cookies and change a
/// page's code. A list added by address is anyone's list, so its trusted rules must run only after
/// the TV asked and the answer was Allow, and that answer must stay with the list in the profile
/// (owner, 2026-11-12; docs/engine.md, Trusted rules from a list added by address).
@Suite struct TrustedListRulesTests {
    private let custom = CustomBlocklist(url: URL(string: "https://lists.example/mine.txt")!, name: "Mine")
    private let raw = """
        ! Title: Mine
        ||ads.example^
        example.com##+js(trusted-click-element, button.accept)
        example.com#%#//scriptlet('trusted-set-cookie', 'consent', 'yes')
        example.com##+js(set-constant, ads, false)
        """
    private let noIncludes: @Sendable (URL) async throws -> String = { _ in throw URLError(.fileDoesNotExist) }

    private func profile(answer: Bool?) -> ProfileBlocklists {
        var list = custom
        list.trustedRules = answer
        return ProfileBlocklists(custom: CustomBlocklists(lists: [list]))
    }

    private func customGroup(_ profile: ProfileBlocklists) throws -> BlocklistGroup {
        try #require(
            profile.groups(from: [custom.blocklist], rules: { _ in 10 }).first { BlocklistGrouping.isCustom($0.name) })
    }

    /// What the converter gets for the profile's custom group, and what was dropped.
    private func prepared(_ profile: ProfileBlocklists) async throws -> (text: String, dropped: [String: Int]) {
        let group = try customGroup(profile)
        let lists = try GroupConversion.lists(for: group, in: [custom.blocklist])
        return try await GroupConversion.prepare(lists.map { ($0, raw) }, covered: [], include: noIncludes)
    }

    @Test("A list added by address runs none of its trusted rules before the TV's Allow, and the log gets their count")
    func noTrustedRulesBeforeAllow() async throws {
        for answer in [nil, false] as [Bool?] {
            let (text, dropped) = try await prepared(profile(answer: answer))
            #expect(!text.contains("trusted-"), "answer \(String(describing: answer))")
            #expect(text.contains("##+js(set-constant, ads, false)"), "its other scriptlets still run")
            #expect(text.contains("||ads.example^"))
            #expect(dropped == [custom.id: 2])
        }
        #expect(ScriptletTrust.count(in: raw) == 2, "what the TV's question names")
    }

    @Test("After Allow the trusted rules run, and the group is another one, so the TV converts it again")
    func allowRunsThemInANewGroup() async throws {
        let (text, dropped) = try await prepared(profile(answer: true))
        #expect(text.contains("trusted-click-element") && text.contains("trusted-set-cookie"))
        #expect(dropped.isEmpty)
        let before = try customGroup(profile(answer: nil))
        let after = try customGroup(profile(answer: true))
        #expect(after.trustedLists == [custom.id])
        // JSON converted before the answer must not stand in for the group after it: it lacks the rules.
        let old = GroupSource(
            group: before.name, listIDs: before.listIDs, sha256: String(repeating: "a", count: 64), rules: 1,
            origin: .updated, trustedLists: before.trustedLists)
        #expect(old.matches(before))
        #expect(!old.matches(after))
        #expect(
            BlocklistPlan.conversionReason(after, updated: [old], bundled: [], unconverted: []) != nil,
            "the refresh picks the group")
        // Don't Allow is the group as it was: nothing to convert.
        #expect(try customGroup(profile(answer: false)) == before)
    }

    @Test("The answer survives a relaunch and every update of the list, whatever its trusted rules become")
    func answerIsKept() async throws {
        var lists = CustomBlocklists(lists: [custom])
        #expect(lists.setTrustedRules(true, id: custom.id) == nil)
        #expect(lists.setTrustedRules(true, id: "custom-gone") == .gone)
        let stored = try JSONEncoder().encode(lists)
        #expect(String(decoding: stored, as: UTF8.self).contains(#""t":true"#))
        // What the keep suite gives back at the next launch, through the load's checks.
        let relaunched = try JSONDecoder().decode(CustomBlocklists.self, from: stored)
        #expect(relaunched.lists.first?.trustedRules == true)
        #expect(relaunched.fits())
        let reloaded = ProfileBlocklists(custom: relaunched)
        #expect(try customGroup(reloaded).trustedLists == [custom.id])
        // An update with more trusted rules is the same list: the answer covers it.
        let updated = raw + "\nexample.org##+js(trusted-replace-fetch-response, ads, none)"
        let group = try customGroup(reloaded)
        let prepared = try await GroupConversion.prepare(
            try GroupConversion.lists(for: group, in: [custom.blocklist]).map { ($0, updated) }, covered: [],
            include: noIncludes)
        #expect(prepared.text.contains("trusted-replace-fetch-response"))
        // An answer not given yet writes nothing.
        let unanswered = try JSONEncoder().encode(CustomBlocklists(lists: [custom]))
        #expect(!String(decoding: unanswered, as: UTF8.self).contains(#""t""#))
    }

    @Test("The answer is the profile's: the same list with another answer elsewhere is another group")
    func answerIsPerProfile() throws {
        let allowed = try customGroup(profile(answer: true))
        let notAsked = try customGroup(profile(answer: nil))
        #expect(allowed.name == notAsked.name && allowed.listIDs == notAsked.listIDs)
        #expect(allowed != notAsked)
        // The list itself stays untrusted as the catalog code sees it; only its group says otherwise.
        #expect(!custom.blocklist.isTrusted)
    }

    @Test("Answering never pushes the lists past their share, where the next load would drop the last ones")
    func answersHaveRoom() {
        var lists = CustomBlocklists()
        let long = String(repeating: "a", count: 300)
        var index = 0
        while case .success = lists.add(address: "https://lists.example/\(long)/\(index).txt", name: "List \(index)") {
            index += 1
        }
        #expect(lists.lists.count > 1)
        for list in lists.lists { #expect(lists.setTrustedRules(index % 2 == 0, id: list.id) == nil) }
        #expect(lists.fits())
        #expect(CustomBlocklists.valid(lists.lists) == lists.lists, "a relaunch keeps every list and its answer")
    }
}
