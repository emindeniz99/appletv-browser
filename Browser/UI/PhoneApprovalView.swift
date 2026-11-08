//
//  PhoneApprovalView.swift
//  Browser
//
//  "Allow a new phone?" (docs/remote.md, The typed code): a phone typed the short code shown under
//  the QR code and waits. The question names the phone and shows the number the phone shows, so
//  the user can tell it is their phone asking. Deny comes first and holds focus at the start, so a
//  stray Select refuses; Menu denies too. Only the Siri Remote answers it: its buttons' identifiers
//  start with `tvOnly.`, so no phone lists them (`RemoteScreen.listing`) and agent access refuses to
//  press them, and while it is open the app refuses the phones' commands (`PhoneRemote.perform`).
//

import SwiftUI

struct PhoneApprovalView: View {
    let name: String
    let match: String
    let answer: (Bool) -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 30) {
                Text("Allow a new phone?")
                    .font(.system(size: 48, weight: .bold))
                Text(
                    "\(name.isEmpty ? String(localized: "A phone") : name) wants to use this browser as a remote. Allow it only if the phone shows \(match)."
                )
                .font(.system(size: 30))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                Text(match)
                    .font(.system(size: 96, weight: .bold).monospacedDigit())
                    .accessibilityHidden(true)
                HStack(spacing: 40) {
                    Button("Deny") { answer(false) }
                        .accessibilityIdentifier("tvOnly.approval.deny")
                    Button("Allow") { answer(true) }
                        .accessibilityIdentifier("tvOnly.approval.allow")
                }
                .font(.system(size: 32, weight: .semibold))
            }
            .padding(60)
            .frame(maxWidth: 1100)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 40, style: .continuous))
        }
        .onExitCommand { answer(false) }
    }
}
