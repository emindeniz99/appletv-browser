//
//  ProfilesSection.swift
//  Browser
//
//  Settings > Profiles: every profile (its row opens Edit Profile), Add Profile, Ask at Launch
//  and Lock After, and Recently Deleted with Restore (docs/storage.md, Recently Deleted). Hidden
//  in Guest.
//

import BrowserCore
import SwiftUI

struct ProfilesSection: View {
    /// The deleted profile whose row was pressed. The page asks what to do with it
    /// (`RecentlyDeletedDialogs`) and pushes its PIN pad: a navigation destination inside a Form's
    /// section makes the section one cell.
    @Binding var chosenDeleted: DeletedProfile?
    @State private var profiles = Profiles.shared

    var body: some View {
        profilesSection
        if !profiles.recentlyDeleted.isEmpty { RecentlyDeletedSection(chosen: $chosenDeleted) }
    }

    private var profilesSection: some View {
        Section {
            ForEach(profiles.list.profiles) { profile in
                // Pushed in Settings' own navigation: a full-screen cover presented from a row
                // closed Settings instead (docs/bugs/2026-11-08-profile-row-closes-settings.md).
                NavigationLink {
                    ProfileEditView(profileID: profile.id) { _ in }
                } label: {
                    HStack(spacing: 24) {
                        ProfileAvatarView(avatar: profile.avatar, size: 56)
                        Text(verbatim: profile.name)
                        Spacer()
                        if profile.hasPIN { Image(systemName: "lock.fill").foregroundStyle(Theme.color(.secondary)) }
                        if profile.id == profiles.activeID {
                            Text(String(localized: "profiles.current", defaultValue: "In Use"))
                                .foregroundStyle(Theme.color(.secondary))
                        }
                    }
                }
                .accessibilityIdentifier("settings.profile.\(profile.id)")
            }
            if profiles.list.canAdd {
                NavigationLink(String(localized: "profiles.add", defaultValue: "Add Profile")) {
                    ProfileEditView(profileID: nil) { _ in }
                }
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
        } footer: {
            FormNote {
                Text(
                    String(
                        localized: "profiles.section.footer",
                        defaultValue:
                            "Each profile keeps its own sign-ins, history, bookmarks, tabs and settings. Lock After applies to profiles with a PIN or a pattern."
                    ))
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

/// Settings > Profiles > Recently Deleted: each profile deleted on this TV, with the days its data
/// is still kept. Pressing one offers Restore, and Delete Now, which deletes its data at once. A
/// profile with a PIN asks for it before it comes back.
private struct RecentlyDeletedSection: View {
    @Binding var chosen: DeletedProfile?
    @State private var profiles = Profiles.shared
    @State private var status = RestoreStatus.shared

    var body: some View {
        Section {
            ForEach(profiles.recentlyDeleted.entries.reversed()) { entry in
                Button {
                    chosen = entry
                } label: {
                    HStack(spacing: 24) {
                        ProfileAvatarView(avatar: entry.profile.avatar, size: 56)
                        Text(verbatim: entry.profile.name)
                        Spacer()
                        if entry.profile.hasPIN {
                            Image(systemName: "lock.fill").foregroundStyle(Theme.color(.secondary))
                                .accessibilityLabel(Text("Locked"))
                        }
                        Text(Self.daysLeft(entry)).foregroundStyle(Theme.color(.secondary))
                    }
                }
                .accessibilityIdentifier("settings.deletedProfile.\(entry.id)")
            }
        } header: {
            FormNote {
                Text(String(localized: "profiles.recentlyDeleted", defaultValue: "Recently Deleted"))
            }
        } footer: {
            FormNote {
                if let message = status.message {
                    Text(verbatim: message).foregroundStyle(Theme.color(.positive))
                } else {
                    Text(
                        String(
                            localized: "profiles.recentlyDeleted.footer",
                            defaultValue:
                                "Profiles deleted on this Apple TV stay here for 30 days, with their sign-ins, history and bookmarks, unless the room is needed for a new profile. Other Apple TVs keep nothing."
                        ))
                }
            }
        }
    }

    private static func daysLeft(_ entry: DeletedProfile) -> String {
        let days = entry.daysLeft(now: Profiles.now)
        if days == 1 {
            return String(
                localized: "profiles.dayLeft", defaultValue: "1 day left",
                comment: "Recently Deleted: a deleted profile's data is kept one more day")
        }
        return String(
            localized: "profiles.daysLeft", defaultValue: "\(days) days left",
            comment: "Recently Deleted: how many days a deleted profile's data is still kept")
    }
}

/// The questions about the profile chosen in Recently Deleted: Restore or Delete Now, then whether to
/// delete it. On the page, not on the section: a section hands its header's capitals to what hangs on
/// it, and the dialog read RESTORE, DELETE NOW, CANCEL
/// (docs/bugs/2026-12-24-restore-dialog-in-capitals.md).
struct RecentlyDeletedDialogs: ViewModifier {
    @Binding var chosen: DeletedProfile?
    /// Set for a profile with a PIN, which is asked before it comes back.
    @Binding var askingPIN: DeletedProfile?
    @State private var confirmingDeleteNow: DeletedProfile?

    func body(content: Content) -> some View {
        content
            .confirmationDialog(
                Text(verbatim: chosen?.profile.name ?? ""),
                isPresented: Binding(get: { chosen != nil }, set: { if !$0 { chosen = nil } }),
                // The dialog names the profile it acts on.
                titleVisibility: .visible,
                presenting: chosen
            ) { entry in
                Button(String(localized: "profiles.restore", defaultValue: "Restore")) {
                    if entry.profile.hasPIN {
                        // The next question waits until this one is gone, or SwiftUI shows neither.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { askingPIN = entry }
                    } else {
                        RestoreStatus.restore(entry)
                    }
                }
                .accessibilityIdentifier("settings.deletedProfile.restore")
                Button(String(localized: "profiles.deleteNow", defaultValue: "Delete Now"), role: .destructive) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { confirmingDeleteNow = entry }
                }
                .accessibilityIdentifier("settings.deletedProfile.deleteNow.destructive")
                Button("Cancel", role: .cancel) {}
            }
            .alert(
                Text(
                    String(
                        localized: "profiles.deleteNow.title",
                        defaultValue: "Delete \(confirmingDeleteNow?.profile.name ?? "") Now?")),
                isPresented: Binding(
                    get: { confirmingDeleteNow != nil }, set: { if !$0 { confirmingDeleteNow = nil } }),
                presenting: confirmingDeleteNow
            ) { entry in
                Button(String(localized: "profiles.delete.confirm", defaultValue: "Delete"), role: .destructive) {
                    ProfileActions.deleteForGood(entry.id)
                }
                .accessibilityIdentifier("settings.deletedProfile.deleteNowConfirm.destructive")
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text(
                    String(
                        localized: "profiles.deleteNow.message",
                        defaultValue:
                            "Its sign-ins, history, bookmarks, tabs and settings go from this Apple TV. This can't be undone."
                    ))
            }
    }
}

/// What the last Restore said, for Recently Deleted's footer; Restore runs from the section and
/// from the PIN pad the page pushes.
@MainActor @Observable
final class RestoreStatus {
    static let shared = RestoreStatus()
    var message: String?

    static func restore(_ entry: DeletedProfile) {
        switch ProfileActions.restore(entry.id) {
        case .success(let profile):
            shared.message = String(
                localized: "profiles.restored", defaultValue: "\(profile.name) is back.",
                comment: "Settings > Profiles after Restore; the argument is the profile's name")
        case .failure:
            shared.message = String(
                localized: "profiles.limit", defaultValue: "You can have up to \(ProfileList.maxOthers + 1) profiles.")
        }
    }
}
