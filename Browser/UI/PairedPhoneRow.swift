//
//  PairedPhoneRow.swift
//  Browser
//
//  One paired phone in Settings > Phone Remote (docs/remote.md): the name the phone sent, whether
//  it is connected now or when it was last seen, the transport it used last, and when it was
//  paired. Pressing the row asks before removing that phone alone.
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
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if isConnected {
                Text("Connected")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
            }
        }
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
