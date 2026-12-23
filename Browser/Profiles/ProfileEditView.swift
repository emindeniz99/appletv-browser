//
//  ProfileEditView.swift
//  Browser
//
//  Add Profile and Edit Profile (docs/design/profiles.md): the name (20 characters at most,
//  unique ignoring case), the picture, the lock (a PIN or a pattern of 4 to 6 steps, set by
//  entering it twice; changing, swapping or removing it asks for the old one) and Delete, which
//  names what goes. Opened from the picker's long press
//  and from Settings > Profiles.
//
//  Add Profile has the same lock rows (candidate C62). Its lock waits for the profile
//  (`NewProfileLock`) and is written once the profile is added, so changing or removing it there
//  asks for nothing.
//

import BrowserCore
import SwiftUI

struct ProfileEditView: View {
    /// Nil: a new profile.
    let profileID: String?
    /// The new profile's id when one was added; nil otherwise (cancelled, saved, deleted).
    let onDone: (String?) -> Void

    @State private var profiles = Profiles.shared
    @State private var name = ""
    @State private var avatar = ProfileAvatar(symbol: 0, color: 0)
    @State private var problem: String?
    @State private var pinPurpose: PinPadModel.Purpose?
    /// What a new entry makes: a PIN, or a pattern of the length chosen.
    @State private var newLock = ProfilePIN.Lock.pin
    /// Set Pattern, Change Pattern or Use a Pattern Instead: the length is asked first.
    @State private var patternPurpose: PinPadModel.Purpose?
    @State private var confirmDelete = false
    /// The name field: a name the add refused puts focus there, beside its message.
    @FocusState private var nameFocused: Bool
    /// The lock's first row (Set PIN, Change PIN, Change Pattern). Back from the pad, whatever it
    /// did, focus returns there: Set PIN's row became Change PIN, and with the row it was on gone,
    /// focus fell to the name at the top (first-time walkthrough, 2026-12-16).
    @FocusState private var lockFocused: Bool
    @State private var returnsToLock = false
    /// Add Profile's lock, until the profile is added.
    @State private var addLock = NewProfileLock()
    /// The new profile's picture is chosen once: the page appears again after the pad.
    @State private var avatarChosen = false
    /// A profile added without the lock chosen for it: the Keychain refused the lock.
    @State private var addedWithoutLock: Profile?

    private var profile: Profile? { profileID.flatMap(profiles.list.profile) }

    /// The name under the avatar: what is typed, else the profile's, else the field's prompt.
    private var shownName: String {
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? (profile?.name ?? String(localized: "profiles.name", defaultValue: "Name")) : typed
    }

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                // The avatar and the name show on the leading half (`PanelPicture.profile`), and
                // follow every change here.
                FormTextField(
                    String(localized: "profiles.name", defaultValue: "Name"), text: $name,
                    // A new profile's field says what goes in it; an empty white field was a bug
                    // (DESIGN.md, Profiles).
                    prompt: profile.map { Text(verbatim: $0.name) }
                        ?? Text(
                            String(
                                localized: "profiles.name.placeholder", defaultValue: "Name",
                                comment: "Add Profile: the empty name field's placeholder"))
                )
                .autocorrectionDisabled()
                .focused($nameFocused)
                .onSubmit(saveName)
                .accessibilityIdentifier("profiles.edit.name")
            } footer: {
                FormNote {
                    if let problem { Text(verbatim: problem).foregroundStyle(Theme.color(.destructive)) }
                }
            }

            Section {
                // Rows that wrap: in the list panel's 780 pt a sideways row ran past the safe area.
                // Each choice is a button with a style of its own, so each takes focus by itself.
                // With the system's style the whole Form row took focus as one cell and Select ran
                // every button in it: the last, the book and the grey, always won
                // (docs/bugs/2026-11-15-add-profile-picture-not-taken.md).
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 70), spacing: 20)], spacing: 20) {
                    ForEach(ProfileAvatar.symbols.indices, id: \.self) { index in
                        Button {
                            setAvatar(ProfileAvatar(symbol: index, color: avatar.color))
                        } label: {
                            Image(systemName: ProfileAvatar.symbols[index])
                                .font(.headline)
                                .frame(width: 70, height: 70)
                        }
                        // Chosen: the accent on its wash (DESIGN.md, Focus, selected and the other
                        // states). Nothing marked the chosen picture before.
                        .buttonStyle(ToolbarButtonStyle(isOpen: avatar.symbol == index))
                        .accessibilityIdentifier("profiles.edit.symbol.\(index)")
                        .accessibilityAddTraits(avatar.symbol == index ? .isSelected : [])
                    }
                }
                .padding(.vertical, 12)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 70), spacing: 20)], spacing: 20) {
                    ForEach(ProfileAvatar.colors.indices, id: \.self) { index in
                        Button {
                            setAvatar(ProfileAvatar(symbol: avatar.symbol, color: index))
                        } label: {
                            Circle()
                                .fill(Color(hex: ProfileAvatar.colors[index]))
                                .frame(width: 56, height: 56)
                                .overlay {
                                    if avatar.color == index {
                                        Image(systemName: "checkmark").font(.title3.bold())
                                    }
                                }
                                // Room for the focus platter around the swatch.
                                .padding(7)
                        }
                        // Chosen: the checkmark, drawn dark on the platter while focused.
                        .buttonStyle(ToolbarButtonStyle())
                        .accessibilityIdentifier("profiles.edit.color.\(index)")
                        .accessibilityLabel(Self.colorName(index))
                        .accessibilityAddTraits(avatar.color == index ? .isSelected : [])
                    }
                }
                .padding(.vertical, 12)
            } header: {
                FormNote {
                    Text(String(localized: "profiles.avatar", defaultValue: "Picture"))
                }
            }

            if profile != nil || profileID == nil {
                Section {
                    lockButtons
                } footer: {
                    FormNote {
                        Text(
                            String(
                                localized: "profiles.lock.footer",
                                defaultValue:
                                    "A PIN or a pattern keeps others out of this profile. It is a lock, not encryption. If it is forgotten, the only way back is to delete the profile."
                            ))
                    }
                }
            }
            if let profile {
                if !profile.isDefault {
                    Section {
                        Button(role: .destructive) {
                            confirmDelete = true
                        } label: {
                            DestructiveLabel(
                                LocalizedStringKey(
                                    String(localized: "profiles.delete", defaultValue: "Delete Profile")),
                                systemImage: "trash")
                        }
                        .accessibilityIdentifier("profiles.edit.delete.destructive")
                    }
                }
            } else {
                Section {
                    Button(String(localized: "profiles.add", defaultValue: "Add Profile"), action: add)
                        .accessibilityIdentifier("profiles.edit.save")
                } footer: {
                    FormNote {
                        if !profiles.list.canAdd {
                            Text(
                                String(
                                    localized: "profiles.limit",
                                    defaultValue: "You can have up to \(ProfileList.maxOthers + 1) profiles."))
                        }
                    }
                }
            }
        }
        .panelPage(
            profileID == nil
                ? String(localized: "profiles.add", defaultValue: "Add Profile")
                : String(localized: "profiles.edit", defaultValue: "Edit Profile"),
            picture: .profile(avatar, name: shownName)
        )
        .onAppear {
            if let profile {
                name = profile.name
                avatar = profile.avatar
            } else if !avatarChosen {
                avatarChosen = true
                avatar = ProfileAvatar.next(after: profiles.list.profiles.map(\.avatar))
            }
            if returnsToLock {
                returnsToLock = false
                // After the pop has made the page focusable again.
                DispatchQueue.main.async { lockFocused = true }
            }
        }
        .onDisappear(perform: saveName)
        // Pushed, like Edit Profile itself: Menu on the pad cancels and comes back here.
        .navigationDestination(
            item: Binding(
                get: { pinPurpose.map { PinPurposeItem(purpose: $0, newLock: newLock) } },
                set: { pinPurpose = $0?.purpose })
        ) { item in
            if let profile {
                PinPadView(
                    purpose: item.purpose, profileID: profile.id, profileName: profile.name, newLock: item.newLock
                ) { _ in
                    returnsToLock = true
                    pinPurpose = nil
                }
            } else if profileID == nil {
                PinPadView(
                    purpose: .set, profileID: "", profileName: shownName, newLock: item.newLock,
                    keep: { addLock.set($0, kind: $1) }
                ) { _ in
                    returnsToLock = true
                    pinPurpose = nil
                }
            }
        }
        // The pattern's length before its pad: 4 steps first, the owner's pick.
        .confirmationDialog(
            Text(
                String(
                    localized: "profiles.pattern.length", defaultValue: "Pattern Length",
                    comment: "Edit Profile: the question before a new pattern, how many steps it has")),
            isPresented: Binding(get: { patternPurpose != nil }, set: { if !$0 { patternPurpose = nil } })
        ) {
            ForEach(Array(PatternLock.lengths), id: \.self) { length in
                Button(
                    String(
                        localized: "profiles.pattern.steps", defaultValue: "\(length) Steps",
                        comment: "Edit Profile: a choice of how many steps a new pattern has; the argument is 4, 5 or 6"
                    )
                ) {
                    if let purpose = patternPurpose { open(purpose, .pattern(length)) }
                    patternPurpose = nil
                }
                .accessibilityIdentifier("profiles.pattern.length.\(length)")
            }
            Button("Cancel", role: .cancel) { patternPurpose = nil }
        } message: {
            Text(
                String(
                    localized: "profiles.pattern.length.note", defaultValue: "A shorter pattern is easier to guess.",
                    comment: "Edit Profile: under the choice of a new pattern's length"))
        }
        .alert(
            Text(String(localized: "profiles.delete.title", defaultValue: "Delete \(profile?.name ?? "")?")),
            isPresented: $confirmDelete
        ) {
            Button(String(localized: "profiles.delete.confirm", defaultValue: "Delete"), role: .destructive) {
                guard let id = profile?.id else { return }
                let deletion = ProfileActions.delete(id)
                Task {
                    await deletion.value
                    onDone(nil)
                    dismiss()
                }
            }
            .accessibilityIdentifier("profiles.delete.confirm.destructive")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(deleteMessage)
        }
        .alert(
            Text(
                String(
                    localized: "profiles.lock.notSaved",
                    defaultValue:
                        "\(addedWithoutLock?.name ?? "") was added without its lock. Set a PIN or a pattern in Settings > Profiles.",
                    comment:
                        "Add Profile: the Keychain refused the PIN or pattern chosen for the new profile, which was added without it; the argument is its name"
                )),
            isPresented: Binding(get: { addedWithoutLock != nil }, set: { if !$0 { finishAddedWithoutLock() } })
        ) {
            Button("OK") { finishAddedWithoutLock() }
        }
    }

    /// The profile is added all the same: the page closes as after any add.
    private func finishAddedWithoutLock() {
        guard let added = addedWithoutLock else { return }
        addedWithoutLock = nil
        onDone(added.id)
        dismiss()
    }

    /// A synced profile goes from every Apple TV (owner, 2026-11-13), and the question says so;
    /// this one keeps it 30 days under Recently Deleted either way.
    private var deleteMessage: String {
        let kept = String(
            localized: "profiles.delete.kept",
            defaultValue: "This Apple TV keeps its data for 30 days in Settings > Profiles > Recently Deleted.")
        let service = ICloudService.shared
        guard service.isOn, service.availability == .available, profile?.hasPIN == false else { return kept }
        let everywhere = String(
            localized: "profiles.delete.everywhere", defaultValue: "This deletes the profile on all your Apple TVs.")
        return everywhere + " " + kept
    }

    /// The profile's lock, or on Add Profile the one waiting for the profile.
    private var lockKind: LockKind? {
        guard let profile else { return addLock.kind }
        return profile.hasPIN ? ProfilePIN.lock(of: profile.id)?.kind : nil
    }

    /// Lock With: a PIN or a pattern (owner, 2026-11-15). Set, change or swap it for the other
    /// kind, or remove it; every way but Set asks for the one the profile has first.
    @ViewBuilder
    private var lockButtons: some View {
        switch lockKind {
        case nil:
            Button(String(localized: "profiles.pin.set", defaultValue: "Set PIN")) { open(.set, .pin) }
                .focused($lockFocused)
                .accessibilityIdentifier("profiles.edit.setPIN")
            Button(String(localized: "profiles.pattern.set", defaultValue: "Set Pattern")) { patternPurpose = .set }
                .accessibilityIdentifier("profiles.edit.setPattern")
        case .pin:
            Button(String(localized: "profiles.pin.change", defaultValue: "Change PIN")) { open(.change, .pin) }
                .focused($lockFocused)
                .accessibilityIdentifier("profiles.edit.changePIN")
            Button(String(localized: "profiles.pattern.instead", defaultValue: "Use a Pattern Instead")) {
                patternPurpose = .change
            }
            .accessibilityIdentifier("profiles.edit.usePattern")
            Button(String(localized: "profiles.pin.remove", defaultValue: "Remove PIN")) { open(.remove, .pin) }
                .accessibilityIdentifier("profiles.edit.removePIN")
        case .pattern:
            Button(String(localized: "profiles.pattern.change", defaultValue: "Change Pattern")) {
                patternPurpose = .change
            }
            .focused($lockFocused)
            .accessibilityIdentifier("profiles.edit.changePIN")
            Button(String(localized: "profiles.pin.instead", defaultValue: "Use a PIN Instead")) {
                open(.change, .pin)
            }
            .accessibilityIdentifier("profiles.edit.usePIN")
            Button(String(localized: "profiles.pattern.remove", defaultValue: "Remove Pattern")) {
                open(.remove, .pin)
            }
            .accessibilityIdentifier("profiles.edit.removePIN")
        }
    }

    private func open(_ purpose: PinPadModel.Purpose, _ lock: ProfilePIN.Lock) {
        newLock = lock
        guard profileID == nil else {
            pinPurpose = purpose
            return
        }
        // Add Profile's lock is not stored yet, so there is none to ask for: every pad sets a new
        // one, and Remove forgets it, with focus back on Set PIN.
        if purpose == .remove {
            addLock.remove()
            DispatchQueue.main.async { lockFocused = true }
        } else {
            pinPurpose = .set
        }
    }

    private func setAvatar(_ new: ProfileAvatar) {
        avatar = new
        if let id = profile?.id { profiles.setAvatar(new, for: id) }
    }

    /// An existing profile takes its new name when the keyboard closes.
    private func saveName() {
        guard let profile, name != profile.name else { return }
        if let problem = profiles.rename(profile.id, to: name) {
            self.problem = Self.describe(problem)
        } else {
            problem = nil
            name = profiles.list.profile(profile.id)?.name ?? name
        }
    }

    private func add() {
        let outcome = addLock.add(
            {
                profiles.add(name: name).map { added in
                    profiles.setAvatar(avatar, for: added.id)
                    return added
                }
            }, write: { ProfilePIN.set($0, for: $1) })
        switch outcome {
        case .added(let added):
            onDone(added.id)
            dismiss()
        case .addedWithoutLock(let added):
            addedWithoutLock = added
        case .refused(.limit):
            problem = String(
                localized: "profiles.limit", defaultValue: "You can have up to \(ProfileList.maxOthers + 1) profiles.")
        case .refused(.name(let nameProblem)):
            problem = Self.describe(nameProblem)
            // Focus goes where the fix is, not left on the button (focus audit, 2026-11-16).
            nameFocused = true
        }
    }

    /// The spoken name of `ProfileAvatar.colors[index]` (`ProfileAvatar.colorNames`).
    static func colorName(_ index: Int) -> String {
        switch ProfileAvatar.colorNames[index] {
        case "blue":
            String(
                localized: "profiles.color.blue", defaultValue: "Blue",
                comment: "Edit Profile: a picture colour's name, spoken on its swatch")
        case "red":
            String(
                localized: "profiles.color.red", defaultValue: "Red",
                comment: "Edit Profile: a picture colour's name, spoken on its swatch")
        case "green":
            String(
                localized: "profiles.color.green", defaultValue: "Green",
                comment: "Edit Profile: a picture colour's name, spoken on its swatch")
        case "purple":
            String(
                localized: "profiles.color.purple", defaultValue: "Purple",
                comment: "Edit Profile: a picture colour's name, spoken on its swatch")
        case "orange":
            String(
                localized: "profiles.color.orange", defaultValue: "Orange",
                comment: "Edit Profile: a picture colour's name, spoken on its swatch")
        case "teal":
            String(
                localized: "profiles.color.teal", defaultValue: "Teal",
                comment: "Edit Profile: a picture colour's name, spoken on its swatch")
        case "pink":
            String(
                localized: "profiles.color.pink", defaultValue: "Pink",
                comment: "Edit Profile: a picture colour's name, spoken on its swatch")
        default:
            String(
                localized: "profiles.color.gray", defaultValue: "Gray",
                comment: "Edit Profile: a picture colour's name, spoken on its swatch")
        }
    }

    static func describe(_ problem: ProfileList.NameProblem) -> String {
        switch problem {
        case .empty: String(localized: "profiles.name.empty", defaultValue: "Give the profile a name.")
        case .taken: String(localized: "profiles.name.taken", defaultValue: "Another profile has this name.")
        }
    }
}

/// `PinPadModel.Purpose` and the lock a new entry makes, as a presentation item.
private struct PinPurposeItem: Identifiable, Hashable {
    let purpose: PinPadModel.Purpose
    let newLock: ProfilePIN.Lock
    var id: String { "\(purpose)-\(newLock.kind)-\(newLock.length)" }
}
