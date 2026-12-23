//
//  PhoneRemoteView.swift
//  Browser
//
//  The pairing screen (Settings > Phone Remote > Pair a Phone; Send to Phone with no phone
//  connected): turns the remote on or off and, while it runs, shows the QR code that pairs a phone, and This Network, which picks the page the code opens (docs/remote.md).
//  The code holds the pairing secret, so only the address without it is written out under the
//  code. The code is one-time: when a phone pairs with it, the TV makes a new one and this screen
//  shows it at once (`PhoneRemote.pairingURL` changes). Under it is a code of seven characters to
//  type (`ShortCode`), with a secret and a slower schedule of its own (C59), and where to type it;
//  a phone that types it waits for Allow on the TV.
//

import BrowserCore
import SwiftUI

struct PhoneRemoteView: View {
    let remote: PhoneRemote
    let dismiss: () -> Void
    @State private var confirmingForget = false
    /// Which of the screen's buttons has focus: Down into their row lands on Done
    /// (`defaultFocus`), never first on Forget All Phones.
    @FocusState private var focusedButton: ButtonID?

    private enum ButtonID: Hashable { case done, turnOff, forgetAll }

    var body: some View {
        // Titled with the Settings row that opens it (Settings > Phone Remote > Pair a Phone).
        PanelContainer(title: "Pair a Phone", dismiss: dismiss) {
            HStack(alignment: .center, spacing: 70) {
                code
                VStack(alignment: .leading, spacing: 28) {
                    if remote.isOn {
                        Text("Point your phone's camera at the code to use it as a trackpad and keyboard.")
                            .font(.headline)
                        if let address = remote.address {
                            Text(address)
                                .font(.body)
                                .foregroundStyle(Theme.color(.secondary))
                        } else if remote.failed {
                            Text("The remote could not start. Try again later.")
                                .font(.body)
                                .foregroundStyle(Theme.color(.warning))
                        } else if remote.network == .shared, remote.secureFailed {
                            Text("The protected connection could not start. Try again later.")
                                .font(.body)
                                .foregroundStyle(Theme.color(.warning))
                        }
                        networkChoice
                        Text(
                            "Anyone who scans this code can control the browser and read the buttons and lists on its screens while the app is open. Private tabs are never shown on the phone."
                        )
                        .font(.caption)
                        .foregroundStyle(Theme.color(.secondary))
                        if remote.phones > 0 {
                            Label("\(remote.phones) connected", systemImage: "iphone")
                                .font(.caption)
                                .foregroundStyle(Theme.color(.positive))
                        }
                        HStack(spacing: 30) {
                            Button("Done", action: dismiss)
                                .focused($focusedButton, equals: .done)
                                .accessibilityIdentifier("phoneRemote.done")
                            // Turn Off deletes nothing, so it is not marked destructive (owner,
                            // 2026-11-08); Forget All's `.destructive` makes the phone show it red.
                            Button("Turn Off") { remote.setOn(false) }
                                .focused($focusedButton, equals: .turnOff)
                                .accessibilityIdentifier("phoneRemote.turnOff")
                            // Destructive, so it asks first, as Settings > Phone Remote does. Last,
                            // as Apple's sheets order a destructive button. Only while a phone is
                            // paired; it appears as one pairs here.
                            if !remote.pairedPhones.isEmpty {
                                Button("Forget All Phones", role: .destructive) { confirmingForget = true }
                                    .focused($focusedButton, equals: .forgetAll)
                                    .accessibilityIdentifier("phoneRemote.forgetAll.destructive")
                            }
                        }
                        .font(.body)
                        // Down from This Network's wide choices came in nearest their middle, on
                        // Forget All Phones (focus audit, 2026-11-16). The row is one section, and a
                        // move into it lands on Done, under the choices' leading edge.
                        .focusSection()
                        .defaultFocus($focusedButton, .done, priority: .userInitiated)
                    } else {
                        Text("Use your phone as a trackpad and keyboard for this browser.")
                            .font(.headline)
                        Text(
                            "The Apple TV serves a page to phones on your network while the app is open. Nothing is installed on the phone."
                        )
                        .font(.caption)
                        .foregroundStyle(Theme.color(.secondary))
                        HStack(spacing: 30) {
                            Button("Turn On") { remote.setOn(true) }
                            Button("Done", action: dismiss)
                        }
                        .font(.callout)
                    }
                }
                .frame(maxWidth: 900, alignment: .leading)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 20)
            Spacer()
        }
        // The code is one-time, changes every minute on screen (the old one pairs for 15 s more),
        // and stays valid two minutes after the screen closes (`CodeSchedule`); the typed code
        // changes every three minutes, with two minutes of grace.
        .onAppear { remote.codeShown() }
        .onDisappear { remote.codeHidden() }
        .alert("Forget All Phones?", isPresented: $confirmingForget) {
            Button("Forget", role: .destructive) { remote.forgetAllPhones() }
                .accessibilityIdentifier("phoneRemote.forgetAllConfirm.destructive")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every paired phone stops working until it scans the code on the TV again.")
        }
    }

    /// This Network: two choices, each with its one line about it. The line is the button's hint,
    /// not part of its label, so VoiceOver reads the name, then the line, and the phone's screen
    /// list shows them apart (it read "Home (private network), Fast and needs no i…").
    private var networkChoice: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("This network:")
                .font(.caption)
            ForEach(PhoneRemoteNetwork.allCases, id: \.self) { choice in
                let selected = remote.network == choice
                Button {
                    remote.setNetwork(choice)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(choice.localizedName)
                                .font(.caption)
                            Text(choice.about)
                                .font(.caption2)
                                .foregroundStyle(Theme.color(.secondary))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        // A button centres the lines of its label.
                        .multilineTextAlignment(.leading)
                    }
                    // Both choices as wide as the column, whatever their text.
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .disabled(choice == .shared && !PhoneRemote.offersSharedNetwork)
                .accessibilityLabel(Text(choice.localizedName))
                .accessibilityHint(Text(choice.about))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("phoneRemote.network.\(choice.rawValue)")
            }
            if !PhoneRemote.offersSharedNetwork {
                Text(PhoneRemoteNetwork.noPublicPage)
                    .font(.caption2)
                    .foregroundStyle(Theme.color(.secondary))
            }
        }
    }

    /// `address` for a line that wraps: a break after the hyphen of "Living-Room.local" reads as if the
    /// hyphen were the line's, so it is drawn as the hyphen that does not break, and a word joiner
    /// keeps "http://" with its host (German broke there).
    private static func unbroken(_ address: String) -> String {
        address.replacingOccurrences(of: "-", with: "\u{2011}")
            .replacingOccurrences(of: "://", with: "://\u{2060}")
    }

    @ViewBuilder private var code: some View {
        if let url = remote.pairingURL, let image = PageQRCode.image(for: url) {
            let module = max(1, (440 / CGFloat(image.width)).rounded(.down))
            VStack(spacing: 18) {
                Image(decorative: image, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: module * CGFloat(image.width), height: module * CGFloat(image.height))
                    // Three more modules of white, which with the generator's own make the quiet zone.
                    .padding(module * 3)
                    .background(.white, in: RadiusToken.lg.shape)
                    .accessibilityLabel(Text("Pairing code for the phone remote"))
                // For a phone that cannot scan: typed into the page, and allowed here.
                if let shortCode = remote.shortCode {
                    Text("Or type \(shortCode)")
                        .font(.callout.monospaced())
                        .accessibilityIdentifier("phoneRemote.shortCode")
                }
                // Where: nothing on the screen said so, and the new-user walkthrough had to guess
                // (docs/roadmap/candidates/c59-typed-pairing-code-for-new-users.md).
                if let typingAddress = remote.typingAddress {
                    Text("No camera? Open \(Self.unbroken(typingAddress)) in your phone's browser and type the code.")
                        .font(.caption)
                        .foregroundStyle(Theme.color(.secondary))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 500)
                        .accessibilityLabel(
                            Text("No camera? Open \(typingAddress) in your phone's browser and type the code.")
                        )
                        .accessibilityIdentifier("phoneRemote.typeWhere")
                }
            }
        } else {
            RadiusToken.lg.shape
                .fill(Theme.color(.surfaceRaised))
                .surfaceEdge(RadiusToken.lg.shape)
                .frame(width: 500, height: 500)
                .overlay {
                    Image(systemName: "iphone.gen3.radiowaves.left.and.right")
                        .font(.title).imageScale(.large)
                        .foregroundStyle(Theme.color(.secondary))
                }
                .accessibilityHidden(true)
        }
    }
}

extension PhoneRemoteNetwork {
    /// The choice's "about this setting" line, here and in Settings.
    var about: LocalizedStringKey {
        switch self {
        case .home: "Fast and needs no internet. Safe as long as you trust everyone on this network."
        case .shared: "Safe on any network: the phone checks that it is talking to this Apple TV."
        }
    }

    /// Why Shared is dimmed in a build without a public loader.
    static let noPublicPage: LocalizedStringKey =
        "This version of \(AppInfo.displayName) offers only Home (private network)."
}
