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
//  A page the server answered with an error status and nothing to show gives the status and its
//  name (`HTTPErrorPage`).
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

    /// A block list's page or a page outside the profile's Allowed Websites: Reload would only be
    /// refused again, so Go Back takes its place.
    private var isBlocked: Bool { failure.reason == .blocked || failure.reason == .notAllowed }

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
                if let status = failure.statusLine {
                    Text(status)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("error.status")
                }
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
        // Why such a site is blocked comes first, in plain words; the lists' names follow.
        if isUnsafeSite {
            parts.append(
                String(
                    localized:
                        "This website is on a list of sites that spread malware, steal passwords or cheat people."))
        }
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

extension PageFailure {
    /// The status an error answer came with, and its name where it is one a person meets:
    /// "Error 503: Service Unavailable". The number is the protocol's, so it is written as it is
    /// (no digit grouping); the name is ours, in the app's language. The system's
    /// `HTTPURLResponse.localizedString(forStatusCode:)` gives lowercase English in every language
    /// (Foundation, 2026-12-05) and a class name for many ("client error" for 429).
    var statusLine: String? {
        guard reason == .httpError, let status else { return nil }
        let code = String(status)
        guard let name = Self.statusName(status) else {
            return String(
                localized: "Error \(code)", comment: "The error screen: an HTTP status the app has no name for")
        }
        return String(localized: "Error \(code): \(name)", comment: "The error screen: an HTTP status and its name")
    }

    /// The standard names (RFC 9110, RFC 6585, RFC 7725) of the statuses a person is likely to
    /// meet; any other shows its number alone.
    static func statusName(_ status: Int) -> String? {
        switch status {
        case 400: String(localized: "Bad Request", comment: "HTTP status 400 on the error screen")
        case 401: String(localized: "Unauthorized", comment: "HTTP status 401 on the error screen")
        case 403: String(localized: "Forbidden", comment: "HTTP status 403 on the error screen")
        case 404: String(localized: "Not Found", comment: "HTTP status 404 on the error screen")
        case 405: String(localized: "Method Not Allowed", comment: "HTTP status 405 on the error screen")
        case 408: String(localized: "Request Timeout", comment: "HTTP status 408 on the error screen")
        case 410:
            String(localized: "Gone", comment: "HTTP status 410 on the error screen: the page was removed for good")
        case 429: String(localized: "Too Many Requests", comment: "HTTP status 429 on the error screen")
        case 451:
            String(
                localized: "Unavailable For Legal Reasons", comment: "HTTP status 451 on the error screen")
        case 500: String(localized: "Internal Server Error", comment: "HTTP status 500 on the error screen")
        case 501: String(localized: "Not Implemented", comment: "HTTP status 501 on the error screen")
        case 502: String(localized: "Bad Gateway", comment: "HTTP status 502 on the error screen")
        case 503: String(localized: "Service Unavailable", comment: "HTTP status 503 on the error screen")
        case 504: String(localized: "Gateway Timeout", comment: "HTTP status 504 on the error screen")
        case 511:
            String(
                localized: "Network Authentication Required",
                comment: "HTTP status 511 on the error screen: the network wants a sign-in first")
        default: nil
        }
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
        case .httpError: "The Server Answered with an Error"
        case .notAllowed: "This Website Isn't Allowed"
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
        case .httpError: "The website sent this error and no page to show. Reload to try again, or check the address."
        case .notAllowed:
            "This profile opens only the websites on its list. Search is off unless its engine is on the list."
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
        case .blocked, .notAllowed: "hand.raised"
        case .httpError: "server.rack"
        case .badAddress, .stopped, .other: "exclamationmark.triangle"
        }
    }
}
