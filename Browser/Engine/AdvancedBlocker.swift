//
//  AdvancedBlocker.swift
//  Browser
//
//  The block lists' advanced rules: what WebKit's content rule lists cannot do (scriptlets such
//  as json-prune on YouTube's player response, extended CSS, cosmetic CSS with styles). The
//  converter sets them aside for each group; this keeps one filter engine over the groups in use
//  (rebuilt when they change, the old one serving until the new one is ready) and gives each
//  main-frame navigation its scripts. The engine follows the active profile's choices: its files
//  are named after the groups' advanced rules (`BlocklistSharing.engineKey`), profiles with the
//  same choices share them, and a switch to other choices drops the engine in use at once, so a
//  list one profile turned off never runs its scriptlets in that profile's pages:
//
//  - scriptlets, from AdGuard's scriptlet library, in the page's world at document start, where
//    they can patch the page's own `JSON.parse` or `fetch`;
//  - CSS as WebKit user style sheets (`css(for:isPrivate:)`, `AdvancedStyleSheets`), in no element
//    of the page, so the page can neither read nor remove it
//    (docs/bugs/2026-11-16-page-sees-advanced-css.md);
//  - extended CSS in WebKit's client world. The page shares the DOM, so it sees the inline styles
//    the library sets on the elements it matches.
//
//  Raw JavaScript rules from the lists are never run. Nothing here sends anything anywhere.
//
//  A rule the runtime guard (`AdvancedRuleGuard`) found over-broad on a site stops applying
//  there, in memory only: for normal tabs until the app quits, for private tabs until the last
//  one closes. A page can arrange the guard's verdict, so it is never written
//  (docs/bugs/2026-11-16-rule-guard-steered-by-page.md).
//

import BrowserBlocking
import BrowserCore
import Foundation

enum AdvancedBlocker {
    /// What one page gets; nil parts are not injected.
    struct Scripts: Equatable {
        var page: String?
        var client: String?
        static let none = Scripts()
    }

    /// The engine in use, nil until the first one is built.
    private(set) static var engine: AdvancedRulesEngine?

    /// `Library/Caches/Blocklists/advanced`: the engine's files.
    private static let folder: URL? = BlocklistLibrary.folder?.appending(path: "advanced", directoryHint: .isDirectory)

    static let library: ScriptletLibrary? = Bundle.main.url(
        forResource: "scriptlets.corelibs", withExtension: "json"
    ).flatMap { try? Data(contentsOf: $0) }.flatMap { ScriptletLibrary(corelibsJSON: $0) }

    private static let extendedCSSLibrary: String? = Bundle.main.url(
        forResource: "extended-css.min", withExtension: "js"
    ).flatMap { try? String(contentsOf: $0, encoding: .utf8) }

    /// The build running now; the next waits for it.
    private static var running: Task<Void, Never>?

    /// Counts the times the engine was dropped for another profile's choices; a build started
    /// before the drop does not install its engine after it.
    private static var generation = 0

    // MARK: Rules the guard stopped

    /// For normal tabs, in memory until the app quits. Until 2026-11-21 this was written to the
    /// profile's keep suite; storage step 3 to 4 removes what was written (`StoreStep.guardStopsDropped`).
    private static var disabled = DisabledAdvancedRules()

    /// Another profile is active: it starts with no stops, since these name the last one's sites.
    static func reloadForProfile() { disabled = DisabledAdvancedRules() }

    /// For private tabs, in memory; `PrivateSession.end` empties it.
    static var privateDisabled = DisabledAdvancedRules()

    /// Stops the rule with `key` on the site of `url`, from a normal or a private tab.
    static func disable(_ key: String, for url: URL?, isPrivate: Bool) {
        if isPrivate { privateDisabled.add(key, for: url) } else { disabled.add(key, for: url) }
        // The web views take the rule out of their sheets now (`AdvancedStyleSheets.refresh`).
        // Without this the guard's reload kept it: a host's sheet holds the page on screen's rules
        // until the next document commits, and the reloaded page had loaded and reported before
        // the commit reached the app (RuleGuardTests, 2026-11-21).
        NotificationCenter.default.post(name: .contentBlockerDidChange, object: nil)
    }

    /// Clear History: the stopped rules name sites the user visited.
    static func clearDisabled() {
        disabled = DisabledAdvancedRules()
        privateDisabled = DisabledAdvancedRules()
    }

    /// The name of the engine over `sources`' advanced rules and the rules given at launch.
    static func key(for sources: [GroupSource]) -> String {
        BlocklistSharing.engineKey(for: sources, extra: TestMode.advancedRules.joined(separator: "\n"))
    }

    /// The same for a profile's `BlocklistSharing.Plan.chosen` row; nil when it has no key yet.
    static func key(chosen: [GroupSource?]) -> String? {
        BlocklistSharing.engineKey(chosen: chosen, extra: TestMode.advancedRules.joined(separator: "\n"))
    }

    /// Builds the engine over the advanced rules of `sources` (the groups compiled now), unless
    /// the one in use was built from the same rules, and removes the files of every engine but
    /// that one and those named in `keeping` (other profiles' engines; nil removes nothing, for a
    /// caller that does not know them). `text` reads a group's
    /// advanced rules. With `dropping` (a switch to a profile with other choices) the engine in
    /// use stops at once instead of serving until the new one is ready: it holds the other
    /// profile's lists.
    static func update(
        sources: [GroupSource], keeping: Set<String>?, dropping: Bool = false,
        text: @escaping @Sendable (GroupSource) async throws -> String
    ) {
        let key = key(for: sources)
        if dropping, engine?.digest != key {
            generation += 1
            if engine != nil {
                engine = nil
                NotificationCenter.default.post(name: .contentBlockerDidChange, object: nil)
            }
        }
        let started = generation
        let previous = running
        running = Task {
            await previous?.value
            guard started == generation else { return }
            await build(sources: sources, key: key, text: text)
            if let keeping { removeUnused(keeping: keeping) }
        }
    }

    /// Removes the files of every engine but the one in use and those named in `keeping`.
    static func removeUnused(keeping: Set<String>) {
        guard let folder else { return }
        let engines = keeping.union(engine.map { [$0.digest] } ?? [])
        let keep = Set(engines.flatMap(AdvancedRulesEngine.fileNames(digest:)))
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where !keep.contains(name)
        {
            try? FileManager.default.removeItem(at: folder.appending(path: name))
        }
    }

    private static func build(
        sources: [GroupSource], key: String, text: @escaping @Sendable (GroupSource) async throws -> String
    ) async {
        guard let folder, key != engine?.digest else { return }
        let started = generation
        var parts: [String] = []
        for source in sources where source.advancedSHA256 != nil {
            do {
                parts.append(try await text(source))
            } catch {
                Diagnostics.log(.engine, "Advanced rules of \(source.group): reading them failed: \(error)")
            }
        }
        // The exception-only lists sit in every group, so their rules repeat; one copy is enough.
        var seen: Set<Substring> = []
        var lines = parts.flatMap { $0.split(separator: "\n") }.filter { seen.insert($0).inserted }
        if !TestMode.advancedRules.isEmpty {
            let converted = SafariListConverter.convertNow(
                TestMode.advancedRules.joined(separator: "\n"), library: library
            ).advanced
            lines += converted.split(separator: "\n").filter { seen.insert($0).inserted }
            Diagnostics.log(
                .engine, "Advanced rules from the launch: \(TestMode.advancedRules.count) given, \(converted)")
        }
        let rules = lines.joined(separator: "\n")
        let clock = ContinuousClock()
        let start = clock.now
        let footprintBefore = ContentBlocker.memoryFootprint()
        do {
            let (built, loaded) = try await AdvancedRulesEngine.make(rules: rules, key: key, in: folder)
            guard started == generation else { return }
            engine = built
            let elapsed = clock.now - start
            Diagnostics.log(
                .memory,
                "Advanced rules ready: \(built.ruleCount) rules \(loaded ? "loaded" : "built") in "
                    + "\(String(format: "%.2f", Double(elapsed.components.attoseconds) / 1e18 + Double(elapsed.components.seconds))) s; "
                    + "app footprint \(ContentBlocker.memoryFootprint()) MB, \(footprintBefore) MB before")
            NotificationCenter.default.post(name: .contentBlockerDidChange, object: nil)
        } catch {
            Diagnostics.log(.engine, "Building the advanced rules failed; kept the last ones: \(error)")
        }
    }

    /// The CSS rules for a main-frame load of `url`, without the ones the guard stopped there, for
    /// the web view's user style sheets (`AdvancedStyleSheets`). None until the first engine is
    /// built.
    static func css(for url: URL, isPrivate: Bool) -> [String] {
        guard let engine, url.scheme == "http" || url.scheme == "https" else { return [] }
        let stopped = (isPrivate ? privateDisabled : disabled).rules(for: url)
        return AdvancedRuleGuard.removing(stopped, from: engine.rules(for: url)).css
    }

    /// The scripts for a main-frame load of `url`, without the rules the guard stopped there,
    /// and with the guard's check in the client world. `log` writes the lookup to the
    /// diagnostics log (never for a private tab).
    static func scripts(for url: URL, isPrivate: Bool, log: Bool) -> Scripts {
        guard let engine, let library, url.scheme == "http" || url.scheme == "https" else { return .none }
        let clock = ContinuousClock()
        let start = clock.now
        let stopped = (isPrivate ? privateDisabled : disabled).rules(for: url)
        let rules = AdvancedRuleGuard.removing(stopped, from: engine.rules(for: url))
        let client = [
            AdvancedRuleGuard.script(for: rules),
            AdvancedRulesScript.clientWorld(rules, extendedCSSLibrary: extendedCSSLibrary),
        ].compactMap { $0 }
        let scripts = Scripts(
            page: AdvancedRulesScript.pageWorld(rules, library: library),
            client: client.isEmpty ? nil : client.joined(separator: "\n"))
        if log, !rules.isEmpty || rules.skippedScripts > 0 {
            let elapsed = clock.now - start
            let bytes = (scripts.page?.utf8.count ?? 0) + (scripts.client?.utf8.count ?? 0)
            Diagnostics.log(
                .navigation,
                "Advanced rules for \(url.host() ?? ""): \(rules.scriptlets.count) scriptlets, \(rules.css.count) CSS, "
                    + "\(rules.extendedCSS.count) extended CSS, \(rules.skippedScripts) scripts not run; "
                    + "\(bytes / 1024) KB in \(elapsed.components.seconds * 1_000_000 + elapsed.components.attoseconds / 1_000_000_000_000) µs"
            )
        }
        return scripts
    }
}
