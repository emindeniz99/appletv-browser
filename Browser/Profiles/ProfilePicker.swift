//
//  ProfilePicker.swift
//  Browser
//
//  Who's browsing? (docs/design/profiles.md, The picker): at launch with Ask at Launch on (or
//  when the profile used last has a PIN), from the avatar in the menu's header, and over a
//  profile's pages when it locked again (Lock After). A card opens its profile, after the PIN
//  pad for a profile with a PIN; Guest and Add Profile follow the profiles.
//

import BrowserCore
import SwiftUI
import UIKit

/// Whether the picker is up over a profile's pages waiting for its PIN. While it is, links wait
/// (`ProfileSwitch.pendingTarget`).
@MainActor
enum ProfileLockState {
    static var isLocked = false
}

/// Why the picker is on screen.
enum ProfilePickerMode: Equatable {
    /// At launch: nothing is behind it; Menu leaves the app.
    case launch(focus: String)
    /// Over the active profile's page, from the menu: Menu closes it.
    case overPage(active: String)
    /// Over a profile that locked again: its own card needs its PIN, Menu does nothing.
    case locked(active: String)

    var focus: String {
        switch self {
        case .launch(let id), .overPage(let id), .locked(let id): id
        }
    }
}

/// A profile's picture: its symbol on its colour, round.
struct ProfileAvatarView: View {
    let avatar: ProfileAvatar
    var size: CGFloat = 160

    var body: some View {
        ZStack {
            Circle().fill(Color(hex: avatar.colorHex))
            Image(systemName: avatar.symbolName)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Guest's picture: a question mark on grey.
struct GuestAvatarView: View {
    var size: CGFloat = 160

    var body: some View {
        ZStack {
            Circle().fill(Theme.color(.monogramNeutral))
            Image(systemName: "questionmark")
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension Color {
    /// `#rrggbb`.
    init(hex: String) {
        let value = Int(hex.dropFirst(), radix: 16) ?? 0
        self.init(
            red: Double((value >> 16) & 0xff) / 255, green: Double((value >> 8) & 0xff) / 255,
            blue: Double(value & 0xff) / 255)
    }
}

struct ProfilePickerView: View {
    let mode: ProfilePickerMode
    /// A profile chosen, with its PIN entered where it has one.
    let onChoose: (String) -> Void
    /// Menu over a page, or the open profile's own card.
    let onCancel: () -> Void

    @State private var profiles = Profiles.shared
    /// The profile whose PIN pad is up.
    @State private var unlocking: Profile?
    /// The profile being edited (long press), or a new one.
    @State private var editing: EditTarget?
    @FocusState private var focused: String?

    enum EditTarget: Identifiable {
        case new
        case existing(String)
        var id: String {
            switch self {
            case .new: "new"
            case .existing(let id): id
            }
        }
    }

    private static let addCard = "add"

    var body: some View {
        ZStack {
            PanelBackground()
            VStack(spacing: 70) {
                Text(String(localized: "profiles.picker.title", defaultValue: "Who's browsing?"))
                    .font(.title3)
                HStack(alignment: .top, spacing: 50) {
                    ForEach(profiles.list.profiles) { profile in
                        card(profile)
                    }
                    guestCard
                    if profiles.list.canAdd && !isLocked { addCard }
                }
                .focusSection()
            }
            .padding(60)
        }
        .defaultFocus($focused, mode.focus)
        .onAppear { focused = mode.focus }
        .onExitCommand {
            // At launch the system's Home takes Menu; over a page it closes the picker; a locked
            // profile's pages stay behind it.
            if case .overPage = mode { onCancel() }
        }
        .fullScreenCover(item: $unlocking) { profile in
            PinPadView(purpose: .unlock, profileID: profile.id, profileName: profile.name) { unlocked in
                unlocking = nil
                if unlocked { onChoose(profile.id) }
            }
        }
        .fullScreenCover(item: $editing) { target in
            ZStack {
                PanelBackground()
                NavigationStack {
                    switch target {
                    case .new:
                        ProfileEditView(profileID: nil) { added in
                            editing = nil
                            if let added { onChoose(added) }
                        }
                    case .existing(let id):
                        ProfileEditView(profileID: id) { _ in editing = nil }
                    }
                }
            }
            .onExitCommand { editing = nil }
        }
    }

    private var isLocked: Bool {
        if case .locked = mode { return true }
        return false
    }

    private func card(_ profile: Profile) -> some View {
        Button {
            choose(profile)
        } label: {
            ProfileCardLabel(name: profile.name, hasPIN: profile.hasPIN) {
                ProfileAvatarView(avatar: profile.avatar)
            }
        }
        .buttonStyle(.card)
        .focused($focused, equals: profile.id)
        .contextMenu {
            if !isLocked {
                Button(String(localized: "profiles.edit", defaultValue: "Edit Profile")) {
                    editing = .existing(profile.id)
                }
            }
        }
        .accessibilityIdentifier("profiles.card.\(profile.id)")
        .accessibilityLabel(
            Text(
                verbatim: profile.hasPIN
                    ? profile.name + ", "
                        + String(localized: "profiles.locked.badge", defaultValue: "Locked with a PIN")
                    : profile.name))
    }

    private var guestCard: some View {
        Button {
            onChoose(Profile.guestID)
        } label: {
            ProfileCardLabel(name: String(localized: "profiles.guest", defaultValue: "Guest"), hasPIN: false) {
                GuestAvatarView()
            }
        }
        .buttonStyle(.card)
        .focused($focused, equals: Profile.guestID)
        .accessibilityIdentifier("profiles.card.guest")
        .accessibilityLabel(Text(String(localized: "profiles.guest.label", defaultValue: "Guest, private browsing")))
    }

    private var addCard: some View {
        Button {
            editing = .new
        } label: {
            ProfileCardLabel(name: String(localized: "profiles.add", defaultValue: "Add Profile"), hasPIN: false) {
                ZStack {
                    Circle().strokeBorder(.white.opacity(0.6), lineWidth: 4)
                    Image(systemName: "plus").font(.title2)
                }
                .frame(width: 160, height: 160)
            }
        }
        .buttonStyle(.card)
        .focused($focused, equals: Self.addCard)
        .accessibilityIdentifier("profiles.add")
    }

    /// The open profile's own card over its page closes the picker; a PIN asks first otherwise.
    private func choose(_ profile: Profile) {
        if case .overPage(let active) = mode, active == profile.id {
            onCancel()
            return
        }
        if profile.hasPIN {
            unlocking = profile
        } else {
            onChoose(profile.id)
        }
    }
}

/// A card's face: the picture, its name under it (two lines with larger text), the lock badge.
private struct ProfileCardLabel<Avatar: View>: View {
    let name: String
    let hasPIN: Bool
    @ViewBuilder var avatar: () -> Avatar

    var body: some View {
        VStack(spacing: 22) {
            avatar()
                .overlay(alignment: .bottomTrailing) {
                    if hasPIN {
                        Image(systemName: "lock.fill")
                            .font(.body)
                            .foregroundStyle(.white)
                            .padding(12)
                            .background(.black.opacity(0.7), in: Circle())
                    }
                }
            Text(verbatim: name)
                .font(.callout)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 220)
        }
        .padding(.vertical, 30)
        .padding(.horizontal, 20)
        .frame(width: 260)
    }
}

/// The picker as the window's root at launch, with nothing behind it.
@MainActor
final class ProfilePickerHost: UIHostingController<AnyView> {
    static func atLaunch(focus: String) -> UIViewController {
        let host = ProfilePickerHost(rootView: AnyView(EmptyView()))
        host.rootView = AnyView(
            ProfilePickerView(
                mode: .launch(focus: focus),
                onChoose: { [weak host] id in
                    guard let window = host?.view.window else { return }
                    // The picker asked for the PIN of a profile with one.
                    ProfileSwitch.show(id, in: window, locked: false)
                },
                onCancel: {}))
        return host
    }
}

/// What the menu and Settings do with profiles, on the scene's window.
@MainActor
enum ProfileActions {
    static var window: UIWindow? { SceneDelegate.window }

    /// Opens profile `id` from the picker over a page or from a locked picker.
    static func open(_ id: String) {
        guard let window else { return }
        if ProfileLockState.isLocked, id == ProfileContext.current.id {
            unlock()
            return
        }
        ProfileLockState.isLocked = false
        // Chosen on the picker (after its PIN) or from the phone (after the TV's pad).
        Task { await ProfileSwitch.open(id, in: window, locked: false) }
    }

    /// The right PIN over a locked profile: the picker goes and its pages are there again.
    static func unlock() {
        ProfileLockState.isLocked = false
        guard let browser = window?.rootViewController as? BrowserViewController else { return }
        browser.dismiss(animated: true) {
            browser.removePrivacyCover()
            if let target = ProfileSwitch.pendingTarget {
                ProfileSwitch.pendingTarget = nil
                browser.open(target, resume: ProfileSwitch.pendingResume)
                ProfileSwitch.pendingResume = false
            }
            // What waited behind the picker: restored add-ons, a list's trusted rules.
            TVQuestions.shared.ask(in: browser)
        }
    }

    /// Deletes profile `id` (Settings > Profiles, the picker's Edit, or the phone): it goes to
    /// Recently Deleted with its data, and from every Apple TV that syncs. The active profile is
    /// left for the default one first, so its store is closed; a default profile with a PIN opens
    /// behind the locked picker (`ProfileOpening.afterDeleting`).
    static func delete(_ id: String) async {
        await leave(id)
        Profiles.shared.delete(id)
        BlocklistLibrary.shared.profilesChanged()
    }

    /// Deletes profile `id` for good, keeping nothing: another Apple TV deleted it, or Delete Now
    /// in Recently Deleted.
    static func deleteForGood(_ id: String) async {
        await leave(id)
        _ = await Profiles.shared.deleteForGood(id)
        BlocklistLibrary.shared.profilesChanged()
    }

    /// Restores profile `id` from Recently Deleted (its PIN, if it has one, was typed first).
    static func restore(_ id: String) -> Result<Profile, ProfileList.AddProblem> {
        let result = Profiles.shared.restore(id)
        if case .success = result { BlocklistLibrary.shared.profilesChanged() }
        return result
    }

    private static func leave(_ id: String) async {
        guard id == ProfileContext.current.id, let window else { return }
        let next = ProfileOpening.afterDeleting(id, in: Profiles.shared.list)
        await ProfileSwitch.open(next.id, in: window, locked: next.locked)
    }
}
