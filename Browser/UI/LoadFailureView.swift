//
//  LoadFailureView.swift
//  Browser
//
//  The native screen that replaces the blank page when a page cannot load or has stopped working
//  (DESIGN.md, Dialogs, toasts, errors): a symbol, the reason in Title 3, the address in secondary,
//  and Reload and Edit Address. It covers the page the way the start page does
//  (`BrowserViewController.syncContent`), on the same solid backdrop, and Back goes back one page.
//

import BrowserCore
import SwiftUI

struct LoadFailureView: View {
    let failure: PageFailure
    let isPrivate: Bool
    let onReload: () -> Void
    let onEditAddress: () -> Void

    /// Reload is where focus lands: it is what most people want, and it does nothing harmful.
    @FocusState private var reloadFocused: Bool

    var body: some View {
        ZStack {
            (isPrivate ? Theme.color(.surfacePrivate) : Theme.backdrop).ignoresSafeArea()
            VStack(spacing: 28) {
                Image(systemName: failure.reason.symbol)
                    .font(.title)
                    .foregroundStyle(Theme.color(.secondary))
                    .accessibilityHidden(true)
                Text(failure.reason.title)
                    .font(.title3)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                if let address = failure.address {
                    Text(address.absoluteString)
                        .font(.body)
                        .foregroundStyle(Theme.color(.secondary))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                HStack(spacing: 40) {
                    Button(action: onReload) {
                        Label("Reload", systemImage: "arrow.clockwise")
                    }
                    .focused($reloadFocused)
                    .accessibilityIdentifier("error.reload")
                    Button(action: onEditAddress) {
                        Label("Edit Address", systemImage: "pencil")
                    }
                    .accessibilityIdentifier("error.editAddress")
                }
                .padding(.top, 24)
            }
            .frame(maxWidth: CGFloat(SpacingToken.listColumn.value))
            .padding(.horizontal, StartPageGrid.safeSide)
        }
        .defaultFocus($reloadFocused, true)
    }
}

extension PageFailure.Reason {
    /// The title: the reason in a person's words. The system's own text goes to the log, not here.
    var title: LocalizedStringKey {
        switch self {
        case .offline: "You Are Not Connected to the Internet"
        case .serverNotFound: "Can't Find the Server"
        case .cannotConnect: "Can't Connect to the Server"
        case .timedOut: "The Connection Timed Out"
        case .connectionLost: "The Connection Was Lost"
        case .secureConnection: "Can't Open the Page Securely"
        case .badAddress: "The Address Isn't Valid"
        case .stopped: "This Page Stopped Working"
        case .other: "Can't Open the Page"
        }
    }

    var symbol: String {
        switch self {
        case .offline: "wifi.slash"
        case .serverNotFound: "magnifyingglass"
        case .cannotConnect: "network.slash"
        case .timedOut: "clock"
        case .connectionLost: "wifi.exclamationmark"
        case .secureConnection: "lock.slash"
        case .badAddress, .stopped, .other: "exclamationmark.triangle"
        }
    }
}
