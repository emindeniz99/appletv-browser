//
//  TrackingParameterRemoval.swift
//  Browser
//
//  Takes tracking parameters out of the addresses the user opens (typed, link-clicked, from a
//  deep link, a favourite or history) before they load, with ClearURLs' rules
//  (Browser/Resources/ClearURLs, LGPL-3.0; `TrackingParameters` in BrowserCore). A site can keep
//  its parameters ("This Site" in the menu). Nothing here sends anything anywhere.
//

import BrowserCore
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
    static func cleaned(_ url: URL) -> URL {
        guard let rules, !keptSites.isOff(for: url) else { return url }
        return rules.cleaned(url)
    }

    // MARK: Per-site switch

    private static let keptSitesKey = "trackingParameters.keptSites"

    /// The sites whose addresses keep their parameters, kept in UserDefaults within their share.
    private(set) static var keptSites: TrackingParameterSites = {
        guard let data = UserDefaults.standard.data(forKey: keptSitesKey),
            let sites = try? JSONDecoder().decode(TrackingParameterSites.self, from: data)
        else { return TrackingParameterSites() }
        return sites
    }()

    static func setRemoving(_ on: Bool, for url: URL?) {
        keptSites.set(!on, for: url)
        UserDefaults.standard.set(try? JSONEncoder().encode(keptSites), forKey: keptSitesKey)
    }

    /// Clear History: the list names sites the user visited.
    static func clearKeptSites() {
        keptSites = TrackingParameterSites()
        UserDefaults.standard.removeObject(forKey: keptSitesKey)
    }
}
