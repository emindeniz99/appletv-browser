//
//  PageQRCodeView.swift
//  Browser
//
//  QR Code in the menu: the current page's address as a QR code, so a phone's camera can
//  open the page. Private tabs may show it too; it shows only the address already on screen.
//  Settings > About > Send Feedback shows its GitHub address on the same sheet, with its own
//  title and line, and Send to Phone when a phone is paired (`FeedbackPage`).
//

import BrowserCore
import SwiftUI

struct PageQRCodeView: View {
    var title: LocalizedStringKey = "Open on Your Phone"
    /// What the code says (`PageQRCode.payload`), shown as text under it.
    let address: String
    /// One pixel per module (`PageQRCode.image`).
    let code: CGImage
    let isPrivate: Bool
    /// The line under the address: what to do with the code.
    var instruction: LocalizedStringKey = "Scan the code with your phone's camera to open this page."
    /// Send to Phone, before Done: sends the address to the paired phones and answers what to
    /// show under it. Nil: no such button.
    var sendToPhone: (() async -> String)?
    let dismiss: () -> Void

    @State private var sent: String?

    /// Points per module: the largest whole number that keeps the code within 560 points, so
    /// nearest-neighbour scaling draws every module as an equal, sharp square. A short address's
    /// code (25 to 41 modules with the generator's margin) gets 13 to 22 points a module, which a
    /// phone across the room reads; the code, the address, the line and Done fit under the title.
    private var moduleSize: CGFloat { max(1, (560 / CGFloat(code.width)).rounded(.down)) }

    var body: some View {
        PanelContainer(title: title, dismiss: dismiss) {
            if isPrivate { PrivatePill() }
        } content: {
            // One column in the middle, as the system's own sign-in codes: the code, the address it
            // holds under it, what to do with it, and Done.
            VStack(spacing: SpacingToken.md.value) {
                Image(decorative: code, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: moduleSize * CGFloat(code.width), height: moduleSize * CGFloat(code.height))
                    // A white margin of two more modules, which with the generator's own makes the
                    // four-module quiet zone a camera needs over a dark panel.
                    .padding(moduleSize * 2)
                    .background(.white, in: RadiusToken.lg.shape)
                    .accessibilityLabel(Text("QR code of \(address)"))
                Text(address)
                    .font(.body)
                    .foregroundStyle(Theme.color(.secondary))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 1200)
                Text(instruction)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                if let sent {
                    Text(sent).font(.callout).foregroundStyle(Theme.color(.positive))
                }
                HStack(spacing: SpacingToken.md.value) {
                    if let sendToPhone {
                        Button("Send to Phone") {
                            Task { sent = await sendToPhone() }
                        }
                        .accessibilityIdentifier("qrCode.sendToPhone")
                    }
                    Button("Done", action: dismiss)
                        .accessibilityIdentifier("qrCode.done")
                }
                .font(.callout)
                .padding(.top, SpacingToken.sm.value)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}
