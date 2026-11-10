//
//  BrowserMenuView.swift
//  Browser
//
//  The Play/Pause menu (owner's layout, 2026-11-07; sections that wrap and THIS SITE,
//  2026-11-08). No row scrolls sideways and no row has more than eight stops (`MenuRows`): a
//  section with more wraps onto a second row. The menu scrolls up and down instead, with focus.
//  Every button has a text label, switches show their state, and buttons keep their places
//  whatever the page, so muscle memory holds. What depends on the page sits in a fixed context
//  slot at the top right; a button that does not apply is dimmed, never removed. An adjustment
//  keeps the menu open on itself, and the menu reopens there (`MenuBehavior`).
//

import BrowserCore
import SwiftUI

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
    /// THIS SITE: the site's switches, as This Site reads them (`SiteSettingsModel`); nil on a
    /// page with no site, where the section is dimmed.
    var site: SiteSwitchState?
    /// The active profile, for the avatar at the header's left; nil for Guest.
    var profile: Profile?
}

/// THIS SITE's buttons in the menu, as the site's choices stand.
struct SiteSwitchState {
    /// The agent the site gets, and whether it is its own choice.
    var requestAs: UserAgentMode
    var requestAsIsOwn: Bool
    var popups: SitePopups?
    var allowsAutoplay: Bool
    var allowsJavaScript: Bool
    var canTurnOffJavaScript: Bool
    /// What the site's own full-screen request opens.
    var fullScreen: FullScreenPlayer
}

/// What the open menu shows. A button that keeps the menu open (`MenuBehavior`) changes the page
/// under it; the browser then hands the menu a new `state`, and the buttons keep their identity,
/// so focus stays on the one pressed.
@Observable
final class MenuModel {
    var state: MenuState
    /// Where focus starts: the button the menu remembers (`MenuFocusMemory`), else the address bar.
    let initialFocus: BrowserAction?

    init(state: MenuState, initialFocus: BrowserAction?) {
        self.state = state
        self.initialFocus = initialFocus
    }
}

/// What can hold focus in the menu, for `@FocusState`.
enum MenuFocus: Hashable {
    case address
    case action(BrowserAction)
}

struct BrowserMenuView: View {
    let model: MenuModel
    /// Asks the page what the context slot offers; the slot fills in when it answers.
    let loadContext: () async -> MenuContext?
    let onAction: (BrowserAction) -> Void
    let onDismiss: () -> Void

    @FocusState private var focus: MenuFocus?
    @State private var context: MenuContext?
    /// A held Select on Back or Forward opened Tab History; the press's own end is ignored.
    @State private var heldForHistory = false

    private var state: MenuState { model.state }

    var body: some View {
        ZStack(alignment: .top) {
            MenuBackdrop()

            // The menu scrolls up and down with focus; the rows never scroll sideways.
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 28) {
                    header
                    addressBar
                    row("Tabs", detail: "\(state.tabCount) open") { tabsRow }
                    section("Go", goButtons)
                    section("Page", pageButtons)
                    section("Library", libraryButtons)
                    section("This Site", siteButtons)
                }
                .padding(.horizontal, 80)
                .padding(.top, 44)
                .padding(.bottom, 60)
            }
            .scrollClipDisabled()
        }
        .onExitCommand(perform: onDismiss)
        .onPlayPauseCommand(perform: onDismiss)
        .onAppear { focus = model.initialFocus.map(MenuFocus.action) ?? .address }
        .task { context = await loadContext() }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 24) {
            profileButton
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

    private var profileName: String {
        state.profile?.name ?? String(localized: "profiles.guest", defaultValue: "Guest")
    }

    /// The active profile's picture: Select opens the picker over the page.
    private var profileButton: some View {
        Button {
            onAction(.profiles)
        } label: {
            if let profile = state.profile {
                ProfileAvatarView(avatar: profile.avatar, size: 56)
            } else {
                GuestAvatarView(size: 56)
            }
        }
        .buttonStyle(.plain)
        .buttonBorderShape(.circle)
        .accessibilityIdentifier("menu.profiles")
        .accessibilityLabel(Text(String(localized: "profiles.menu.label", defaultValue: "Profile: \(profileName)")))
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
        .focused($focus, equals: .address)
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
            HStack(spacing: 22) { content() }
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
        button(MenuButton("New Tab", "plus.square.on.square", .newTab))
        button(MenuButton("All Tabs", "square.grid.2x2", .tabs))
        button(MenuButton("Close Tab", "xmark.square", .closeTab))
    }

    /// A section's buttons in rows of at most eight (`MenuRows`), its name beside the first row.
    /// Each row is a focus section, so Up and Down move between rows from any button. The rows
    /// are plain stacks, not a `GlassEffectContainer`: inside one, a focus move lit the row's
    /// other buttons white for a moment (`ChromeButton`, docs/bugs/2026-11-08-menu-flash.md).
    @ViewBuilder
    private func section(_ title: LocalizedStringKey, _ buttons: [MenuButton]) -> some View {
        let rows = MenuRows.split(buttons.count)
        VStack(alignment: .leading, spacing: 22) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, range in
                HStack(alignment: .center, spacing: 0) {
                    Group {
                        if index == 0 { SectionHeader(title: title) } else { Color.clear }
                    }
                    .frame(width: 170, alignment: .leading)
                    HStack(spacing: 22) {
                        ForEach(buttons[range]) { item in button(item) }
                    }
                    Spacer(minLength: 0)
                }
                .focusSection()
            }
        }
    }

    // Row sizes are held to eight buttons, all on screen after scrolling, by
    // `testMenuRowsFitTheScreen` (BrowserUITests/FocusTransitions.swift).
    private var goButtons: [MenuButton] {
        [
            MenuButton("Back", "chevron.backward", .back, isEnabled: state.canGoBack),
            MenuButton("Forward", "chevron.forward", .forward, isEnabled: state.canGoForward),
            state.isLoading
                ? MenuButton("Stop", "xmark", .stop)
                : MenuButton("Reload", "arrow.clockwise", .reload, isEnabled: !state.isStartPage),
            MenuButton("Home", "house.fill", .home),
            MenuButton("Top", "arrow.up.to.line", .scrollToTop, isEnabled: !state.isStartPage),
            MenuButton("Bottom", "arrow.down.to.line", .scrollToBottom, isEnabled: !state.isStartPage),
            MenuButton("Scroll Mode", "arrow.up.and.down", .toggleMode, isOn: state.mode == .scroll),
            MenuButton(
                "Clear Overlays", "square.3.layers.3d.down.right.slash", .clearOverlays,
                isEnabled: !state.isStartPage),
        ]
    }

    /// Dark and the site's blocking moved to THIS SITE (2026-11-08): both were per-site choices
    /// already, and two buttons for one choice on one screen read as two different things.
    private var pageButtons: [MenuButton] {
        [
            MenuButton("Find", "text.magnifyingglass", .find, isEnabled: !state.isStartPage),
            MenuButton(
                "Reader", "doc.plaintext", .reader, isOn: state.isReaderActive, isEnabled: !state.isStartPage),
            MenuButton("Mobile", "ipad", .toggleMobile, isOn: state.userAgent.isMobile),
            MenuButton("Zoom Out", "minus.magnifyingglass", .zoomOut),
            MenuButton(
                LocalizedStringKey(String(localized: "\(Int((state.zoom * 100).rounded()))%")), "textformat.size",
                .zoomReset),
            MenuButton("Zoom In", "plus.magnifyingglass", .zoomIn),
        ]
    }

    private var libraryButtons: [MenuButton] {
        [
            MenuButton(
                "Favorite", state.isBookmarked ? "star.fill" : "star", .toggleBookmark, tint: .yellow,
                isOn: state.isBookmarked, isEnabled: state.url != nil && state.profile != nil),
            MenuButton("Bookmarks", "book.fill", .bookmarks),
            MenuButton("History", "clock.fill", .history),
            MenuButton(
                "Tab History", "point.3.connected.trianglepath.dotted", .tabHistory, isEnabled: state.url != nil),
            MenuButton("Private Tab", "eye.slash.fill", .newPrivateTab, tint: .purple),
            MenuButton("QR Code", "qrcode", .showQRCode, isEnabled: PageQRCode.payload(for: state.url) != nil),
            // Guest pairs no phone; a phone paired before still works.
            MenuButton("Phone Remote", "iphone", .phoneRemote, isEnabled: state.profile != nil),
            MenuButton(
                "Send to Phone", "iphone.and.arrow.forward", .sendToPhone,
                isEnabled: !state.isStartPage && state.url != nil),
            MenuButton("Settings", "gearshape.fill", .settings),
            MenuButton("Help", "questionmark.circle", .controls),
        ]
    }

    /// The site's switches most used, in This Site's model: they work in a private tab too, for
    /// private tabs only. Dimmed, never removed, on a page with no site.
    private var siteButtons: [MenuButton] {
        let site = state.site
        let hasSite = site != nil && !state.isStartPage
        return [
            MenuButton(
                "Block Ads", "shield.lefthalf.filled", .toggleSiteBlocking, isOn: state.siteBlocking == true,
                isEnabled: state.siteBlocking != nil),
            MenuButton("Dark", "moon.fill", .toggleDarkPages, isOn: state.isDarkPages),
            MenuButton(
                LocalizedStringKey(site.map { Self.agentName($0.requestAs) } ?? String(localized: "Request As")),
                site.map { Self.agentSymbol($0.requestAs) } ?? "appletv", .siteRequestAs,
                isOn: site?.requestAsIsOwn == true, isEnabled: hasSite,
                label: "Request As",
                value: site.map { $0.requestAsIsOwn ? Self.agentName($0.requestAs) : String(localized: "Default") }),
            MenuButton(
                LocalizedStringKey(Self.popupsTitle(site?.popups)), "macwindow.on.rectangle", .sitePopups,
                isOn: site?.popups != nil, isEnabled: hasSite, label: "Pop-ups",
                value: Self.popupsValue(site?.popups)),
            MenuButton(
                "Autoplay", "play.square.stack", .siteAutoplay, isOn: site?.allowsAutoplay ?? true,
                isEnabled: hasSite),
            MenuButton(
                "JavaScript", "curlybraces", .siteJavaScript, isOn: site?.allowsJavaScript ?? true,
                isEnabled: hasSite && site?.canTurnOffJavaScript == true),
            MenuButton(
                "Site's Player", "arrow.up.left.and.arrow.down.right", .siteFullScreen,
                isOn: site?.fullScreen == .site, isEnabled: hasSite),
            MenuButton(
                "More…", "slider.horizontal.3", .siteSettings, isEnabled: hasSite, identifier: "menu.siteMore"),
        ]
    }

    private static func agentName(_ mode: UserAgentMode) -> String {
        switch mode {
        case .appleTV: String(localized: "Apple TV", comment: "Request As choice")
        case .iPhone: "iPhone"
        case .iPad: "iPad"
        case .desktop: String(localized: "Desktop", comment: "Request As choice")
        }
    }

    private static func agentSymbol(_ mode: UserAgentMode) -> String {
        switch mode {
        case .appleTV: "appletv"
        case .iPhone: "iphone"
        case .iPad: "ipad"
        case .desktop: "desktopcomputer"
        }
    }

    private static func popupsTitle(_ popups: SitePopups?) -> String {
        switch popups {
        case nil: String(localized: "Pop-ups")
        case .block: String(localized: "No Pop-ups")
        case .allow: String(localized: "All Pop-ups")
        }
    }

    private static func popupsValue(_ popups: SitePopups?) -> String {
        switch popups {
        case nil: String(localized: "Default (After a Click)")
        case .block: String(localized: "Block")
        case .allow: String(localized: "Allow")
        }
    }

    /// Holding Select on Back or Forward opens Tab History, as a held Back button does in a
    /// desktop browser (the remote's own Back cannot be held: tvOS keeps it). Only those two
    /// carry the hold, so no other button's press waits on it.
    @ViewBuilder
    private func button(_ item: MenuButton) -> some View {
        if item.action == .back || item.action == .forward {
            // Simultaneous, so the button keeps its own press; the press's end is then ignored.
            plainButton(item)
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.6).onEnded { _ in
                        heldForHistory = true
                        onAction(.tabHistory)
                    })
        } else {
            plainButton(item)
        }
    }

    private func plainButton(_ item: MenuButton) -> some View {
        ChromeButton(
            title: item.title, systemImage: item.systemImage, tint: item.tint, isOn: item.isOn,
            isEnabled: item.isEnabled, label: item.label, value: item.value
        ) {
            // The press that ended a hold already opened Tab History.
            if heldForHistory {
                heldForHistory = false
                return
            }
            onAction(item.action)
        }
        .focused($focus, equals: .action(item.action))
        .accessibilityIdentifier(item.identifier ?? "menu.\(item.action.identifier)")
    }

}

/// One button of a menu section.
struct MenuButton: Identifiable {
    let title: LocalizedStringKey
    let systemImage: String
    let action: BrowserAction
    var tint: Color = .white
    var isOn: Bool? = nil
    var isEnabled = true
    /// What VoiceOver and the UI tests read as the name, where the title shows a state.
    var label: LocalizedStringKey? = nil
    var value: String? = nil
    /// For a second button with the same action (THIS SITE's More…).
    var identifier: String? = nil

    var id: String { identifier ?? action.identifier }

    init(
        _ title: LocalizedStringKey, _ systemImage: String, _ action: BrowserAction, tint: Color = .white,
        isOn: Bool? = nil, isEnabled: Bool = true, label: LocalizedStringKey? = nil, value: String? = nil,
        identifier: String? = nil
    ) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
        self.tint = tint
        self.isOn = isOn
        self.isEnabled = isEnabled
        self.label = label
        self.value = value
        self.identifier = identifier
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
