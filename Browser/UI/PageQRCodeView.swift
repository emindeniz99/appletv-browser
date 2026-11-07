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

    /// The side of the code, in points: the largest whole number of points per module that fits
    /// 600, so nearest-neighbour scaling draws every module as an equal, sharp square.
    private var moduleSize: CGFloat { max(1, (600 / CGFloat(code.width)).rounded(.down)) }

    var body: some View {
        PanelContainer(title: "Open on Your Phone", dismiss: dismiss) {
            if isPrivate { PrivatePill() }
        } content: {
            VStack(spacing: 36) {
                Image(decorative: code, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: moduleSize * CGFloat(code.width), height: moduleSize * CGFloat(code.height))
                    // A white margin of three more modules, so the code has the quiet zone a
                    // camera needs over a dark panel.
                    .padding(moduleSize * 3)
                    .background(.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .accessibilityLabel(Text("QR code of \(address)"))
                Text("Point your phone's camera at the code.")
                    .font(.system(size: 30, weight: .semibold))
                Text(address)
                    .font(.system(size: 26))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 1400)
                Button("Done", action: dismiss)
                    .font(.system(size: 30, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
        }
    }
}
