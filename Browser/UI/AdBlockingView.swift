//
//  AdBlockingView.swift
//  Browser
//
//  Settings > General > Ad Blocking: the global switch and a switch for every list in uBlock
//  Origin's and AdGuard's catalogs, grouped by what they block. What describes the engine, the
//  compiled lists with their rule counts and compile times on this Apple TV, and My Filters, are
//  in Settings > Advanced (`BlockingInternals`).
//

import BrowserCore
import SwiftUI

struct AdBlockingView: View {
    @Bindable var settings: BrowserSettings
    let library: BlocklistLibrary
    @State private var addingList = false
    @State private var listAddress = ""
    @State private var listName = ""
    @State private var listRefusal: CustomBlocklists.Refusal?

    var body: some View {
        Form {
            Section {
                Toggle("Block Ads & Trackers", isOn: $settings.blockAds)
                    .disabled(!ContentBlocker.isSupported)
                SettingToggle(
                    "Block Malware & Phishing Sites",
                    isOn: Binding(get: { library.blocksUnsafeSites }, set: { library.setBlocksUnsafeSites($0) }),
                    about: About.blockUnsafeSites
                )
                .disabled(!ContentBlocker.isSupported || !settings.blockAds)
                .accessibilityIdentifier("settings.blockUnsafeSites")
            } footer: {
                FormNote {
                    if !ContentBlocker.isSupported {
                        Text("This version of tvOS has no content blocker.")
                    } else if library.manifest == nil {
                        Text("This build has no block lists. Run scripts/blocklists/build.sh and build again.")
                    } else {
                        Text(
                            "Blocked loads never leave the Apple TV. To turn blocking off for one site, choose Block Ads on This Site in the page menu."
                        )
                    }
                }
            }

            ForEach(BlocklistKind.allCases, id: \.self) { kind in
                let lists = library.lists.filter { $0.kind == kind }
                if !lists.isEmpty || kind == .custom {
                    Section {
                        ForEach(lists) { list in row(list) }
                        if kind == .custom { addListButton }
                    } header: {
                        FormNote {
                            Text(kind.localizedName)
                        }
                    } footer: {
                        FormNote {
                            if kind == .custom {
                                Text(
                                    "Lists added by their address are fetched and refreshed like the others. Hold Select on one to remove it."
                                )
                            }
                        }
                    }
                }
            }
        }
        .panelPage("Ad Blocking", picture: .symbol("shield.lefthalf.filled"))
        .alert("Add a List by Address", isPresented: $addingList) {
            FormTextField("https://example.com/filters.txt", text: $listAddress)
                .keyboardType(.URL)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            FormTextField("Name", text: $listName)
            Button("Add") { addList() }
            Button("Cancel", role: .cancel) {}
        }
        .alert(
            "The list was not added",
            isPresented: Binding(get: { listRefusal != nil }, set: { if !$0 { listRefusal = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(listRefusal?.localizedDescription ?? "")
        }
    }

    // MARK: Lists added by address

    private var addListButton: some View {
        Button("Add a List by Address…") {
            listAddress = ""
            listName = ""
            addingList = true
        }
        .disabled(library.custom.lists.count >= CustomBlocklists.maxLists)
        .accessibilityIdentifier("adBlocking.addList")
    }

    private func addList() {
        listRefusal = library.addCustomList(address: listAddress, name: listName)
    }

    // MARK: Lists

    private func row(_ list: Blocklist) -> some View {
        Toggle(isOn: Binding(get: { library.isEnabled(list) }, set: { library.setEnabled($0, for: list) })) {
            VStack(alignment: .leading, spacing: 4) {
                Text(list.title)
                Text(listDetail(list))
                    .font(.caption)
                    .foregroundStyle(Theme.color(.secondary))
            }
        }
        .disabled(!ContentBlocker.isSupported || !settings.blockAds)
        .contextMenu {
            if list.kind == .custom {
                Button("Remove List", role: .destructive) { _ = library.removeCustomList(list.id) }
            }
        }
    }

    /// A list added by address: when it was fetched here, or what stopped it.
    private func customDetail(_ list: Blocklist) -> String {
        guard let custom = library.custom.lists.first(where: { $0.id == list.id }) else { return "" }
        var parts: [String] = []
        if let problem = library.customListProblem(custom) {
            parts.append(problem)
        } else if let date = library.lastFetch(of: custom) {
            parts.append(String(localized: "fetched \(date.formatted(date: .abbreviated, time: .shortened))"))
        } else {
            parts.append(String(localized: "Not fetched yet"))
        }
        parts.append(list.url.host() ?? "")
        return parts.joined(separator: " · ")
    }

    private func listDetail(_ list: Blocklist) -> String {
        if list.kind == .custom { return customDetail(list) }
        var parts: [String] = []
        if let rules = library.ruleCount(for: list) {
            parts.append(String(localized: "\(rules) rules"))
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

/// Settings > Advanced: what ad blocking does inside, not a choice (DESIGN.md, Panels and
/// Settings): the compiled lists with their rule counts and compile times on this Apple TV, the
/// engine's warnings, and My Filters, the rules written by hand.
struct BlockingInternals: View {
    @Bindable var settings: BrowserSettings
    let library: BlocklistLibrary

    var body: some View {
        if settings.blockAds, ContentBlocker.isSupported {
            compiledSection
        }
        myFiltersSection
    }

    private var myFiltersSection: some View {
        Section {
            NavigationLink {
                MyFiltersView(library: library, settings: settings)
            } label: {
                LabeledContent("My Filters", value: myFiltersDetail)
            }
            .accessibilityIdentifier("settings.myFilters")
        }
    }

    private var myFiltersDetail: String {
        let mine = library.mine
        if library.myFiltersFailure != nil { return String(localized: "Not converted") }
        guard mine.isEnabled else { return String(localized: "Off") }
        return mine.ruleCount == 1 ? String(localized: "1 rule") : String(localized: "\(mine.ruleCount) rules")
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
            FormNote {
                Text("Compiled Lists")
            }
        } footer: {
            FormNote {
                VStack(alignment: .leading, spacing: 8) {
                    Text(
                        "\(totalRules.formatted()) rules in \(library.outcomes.count) lists, at most \(BlocklistGrouping.ruleLimit.formatted()) each."
                    )
                    if let estimate = compileEstimate {
                        Text("A first compile of these lists takes about \(estimate) s on this Apple TV.")
                    }
                    ForEach(warnings, id: \.self) { warning in
                        Text(warning).foregroundStyle(Theme.color(.warning))
                    }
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
        let rules = String(localized: "\(outcome.source?.rules ?? 0) rules")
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
        let compiledIDs = Set(
            library.outcomes.filter { $0.group.name != MyFilters.groupName }.compactMap(\.source).flatMap(\.listIDs))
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
        case .custom: String(localized: "Added by Address", comment: "Block list kind")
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
        case MyFilters.groupName: base = String(localized: "My Filters")
        case BlocklistGrouping.customGroup: base = String(localized: "Added by Address", comment: "Block list kind")
        default: base = name
        }
        return parts.count > 1 ? "\(base) \(parts[1])" : base
    }
}

extension CustomBlocklists.Refusal {
    var localizedDescription: String {
        switch self {
        case .address: String(localized: "Type the list’s whole address, starting with https://.")
        case .credentials: String(localized: "An address with a user name or password is not allowed.")
        case .name: String(localized: "The name is too long.")
        case .duplicate: String(localized: "That list is already here.")
        case .full: String(localized: "There is no room for another list.")
        case .gone: String(localized: "The list is gone.")
        }
    }
}
