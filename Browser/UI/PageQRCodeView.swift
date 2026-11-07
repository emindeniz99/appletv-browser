//
//  PageQRCodeView.swift
//  Browser
//
//  Show QR Code in the menu: the current page's address as a QR code, so a phone's camera can
//  open the page. Private tabs may show it too; it shows only the address already on screen.
//

import BrowserCore
import SwiftUI

struct PageQRCodeView: View {
    /// What the code says (`PageQRCode.payload`), shown as text under it.
    let address: String
    /// One pixel per module (`PageQRCode.image`).
    let code: CGImage
    let isPrivate: Bool
    let dismiss: () -> Void

    /// Points per module: the largest whole number that keeps the code within 440 points, so
    /// nearest-neighbour scaling draws every module as an equal, sharp square, and the code and
    /// its margin stay well inside the screen's height.
    private var moduleSize: CGFloat { max(1, (440 / CGFloat(code.width)).rounded(.down)) }

    var body: some View {
        PanelContainer(title: "Open on Your Phone", dismiss: dismiss) {
            if isPrivate { PrivatePill() }
        } content: {
            HStack(alignment: .center, spacing: 70) {
                Image(decorative: code, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: moduleSize * CGFloat(code.width), height: moduleSize * CGFloat(code.height))
                    // A white margin of three more modules, which with the generator's own makes
                    // the four-module quiet zone a camera needs over a dark panel.
                    .padding(moduleSize * 3)
                    .background(.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .accessibilityLabel(Text("QR code of \(address)"))
                VStack(alignment: .leading, spacing: 30) {
                    Text("Point your phone's camera at the code.")
                        .font(.system(size: 34, weight: .semibold))
                    Text(address)
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                        .truncationMode(.middle)
                    Button("Done", action: dismiss)
                        .font(.system(size: 30, weight: .semibold))
                }
                .frame(maxWidth: 900, alignment: .leading)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 20)
            // Keeps the title at the top of the panel, as in the other panels.
            Spacer()
        }
    }
}
