//
//  AdBlockingView.swift
//  Browser
//
//  Settings > Ad Blocking: the global switch, the compiled lists with their rule counts and
//  compile times on this Apple TV, and a switch for every list in uBlock Origin's and AdGuard's
//  catalogs, grouped by what they block.
//

import BrowserCore
import SwiftUI

struct AdBlockingView: View {
    @Bindable var settings: BrowserSettings
    let library: BlocklistLibrary

    var body: some View {
        Form {
            Section {
                Toggle("Block Ads & Trackers", isOn: $settings.blockAds)
                    .disabled(!ContentBlocker.isSupported)
            } footer: {
                if !ContentBlocker.isSupported {
                    Text("This version of tvOS has no content blocker.")
                } else if library.manifest == nil {
                    Text("This build has no block lists. Run scripts/blocklists/build.sh and build again.")
                } else {
                    Text(
                        "Blocked loads never leave the Apple TV. To turn blocking off for one site, choose the blocked count at the top of the menu."
                    )
                }
            }

            if settings.blockAds, ContentBlocker.isSupported {
                compiledSection
            }

            ForEach(BlocklistKind.allCases, id: \.self) { kind in
                let lists = library.lists.filter { $0.kind == kind }
                if !lists.isEmpty {
                    Section(kind.localizedName) {
                        ForEach(lists) { list in row(list) }
                    }
                }
            }
        }
        .navigationTitle("Ad Blocking")
    }

    // MARK: Compiled lists

    private var compiledSection: some View {
        Section {
            ForEach(library.outcomes) { outcome in
                LabeledContent(outcome.group.localizedName, value: detail(outcome))
            }
            if let activity = library.activity {
                LabeledContent(activityText(activity)) { ProgressView() }
            }
            if library.isUpdating {
                LabeledContent("Compiling…") { ProgressView() }
            }
        } header: {
            Text("Compiled Lists")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text(
                    "\(totalRules.formatted()) rules in \(library.outcomes.count) lists, at most \(BlocklistGrouping.ruleLimit.formatted()) each."
                )
                if let estimate = compileEstimate {
                    Text("A first compile of these lists takes about \(estimate) s on this Apple TV.")
                }
                ForEach(warnings, id: \.self) { warning in
                    Text(warning).foregroundStyle(.orange)
                }
            }
        }
    }

    private func activityText(_ activity: BlocklistLibrary.Activity) -> String {
        switch activity {
        case .fetching(let title): String(localized: "Fetching \(title)…")
        case .converting(let group, let index, let count):
            String(localized: "Converting \(group.localizedName) (\(index) of \(count))…")
        }
    }

    private func detail(_ outcome: ContentBlocker.Outcome) -> String {
        switch outcome.failure {
        case .notConverted?: return String(localized: "Waiting to be converted")
        case .didNotCompile?: return String(localized: "Did not compile")
        case nil: break
        }
        let rules = String(localized: "\((outcome.source?.rules ?? 0).formatted()) rules")
        if let seconds = outcome.compileSeconds {
            return String(
                localized: "\(rules), compiled in \(seconds.formatted(.number.precision(.fractionLength(1)))) s")
        }
        return String(localized: "\(rules), ready")
    }

    private var totalRules: Int { library.outcomes.compactMap { $0.source?.rules }.reduce(0, +) }

    /// From this TV's measured compile times, scaled to the lists that are on.
    private var compileEstimate: String? {
        let measured = library.outcomes.compactMap { outcome -> (Double, Int)? in
            guard let source = outcome.source, let seconds = library.compileSeconds[outcome.group.name] else {
                return nil
            }
            return (seconds, source.rules)
        }
        let seconds = measured.map(\.0).reduce(0, +)
        let rules = measured.map(\.1).reduce(0, +)
        guard seconds > 0, rules > 0 else { return nil }
        let planned = library.plannedGroups.map(\.estimatedRules).reduce(0, +)
        return (seconds / Double(rules) * Double(planned)).formatted(.number.precision(.fractionLength(0)))
    }

    private var warnings: [String] {
        var result: [String] = []
        if library.plannedGroups.contains(where: \.isOverLimit) {
            result.append(
                String(
                    localized:
                        "A list is larger than WebKit’s limit of \(BlocklistGrouping.ruleLimit.formatted()) rules; the rules past it are left out."
                ))
        }
        if library.plannedGroups.count > 4 {
            result.append(
                String(
                    localized:
                        "The lists that are on need \(library.plannedGroups.count) compiled lists; each one adds to memory use and compile time."
                ))
        }
        // What the compiled lists hold, against what is on: a list on but in no compiled list
        // waits for conversion; a list off but still in one keeps blocking.
        let compiledIDs = Set(library.outcomes.compactMap(\.source).flatMap(\.listIDs))
        let enabledIDs = Set(library.enabledLists.map(\.id))
        if !enabledIDs.subtracting(compiledIDs).isEmpty {
            result.append(
                String(
                    localized:
                        "Some lists that are on are not in the compiled lists yet. The Apple TV converts them now or at the next refresh."
                ))
        }
        // A conversion that stopped says why, instead of the note above promising one.
        for group in library.plannedGroups {
            guard let failure = library.conversionFailures[group.name] else { continue }
            result.append(
                String(
                    localized:
                        "\(group.localizedName) was not converted (\(failure.step)): \(failure.reason). It keeps blocking with the lists it had."
                ))
        }
        if !compiledIDs.subtracting(enabledIDs).isEmpty {
            result.append(
                String(
                    localized:
                        "Lists turned off keep blocking until the Apple TV has converted the lists without them."
                ))
        }
        return result
    }

    // MARK: Lists

    private func row(_ list: Blocklist) -> some View {
        Toggle(isOn: Binding(get: { library.isEnabled(list) }, set: { library.setEnabled($0, for: list) })) {
            VStack(alignment: .leading, spacing: 4) {
                Text(list.title)
                Text(listDetail(list))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .disabled(!ContentBlocker.isSupported || !settings.blockAds)
    }

    private func listDetail(_ list: Blocklist) -> String {
        var parts: [String] = []
        if let rules = library.ruleCount(for: list) {
            parts.append(String(localized: "\(rules.formatted()) rules"))
        } else if library.isConverted(list) {
            parts.append(String(localized: "Converted on this Apple TV"))
        } else {
            parts.append(String(localized: "Not in this build"))
        }
        if let date = library.lastUpdate(for: list) {
            parts.append(String(localized: "updated \(date.formatted(date: .abbreviated, time: .omitted))"))
        }
        if list.isExceptionList { parts.append(String(localized: "exceptions for every list")) }
        parts.append(list.url.host() ?? "")
        return parts.joined(separator: " · ")
    }
}

extension BlocklistKind {
    var localizedName: String {
        switch self {
        case .ads: String(localized: "Ads", comment: "Block list kind")
        case .privacy: String(localized: "Privacy", comment: "Block list kind")
        case .malware: String(localized: "Malware and Scams", comment: "Block list kind")
        case .annoyances: String(localized: "Annoyances", comment: "Block list kind")
        case .social: String(localized: "Social Widgets", comment: "Block list kind")
        case .regional: String(localized: "Regional", comment: "Block list kind")
        case .other: String(localized: "Other", comment: "Block list kind")
        }
    }
}

extension BlocklistGroup {
    /// "Ads", "Privacy", "Ads 2".
    var localizedName: String {
        let parts = name.split(separator: "-")
        let base: String
        switch parts.first.map(String.init) ?? name {
        case "ads": base = String(localized: "Ads", comment: "Block list kind")
        case "privacy": base = String(localized: "Privacy", comment: "Block list kind")
        case "badware": base = String(localized: "Malware and Scams", comment: "Block list kind")
        case "annoyances": base = String(localized: "Annoyances", comment: "Block list kind")
        default: base = name
        }
        return parts.count > 1 ? "\(base) \(parts[1])" : base
    }
}
