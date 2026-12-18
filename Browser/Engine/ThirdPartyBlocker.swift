//
//  ThirdPartyBlocker.swift
//  Browser
//
//  This Site > Third-Party Requests (C26): a site's pages load nothing from other sites but the
//  hosts its list allows. Each choice is a small WebKit content rule list (`ThirdPartyRules`),
//  named after a digest of its JSON, compiled in milliseconds in a store of its own in Caches
//  (`ThirdPartyRuleLists`), apart from the block lists' and the extensions'. Web views attach
//  every compiled one; each main-frame navigation turns on only its page's (`NavigationRules`,
//  `BrowserWebView.ruleListsFor`). The store is emptied at launch, and a list only private tabs
//  needed goes when the last private tab closes, so no file outlives the choices it was made from.
//  Rules in docs/engine.md (Third-party requests).
//

import BrowserCore
import Foundation

/// A WebKit object handed from a completion handler back to the main actor. WebKit calls the
/// content rule list store's handlers on the main thread, so it never crosses threads.
private struct OnMain<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}

@MainActor
enum ThirdPartyBlocker {
    private static var lists: [String: WebKitContentRuleList] = [:]
    private static var compiling: [String: Task<Void, Never>] = [:]
    /// Lists WebKit refused: not tried again this run, and no navigation waits for them.
    private static var failed: Set<String> = []
    /// Lists compiled for a private tab's choice: they go with the private session.
    private static var forPrivateTabs: Set<String> = []
    /// The settings whose saved choices were compiled: a new profile's are compiled on first use.
    private static var preparedSettings: ObjectIdentifier?

    static var storeURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("ThirdPartyRuleLists", isDirectory: true)
    }

    /// Made on first use, after the folder a previous run left is deleted.
    private static let store: WebKitContentRuleListStore? = {
        guard let storeClass = WebKitRuntime.contentRuleListStore, let storeURL else { return nil }
        try? FileManager.default.removeItem(at: storeURL)
        return storeClass.store(with: storeURL)
    }()

    private static var settings: BrowserSettings { .shared }

    /// What the page at `url` blocks, from its site's choices (a private tab's first).
    static func policy(for url: URL?, isPrivate: Bool) -> ThirdPartyPolicy? {
        settings.sitePreferences(for: url, isPrivate: isPrivate).thirdPartyPolicy
    }

    /// The compiled lists a web view attaches. The first call for a profile compiles its saved
    /// choices.
    static func ruleLists() -> [WebKitContentRuleList] {
        if TestMode.thirdPartyProbe, !probed {
            probed = true
            Task { await probe() }
        }
        let current = ObjectIdentifier(settings)
        if preparedSettings != current {
            preparedSettings = current
            prepareSaved()
        }
        return lists.keys.sorted().compactMap { lists[$0] }
    }

    /// The identifiers of every compiled list, for a page's exceptions.
    static var identifiers: [String] { lists.keys.sorted() }

    /// The page's own list, when its site blocks third-party loads and the list is compiled.
    /// A list not compiled yet starts compiling; the page loads without it, and the log says so.
    static func identifier(for url: URL?, isPrivate: Bool) -> String? {
        guard let policy = policy(for: url, isPrivate: isPrivate) else { return nil }
        let identifier = ThirdPartyRules.identifier(for: policy)
        guard lists[identifier] == nil else { return identifier }
        prepare(policy, isPrivate: isPrivate)
        Diagnostics.log(.engine, "Third-party list \(identifier) was not ready; a page loaded without it")
        return nil
    }

    /// How long a navigation waits for its page's list before it loads without it.
    static let navigationWait = Duration.seconds(2)

    /// Whether the page at `url` has a third-party choice whose list is not compiled yet.
    static func needsCompile(for url: URL?, isPrivate: Bool) -> Bool {
        guard store != nil, let policy = policy(for: url, isPrivate: isPrivate) else { return false }
        let identifier = ThirdPartyRules.identifier(for: policy)
        return lists[identifier] == nil && !failed.contains(identifier)
    }

    /// Compiles the list for the page's choices now and waits for it: This Site does, before the
    /// page reloads.
    static func prepare(for url: URL?, isPrivate: Bool) async {
        guard let policy = policy(for: url, isPrivate: isPrivate) else { return }
        await prepare(policy, isPrivate: isPrivate).value
    }

    /// Every saved site's choice: few, and each compiles in milliseconds.
    private static func prepareSaved() {
        for entry in settings.sitePreferences.entries where entry.thirdParty != nil {
            let url = WebsiteSettingsIndex.url(forSite: entry.site)
            if let policy = settings.sitePreferences.resolved(for: url).thirdPartyPolicy {
                prepare(policy, isPrivate: false)
            }
        }
    }

    @discardableResult
    private static func prepare(_ policy: ThirdPartyPolicy, isPrivate: Bool) -> Task<Void, Never> {
        let identifier = ThirdPartyRules.identifier(for: policy)
        if isPrivate, !isSaved(identifier) { forPrivateTabs.insert(identifier) }
        if lists[identifier] != nil || failed.contains(identifier) { return Task {} }
        if let running = compiling[identifier] { return running }
        let json = ThirdPartyRules.json(for: policy)
        let rules =
            1 + policy.allowedHosts.count * 2
            + (policy.mode == .video ? 1 + ThirdPartyRules.videoFilePatterns.count : 0)
        let task = Task {
            let compiled = await compile(identifier, json: json, rules: rules)
            compiling[identifier] = nil
            if compiled { NotificationCenter.default.post(name: .contentBlockerDidChange, object: nil) }
        }
        compiling[identifier] = task
        return task
    }

    /// Compiles one list into `lists`; false when it did not compile.
    private static func compile(_ identifier: String, json: String, rules: Int) async -> Bool {
        guard let store else { return false }
        let clock = ContinuousClock()
        let start = clock.now
        let result: (WebKitContentRuleList?, NSError?) = await withCheckedContinuation { continuation in
            store.compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: json) { list, error in
                continuation.resume(returning: OnMain((list, error as NSError?)))
            }
        }.value
        let milliseconds = Self.milliseconds(clock.now - start)
        if let list = result.0 {
            lists[identifier] = list
            Diagnostics.log(.engine, "Third-party list \(identifier): \(rules) rules compiled in \(milliseconds) ms")
        } else {
            failed.insert(identifier)
            let error = result.1
            Diagnostics.log(
                .engine,
                "Third-party list \(identifier) did not compile (\(error?.domain ?? "?") \(error?.code ?? 0) \(error?.userInfo[NSLocalizedDescriptionKey] ?? ""))"
            )
        }
        return result.0 != nil
    }

    /// Whether a saved site's choice makes this list.
    private static func isSaved(_ identifier: String) -> Bool {
        settings.sitePreferences.entries.contains { entry in
            guard entry.thirdParty != nil,
                let policy = settings.sitePreferences.resolved(for: WebsiteSettingsIndex.url(forSite: entry.site))
                    .thirdPartyPolicy
            else { return false }
            return ThirdPartyRules.identifier(for: policy) == identifier
        }
    }

    /// The last private tab closed: the lists only its choices made leave memory and the store.
    static func endPrivateSession() {
        let gone = forPrivateTabs.filter { !isSaved($0) }
        forPrivateTabs = []
        guard !gone.isEmpty else { return }
        for identifier in gone { lists[identifier] = nil }
        NotificationCenter.default.post(name: .contentBlockerDidChange, object: nil)
        guard WebKitRuntime.canCacheRuleLists, let cache = (store as AnyObject?) as? WebKitContentRuleListCache else {
            return
        }
        for identifier in gone { cache.removeContentRuleList(forIdentifier: identifier) { _ in } }
    }

    private static func milliseconds(_ duration: Duration) -> Int {
        let parts = duration.components
        return Int(parts.seconds) * 1000 + Int(parts.attoseconds / 1_000_000_000_000_000)
    }

    // MARK: The compile-time probe (`-WBThirdPartyProbe`)

    private static var probed = false

    /// Compiles the list both ways, as `-WBThirdPartyProbe` asks, and logs each time: a list per
    /// choice as shipped (block only; video with ten hosts), and the alternative, one list for
    /// every site, each site's block rule and five allowed hosts tied to it with `if-domain`.
    private static func probe() async {
        guard let storeClass = WebKitRuntime.contentRuleListStore,
            let folder = storeURL?.deletingLastPathComponent().appendingPathComponent(
                "ThirdPartyProbe", isDirectory: true)
        else { return }
        try? FileManager.default.removeItem(at: folder)
        let probeStore = storeClass.store(with: folder)
        var cases: [(name: String, json: String, rules: Int)] = [
            ("per-site, block", ThirdPartyRules.json(for: ThirdPartyPolicy(mode: .block)), 1),
            (
                "per-site, video, 10 hosts",
                ThirdPartyRules.json(
                    for: ThirdPartyPolicy(mode: .video, allowedHosts: (1...10).map { "host\($0).example" })),
                1 + 20 + 1 + ThirdPartyRules.videoFilePatterns.count
            ),
        ]
        for sites in [1, 100, 1000] {
            var rules: [[String: Any]] = []
            for site in 1...sites {
                let domain = ["*site\(site).example"]
                rules.append([
                    "trigger": [
                        "url-filter": ".*", "load-type": ["third-party"], "resource-type": ThirdPartyRules.blockedTypes,
                        "if-domain": domain,
                    ],
                    "action": ["type": "block"],
                ])
                for host in 1...5 {
                    rules.append([
                        "trigger": [
                            "url-filter": ThirdPartyRules.hostPattern("cdn\(host).site\(site).example"),
                            "if-domain": domain,
                        ],
                        "action": ["type": "ignore-previous-rules"],
                    ])
                }
            }
            let data = (try? JSONSerialization.data(withJSONObject: rules)) ?? Data()
            cases.append(("one list, if-domain, \(sites) sites", String(decoding: data, as: UTF8.self), rules.count))
        }
        for (index, item) in cases.enumerated() {
            let clock = ContinuousClock()
            let start = clock.now
            let failure: NSError? = await withCheckedContinuation { continuation in
                probeStore.compileContentRuleList(forIdentifier: "wb-probe-\(index)", encodedContentRuleList: item.json)
                {
                    _, error in
                    continuation.resume(returning: OnMain(error as NSError?))
                }
            }.value
            let time = milliseconds(clock.now - start)
            Diagnostics.log(
                .engine,
                "Third-party probe: \(item.name): \(item.rules) rules, "
                    + (failure.map { "failed (\($0.code))" } ?? "\(time) ms"))
        }
        try? FileManager.default.removeItem(at: folder)
    }
}
