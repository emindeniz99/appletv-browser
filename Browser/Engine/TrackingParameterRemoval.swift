//
//  TrackingParameterRemoval.swift
//  Browser
//
//  Takes tracking parameters out of the addresses the user opens (typed, link-clicked, from a
//  deep link, a favourite or history) before they load, with ClearURLs' rules
//  (Browser/Resources/ClearURLs, LGPL-3.0; `TrackingParameters` in BrowserCore) and then with the
//  block lists' own (`$removeparam`, `RemoveParamRules`), where blocking is on. A site can keep
//  its parameters ("This Site" in the menu). Nothing here sends anything anywhere.
//

import BrowserCore
import BrowserStore
import Foundation

enum TrackingParameterRemoval {
    /// The rules, nil until read (about 200 providers, read off the main thread at launch) or when
    /// the file is missing. Until then addresses load as they are.
    private static var rules: TrackingParameters?

    /// Starts reading the rules.
    static func prepare() {
        Task {
            rules = await Task.detached(priority: .utility) { () -> TrackingParameters? in
                guard let url = Bundle.main.url(forResource: "data.min", withExtension: "json"),
                    let data = try? Data(contentsOf: url)
                else { return nil }
                return TrackingParameters(json: data)
            }.value
            if rules == nil {
                Diagnostics.log(.engine, "ClearURLs rules missing or unreadable; addresses load as they are")
            }
        }
    }

    /// `url` without its tracking parameters, or as it is on a site that keeps them.
    static func cleaned(_ url: URL, isPrivate: Bool) -> URL {
        guard !isKept(for: url, isPrivate: isPrivate) else { return url }
        // A redirector's address opens its target, whose own site then decides.
        let opened = rules?.cleaned(url) ?? url
        guard let lists = AdvancedBlocker.parameterRules, ContentBlocker.isEnabled,
            !ContentBlocker.isBlockingOff(for: opened, isPrivate: isPrivate),
            !isKept(for: opened, isPrivate: isPrivate)
        else { return opened }
        let cleaned = lists.cleaned(opened)
        logStopped(lists, isPrivate: isPrivate)
        return cleaned
    }

    /// Rules already named in the log.
    private static var loggedStops: Set<String> = []

    /// A list's regular expression that ran past its time limit is off until the next launch or
    /// list change; the log names it once (the rule, never the address). Not when a private tab's
    /// address stopped it: a rule can be for one site.
    private static func logStopped(_ lists: RemoveParamRules, isPrivate: Bool) {
        for rule in lists.stopped where loggedStops.insert(rule).inserted {
            Diagnostics.log(
                .engine,
                "A block list's $removeparam rule took too long and is off"
                    + (isPrivate ? " (stopped in a private tab)" : ": \(rule)"))
        }
    }

    /// Whether the site of `url` keeps its parameters; in a private tab, a choice made there
    /// comes first (`PrivateSession`).
    static func isKept(for url: URL?, isPrivate: Bool) -> Bool {
        PrivateSession.choices.isOff(.trackingParameters, for: url, saved: keptSites, isPrivate: isPrivate)
    }

    // MARK: Per-site switch

    private static let keptSitesKey = "trackingParameters.keptSites"

    /// The sites whose addresses keep their parameters, kept in the profile's UserDefaults within
    /// their share.
    private(set) static var keptSites = storedKeptSites()

    private static func storedKeptSites() -> TrackingParameterSites {
        ProfileStorage.current.defaults.storedList(forKey: keptSitesKey) {
            ListJSON.decode(TrackingParameterSites.self, from: $0)
        } ?? TrackingParameterSites()
    }

    /// Another profile is active: its own list.
    static func reloadForProfile() { keptSites = storedKeptSites() }

    /// A normal tab's choice is written to UserDefaults; a private tab's stays in memory.
    static func setRemoving(_ on: Bool, for url: URL?, isPrivate: Bool) {
        if isPrivate {
            PrivateSession.choices.set(.trackingParameters, off: !on, for: url)
            return
        }
        keptSites.set(!on, for: url)
        ProfileStorage.current.defaults.set(ListJSON.encode(keptSites), forKey: keptSitesKey)
    }

    /// Clear History: the list names sites the user visited.
    static func clearKeptSites() {
        keptSites = TrackingParameterSites()
        ProfileStorage.current.defaults.removeObject(forKey: keptSitesKey)
    }
}
