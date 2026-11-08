//
//  ProfilesSection.swift
//  Browser
//
//  Settings > Profiles: every profile (its row opens Edit Profile), Add Profile, Ask at Launch
//  and Lock After. Hidden in Guest.
//

import BrowserCore
import SwiftUI

struct ProfilesSection: View {
    @State private var profiles = Profiles.shared
    @State private var editing: ProfilePickerView.EditTarget?

    var body: some View {
        Section {
            ForEach(profiles.list.profiles) { profile in
                Button {
                    editing = .existing(profile.id)
                } label: {
                    HStack(spacing: 24) {
                        ProfileAvatarView(avatar: profile.avatar, size: 56)
                        Text(verbatim: profile.name)
                        Spacer()
                        if profile.hasPIN { Image(systemName: "lock.fill").foregroundStyle(.secondary) }
                        if profile.id == profiles.activeID {
                            Text(String(localized: "profiles.current", defaultValue: "In Use"))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityIdentifier("settings.profile.\(profile.id)")
            }
            if profiles.list.canAdd {
                Button(String(localized: "profiles.add", defaultValue: "Add Profile")) { editing = .new }
                    .accessibilityIdentifier("settings.addProfile")
            }
            Toggle(
                String(localized: "profiles.askAtLaunch", defaultValue: "Ask at Launch"),
                isOn: $profiles.askAtLaunch
            )
            .disabled(profiles.list.others.isEmpty)
            .accessibilityIdentifier("settings.askAtLaunch")
            ChoiceRow(
                LocalizedStringKey(String(localized: "profiles.lockAfter", defaultValue: "Lock After")),
                selection: $profiles.lockAfter,
                choices: LockAfter.allCases.map { ($0.localizedName, $0) }
            )
            .accessibilityIdentifier("settings.lockAfter")
        } header: {
            Text(String(localized: "profiles.section", defaultValue: "Profiles"))
        } footer: {
            Text(
                String(
                    localized: "profiles.section.footer",
                    defaultValue:
                        "Each profile keeps its own sign-ins, history, bookmarks, tabs and settings. Lock After applies to profiles with a PIN."
                ))
        }
        .fullScreenCover(item: $editing) { target in
            switch target {
            case .new:
                ProfileEditView(profileID: nil) { _ in editing = nil }
            case .existing(let id):
                ProfileEditView(profileID: id) { _ in editing = nil }
            }
        }
    }
}

extension LockAfter {
    var localizedName: String {
        switch self {
        case .never: String(localized: "profiles.lockAfter.never", defaultValue: "Never")
        case .fiveMinutes: String(localized: "profiles.lockAfter.5m", defaultValue: "5 Minutes")
        case .thirtyMinutes: String(localized: "profiles.lockAfter.30m", defaultValue: "30 Minutes")
        case .fourHours: String(localized: "profiles.lockAfter.4h", defaultValue: "4 Hours")
        }
    }
}
