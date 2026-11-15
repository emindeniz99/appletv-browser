import BrowserBlocking
import BrowserCore
import Foundation
import Testing

/// A list turned on in Settings never took effect on the TV, and nothing said so
/// (docs/bugs/2026-11-08-list-never-took-effect.md, 2026-11-08): Web Annoyances Ultralist is
/// nothing but `!#include` lines, the app took it for an error page, and the conversion of its
/// whole group, Fanboy's Annoyances included, returned without a line. These tests hold each way a
/// conversion can stop to a named failure the log shows, and the include-only list to being read.
@Suite struct BlocklistConversionTests {
    private func list(_ id: String, group: String = "annoyances", trusted: Bool = true) -> Blocklist {
        Blocklist(
            id: id, title: id, url: URL(string: "https://lists.test/\(id)/list.txt")!, kind: .annoyances, group: group,
            isTrusted: trusted)
    }

    private let noIncludes: @Sendable (URL) async throws -> String = { _ in throw URLError(.fileDoesNotExist) }

    @Test("A list of only includes is a filter list: its rules come from the files it names")
    func includeOnlyList() async throws {
        let ultralist = """
            ! Title: Web Annoyances Ultralist
            !#include filters/modal_filters.txt
            !#if adguard_app_android
            !#include filters/android_exclusions.txt
            !#endif
            """
        #expect(BlocklistRefresh.looksLikeFilterList(ultralist))
        // A list whose only include is in a branch that is off has nothing to give.
        #expect(!BlocklistRefresh.looksLikeFilterList("!#if adguard_app_android\n!#include a.txt\n!#endif"))
        // An error page is still not one, whatever it says.
        #expect(!BlocklistRefresh.looksLikeFilterList("<html>\n!#include a.txt"))

        let text = try await GroupConversion.text([(list("adguard-201"), ultralist)], covered: []) { url in
            guard url.absoluteString == "https://lists.test/adguard-201/filters/modal_filters.txt" else {
                throw URLError(.fileDoesNotExist)
            }
            return "##.modal-overlay"
        }
        #expect(text.contains("##.modal-overlay"))
    }

    @Test("The group's text joins its lists in order, and a list that is not a filter list stops it by name")
    func textOfAGroup() async throws {
        let joined = try await GroupConversion.text(
            [(list("a"), "||a.test^"), (list("b"), "||b.test^")], covered: [], include: noIncludes)
        #expect(joined == "||a.test^\n||b.test^")

        let page = "<!doctype html><title>Wi-Fi login</title>"
        await #expect(throws: ConversionFailure.notFilterList(list: "b", bytes: page.utf8.count)) {
            try await GroupConversion.text(
                [(list("a"), "||a.test^"), (list("b"), page)], covered: [], include: noIncludes)
        }
    }

    @Test("An include that fails stops the group and names the list and the file")
    func includeFails() async {
        await #expect(throws: ConversionFailure.self) {
            try await GroupConversion.text([(list("a"), "!#include gone.txt")], covered: [], include: noIncludes)
        }
        do {
            _ = try await GroupConversion.text([(list("a"), "!#include ../x.txt")], covered: [], include: noIncludes)
            Issue.record("an include outside the folder was fetched")
        } catch {
            #expect(error == .includeFailed(list: "a", reason: "../x.txt is past the include limits or the folder"))
        }
    }

    @Test("A list no catalog has any more stops the group by name")
    func listGone() {
        let group = BlocklistGroup(name: "annoyances", listIDs: ["a", "gone"], estimatedRules: 2)
        #expect(throws: ConversionFailure.listNotInCatalog("gone")) {
            try GroupConversion.lists(for: group, in: [list("a")])
        }
        #expect(throws: Never.self) { try GroupConversion.lists(for: group, in: [list("gone"), list("a")]) }
        #expect((try? GroupConversion.lists(for: group, in: [list("gone"), list("a")]))?.map(\.id) == ["a", "gone"])
    }

    @Test("A conversion past WebKit's limit is a failure with both numbers, not a silent nil")
    func overLimit() {
        let limit = BlocklistGrouping.ruleLimit
        #expect(throws: Never.self) { try GroupConversion.check(ConvertedRules(json: "[]", rules: limit)) }
        #expect(throws: ConversionFailure.overLimit(rules: limit + 1, limit: limit)) {
            try GroupConversion.check(ConvertedRules(json: "[]", rules: limit + 1))
        }
        let line = ConversionFailure.overLimit(rules: limit + 1, limit: limit).message(group: "annoyances")
        #expect(line.contains("annoyances") && line.contains("\(limit + 1)") && line.contains("\(limit)"))
    }

    @Test(
        "Every failure's log line names the group, the step and the detail",
        arguments: [
            ConversionFailure.listNotInCatalog("x1"), .noText(list: "x1", reason: "HTTP 404"),
            .notFilterList(list: "x1", bytes: 2048), .includeFailed(list: "x1", reason: "URL error -1001"),
            .converterFailed("boom 42"), .overLimit(rules: 150_042, limit: 150_000), .saveFailed("disk full 42"),
        ])
    func messages(failure: ConversionFailure) {
        let line = failure.message(group: "ads-2")
        #expect(line.hasPrefix("Block list group ads-2 was not converted (\(failure.step)): "))
        #expect(!failure.step.isEmpty)
        #expect(line.contains("x1") || line.contains("42"))
    }

    @Test("The log says why a group is converted: a new set of lists, new text, or both")
    func conversionReasons() {
        let group = BlocklistGroup(name: "annoyances", listIDs: ["a", "b", "fix"], estimatedRules: 3)
        let exact = GroupSource(
            group: "annoyances", listIDs: ["a", "b", "fix"], sha256: "1", rules: 3, origin: .updated)
        let older = GroupSource(group: "annoyances", listIDs: ["a", "fix"], sha256: "2", rules: 2, origin: .bundled)
        #expect(BlocklistPlan.conversionReason(group, updated: [exact], bundled: [], unconverted: []) == nil)
        #expect(
            BlocklistPlan.conversionReason(group, updated: [exact], bundled: [], unconverted: ["b", "other"])
                == "new text in b")
        #expect(
            BlocklistPlan.conversionReason(group, updated: [], bundled: [older], unconverted: ["b"])
                == "no JSON made from exactly its lists; new text in b")
        #expect(
            BlocklistPlan.needsConversion(group, updated: [], bundled: [older], unconverted: [])
                == (BlocklistPlan.conversionReason(group, updated: [], bundled: [older], unconverted: []) != nil))
    }
}
