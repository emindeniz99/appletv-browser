//
//  TVQuestionViews.swift
//  Browser
//
//  Two questions the TV asks before code that came from elsewhere acts on pages (owner,
//  2026-11-12), shown by `TVQuestions`. Only the Siri Remote answers them, as "Allow a new phone?":
//  their buttons' identifiers start with `tvOnly.`, so no phone lists them, and while one is open
//  the app refuses the phones' commands (`PhoneRemote.perform`). A paired phone is not the TV's
//  owner, so it never approves code (docs/bugs/2026-11-15-phone-approves-own-addons.md: the
//  restored add-ons' buttons were a phone's to press).
//
//  - "Allow Trusted Rules?" for a list added by address with `trusted-` scriptlets
//    (docs/engine.md, Trusted rules from a list added by address), and for such rules in My Filters
//    sent from the phone. Don't Allow holds focus at the start; Menu answers Don't Allow.
//  - "Install Restored Add-ons?" for userscripts and extensions a restore wrote with their code
//    (docs/privacy.md, Userscripts and extensions). Not Now holds focus at the start, since both
//    other answers change something; Menu is Not Now.
//
//  SwiftUI, not a system alert: a phone presses a system alert's buttons (`SystemAlertPress`), and
//  the `tvOnly.` identifiers that keep a phone away never reach them (`scripts/lint/alerts.py`).
//  These follow the TV's other questions (`PhoneApprovalView`, `SharePromptView`).
//

import BrowserCore
import SwiftUI

struct TrustedRulesQuestionView: View {
    /// What asks: a list added by address, or My Filters from the phone.
    enum Source {
        case list(CustomBlocklist)
        case myFilters
    }

    let source: Source
    let rules: Int
    let answer: (Bool) -> Void

    var body: some View {
        ZStack {
            Theme.color(.scrimModal).ignoresSafeArea()
            VStack(spacing: 30) {
                Text("Allow Trusted Rules?")
                    .font(.title3)
                switch source {
                case .list(let list):
                    Text(list.name)
                        .font(.title3)
                        .lineLimit(1)
                    Text(list.url.absoluteString)
                        .font(.caption)
                        .foregroundStyle(Theme.color(.secondary))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    explanation(
                        "Trusted rules in this list: \(rules). They act on pages for you: they can click buttons, set cookies and change a page's code, on the sites the list names. Its other rules work either way."
                    )
                    note("The answer is kept with the list. To change it, remove the list and add it again.")
                case .myFilters:
                    Text("My Filters")
                        .font(.title3)
                    Text("Sent from a phone")
                        .font(.caption)
                        .foregroundStyle(Theme.color(.secondary))
                    explanation(
                        "Trusted rules the phone added: \(rules). They act on pages for you: they can click buttons, set cookies and change a page's code, on the sites they name. Your other rules work either way."
                    )
                    note("Don't Allow removes them from My Filters.")
                }
                HStack(spacing: 40) {
                    Button("Don't Allow") { answer(false) }
                        .accessibilityIdentifier("tvOnly.trustedRules.deny")
                    Button("Allow") { answer(true) }
                        .accessibilityIdentifier("tvOnly.trustedRules.allow")
                }
                .font(.callout)
            }
            .padding(60)
            .frame(maxWidth: 1300)
            .panelSurface(RadiusToken.xl.shape)
        }
        .onExitCommand { answer(false) }
    }

    private func explanation(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.callout)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(Theme.color(.secondary))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// One add-on in "Install Restored Add-ons?": what it is and where it runs.
struct RestoredAddOnRow: Identifiable {
    let id: String
    let name: String
    let version: String
    let isExtension: Bool
    /// The patterns it runs on (a userscript) or the hosts it may reach (an extension); empty
    /// for every website (a userscript with no patterns).
    let patterns: [String]
}

enum RestoredAddOnsAnswer {
    case install, discard, later
}

struct RestoredAddOnsQuestionView: View {
    let addOns: [RestoredAddOnRow]
    let answer: (RestoredAddOnsAnswer) -> Void

    private static let shownPatterns = 3

    var body: some View {
        ZStack {
            Theme.color(.scrimModal).ignoresSafeArea()
            VStack(spacing: 30) {
                Text("Install Restored Add-ons?")
                    .font(.title3)
                Text(
                    "The restore brought back this code. None of it has run on this TV. Install turns each one on as the backup had it; Don't Install removes it with what it stored."
                )
                .font(.callout)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(addOns.prefix(6)) { addOn in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(
                                "\(addOn.name) \(addOn.version) · \(addOn.isExtension ? String(localized: "Extension") : String(localized: "Userscript"))"
                            )
                            .font(.callout)
                            .lineLimit(1)
                            Text(placeLine(addOn))
                                .font(.caption)
                                .foregroundStyle(Theme.color(.secondary))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    if addOns.count > 6 {
                        Text("And \(addOns.count - 6) more").font(.caption).foregroundStyle(Theme.color(.secondary))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 40) {
                    Button("Not Now") { answer(.later) }
                        .accessibilityIdentifier("tvOnly.restoredAddOns.later")
                    Button("Install") { answer(.install) }
                        .accessibilityIdentifier("tvOnly.restoredAddOns.install")
                    Button("Don't Install", role: .destructive) { answer(.discard) }
                        .accessibilityIdentifier("tvOnly.restoredAddOns.discard.destructive")
                }
                .font(.callout)
            }
            .padding(60)
            .frame(maxWidth: 1400)
            .panelSurface(RadiusToken.xl.shape)
        }
        .onExitCommand { answer(.later) }
    }

    private func placeLine(_ addOn: RestoredAddOnRow) -> String {
        if addOn.patterns.isEmpty {
            return addOn.isExtension ? String(localized: "Names no sites") : String(localized: "Every website")
        }
        let shown = addOn.patterns.prefix(Self.shownPatterns).joined(separator: ", ")
        let more = addOn.patterns.count - Self.shownPatterns
        let list = more > 0 ? String(localized: "\(shown) and \(more) more") : shown
        return addOn.isExtension ? String(localized: "May reach \(list)") : String(localized: "Runs on \(list)")
    }
}
