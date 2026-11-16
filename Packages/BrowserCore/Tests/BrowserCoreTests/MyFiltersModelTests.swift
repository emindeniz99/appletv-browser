import BrowserCore
import Foundation
import Testing

/// My Filters and the lists added by address are a profile's, in its UserDefaults suite, which
/// tvOS ends the app over; each must stay inside its share and take only what an add would take.
/// Their groups must come after the lists', and the owner's exceptions must reach every group.
@Suite struct MyFiltersModelTests {
    // MARK: Budget

    /// uBO's and AdGuard's own rules are usually a few KB; 30 KB is about 750 rules.
    @Test("30 KB of ordinary rules fit the share; more text, or a record the escapes push over, does not")
    func budget() {
        let rule = "||ads-tracker-\(String(repeating: "x", count: 20)).example^$third-party\n"
        var text = ""
        while text.utf8.count + rule.utf8.count <= MyFilters.maxTextBytes { text += rule }
        #expect(MyFilters(text: text, applied: MyFilters.digest(text)).fits())
        #expect(!MyFilters(text: text + rule).fits())
        // Each quote and backslash takes two bytes once encoded.
        let quotes = String(repeating: #"example.com##[href="\x"]"# + "\n", count: MyFilters.maxTextBytes / 27)
        #expect(quotes.utf8.count <= MyFilters.maxTextBytes)
        #expect(!MyFilters(text: quotes).fits())
    }

    @Test("Every share still adds up inside the total, My Filters and the lists added by address included")
    func sharesIncluded() {
        #expect(DefaultsBudget.shares.contains { $0.maxBytes == DefaultsBudget.myFilters.maxBytes })
        #expect(
            DefaultsBudget.shares.map(\.maxBytes).reduce(0, +) + DefaultsBudget.settingsRoom <= DefaultsBudget.total)
    }

    @Test("A phone's line breaks and trailing spaces do not count as a change of the rules")
    func normalized() {
        #expect(MyFilters.normalized("||a.example^  \r\nexample.com##.ad\t\r\n") == "||a.example^\nexample.com##.ad\n")
        #expect(MyFilters.lineCount("a\nb\n") == 3)
        #expect(MyFilters.lineCount("") == 0)
    }

    // MARK: Rules from the phone

    /// A paired phone is not the TV's owner (docs/bugs/2026-11-15-phone-approves-own-addons.md): My
    /// Filters sent from the phone were saved as the owner's own rules, so their `trusted-`
    /// scriptlets (which click, set cookies and change page code) ran with no question on the TV. A
    /// list added by address waits for "Allow Trusted Rules?"; rules from the phone wait for the
    /// same question.
    /// Which lines call a `trusted-` scriptlet is the block lists' own reading (`ScriptletTrust`,
    /// tested on its own); here a plain stand-in for it.
    private static let trusted: @Sendable (Substring) -> Bool = { $0.contains("trusted-") }

    @Test("Trusted rules from the phone wait for the TV and are left out of what converts; other rules do not")
    func phoneTrustedRulesWait() {
        let trusted = "example.com#%#//scriptlet('trusted-click-element', '#accept')"
        let ubo = "example.org##+js(trusted-set-cookie, consent, yes)"
        let mine = MyFilters(text: "||a.example^", applied: MyFilters.digest("||a.example^"))
        let next = mine.received("||a.example^\n\(trusted)\nexample.com##.ad\n  \(ubo)", trustedRule: Self.trusted)
        #expect(next.waiting == [trusted, ubo])
        #expect(next.textInUse == "||a.example^\nexample.com##.ad", "a waiting rule would convert: \(next.textInUse)")
        #expect(next.digest == MyFilters.digest(next.textInUse), "the digest names the text that converts")
        #expect(next.applied == mine.applied, "the rules in use change only once the new ones converted")
        // Allow keeps them and converts them; Don't Allow takes them out of My Filters.
        let allowed = next.allowing([trusted, ubo])
        #expect(allowed.textInUse == next.text && allowed.waiting == nil)
        #expect(
            next.refusing([trusted, ubo]).text == "||a.example^\nexample.com##.ad"
                && next.refusing([trusted, ubo]).waiting == nil)
        // Rules without trusted scriptlets never wait.
        #expect(
            mine.received("||b.example^\nexample.com##+js(set-constant, a, 1)", trustedRule: Self.trusted).waiting
                == nil)
    }

    @Test("A trusted rule the TV already runs does not ask again; one still waiting keeps waiting")
    func phoneKeepsApproved() {
        let first = "example.com#%#//scriptlet('trusted-click-element', '#a')"
        let second = "example.com#%#//scriptlet('trusted-click-element', '#b')"
        // Typed on the TV: the owner's own, nothing waits.
        let owner = MyFilters(text: first)
        let edited = owner.received("||c.example^\n\(first)", trustedRule: Self.trusted)
        #expect(edited.waiting == nil, "an edit from the phone asked again about a rule the TV runs")
        let added = owner.received("\(first)\n\(second)", trustedRule: Self.trusted)
        #expect(added.waiting == [second])
        // Saved again from the phone before the TV answered: still waiting, not approved by the save.
        #expect(added.received("\(first)\n\(second)\n||d.example^", trustedRule: Self.trusted).waiting == [second])
    }

    /// The phone can save again between the TV's question and its answer; the answer is about
    /// the rules the question named, so a rule added meanwhile is neither allowed nor removed with
    /// them (seen in e2e-secure: a second rule rode on the first one's Allow).
    @Test("The TV's answer covers the rules it asked about; one the phone added meanwhile still waits")
    func answerCoversAskedRules() {
        let first = "example.com#%#//scriptlet('trusted-click-element', '#a')"
        let second = "example.com#%#//scriptlet('trusted-click-element', '#b')"
        let asked = MyFilters(text: "").received(first, trustedRule: Self.trusted)
        let meanwhile = asked.received("\(first)\n\(second)", trustedRule: Self.trusted)
        #expect(meanwhile.waiting == [first, second])
        let allowed = meanwhile.allowing([first])
        #expect(allowed.waiting == [second], "the rule added meanwhile rode on the answer")
        #expect(allowed.textInUse == first)
        let refused = meanwhile.refusing([first])
        #expect(refused.text == second && refused.waiting == [second])
    }

    // MARK: Order and exceptions

    private func list(_ id: String, _ kind: BlocklistKind, exceptions: Bool = false) -> Blocklist {
        Blocklist(
            id: id, title: id, url: URL(string: "https://lists.example/\(id).txt")!, kind: kind,
            group: id == "dns" ? HostPruning.group : nil, isExceptionList: exceptions, isDefault: true)
    }

    @Test("My Filters' group comes after every list's, the hosts group and the lists added by address included")
    func mineIsLast() throws {
        let custom = CustomBlocklist(url: URL(string: "http://127.0.0.1:8000/filters/custom.txt")!, name: "Mine")
        var profile = ProfileBlocklists(
            custom: CustomBlocklists(lists: [custom]), mine: MyFilters(text: "||a.example^", applied: "ab12"))
        let lists = [
            list("easylist", .ads), list("unbreak", .ads, exceptions: true), list("easyprivacy", .privacy),
            list("dns", .other), custom.blocklist,
        ]
        let groups = profile.groups(from: lists, rules: { _ in 10 })
        #expect(groups.map(\.name) == ["ads", "privacy", "custom", "hosts", "mine"])
        #expect(groups.last?.listIDs == [MyFilters.listID("ab12")])
        // The lists added by address join the hosts group's pruning nowhere: the bundled hosts group
        // still matches, and adding one converts only the custom group.
        let hosts = try #require(groups.first { $0.name == "hosts" })
        #expect(!hosts.prunedAgainst.contains(custom.id))
        #expect(hosts.prunedAgainst.contains("easylist"))

        profile.mine.isEnabled = false
        #expect(!profile.groups(from: lists, rules: { _ in 10 }).contains { $0.name == "mine" })
        profile.mine = MyFilters(text: "||a.example^")
        #expect(
            !profile.groups(from: lists, rules: { _ in 10 }).contains { $0.name == "mine" }, "nothing converted yet")
    }

    @Test("A list added by address is on only in the profile that added it")
    func customIsProfiles() {
        let custom = CustomBlocklist(url: URL(string: "https://lists.example/a.txt")!, name: "A")
        let mine = ProfileBlocklists(custom: CustomBlocklists(lists: [custom]))
        let other = ProfileBlocklists()
        #expect(mine.isEnabled(custom.blocklist))
        #expect(!other.isEnabled(custom.blocklist))
        var off = mine
        _ = off.custom.setEnabled(false, id: custom.id)
        #expect(!off.isEnabled(custom.blocklist))
    }

    private func source(_ group: String, rules: Int = 100) -> GroupSource {
        GroupSource(
            group: group, listIDs: [group], sha256: String(repeating: "a", count: 64), rules: rules, origin: .bundled)
    }

    @Test("The tail goes on every group's candidates but My Filters' own, under new compiled names")
    func tailOnEveryGroup() {
        let tail = ExceptionTail(sha256: String(repeating: "b", count: 64), rules: 2)
        let names = ["ads", "hosts", "mine"]
        let entries = BlocklistPlan.entries(
            wanted: names.map { BlocklistGroup(name: $0, listIDs: [$0], estimatedRules: 100) }, updated: [],
            bundled: names.map { source($0) })
        let (tailed, skipped) = ExceptionTail.apply(tail, to: entries)
        #expect(skipped.isEmpty)
        for entry in tailed {
            let candidate = entry.candidates[0]
            if entry.group.name == "mine" {
                #expect(candidate.tail == nil)
                #expect(candidate.identifier == source("mine").identifier)
            } else {
                #expect(candidate.tail == tail)
                #expect(candidate.identifier != candidate.baseIdentifier, "the same name would find the list without")
                #expect(candidate.baseIdentifier == source(entry.group.name).identifier, "its files stay its own")
                #expect(RuleListIdentifier.group(of: candidate.identifier) == entry.group.name)
            }
        }
        // Other exceptions, other names; no exceptions, the names as before.
        let other = ExceptionTail(sha256: String(repeating: "c", count: 64), rules: 2)
        #expect(
            ExceptionTail.apply(other, to: entries).entries[0].candidates[0].identifier
                != tailed[0].candidates[0].identifier)
        #expect(ExceptionTail.apply(nil, to: entries).entries == entries)
    }

    @Test("A group the tail would push past WebKit's limit keeps its JSON as it is, and is named")
    func tailOverLimit() {
        let tail = ExceptionTail(sha256: String(repeating: "b", count: 64), rules: 5)
        let entries = BlocklistPlan.entries(
            wanted: [BlocklistGroup(name: "ads", listIDs: ["ads"], estimatedRules: 0)], updated: [],
            bundled: [source("ads", rules: BlocklistGrouping.ruleLimit - 2)])
        let (tailed, skipped) = ExceptionTail.apply(tail, to: entries)
        #expect(skipped == ["ads"])
        #expect(tailed[0].candidates[0].tail == nil)
    }

    @Test("Appending joins two arrays, and leaves the JSON alone when either is not one")
    func append() {
        #expect(ExceptionTail.append(#"[{"b":2}]"#, to: #"[{"a":1}]"#) == #"[{"a":1},{"b":2}]"#)
        #expect(ExceptionTail.append(#"[{"b":2}]"#, to: "[]") == #"[{"b":2}]"#)
        #expect(ExceptionTail.append("[]", to: #"[{"a":1}]"#) == #"[{"a":1}]"#)
        #expect(ExceptionTail.append("nonsense", to: #"[{"a":1}]"#) == #"[{"a":1}]"#)
    }

    // MARK: Lists added by address

    @Test("An address is https with a host and no credentials; a name is one line of 60 at most")
    func customValidation() {
        var lists = CustomBlocklists()
        #expect(lists.add(address: "ftp://lists.example/a.txt", name: "").failure == .address)
        #expect(lists.add(address: "lists.example/a.txt", name: "").failure == .address)
        #expect(lists.add(address: "https://user:secret@lists.example/a.txt", name: "").failure == .credentials)
        #expect(lists.add(address: "https://token@lists.example/a.txt", name: "").failure == .credentials)
        #expect(
            lists.add(address: "https://lists.example/a.txt", name: String(repeating: "n", count: 61)).failure == .name)
        #expect(lists.add(address: "https://lists.example/a.txt", name: "Bad\u{7}name").failure == .name)
        #expect(lists.lists.isEmpty)

        let added = lists.add(address: "  HTTPS://Lists.Example/a.txt#top ", name: "")
        #expect(added.success?.url.absoluteString == "https://lists.example/a.txt")
        #expect(added.success?.name == "lists.example", "an empty name names it after its host")
        #expect(lists.add(address: "https://lists.example/a.txt", name: "Again").failure == .duplicate)
        let catalog = [
            Blocklist(
                id: "easylist", title: "EasyList", url: URL(string: "https://easylist.to/easylist/easylist.txt")!,
                kind: .ads)
        ]
        #expect(
            lists.add(address: "https://easylist.to/easylist/easylist.txt", name: "", catalog: catalog).failure
                == .duplicate)
    }

    /// A list's rules run in every page, its `trusted-` scriptlets as page code once the TV allowed
    /// them, so whoever can change the list in transit writes into every site. Over plain http that
    /// is anyone on the network path. Safari's content blockers come from signed apps; the closest
    /// rule here is https, with plain http only to the device's own loopback, which never leaves
    /// it (the test server in the simulator), as for the update feed (docs/engine.md, Lists added
    /// by address).
    @Test("A list is added only over https, or plain http to the device's own loopback")
    func customListsNeedHTTPS() throws {
        var lists = CustomBlocklists()
        for address in [
            "http://lists.example/a.txt", "HTTP://lists.example/a.txt", "http://192.168.1.20/a.txt",
            "http://127.0.0.1.example.com/a.txt", "http://128.0.0.1/a.txt",
        ] {
            #expect(lists.add(address: address, name: "").failure == .address, "\(address)")
        }
        #expect(lists.lists.isEmpty)
        #expect(lists.add(address: "http://127.0.0.1:8000/filters/custom.txt", name: "").success != nil)
        #expect(lists.add(address: "http://localhost:8000/filters/b.txt", name: "").success != nil)
        #expect(CustomBlocklists.isSecure(try #require(URL(string: "https://lists.example/a.txt"))))
        #expect(!CustomBlocklists.isSecure(try #require(URL(string: "http://lists.example/inc.txt"))))

        // One stored before this rule, or in a backup, is not loaded: it would be fetched in clear.
        let stored: [[String: Any]] = [["u": "http://lists.example/a.txt", "n": "Old", "on": true]]
        let loaded = try JSONDecoder().decode(
            CustomBlocklists.self, from: JSONSerialization.data(withJSONObject: stored))
        #expect(loaded.lists.isEmpty)
    }

    @Test("At most ten lists, and never past the share")
    func customLimit() {
        var lists = CustomBlocklists()
        for index in 0..<CustomBlocklists.maxLists {
            #expect(lists.add(address: "https://lists.example/\(index).txt", name: "List \(index)").success != nil)
        }
        #expect(lists.add(address: "https://lists.example/more.txt", name: "").failure == .full)
        #expect(lists.fits())

        var long = CustomBlocklists()
        var refused = false
        for index in 0..<CustomBlocklists.maxLists {
            let address = "https://lists.example/\(index)/" + String(repeating: "p", count: 480)
            if long.add(address: address, name: String(repeating: "n", count: 60)).failure == .full { refused = true }
        }
        #expect(refused, "ten addresses at their longest are past the share")
        #expect(long.fits())
    }

    @Test("The id is the same for the same address in any profile, and every list is a custom one, never trusted")
    func customIdentity() throws {
        let url = try #require(URL(string: "https://lists.example/a.txt"))
        let list = CustomBlocklist(url: url, name: "A")
        #expect(list.id == CustomBlocklist(url: url, name: "Other name", isEnabled: false).id)
        #expect(list.id.hasPrefix(CustomBlocklist.idPrefix))
        #expect(list.blocklist.kind == .custom)
        #expect(list.blocklist.group == BlocklistGrouping.customGroup)
        #expect(!list.blocklist.isTrusted)
        #expect(!list.blocklist.isDefault)
    }

    @Test("A load keeps only lists an add would take, once")
    func customLoadIsChecked() throws {
        let good = CustomBlocklist(url: URL(string: "https://lists.example/a.txt")!, name: "A")
        let stored: [[String: Any]] = [
            ["u": "https://lists.example/a.txt", "n": "A", "on": true],
            ["u": "https://lists.example/a.txt", "n": "A again", "on": true],
            ["u": "https://user:pw@lists.example/b.txt", "n": "B", "on": true],
            ["u": "javascript:alert(1)", "n": "C", "on": true],
            ["u": "https://lists.example/d.txt", "n": String(repeating: "d", count: 200), "on": true],
        ]
        let data = try JSONSerialization.data(withJSONObject: stored)
        let lists = try JSONDecoder().decode(CustomBlocklists.self, from: data)
        #expect(lists.lists == [good])
    }

    @Test("A list added by address refreshes by its own Expires line and keeps its text when a fetch is no list")
    func customRefresh() {
        let text = "! Title: Mine\n! Expires: 6 hours\n||ads.example^\n"
        let now = Date()
        let (state, result) = BlocklistRefresh.apply(
            .ok(body: Data(text.utf8), etag: nil, lastModified: nil), to: nil, cachedDigest: nil, now: now)
        #expect(result == .changed(text))
        #expect(state.expires == TimeInterval(6 * 3_600))
        #expect(
            BlocklistRefresh.decide(
                state, baseline: nil, hasCachedText: true, catalogInterval: nil, now: now.addingTimeInterval(3_600))
                == .keep)
        #expect(
            BlocklistRefresh.decide(
                state, baseline: nil, hasCachedText: true, catalogInterval: nil, now: now.addingTimeInterval(7 * 3_600))
                == .fetch(ifNoneMatch: nil, ifModifiedSince: nil))
        // A sign-in page instead of the list: the last good text stays.
        let (_, html) = BlocklistRefresh.apply(
            .ok(body: Data("<html><body>Sign in</body></html>".utf8), etag: nil, lastModified: nil), to: state,
            cachedDigest: "x", now: now)
        guard case .failed = html else {
            Issue.record("HTML was taken as a list")
            return
        }
    }
}

extension Result {
    fileprivate var failure: Failure? {
        if case .failure(let error) = self { error } else { nil }
    }
    fileprivate var success: Success? {
        if case .success(let value) = self { value } else { nil }
    }
}
