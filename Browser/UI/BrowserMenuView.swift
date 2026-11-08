//
//  BrowserMenuView.swift
//  Browser
//
//  The Play/Pause menu (owner's layout, 2026-11-07). Everything shows at once: no row scrolls
//  sideways, no row has more than eight stops, every button has a text label, toggles show
//  their state, and buttons keep their places whatever the page, so muscle memory holds. What
//  depends on the page sits in a fixed context slot at the top right; a button that does not
//  apply is dimmed, never removed.
//

import BrowserCore
import SwiftUI

enum BrowserAction: Equatable {
    case back, forward, reload, stop, home, search, newTab, closeTab, reopenTab, tabs
    case find, toggleDarkPages, scrollToTop, scrollToBottom, showQRCode
    /// Hides the layers left over the page and unlocks its scrolling, once (`ClearOverlays`).
    case clearOverlays
    case toggleBookmark, bookmarks, history, settings
    case reader, playVideo, sendEnter, zoomIn, zoomOut, zoomReset
    case toggleMode, toggleMobile, newPrivateTab, controls
    case nextTab, previousTab
    case toggleSiteBlocking
    /// "This Site": the per-site switches (`SiteSettingsView`).
    case siteSettings
    case selectTab(UUID)
    /// The phone remote (the roadmap's Phone remote step). A hook for now: it says the feature is coming.
    case phoneRemote
}

/// A tab as the menu's TABS row shows it.
struct MenuTab: Identifiable {
    let id: UUID
    let title: String
    let url: URL?
    let snapshot: UIImage?
    let isPrivate: Bool
    let isCurrent: Bool
}

struct MenuState {
    var title: String
    var url: URL?
    var canGoBack: Bool
    var canGoForward: Bool
    var isLoading: Bool
    var isBookmarked: Bool
    var isReaderActive: Bool
    var isStartPage: Bool
    var blockedCount: Int
    /// Blocking on this page's site: on, off ("Blocking on This Site"), or nil where the switch
    /// does not apply (start page, blocking off or unsupported). In a private tab it is the
    /// private tabs' own choice.
    var siteBlocking: Bool?
    var zoom: Double
    var mode: InputMode
    var userAgent: UserAgentMode
    var tabCount: Int
    var isPrivate: Bool
    var isDarkPages: Bool
    /// The site's colour for the header (`SiteColor.tint`); nil keeps the default look, and is
    /// what a private tab and the start page give.
    var siteColor: SiteColor?
    /// The tabs for the thumbnails (`RecentTabs`), the current one first.
    var recentTabs: [MenuTab]
}

struct BrowserMenuView: View {
    let state: MenuState
    /// Asks the page what the context slot offers; the slot fills in when it answers.
    let loadContext: () async -> MenuContext?
    let onAction: (BrowserAction) -> Void
    let onDismiss: () -> Void

    @FocusState private var focusedSearch: Bool
    @State private var context: MenuContext?

    var body: some View {
        ZStack(alignment: .top) {
            MenuBackdrop()

            VStack(alignment: .leading, spacing: 28) {
                header
                addressBar
                row("Tabs", detail: "\(state.tabCount) open") { tabsRow }
                row("Go") { goRow }
                row("Page") { pageRow }
                row("Library") { libraryRow }
            }
            .padding(.horizontal, 80)
            .padding(.top, 44)
        }
        .onExitCommand(perform: onDismiss)
        .onPlayPauseCommand(perform: onDismiss)
        .onAppear { focusedSearch = true }
        .task { context = await loadContext() }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 24) {
            if state.isPrivate { PrivatePill() }
            HStack(alignment: .center, spacing: 24) {
                Image(systemName: state.url?.scheme == "https" ? "lock.fill" : "globe")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(headerSecondary)
                    .accessibilityLabel(state.url?.scheme == "https" ? "Secure" : "Not Secure")
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.isStartPage ? String(localized: "Start Page") : state.title)
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(headerPrimary)
                        .lineLimit(1)
                    if let host = state.url.map(URLResolver.displayHost) {
                        Text(host)
                            .font(.system(size: 22))
                            .foregroundStyle(headerSecondary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, siteTint == nil ? 0 : 22)
            .frame(maxHeight: .infinity)
            .background {
                // The site's colour behind its title and address, with text chosen to read on it
                // (`SiteColor.foreground`). A private tab keeps its purple, so it never gets one.
                if let siteTint {
                    RoundedRectangle(cornerRadius: 22, style: .continuous).fill(siteTint.color)
                }
            }
            Spacer(minLength: 20)
            blockingButton
            siteButton
            contextSlot
        }
        .frame(height: 76)
        // Up from the address bar lands here, wherever the buttons are.
        .focusSection()
    }

    /// The colour the header's title area wears, nil for the default look.
    private var siteTint: SiteColor? { state.isPrivate || state.isStartPage ? nil : state.siteColor }

    private var headerPrimary: Color {
        switch siteTint?.foreground {
        case .light?: .white
        case .dark?: .black
        case nil: .primary
        }
    }

    /// The address and the lock: the foreground at reduced opacity, which keeps at least 3:1 on
    /// the site's colour where full strength has 4.5:1.
    private var headerSecondary: Color {
        switch siteTint?.foreground {
        case .light?: .white.opacity(0.82)
        case .dark?: .black.opacity(0.72)
        case nil: .secondary
        }
    }

    /// The blocked count, which is also the switch for blocking on this site where that applies.
    @ViewBuilder private var blockingButton: some View {
        let label = BlockingLabel(count: state.blockedCount, isOff: state.siteBlocking == false)
        if state.siteBlocking != nil {
            Button {
                onAction(.toggleSiteBlocking)
            } label: {
                label
            }
            .buttonStyle(.glass)
            .accessibilityIdentifier("menu.blocking")
            .accessibilityValue(state.siteBlocking == true ? Text("On") : Text("Off"))
            .accessibilityHint("Turns blocking on or off for this site")
        } else if state.blockedCount > 0 {
            label.padding(.horizontal, 20)
        }
    }

    /// The per-site switches; dimmed where they do not apply (the start page, an address with
    /// no site).
    private var siteButton: some View {
        Button {
            onAction(.siteSettings)
        } label: {
            Label("This Site", systemImage: "slider.horizontal.3")
                .font(.system(size: 22, weight: .semibold))
        }
        .buttonStyle(.glass)
        .disabled(state.isStartPage || BlockingOffSites.site(of: state.url) == nil)
        .accessibilityIdentifier("menu.siteSettings")
    }

    /// Play Video or Send Enter, in a slot of fixed size that stays put when it is empty.
    private var contextSlot: some View {
        ZStack {
            switch context {
            case .playVideo:
                Button {
                    onAction(.playVideo)
                } label: {
                    Label("Play Video", systemImage: "play.rectangle.fill")
                }
                .buttonStyle(.glassProminent)
                .accessibilityIdentifier("menu.context")
            case .sendEnter:
                Button {
                    onAction(.sendEnter)
                } label: {
                    Label("Send Enter", systemImage: "return")
                }
                .buttonStyle(.glassProminent)
                .accessibilityIdentifier("menu.context")
            case nil:
                Color.clear
            }
        }
        .font(.system(size: 24, weight: .semibold))
        .frame(width: 290, height: 76)
    }

    // MARK: Address bar

    private var addressBar: some View {
        Button {
            onAction(.search)
        } label: {
            HStack(spacing: 18) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 28, weight: .semibold))
                    .accessibilityHidden(true)
                Text(state.url?.absoluteString ?? String(localized: "Search or enter website"))
                    .font(.system(size: 28, weight: .medium))
                    .lineLimit(1)
                Spacer()
                Image(systemName: "mic.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.card)
        .focused($focusedSearch)
        .accessibilityIdentifier("menu.address")
    }

    // MARK: Rows

    /// A row: its name on the left, then its buttons. Each row is a focus section, so Up and
    /// Down move between rows from any button.
    private func row<Content: View>(
        _ title: LocalizedStringKey, detail: LocalizedStringKey? = nil, @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .center, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: title)
                if let detail {
                    Text(detail).font(.system(size: 20)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 170, alignment: .leading)
            GlassEffectContainer(spacing: 22) {
                HStack(spacing: 22) { content() }
            }
            Spacer(minLength: 0)
        }
        .focusSection()
    }

    @ViewBuilder private var tabsRow: some View {
        ForEach(0..<RecentTabs.limit, id: \.self) { index in
            if index < state.recentTabs.count {
                TabThumbnail(tab: state.recentTabs[index]) { onAction(.selectTab(state.recentTabs[index].id)) }
                    .accessibilityIdentifier("menu.tab.\(index)")
            } else {
                Color.clear.frame(width: TabThumbnail.width, height: TabThumbnail.height)
            }
        }
        button("New Tab", "plus.square.on.square", .newTab)
        button("All Tabs", "square.grid.2x2", .tabs)
        button("Close Tab", "xmark.square", .closeTab)
    }

    // Row sizes are held to eight buttons, all on screen, by `testMenuRowsFitTheScreen`
    // (BrowserUITests/FocusTransitions.swift). Adding a ninth stop fails it.
    @ViewBuilder private var goRow: some View {
        button("Back", "chevron.backward", .back, isEnabled: state.canGoBack)
        button("Forward", "chevron.forward", .forward, isEnabled: state.canGoForward)
        if state.isLoading {
            button("Stop", "xmark", .stop)
        } else {
            button("Reload", "arrow.clockwise", .reload, isEnabled: !state.isStartPage)
        }
        button("Home", "house.fill", .home)
        button("Top", "arrow.up.to.line", .scrollToTop, isEnabled: !state.isStartPage)
        button("Bottom", "arrow.down.to.line", .scrollToBottom, isEnabled: !state.isStartPage)
        button("Scroll Mode", "arrow.up.and.down", .toggleMode, isOn: state.mode == .scroll)
        button("Clear Overlays", "square.3.layers.3d.down.right.slash", .clearOverlays, isEnabled: !state.isStartPage)
    }

    @ViewBuilder private var pageRow: some View {
        button("Find", "text.magnifyingglass", .find, isEnabled: !state.isStartPage)
        button("Reader", "doc.plaintext", .reader, isOn: state.isReaderActive, isEnabled: !state.isStartPage)
        button("Dark", "moon.fill", .toggleDarkPages, isOn: state.isDarkPages)
        button("Mobile", "ipad", .toggleMobile, isOn: state.userAgent.isMobile)
        // Blocking on this site in one press, the header's switch spelled out; dimmed where it
        // does not apply (`siteBlocking` is nil), never removed.
        if state.siteBlocking == false {
            button("Resume Blocking", "shield.fill", .toggleSiteBlocking)
        } else {
            button("Pause Blocking", "shield.slash", .toggleSiteBlocking, isEnabled: state.siteBlocking != nil)
        }
        button("Zoom Out", "minus.magnifyingglass", .zoomOut)
        button("\(Int((state.zoom * 100).rounded()))%", "textformat.size", .zoomReset)
        button("Zoom In", "plus.magnifyingglass", .zoomIn)
    }

    @ViewBuilder private var libraryRow: some View {
        button(
            "Favorite", state.isBookmarked ? "star.fill" : "star", .toggleBookmark, tint: .yellow,
            isOn: state.isBookmarked, isEnabled: state.url != nil)
        button("Bookmarks", "book.fill", .bookmarks)
        button("History", "clock.fill", .history)
        button("Private Tab", "eye.slash.fill", .newPrivateTab, tint: .purple)
        button("QR Code", "qrcode", .showQRCode, isEnabled: PageQRCode.payload(for: state.url) != nil)
        button("Phone Remote", "iphone", .phoneRemote)
        button("Settings", "gearshape.fill", .settings)
        button("Help", "questionmark.circle", .controls)
    }

    private func button(
        _ title: LocalizedStringKey, _ systemImage: String, _ action: BrowserAction, tint: Color = .white,
        isOn: Bool? = nil, isEnabled: Bool = true
    ) -> some View {
        ChromeButton(title: title, systemImage: systemImage, tint: tint, isOn: isOn, isEnabled: isEnabled) {
            onAction(action)
        }
        .accessibilityIdentifier("menu.\(action.identifier)")
    }
}

extension BrowserAction {
    /// A stable name for UI tests (`menu.<name>`).
    var identifier: String {
        switch self {
        case .selectTab: "selectTab"
        default: String(describing: self)
        }
    }
}

/// "12 blocked" with a shield, or "Blocking Off" with a crossed-out one.
private struct BlockingLabel: View {
    let count: Int
    let isOff: Bool

    var body: some View {
        Group {
            if isOff {
                Label("Blocking Off", systemImage: "shield.slash")
            } else {
                Label("\(count) blocked", systemImage: "shield.fill")
            }
        }
        .font(.system(size: 22, weight: .semibold))
    }
}

/// A tab's snapshot (or its site icon) with its title, for the TABS row.
private struct TabThumbnail: View {
    static let width: CGFloat = 220
    static let height: CGFloat = 158

    let tab: MenuTab
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    Color.black
                    if let snapshot = tab.snapshot, tab.url != nil {
                        Image(uiImage: snapshot).resizable().scaledToFill().accessibilityHidden(true)
                    } else if let url = tab.url {
                        FaviconView(url: url, size: 56, allowsNetwork: !tab.isPrivate)
                    } else {
                        Image(systemName: tab.isPrivate ? "eye.slash.fill" : "house.fill")
                            .font(.system(size: 40)).foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    if tab.isPrivate { Color.purple.opacity(0.35) }
                }
                .frame(width: Self.width, height: 118)
                .clipped()
                HStack(spacing: 8) {
                    if tab.isCurrent { Circle().fill(Theme.accent).frame(width: 10, height: 10) }
                    Text(tab.title).font(.system(size: 18, weight: .semibold)).lineLimit(1)
                }
                .padding(.horizontal, 12)
                .frame(width: Self.width, height: Self.height - 118, alignment: .leading)
            }
        }
        .buttonStyle(.card)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(tab.isCurrent ? .isSelected : [])
    }
}
