//
//  ProfileEditView.swift
//  Browser
//
//  Add Profile and Edit Profile (docs/design/profiles.md): the name (20 characters at most,
//  unique ignoring case), the picture, the PIN (set by typing it twice; changing or removing it
//  asks for the old one) and Delete, which names what goes. Opened from the picker's long press
//  and from Settings > Profiles.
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
    @State private var confirmDelete = false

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
                .onSubmit(saveName)
                .accessibilityIdentifier("profiles.edit.name")
            } footer: {
                FormNote {
                    if let problem { Text(verbatim: problem).foregroundStyle(Theme.color(.destructive)) }
                }
            }

            Section {
                // Rows that wrap: in the list panel's 780 pt a sideways row ran past the safe area.
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 70), spacing: 20)], spacing: 20) {
                    ForEach(ProfileAvatar.symbols.indices, id: \.self) { index in
                        Button {
                            setAvatar(ProfileAvatar(symbol: index, color: avatar.color))
                        } label: {
                            Image(systemName: ProfileAvatar.symbols[index])
                                .font(.headline)
                                .frame(width: 70, height: 70)
                        }
                        .accessibilityIdentifier("profiles.edit.symbol.\(index)")
                        .accessibilityAddTraits(avatar.symbol == index ? .isSelected : [])
                    }
                }
                .padding(.vertical, 12)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 20)], spacing: 20) {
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
                        }
                        .accessibilityIdentifier("profiles.edit.color.\(index)")
                        .accessibilityAddTraits(avatar.color == index ? .isSelected : [])
                    }
                }
                .padding(.vertical, 12)
            } header: {
                FormNote {
                    Text(String(localized: "profiles.avatar", defaultValue: "Picture"))
                }
            }

            if let profile {
                Section {
                    if profile.hasPIN {
                        Button(String(localized: "profiles.pin.change", defaultValue: "Change PIN")) {
                            pinPurpose = .change
                        }
                        .accessibilityIdentifier("profiles.edit.changePIN")
                        Button(String(localized: "profiles.pin.remove", defaultValue: "Remove PIN")) {
                            pinPurpose = .remove
                        }
                        .accessibilityIdentifier("profiles.edit.removePIN")
                    } else {
                        Button(String(localized: "profiles.pin.set", defaultValue: "Set PIN")) {
                            pinPurpose = .set
                        }
                        .accessibilityIdentifier("profiles.edit.setPIN")
                    }
                } footer: {
                    FormNote {
                        Text(
                            String(
                                localized: "profiles.pin.footer",
                                defaultValue:
                                    "A PIN keeps others out of this profile. It is a lock, not encryption. If it is forgotten, the only way back is to delete the profile."
                            ))
                    }
                }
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
            } else {
                avatar = ProfileAvatar.next(after: profiles.list.profiles.map(\.avatar))
            }
        }
        .onDisappear(perform: saveName)
        // Pushed, like Edit Profile itself: Menu on the pad cancels and comes back here.
        .navigationDestination(
            item: Binding(get: { pinPurpose.map(PinPurposeItem.init) }, set: { pinPurpose = $0?.purpose })
        ) { item in
            if let profile {
                PinPadView(purpose: item.purpose, profileID: profile.id, profileName: profile.name) { _ in
                    pinPurpose = nil
                }
            }
        }
        .alert(
            Text(String(localized: "profiles.delete.title", defaultValue: "Delete \(profile?.name ?? "")?")),
            isPresented: $confirmDelete
        ) {
            Button(String(localized: "profiles.delete.confirm", defaultValue: "Delete"), role: .destructive) {
                guard let id = profile?.id else { return }
                Task {
                    await ProfileActions.delete(id)
                    onDone(nil)
                    dismiss()
                }
            }
            .accessibilityIdentifier("profiles.delete.confirm.destructive")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(deleteMessage)
        }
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
        switch profiles.add(name: name) {
        case .success(let added):
            profiles.setAvatar(avatar, for: added.id)
            onDone(added.id)
            dismiss()
        case .failure(.limit):
            problem = String(
                localized: "profiles.limit", defaultValue: "You can have up to \(ProfileList.maxOthers + 1) profiles.")
        case .failure(.name(let nameProblem)):
            problem = Self.describe(nameProblem)
        }
    }

    static func describe(_ problem: ProfileList.NameProblem) -> String {
        switch problem {
        case .empty: String(localized: "profiles.name.empty", defaultValue: "Give the profile a name.")
        case .taken: String(localized: "profiles.name.taken", defaultValue: "Another profile has this name.")
        }
    }
}

/// `PinPadModel.Purpose` as a presentation item.
private struct PinPurposeItem: Identifiable, Hashable {
    let purpose: PinPadModel.Purpose
    var id: String { "\(purpose)" }
}
