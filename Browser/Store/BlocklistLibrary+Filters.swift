//
//  BlocklistLibrary+Filters.swift
//  Browser
//
//  My Filters and the lists added by address, for the active profile (docs/engine.md, My
//  Filters; Lists added by address). Both are the profile's, in its suite; what they convert to
//  is the device's, in Caches, named by content and shared like every group.
//
//  My Filters convert when they are saved, with the lists' converter and checks
//  (`MyFiltersCheck.convert`): a text that does not convert is still saved, so the owner can fix
//  it, but the rules in use stay the last ones that converted (`MyFilters.applied`), as a list
//  whose new text did not convert keeps its last good JSON. A list added by address is fetched,
//  refreshed and converted by the refresh, like a catalog list.
//
//  My Filters typed on the TV are the owner's, `trusted-` scriptlets included. Those sent from the
//  phone are not (docs/bugs/2026-11-15-phone-approves-own-addons.md): their new `trusted-` rules
//  wait for the TV's "Allow Trusted Rules?", as a list added by address does, and convert only
//  after Allow (`MyFilters.received`, `textInUse`).
//

import BrowserBlocking
import BrowserCore
import Foundation

extension BlocklistLibrary {
    /// Posted when My Filters or the lists added by address change, or a conversion of My Filters
    /// ends: the phone's page asks again.
    static let filtersDidChange = Notification.Name("BlocklistLibraryFiltersDidChange")

    // MARK: My Filters

    /// Saves the active profile's rules and converts them. Refused (nothing saved) past the
    /// share; otherwise saved even when they do not convert. The conversion's outcome lands in
    /// `myFiltersFailure` and `mine.applied`. `fromPhone`: the rules came from a paired phone, and
    /// their new trusted rules wait for the TV's question (`myFiltersQuestion`).
    @discardableResult
    func saveMyFilters(_ text: String, fromPhone: Bool = false) -> MyFiltersFailure? {
        var next = mine
        if fromPhone {
            next = mine.received(text, trustedRule: Self.callsTrustedScriptlet)
        } else {
            next.text = MyFilters.normalized(text)
            next.waiting = nil
        }
        guard next.fits() else {
            let failure = MyFiltersFailure.tooLarge(bytes: next.text.utf8.count)
            Diagnostics.log(.storage, failure.message)
            return failure
        }
        mine = next
        saveMine()
        Diagnostics.log(.storage, "My Filters saved: \(mine.ruleCount) rules, \(mine.text.utf8.count) bytes")
        if let waiting = mine.waiting {
            Diagnostics.log(.storage, "My Filters: \(waiting.count) trusted rules from the phone wait for the TV")
            NotificationCenter.default.post(name: Self.trustedRulesDidChange, object: nil)
        }
        Task { await convertMyFiltersIfMissing() }
        return nil
    }

    /// Whether a line of a filter list calls a `trusted-` scriptlet, as the lists' conversion reads
    /// it (`ScriptletTrust`): for My Filters from the phone, saved or restored (`PhoneBackup`).
    nonisolated static func callsTrustedScriptlet(_ line: Substring) -> Bool {
        ScriptletTrust.count(in: String(line)) > 0
    }

    /// The trusted rules from the phone that wait for the TV's question, if any do.
    var myFiltersQuestion: [String]? {
        guard let waiting = mine.waiting, !waiting.isEmpty else { return nil }
        return waiting
    }

    /// The TV's answer about `rules`, the trusted rules from the phone its question named: Allow
    /// converts them with the rest; Don't Allow takes them out of My Filters. A rule the phone
    /// added while the question was up waits for the next one.
    func answerMyFiltersTrustedRules(_ allowed: Bool, rules: [String]) {
        guard mine.waiting != nil else { return }
        mine = allowed ? mine.allowing(rules) : mine.refusing(rules)
        saveMine()
        Diagnostics.log(
            .storage, "My Filters: trusted rules from the phone \(allowed ? "allowed" : "removed") on the TV")
        NotificationCenter.default.post(name: Self.trustedRulesDidChange, object: nil)
        Task { await convertMyFiltersIfMissing() }
    }

    /// The switch of Settings > Ad Blocking > My Filters.
    func setMyFiltersEnabled(_ on: Bool) {
        guard mine.isEnabled != on else { return }
        mine.isEnabled = on
        saveMine()
        apply()
        Task { await convertMyFiltersIfMissing() }
    }

    /// Converts the active profile's rules when the ones in use are not them, or Caches lost what
    /// they converted to (a purge, a restore). Runs once at a time; a save meanwhile is taken in
    /// by the loop.
    func convertMyFiltersIfMissing() async {
        guard !isConvertingMyFilters else { return }
        isConvertingMyFilters = true
        defer {
            isConvertingMyFilters = false
            NotificationCenter.default.post(name: Self.filtersDidChange, object: nil)
        }
        while true {
            let profile = ProfileStorage.current.id
            let text = mine.textInUse
            await convertMyFilters(text)
            guard profile == ProfileStorage.current.id, mine.textInUse != text else { return }
        }
    }

    /// One conversion of `text` (My Filters without the rules that wait for the TV), for the
    /// profile active now.
    private func convertMyFilters(_ text: String) async {
        let digest = MyFilters.digest(text)
        let profile = ProfileStorage.current.id
        // No rules: nothing to convert, and nothing applies.
        guard FilterListText.ruleCount(in: text) > 0 else {
            if mine.applied != nil || myFiltersFailure != nil {
                mine.applied = nil
                myFiltersFailure = nil
                saveMine()
                apply()
            }
            return
        }
        let listID = MyFilters.listID(digest)
        let converted = updatedSources().first { $0.group == MyFilters.groupName && $0.listIDs == [listID] }
        if converted != nil {
            guard mine.applied != digest || myFiltersFailure != nil else { return }
            myFiltersFailure = nil
            mine.applied = digest
            saveMine()
            apply()
            return
        }
        guard mine.isEnabled else { return }
        guard let converter, let folder = Self.folder else { return }
        let clock = ContinuousClock()
        let start = clock.now
        let output: MyFiltersCheck.Output
        do {
            output = try await MyFiltersCheck.convert(text, with: converter)
        } catch {
            guard profile == ProfileStorage.current.id, mine.textInUse == text else { return }
            myFiltersFailure = error
            Diagnostics.log(.storage, error.message)
            return
        }
        let json = Data(output.converted.json.utf8)
        let advanced = Data(output.converted.advanced.utf8)
        let exceptions = output.exceptions.map { (data: Data($0.json.utf8), rules: $0.rules) }
        let tail = exceptions.map { ExceptionTail(sha256: RuleListIdentifier.sha256($0.data), rules: $0.rules) }
        let source = GroupSource(
            group: MyFilters.groupName, listIDs: [listID], sha256: RuleListIdentifier.sha256(json),
            rules: output.converted.rules, origin: .updated,
            advancedSHA256: advanced.isEmpty ? nil : RuleListIdentifier.sha256(advanced), exceptions: tail)
        do {
            try FileManager.default.createDirectory(
                at: folder.appending(path: "groups", directoryHint: .isDirectory), withIntermediateDirectories: true)
            try json.write(to: UpdatedGroups.file(for: source, in: folder), options: .atomic)
            if !advanced.isEmpty {
                try advanced.write(to: UpdatedGroups.advancedFile(for: source, in: folder), options: .atomic)
            }
            if let exceptions, let tail {
                try exceptions.data.write(to: UpdatedGroups.exceptionsFile(tail, in: folder), options: .atomic)
            }
            let current = updatedSources().filter { !($0.group == source.group && $0.listIDs == source.listIDs) }
            try UpdatedGroups.save(current + [source], in: folder)
        } catch {
            let failure = MyFiltersFailure.notConverted(.saveFailed("\(error)"))
            if profile == ProfileStorage.current.id { myFiltersFailure = failure }
            Diagnostics.log(.storage, failure.message)
            return
        }
        Diagnostics.log(
            .storage,
            "Converted My Filters: \(output.converted.rules) WebKit rules, \(output.converted.advancedRules) advanced, "
                + "\(tail?.rules ?? 0) exceptions for the lists, in "
                + String(
                    format: "%.2f",
                    Double((clock.now - start).components.attoseconds) / 1e18
                        + Double((clock.now - start).components.seconds)) + " s")
        guard profile == ProfileStorage.current.id, mine.textInUse == text else { return }
        myFiltersFailure = nil
        mine.applied = digest
        saveMine()
        pruneConvertedGroups()
        apply()
    }

    /// The line of My Filters that blocks the main document at `url`, for the blocked page's
    /// screen (C25). Only while the text saved is the text in use: a text that did not convert is
    /// not what blocked the page.
    func myFiltersRule(blocking url: URL) async -> String? {
        let text = mine.textInUse
        guard mine.isEnabled, mine.applied == MyFilters.digest(text) else { return nil }
        return await MyFiltersCheck.blockingRule(for: url, in: text)
    }

    private func saveMine() {
        profileDefaults.set(try? JSONEncoder().encode(mine), forKey: MyFilters.key)
        NotificationCenter.default.post(name: Self.filtersDidChange, object: nil)
    }

    // MARK: Lists added by address

    /// Adds a list for the active profile, on; the refresh fetches and converts it.
    func addCustomList(address: String, name: String) -> CustomBlocklists.Refusal? {
        var next = custom
        switch next.add(address: address, name: name, catalog: catalogLists) {
        case .failure(let refusal):
            return refusal
        case .success(let list):
            Diagnostics.log(.storage, "Added block list \(list.id) by its address")
        }
        changeCustom(next)
        return nil
    }

    @discardableResult
    func setCustomList(_ id: String, enabled: Bool) -> CustomBlocklists.Refusal? {
        var next = custom
        if let refusal = next.setEnabled(enabled, id: id) { return refusal }
        changeCustom(next)
        return nil
    }

    func removeCustomList(_ id: String) -> CustomBlocklists.Refusal? {
        var next = custom
        if let refusal = next.remove(id: id) { return refusal }
        Diagnostics.log(.storage, "Removed block list \(id)")
        changeCustom(next)
        return nil
    }

    private func changeCustom(_ next: CustomBlocklists) {
        custom = next
        profileDefaults.set(try? JSONEncoder().encode(custom), forKey: CustomBlocklists.key)
        rebuildLists()
        NotificationCenter.default.post(name: Self.filtersDidChange, object: nil)
        apply()
        refreshIfDue(startedBy: .owner)
    }

    // MARK: Trusted rules of lists added by address

    /// Posted when a list added by address turns out to have trusted rules, or one was answered:
    /// the TV's question looks again (`TVQuestions`).
    static let trustedRulesDidChange = Notification.Name("BlocklistLibraryTrustedRulesDidChange")

    /// After the custom group converted: how many trusted rules each of its lists lost, logged and
    /// kept for the TV's question. A list whose rules were kept is not counted: it was answered.
    func noteTrustedRules(in group: BlocklistGroup, dropped: [String: Int]) {
        for id in group.listIDs where id.hasPrefix(CustomBlocklist.idPrefix) && !group.trustedLists.contains(id) {
            trustedRuleCounts[id] = dropped[id] ?? 0
        }
        for (id, count) in dropped.sorted(by: { $0.key < $1.key }) {
            Diagnostics.log(
                .storage, "Block list \(id): \(count) trusted scriptlet rules left out, not allowed on this TV")
        }
        if !dropped.isEmpty { NotificationCenter.default.post(name: Self.trustedRulesDidChange, object: nil) }
    }

    /// The active profile's list the TV should ask about now: on, never answered, and with trusted
    /// rules at its last conversion or in its cached text.
    var trustedRulesQuestion: (list: CustomBlocklist, rules: Int)? {
        for list in custom.lists where list.isEnabled && list.trustedRules == nil {
            if let rules = trustedRuleCounts[list.id], rules > 0 { return (list, rules) }
        }
        return nil
    }

    /// The TV's answer, kept with the list. Allow converts the custom group again with the rules
    /// in, since its group now names the list (`BlocklistGroup.trustedLists`); Don't Allow changes
    /// nothing that runs.
    func answerTrustedRules(_ allowed: Bool, for id: String) {
        var next = custom
        guard next.setTrustedRules(allowed, id: id) == nil else { return }
        Diagnostics.log(.storage, "Block list \(id): trusted rules \(allowed ? "allowed" : "not allowed") on the TV")
        changeCustom(next)
        NotificationCenter.default.post(name: Self.trustedRulesDidChange, object: nil)
    }

    /// At a profile's open: the trusted rules in the cached text of each of its lists with no
    /// answer and no count yet, so a question the app quit before is asked again. Includes are not
    /// fetched here; the next conversion counts them.
    func countTrustedRulesInCache() {
        guard let folder = Self.folder else { return }
        let ids = custom.lists.filter { $0.trustedRules == nil && trustedRuleCounts[$0.id] == nil }.map(\.id)
        guard !ids.isEmpty else { return }
        Task {
            let counts = await Self.trustedRules(in: ids, folder: folder)
            var found = false
            for (id, count) in counts where trustedRuleCounts[id] == nil {
                trustedRuleCounts[id] = count
                found = found || count > 0
            }
            if found { NotificationCenter.default.post(name: Self.trustedRulesDidChange, object: nil) }
        }
    }

    nonisolated private static func trustedRules(in ids: [String], folder: URL) async -> [String: Int] {
        await Task.detached(priority: .utility) {
            var counts: [String: Int] = [:]
            for id in ids {
                let file = folder.appending(path: "lists/\(id).txt")
                guard let data = try? Data(contentsOf: file) else { continue }
                counts[id] = ScriptletTrust.count(in: String(decoding: data, as: UTF8.self))
            }
            return counts
        }.value
    }

    /// Why the group of lists added by address did not convert at the last refresh, if it did not.
    var customFailure: ConversionFailure? {
        conversionFailures.first { BlocklistGrouping.isCustom($0.key) }?.value
    }

    /// When the list's text in use was fetched on this TV.
    func lastFetch(of list: CustomBlocklist) -> Date? { state.fetchStates[list.id]?.lastSuccess }

    /// What stands between a list added by address and blocking, for Settings and the phone: its
    /// group's conversion failure when that names the list, else a fetch that failed since the
    /// last good one; nil when there is none.
    func customListProblem(_ list: CustomBlocklist) -> String? {
        if let failure = customFailure {
            switch failure {
            case .noText(let id, _), .notFilterList(let id, _), .includeFailed(let id, _), .listNotInCatalog(let id):
                if id == list.id { return failure.reason }
            case .converterFailed, .overLimit, .saveFailed:
                return failure.reason
            }
        }
        guard list.isEnabled, let fetch = state.fetchStates[list.id], let attempt = fetch.lastAttempt,
            attempt > (fetch.lastSuccess ?? .distantPast)
        else { return nil }
        if fetch.oldTLS == true {
            return fetch.lastSuccess == nil
                ? String(localized: "Its server offers only TLS 1.0 or 1.1, and the app needs TLS 1.2 or later.")
                : String(
                    localized:
                        "Its server now offers only TLS 1.0 or 1.1, and the app needs TLS 1.2 or later; the list keeps its last good copy."
                )
        }
        return fetch.lastSuccess == nil
            ? String(localized: "The list could not be fetched.")
            : String(localized: "The last fetch failed; the list keeps its last good copy.")
    }
}
