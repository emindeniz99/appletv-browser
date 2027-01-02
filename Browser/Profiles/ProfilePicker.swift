//
//  ProfilePicker.swift
//  Browser
//
//  Who's browsing? (docs/design/profiles.md, The picker): at launch with Ask at Launch on (or
//  when the profile used last has a PIN not unlocked within Lock After), from the avatar in the
//  menu's header, and over a profile's pages when it locked again (Lock After). A card opens its
//  profile, after the PIN pad for a profile with a PIN; Guest and Add Profile follow the profiles.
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

/// A profile's picture: its symbol on its colour, round, with its colour again as a 4 pt ring
/// around it (DESIGN.md, Profiles). Settings' rows and the picker draw the same picture.
struct ProfileAvatarView: View {
    let avatar: ProfileAvatar
    var size: CGFloat = 160

    var body: some View {
        let colour = Color(hex: avatar.colorHex)
        ZStack {
            Circle().strokeBorder(colour, lineWidth: 4)
            Circle().fill(colour).padding(size * 0.07)
            Image(systemName: avatar.symbolName)
                // Icon art: the symbol scales with its circle, so it is not a text size.
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(Theme.ink(isDark: false).color)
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
                .foregroundStyle(Theme.ink(isDark: false).color)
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
                // A centred row of circles, the names under them (DESIGN.md, Profiles).
                HStack(alignment: .top, spacing: CGFloat(SpacingToken.gutter.value)) {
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
                // The profile editor is a list panel here too, as in Settings (DESIGN.md, Panels
                // and Settings). Without it the picker's editor kept the system's title and a
                // full-width form with no avatar beside it.
                .environment(\.drawsPanelPages, true)
            }
            .onExitCommand { editing = nil }
        }
    }

    private var isLocked: Bool {
        if case .locked = mode { return true }
        return false
    }

    private func card(_ profile: Profile) -> some View {
        let button = Button {
            choose(profile)
        } label: {
            ProfileCardLabel(name: profile.name, hasPIN: profile.hasPIN) {
                ProfileAvatarView(avatar: profile.avatar)
            }
        }
        .buttonStyle(AvatarButtonStyle())
        .focused($focused, equals: profile.id)
        // No menu at all rather than an empty one, which takes a slow Select and does nothing with it
        // (docs/bugs/2027-01-02-slow-select-ignored.md). `mode` never changes while the picker shows.
        return Group {
            if isLocked {
                button
            } else {
                button.contextMenu {
                    Button(String(localized: "profiles.edit", defaultValue: "Edit Profile")) {
                        editing = .existing(profile.id)
                    }
                }
            }
        }
        .accessibilityIdentifier("profiles.card.\(profile.id)")
        .accessibilityLabel(
            Text(
                verbatim: profile.hasPIN
                    ? profile.name + ", "
                        + (ProfilePIN.lock(of: profile.id)?.kind == .pattern
                            ? String(
                                localized: "profiles.locked.pattern", defaultValue: "Locked with a pattern",
                                comment: "Profile picker, VoiceOver: a card whose profile has a direction pattern")
                            : String(localized: "profiles.locked.badge", defaultValue: "Locked with a PIN"))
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
        .buttonStyle(AvatarButtonStyle())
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
                    Circle().strokeBorder(Theme.color(.secondary), lineWidth: 4)
                    Image(systemName: "plus").font(.title2)
                }
                .frame(width: ProfileCardLabel<EmptyView>.circle, height: ProfileCardLabel<EmptyView>.circle)
            }
        }
        .buttonStyle(AvatarButtonStyle())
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

/// A card's face: the picture, its name in Callout under it (two lines with larger text), and the
/// lock badge of a profile with a PIN.
private struct ProfileCardLabel<Avatar: View>: View {
    static var circle: CGFloat { 160 }

    let name: String
    let hasPIN: Bool
    @ViewBuilder var avatar: () -> Avatar
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var motion: MotionPolicy { MotionPolicy(reduceMotion: reduceMotion) }

    var body: some View {
        VStack(spacing: CGFloat(SpacingToken.lg.value)) {
            avatar()
                .overlay(alignment: .bottomTrailing) {
                    if hasPIN {
                        Image(systemName: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(Theme.color(.primary))
                            .padding(12)
                            .background(Theme.color(.surfaceRaised2), in: Circle())
                            .overlay(Circle().strokeBorder(Theme.color(.neutral), lineWidth: 4))
                    }
                }
                // Under Reduce Motion the circle keeps its size; the shadow and the name's
                // colour still show focus (DESIGN.md, Accessibility).
                .scaleEffect(motion.focusScale(FocusToken.scaleSquare.value, isFocused: isFocused))
                .shadow(color: Theme.color(.scrimMedia).opacity(isFocused ? 1 : 0), radius: 20, y: 12)
            Text(verbatim: name)
                .font(.callout)
                .foregroundStyle(Theme.color(isFocused ? .primary : .secondary))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 220)
        }
        .animation(.easeOut(duration: 0.2), value: isFocused)
        .frame(width: 240)
    }
}

/// The picker's circles: no card behind them; focus lifts the circle and lights its name, as the
/// TV's own user circles do.
private struct AvatarButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(Rectangle())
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
                    // Deleted while its PIN pad was up: the picker stays, without its card.
                    guard let window = host?.view.window, ProfileOpening.mayOpen(id, in: Profiles.shared.list)
                    else { return }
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

    /// Opens profile `id` from the picker over a page or from a locked picker. False when it does not
    /// open: another switch runs, or the profile was deleted meanwhile. The locked picker then stays, and
    /// so does the lock, which ends only as the next profile opens (`ProfileSwitch.show`).
    @discardableResult
    static func open(_ id: String) -> Bool {
        guard let window, !ProfileSwitch.isSwitching else { return false }
        if ProfileLockState.isLocked, id == ProfileContext.current.id {
            unlock()
            return true
        }
        // Chosen on the picker (after its PIN) or from the phone (after the TV's pad).
        return ProfileSwitch.start(id, in: window, locked: false) != nil
    }

    /// The right PIN over a locked profile: the picker goes and its pages are there again.
    static func unlock() {
        ProfileLockState.isLocked = false
        ProfilePIN.markUnlocked(ProfileContext.current.id)
        guard let browser = window?.rootViewController as? BrowserViewController else { return }
        // The tabs' pictures a locked launch left in Caches (`TabManager.restoreSession`).
        browser.tabManager.showSavedPreviews()
        browser.profileDidUnlock()
        browser.dismiss(animated: true) {
            browser.removePrivacyCover()
            ProfileSwitch.openPending(in: browser)
            SiriRouter.profileDidOpen(browser)
            // What waited behind the picker: restored add-ons, a list's trusted rules.
            TVQuestions.shared.ask(in: browser)
        }
    }

    /// Deletes profile `id` (Settings > Profiles, the picker's Edit, or the phone): it goes to
    /// Recently Deleted with its data, and from every Apple TV that syncs. The active profile is
    /// left for the default one first, so its store is closed; a default profile with a PIN opens
    /// behind the locked picker (`ProfileOpening.afterDeleting`). The task ends with the deletion.
    @discardableResult
    static func delete(_ id: String) -> Task<Void, Never> {
        remove(id) { Profiles.shared.delete(id) }
    }

    /// Deletes profile `id` for good, keeping nothing: another Apple TV deleted it, or Delete Now
    /// in Recently Deleted.
    @discardableResult
    static func deleteForGood(_ id: String) -> Task<Void, Never> {
        remove(id) { _ = await Profiles.shared.deleteForGood(id) }
    }

    /// Restores profile `id` from Recently Deleted (its PIN, if it has one, was typed first).
    static func restore(_ id: String) -> Result<Profile, ProfileList.AddProblem> {
        let result = Profiles.shared.restore(id)
        if case .success = result { BlocklistLibrary.shared.profilesChanged() }
        return result
    }

    /// Leaves profile `id` if it is open, then deletes it with `delete`. The leave starts before this
    /// returns: a page that came in the task's place, one turn of the main queue later, went into the
    /// profile being deleted (docs/bugs/2026-12-23-command-during-a-switch-opens-in-the-old-profile.md).
    private static func remove(_ id: String, _ delete: @escaping () async -> Void) -> Task<Void, Never> {
        if let link = TestMode.deleteLink {
            DispatchQueue.main.async { (window?.rootViewController as? BrowserViewController)?.open(link) }
        }
        let asked = place(of: id)
        let leaving = leave(id)
        return Task {
            await leaving?.value
            // It may be open all the same: a switch that ran already was on its way to it, or the
            // launch was opening it while iCloud's pass asked for this.
            while true {
                switch ProfileDeletion.next(
                    asked: asked, now: place(of: id), isOpen: id == ProfileContext.current.id,
                    isSwitching: ProfileSwitch.isSwitching)
                {
                case .wait:
                    await ProfileSwitch.settled()
                case .leave:
                    guard let again = leave(id) else { return }
                    await again.value
                case .delete:
                    await delete()
                    BlocklistLibrary.shared.profilesChanged()
                    return
                case .drop:
                    Diagnostics.log(.storage, "A profile's deletion was dropped: it was deleted or restored meanwhile")
                    return
                }
            }
        }
    }

    private static func place(of id: String) -> ProfileDeletion.Place {
        let profiles = Profiles.shared
        return .init(
            isListed: profiles.list.profile(id) != nil, isRecentlyDeleted: profiles.recentlyDeleted.entry(id) != nil)
    }

    /// Starts leaving profile `id`, which is being deleted; nil when it is not open, or another switch
    /// runs. The next profile says whose pages these are now, since nobody chose it; behind the
    /// locked picker the picker says it.
    private static func leave(_ id: String) -> Task<Void, Never>? {
        guard id == ProfileContext.current.id, let window else { return nil }
        let next = ProfileOpening.afterDeleting(id, in: Profiles.shared.list)
        // Only the default profile alone has no other to open, and it is never deleted.
        guard next.id != id else { return nil }
        let names = [id, next.id].compactMap { Profiles.shared.list.profile($0)?.name }
        guard let leaving = ProfileSwitch.start(next.id, in: window, locked: next.locked) else { return nil }
        return Task {
            await leaving.value
            guard !next.locked, names.count == 2, ProfileContext.current.id == next.id,
                let browser = window.rootViewController as? BrowserViewController
            else { return }
            browser.toast.show(
                String(
                    localized: "profiles.deletedOpen",
                    defaultValue: "\(names[0]) was deleted. \(names[1]) is open now.",
                    comment:
                        "Toast after the open profile was deleted: another profile opened by itself. The arguments are the two profiles' names"
                ), for: MotionToken.hintVisible.value)
        }
    }
}
