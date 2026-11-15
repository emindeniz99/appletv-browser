//
//  ICloudSection.swift
//  Browser
//
//  Settings > iCloud (docs/storage.md, iCloud): Sync with iCloud, the device's, and what the last
//  pass found; Apply Now while a change waits for the open profile; Remove from iCloud, which asks
//  first. Hidden in Guest with the other device-wide sections.
//

import BrowserCore
import SwiftUI

struct ICloudSection: View {
    @State private var service = ICloudService.shared
    @State private var profiles = Profiles.shared
    @State private var confirmingRemove = false
    @State private var message: String?

    var body: some View {
        Section {
            SettingToggle(
                "Sync with iCloud", isOn: Binding(get: { service.isOn }, set: { service.setOn($0) }),
                about:
                    "Each profile's settings, bookmarks, website settings, block lists and add-ons, in your iCloud for your other Apple TVs. History, tabs and add-on code stay here."
            )
            .accessibilityIdentifier("settings.iCloudSync")
            if service.isOn, !service.status.waiting.isEmpty {
                Button {
                    Task { await service.applyNow() }
                } label: {
                    RowTitle(
                        title: "Apply Changes from iCloud",
                        about: "Opens this profile again with what changed on another Apple TV.")
                }
                .accessibilityIdentifier("settings.iCloudApply")
            }
            Button(role: .destructive) {
                confirmingRemove = true
            } label: {
                DestructiveLabel(
                    "Remove from iCloud", systemImage: "icloud.slash",
                    about: "Deletes this app's copy in iCloud for every profile. This Apple TV keeps its data.")
            }
            .aboutHint("Deletes this app's copy in iCloud for every profile. This Apple TV keeps its data.")
            .disabled(service.availability != .available)
            .accessibilityIdentifier("settings.iCloudRemove.destructive")
        } footer: {
            FormNote {
                VStack(alignment: .leading, spacing: 8) {
                    if let message {
                        Text(message).foregroundStyle(Theme.color(.positive))
                    }
                    ForEach(lines, id: \.self) { Text($0) }
                }
            }
        }
        .alert("Remove from iCloud?", isPresented: $confirmingRemove) {
            Button("Remove", role: .destructive) {
                let removed = service.removeFromICloud()
                message = String(
                    localized: "Removed \(removed) items from iCloud. Sync with iCloud is off.",
                    comment: "After Remove from iCloud")
            }
            .accessibilityIdentifier("settings.iCloudRemove.confirm.destructive")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "Every profile's copy in iCloud is deleted, also the ones other Apple TVs put there. The data on each Apple TV stays."
            )
        }
    }

    /// What the last pass found, one line each.
    private var lines: [String] {
        guard service.isOn else {
            return [String(localized: "Off: nothing is copied. What is in iCloud stays there.")]
        }
        switch service.availability {
        case .noAccount:
            return [
                String(
                    localized:
                        "iCloud isn't available: no iCloud account is signed in for this Apple TV user. Everything works on this Apple TV alone."
                )
            ]
        case .noEntitlement:
            return [String(localized: "iCloud isn't available to this build of the app.")]
        case .available:
            break
        }
        var lines: [String] = []
        let status = service.status
        if !status.noRoom.isEmpty {
            lines.append(String(localized: "No room in iCloud for: \(names(status.noRoom))."))
        }
        if !status.unreadable.isEmpty {
            lines.append(String(localized: "Not copied, it can't be read: \(names(status.unreadable))."))
        }
        if !status.waiting.isEmpty {
            let units = status.waiting.map(\.localizedName).formatted(.list(type: .and))
            lines.append(String(localized: "Waiting for this profile's next opening: \(units)."))
        }
        if status.profilesWaiting > 0 {
            lines.append(
                String(localized: "Profiles in iCloud with no room on this Apple TV: \(status.profilesWaiting)."))
        }
        let localOnly = status.localOnly.compactMap { profiles.list.profile($0)?.name }
        if !localOnly.isEmpty {
            let names = localOnly.formatted(.list(type: .and))
            lines.append(String(localized: "Only on this Apple TV, removed from iCloud elsewhere: \(names)."))
        }
        if service.quotaExceeded {
            lines.append(String(localized: "iCloud refused a change: this app's space there is full."))
        }
        if profiles.list.profiles.contains(where: \.hasPIN) {
            lines.append(String(localized: "Profiles with a PIN are never copied."))
        }
        return lines
    }

    private func names(_ items: [ICloudStatus.Item]) -> String {
        items.map { item in
            let profile = profiles.list.profile(item.profile)?.name ?? ""
            return String(
                localized: "\(item.unit.localizedName) of \(profile)", comment: "A unit of a profile in iCloud")
        }.formatted(.list(type: .and))
    }
}

extension ICloudUnit {
    var localizedName: String {
        switch self {
        case .profile: String(localized: "Name and Picture", comment: "A profile's unit in iCloud")
        case .settings: String(localized: "Settings")
        case .blockLists: String(localized: "Block Lists", comment: "A profile's unit in iCloud")
        case .website: String(localized: "Website Settings")
        case .addOns: String(localized: "Add-ons", comment: "A profile's unit in iCloud")
        case .bookmarks: String(localized: "Bookmarks")
        case .savedPages: String(localized: "Save for Later")
        }
    }
}
