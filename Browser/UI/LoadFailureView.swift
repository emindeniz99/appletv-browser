//
//  LoadFailureView.swift
//  Browser
//
//  The native screen that replaces the blank page when a page cannot load or has stopped working
//  (DESIGN.md, Dialogs, toasts, errors): a symbol, the reason in Title 3, a sentence about it, the
//  address in secondary, and Reload and Edit Address. It covers the page the way the start page does
//  (`BrowserViewController.syncContent`), on the same solid backdrop, and Back goes back one page.
//  A page a block list stopped says so and names the list (`PageBlocker`, C25): Go Back, Allow
//  This Website and Edit Address take Reload's place, since a reload would only be blocked again.
//

import BrowserCore
import SwiftUI

struct LoadFailureView: View {
    let failure: PageFailure
    let isPrivate: Bool
    let onReload: () -> Void
    let onEditAddress: () -> Void
    /// The blocked page's Go Back: what the remote's Back does here.
    let onGoBack: () -> Void
    /// The blocked page's Allow This Website.
    let onAllow: () -> Void
    /// Up from the buttons, with nothing above them: the toolbar, as Up at a page's top raises it.
    let onUp: () -> Void

    private enum Field { case reload, goBack }

    /// Reload is where focus lands: it is what most people want, and it does nothing harmful. On
    /// a blocked page it is Go Back, the choice that keeps the block, as a warning's safe button
    /// is; Allow This Website is one press away.
    @FocusState private var focus: Field?

    private var isBlocked: Bool { failure.reason == .blocked }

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
                if let blocker = failure.blocker {
                    Text(blocker.sentence)
                        .font(.body)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("error.blockedBy")
                } else if let explanation = failure.reason.explanation {
                    Text(explanation)
                        .font(.body)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("error.reason")
                }
                if let address = failure.address {
                    Text(address.absoluteString)
                        .font(.body)
                        .foregroundStyle(Theme.color(.secondary))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                HStack(spacing: 40) {
                    if isBlocked {
                        Button(action: onGoBack) {
                            Label("Go Back", systemImage: "chevron.backward")
                        }
                        .focused($focus, equals: .goBack)
                        .accessibilityIdentifier("error.goBack")
                        if failure.siteToAllow != nil {
                            Button(action: onAllow) {
                                Label("Allow This Website", systemImage: "checkmark.shield")
                            }
                            .accessibilityIdentifier("error.allowSite")
                        }
                    } else {
                        Button(action: onReload) {
                            Label("Reload", systemImage: "arrow.clockwise")
                        }
                        .focused($focus, equals: .reload)
                        .accessibilityIdentifier("error.reload")
                    }
                    Button(action: onEditAddress) {
                        Label("Edit Address", systemImage: "pencil")
                    }
                    .accessibilityIdentifier("error.editAddress")
                }
                .padding(.top, 24)
                // Nothing above the buttons takes focus, so Up did nothing (focus audit,
                // 2026-11-16); it raises the toolbar, as at a page's top or the PDF's first page.
                .onMoveCommand { direction in
                    if direction == .up { onUp() }
                }
            }
            .frame(maxWidth: CGFloat(SpacingToken.listColumn.value))
            .padding(.horizontal, StartPageGrid.safeSide)
        }
        .defaultFocus($focus, isBlocked ? .goBack : .reload)
    }
}

extension PageBlocker {
    /// What stopped the page, in a sentence for each list or extension that did. WebKit names the
    /// compiled group, so a group of several lists names them all.
    var sentence: String {
        guard !isUnknown else { return String(localized: "Blocked by a block list or My Filters.") }
        var parts: [String] = []
        for group in groups {
            if group.isMyFilters {
                parts.append(
                    myFiltersRule.map { String(localized: "Blocked by your rule “\($0)” in My Filters.") }
                        ?? String(localized: "Blocked by a rule in My Filters."))
            } else if group.lists.count == 1, let title = group.lists.first {
                parts.append(String(localized: "Blocked by the list \(title)."))
            } else {
                let name = BlocklistGroup(name: group.name, listIDs: [], estimatedRules: 0).localizedName
                parts.append(
                    group.lists.isEmpty
                        ? String(localized: "Blocked by the \(name) lists.")
                        : String(
                            localized:
                                "Blocked by one of the \(name) lists: \(group.lists.formatted(.list(type: .or))).")
                )
            }
        }
        for name in extensions {
            parts.append(String(localized: "Blocked by the extension \(name). Its own settings decide what it blocks."))
        }
        return parts.joined(separator: " ")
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
        case .blocked: "This Website Was Blocked"
        case .other: "Can't Open the Page"
        }
    }

    /// One sentence under the title: what happened, or what to try (DESIGN.md, Dialogs, toasts,
    /// errors). A blocked page names what blocked it instead (`PageBlocker.sentence`).
    var explanation: LocalizedStringKey? {
        switch self {
        case .offline: "Check the network in the Apple TV's Settings, then reload."
        case .serverNotFound: "No server has this name. Check the address for typing mistakes."
        case .cannotConnect: "The server did not answer. It may be down, or the address may be wrong."
        case .timedOut: "The server took too long to answer. Reload to try again."
        case .connectionLost: "The connection dropped while the page was loading. Reload to try again."
        case .secureConnection: "The server and the browser could not agree on a secure connection."
        case .badAddress: "Check the address for typing mistakes."
        case .stopped: "It stopped several times in a row. Reload to try once more."
        case .blocked: nil
        case .other: "Something went wrong while the page loaded. Reload to try again."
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
        case .blocked: "hand.raised"
        case .badAddress, .stopped, .other: "exclamationmark.triangle"
        }
    }
}
