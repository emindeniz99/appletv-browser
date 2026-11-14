//
//  PairedPhoneRow.swift
//  Browser
//
//  One paired phone in Settings > Phone Remote (docs/remote.md): its name, its system and browser,
//  whether it is the Home Screen copy, the home-network address it was last seen at, whether it is
//  connected now or when it was last seen, the transport it used last, when it was paired, and
//  until when its shared links open without asking (Accept for a Day). Pressing the row offers
//  Rename and Remove, and Ask Again during such a day.
//

import BrowserCore
import SwiftUI

struct PairedPhoneRow: View {
    let phone: PairedPhone
    let isConnected: Bool

    var body: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text(phone.displayName)
                if !device.isEmpty {
                    Text(device)
                        .font(.caption)
                        .foregroundStyle(Theme.color(.secondary))
                }
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Theme.color(.secondary))
                if let until = phone.sharesWithoutAsking(at: Date()) {
                    Text(
                        "Opens shared links without asking until \(until.formatted(date: .omitted, time: .shortened))"
                    )
                    .font(.caption)
                    .foregroundStyle(Theme.color(.secondary))
                }
            }
            Spacer()
            if isConnected {
                Text("Connected")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.color(.positive))
            }
        }
    }

    /// What the phone is: "iOS 27.2 · Safari · Home Screen · 192.168.1.23", the parts it is known by.
    private var device: String {
        [
            phone.os, phone.browser,
            phone.homeScreen == true
                ? String(localized: "Home Screen", comment: "A paired phone's page added to its Home Screen") : nil,
            phone.address,
        ].compactMap { $0 }.joined(separator: " · ")
    }

    private var detail: String {
        let transport =
            switch phone.transport {
            case .secure: String(localized: "Protected connection", comment: "How a paired phone connected last")
            case .home: String(localized: "Home network", comment: "How a paired phone connected last")
            }
        let paired = String(
            localized: "Paired \(phone.pairedDate.formatted(date: .abbreviated, time: .omitted))",
            comment: "When a phone was paired with the phone remote")
        guard !isConnected else { return "\(transport) · \(paired)" }
        let seen = String(
            localized: "Last seen \(phone.seenDate.formatted(.relative(presentation: .named)))",
            comment: "When a paired phone was last connected")
        return "\(seen) · \(transport) · \(paired)"
    }
}

extension PairedPhone {
    /// The phone's own name, or "Phone" when it sent none.
    var displayName: String {
        name.isEmpty ? String(localized: "Phone", comment: "A paired phone that sent no name") : name
    }
}

/// Rename for a paired phone (Settings > Phone Remote > a phone > Rename): a name for the list, at
/// most 40 characters. The field starts empty with the current name as its prompt, so Save without
/// typing keeps the name.
struct RenamePhoneView: View {
    let phone: PairedPhone
    let done: () -> Void
    @State private var name = ""

    var body: some View {
        VStack(spacing: 30) {
            Text("Rename Phone")
                .font(.title2.bold())
            FormTextField("Name", text: $name, prompt: Text(phone.displayName))
                .accessibilityIdentifier("settings.pairedPhone.name")
                .frame(maxWidth: 900)
            Text("A name for the list, at most 40 characters.")
                .font(.caption)
                .foregroundStyle(Theme.color(.secondary))
            HStack(spacing: 40) {
                Button("Cancel", action: done)
                Button("Save") {
                    PhoneRemote.shared.renamePhone(phone.id, to: name)
                    done()
                }
                .accessibilityIdentifier("settings.pairedPhone.save")
            }
        }
        .padding(80)
    }
}
