//
//  PhoneApprovalView.swift
//  Browser
//
//  "Allow a new phone?" (docs/remote.md, The typed code): a phone typed the short code shown under
//  the QR code and waits. The question names the phone and shows the number the phone shows, so
//  the user can tell it is their phone asking. Deny comes first and holds focus at the start, so a
//  stray Select refuses; Menu denies too. SwiftUI buttons rather than an alert: they answer
//  accessibility's activate, which agent access and the end-to-end checks press.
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
                        .accessibilityIdentifier("phoneApproval.deny")
                    Button("Allow") { answer(true) }
                        .accessibilityIdentifier("phoneApproval.allow")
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
