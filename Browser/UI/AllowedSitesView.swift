//
//  AllowedSitesView.swift
//  Browser
//
//  Settings > Privacy > Allowed Websites Only (C36): the switch, the list's row, and the list's
//  page. While the switch is on, turning it off or changing the list asks for the owner profile's
//  PIN, or the profile's own when the owner has none (`AllowedSitesGate`), on the same pad as a profile's
//  (`PinPadView`, purpose `confirm`). Turning it on asks nothing. Rules in docs/privacy.md
//  (Allowed websites).
//

import BrowserCore
import SwiftUI

/// What waits behind the lock: the pad first, then the change, or the list's page.
enum AllowedSitesStep: Hashable, Identifiable {
    /// The pad of profile `lockID`, before `then`.
    case lock(lockID: String, then: AllowedSitesChange)
    /// The list's page.
    case editor

    var id: Self { self }
}

enum AllowedSitesChange: Hashable {
    case turnOff
    case openEditor
}

@MainActor
enum AllowedSitesLock {
    /// The profile whose lock a change asks for, or nil when it asks for none.
    static func lockProfile(for settings: BrowserSettings, turningOff: Bool, changingList: Bool) -> String? {
        guard
            AllowedSitesGate.needsLock(
                isOn: settings.allowedSitesOnly, turningOff: turningOff, changingList: changingList)
        else { return nil }
        return guardingProfile()
    }

    /// The profile whose lock guards the list while it is on, whatever the change.
    private static func guardingProfile() -> String? {
        let profiles = Profiles.shared
        return AllowedSitesGate.lockProfile(
            current: profiles.activeID, ownerID: Profile.defaultID,
            hasLock: { id in profiles.list.profile(id)?.hasPIN == true })
    }

    /// Whose PIN a change asks for, for the setting's footer and the phone's note.
    static func note() -> String {
        let owner = name(of: Profile.defaultID)
        switch guardingProfile() {
        case Profile.defaultID:
            return String(
                localized:
                    "While it is on, turning it off or changing the list asks for the PIN of \(owner), the owner profile.",
                comment: "Allowed Websites Only: whose PIN guards it. The name is the owner profile's.")
        case .some:
            return String(
                localized:
                    "While it is on, turning it off or changing the list asks for this profile's PIN, because \(owner), the owner profile, has none.",
                comment: "Allowed Websites Only: whose PIN guards it. The name is the owner profile's.")
        case nil:
            return String(
                localized:
                    "No PIN guards it yet: give \(owner), the owner profile, a PIN, and turning it off will ask for it.",
                comment: "Allowed Websites Only: no profile has a PIN. The name is the owner profile's.")
        }
    }

    /// The name the pad shows: the profile whose lock it asks for.
    static func name(of id: String) -> String {
        Profiles.shared.list.profile(id)?.name ?? ""
    }
}

/// The switch and the list's row, in Settings > Privacy.
struct AllowedSitesSection: View {
    @Bindable var settings: BrowserSettings
    @Binding var step: AllowedSitesStep?

    var body: some View {
        Section {
            Toggle(
                "Allowed Websites Only",
                isOn: Binding(
                    get: { settings.allowedSitesOnly },
                    set: { on in
                        guard !on else {
                            settings.allowedSitesOnly = true
                            return
                        }
                        if let lock = AllowedSitesLock.lockProfile(for: settings, turningOff: true, changingList: false)
                        {
                            step = .lock(lockID: lock, then: .turnOff)
                        } else {
                            settings.allowedSitesOnly = false
                        }
                    })
            )
            .accessibilityIdentifier("settings.allowedSitesOnly")
            Button {
                if let lock = AllowedSitesLock.lockProfile(for: settings, turningOff: false, changingList: true) {
                    step = .lock(lockID: lock, then: .openEditor)
                } else {
                    step = .editor
                }
            } label: {
                HStack {
                    Text("Allowed Websites")
                    Spacer()
                    Text(verbatim: String(settings.allowedSites.count)).foregroundStyle(Theme.color(.secondary))
                }
            }
            .accessibilityIdentifier("settings.allowedSites")
        } footer: {
            FormNote {
                VStack(alignment: .leading, spacing: 8) {
                    Text(
                        "With it on, this profile's tabs open only the websites on the list, private tabs too, and search works only when its engine is on the list."
                    )
                    Text(verbatim: AllowedSitesLock.note())
                }
            }
        }
    }
}

/// What the pad or the list's page shows for `step`, pushed by the Privacy page.
struct AllowedSitesDestination: View {
    @Bindable var settings: BrowserSettings
    @Binding var step: AllowedSitesStep?
    let current: AllowedSitesStep

    var body: some View {
        switch current {
        case .lock(let lockID, let then):
            PinPadView(purpose: .confirm, profileID: lockID, profileName: AllowedSitesLock.name(of: lockID)) { right in
                guard right else {
                    step = nil
                    return
                }
                switch then {
                case .turnOff:
                    settings.allowedSitesOnly = false
                    step = nil
                case .openEditor:
                    step = .editor
                }
            }
        case .editor:
            AllowedSitesEditor(settings: settings)
        }
    }
}

/// The list: each site with Remove, and Add a Website.
struct AllowedSitesEditor: View {
    @Bindable var settings: BrowserSettings
    @State private var adding = false
    @State private var typed = ""
    @State private var refused = false

    var body: some View {
        Form {
            Section {
                Button {
                    typed = ""
                    adding = true
                } label: {
                    Label("Add a Website", systemImage: "plus")
                }
                .accessibilityIdentifier("allowedSites.add")
            } footer: {
                FormNote {
                    Text(
                        "A website opens with its subdomains: example.com opens news.example.com. Type https:// first to allow only its secure pages."
                    )
                }
            }
            Section {
                ForEach(settings.allowedSites, id: \.self) { line in
                    Button {
                        settings.allowedSites.removeAll { $0 == line }
                    } label: {
                        HStack {
                            Text(verbatim: line)
                            Spacer()
                            Image(systemName: "minus.circle").foregroundStyle(Theme.color(.secondary))
                                .accessibilityHidden(true)
                        }
                    }
                    .accessibilityLabel(Text("Remove \(line)"))
                    .accessibilityIdentifier("allowedSites.site")
                }
            } footer: {
                FormNote {
                    if settings.allowedSites.isEmpty {
                        Text("No website is on the list. With Allowed Websites Only on, no website opens.")
                    } else {
                        Text("Select a website to remove it.")
                    }
                }
            }
        }
        .panelPage("Allowed Websites", picture: .symbol("checkmark.shield"))
        .alert("Add a Website", isPresented: $adding) {
            FormTextField("example.com", text: $typed)
                .keyboardType(.URL)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Button("Add", action: add)
            Button("Cancel", role: .cancel) {}
        }
        .alert("That isn't a website's address.", isPresented: $refused) {
            Button("OK", role: .cancel) {}
        }
    }

    private func add() {
        guard let entry = AllowedSites.entry(from: typed) else {
            refused = true
            return
        }
        settings.allowedSites = AllowedSites(settings.allowedSites + [entry.text]).lines
    }
}
