//
//  SharePromptView.swift
//  Browser
//
//  "Open a link from <phone>?" (docs/design/open-on-tv.md): a paired phone shared a link with Open
//  on TV while Settings > Phone Remote > Ask Before Opening Shared Links is on. The site comes from
//  the TV's own reading of the address, in large type, so a long name cannot hide it; the whole
//  address is on one line under it, cut in the middle. Accept Once holds focus at the start (owner,
//  2026-11-08); Menu rejects. Only the Siri Remote answers it: its buttons' identifiers start with
//  `tvOnly.`, so no phone lists them (`RemoteScreen.listing`) and agent access refuses to press
//  them, and while it is open the app refuses the phones' other commands (`PhoneRemote.perform`).
//

import BrowserRemote
import SwiftUI

struct SharePromptView: View {
    let phone: String
    let link: SharedLink
    let answer: (ShareAnswer) -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 30) {
                Text("Open a link from \(phone)?")
                    .font(.system(size: 48, weight: .bold))
                    .multilineTextAlignment(.center)
                Text(link.host)
                    .font(.system(size: 64, weight: .bold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.5)
                Text(link.url.absoluteString)
                    .font(.system(size: 26))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 30) {
                    Button("Accept Once") { answer(.once) }
                        .accessibilityIdentifier("tvOnly.share.once")
                    Button("Accept for a Day") { answer(.day) }
                        .accessibilityIdentifier("tvOnly.share.day")
                    Button("Reject") { answer(.reject) }
                        .accessibilityIdentifier("tvOnly.share.reject")
                    Button("Reject and Remove Phone", role: .destructive) { answer(.remove) }
                        .accessibilityIdentifier("tvOnly.share.remove.destructive")
                }
                .font(.system(size: 30, weight: .semibold))
            }
            .padding(60)
            .frame(maxWidth: 1500)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 40, style: .continuous))
        }
        .onExitCommand { answer(.reject) }
    }
}
