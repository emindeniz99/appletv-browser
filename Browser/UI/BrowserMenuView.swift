//
//  BrowserMenuView.swift
//  Browser
//
//  The Play/Pause menu: page info plus every browser action, laid out for the focus engine.
//

import BrowserCore
import SwiftUI

enum BrowserAction {
    case back, forward, reload, stop, home, search, newTab, closeTab, reopenTab, tabs
    case find, toggleDarkPages, scrollToTop, scrollToBottom, showQRCode
    case toggleBookmark, bookmarks, history, settings
    case reader, playVideo, sendEnter, zoomIn, zoomOut, zoomReset
    case toggleMode, toggleDesktop, newPrivateTab, controls
    case nextTab, previousTab
    case toggleSiteBlocking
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
    /// does not apply (start page, private tab, blocking off or unsupported).
    var siteBlocking: Bool?
    var zoom: Double
    var mode: InputMode
    var userAgent: UserAgentMode
    var tabCount: Int
    var isPrivate: Bool
    var canReopenTab: Bool
    var isDarkPages: Bool
}

struct BrowserMenuView: View {
    let state: MenuState
    let onAction: (BrowserAction) -> Void
    let onDismiss: () -> Void

    @FocusState private var focusedSearch: Bool

    var body: some View {
        ZStack(alignment: .top) {
            MenuScrim()

            VStack(alignment: .leading, spacing: 34) {
                header
                addressBar
                row(navigationButtons)
                row(toolButtons)
            }
            .padding(.horizontal, 80)
            .padding(.top, 50)
        }
        .onExitCommand(perform: onDismiss)
        .onPlayPauseCommand(perform: onDismiss)
        .onAppear { focusedSearch = true }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 20) {
            Text(AppInfo.displayName)
                .font(.system(size: 30, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.accent)
            if state.isPrivate { PrivatePill() }
            Spacer()
            if state.siteBlocking == false {
                Label("Blocking off on this site", systemImage: "shield.slash")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.secondary)
            } else if state.blockedCount > 0 {
                Label("\(state.blockedCount) blocked", systemImage: "shield.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.green)
            }
            Label("\(state.tabCount) tabs", systemImage: "square.on.square")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.secondary)
        }
    }

    private var addressBar: some View {
        Button {
            onAction(.search)
        } label: {
            HStack(spacing: 18) {
                Image(systemName: state.url?.scheme == "https" ? "lock.fill" : "magnifyingglass")
                    .font(.system(size: 28, weight: .semibold))
                    .accessibilityLabel("Secure")
                    .accessibilityHidden(state.url?.scheme != "https")
                VStack(alignment: .leading, spacing: 4) {
                    Text(state.isStartPage ? String(localized: "Search or enter website") : state.title)
                        .font(.system(size: 30, weight: .semibold))
                        .lineLimit(1)
                    if let url = state.url {
                        Text(url.absoluteString)
                            .font(.system(size: 22))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Image(systemName: "mic.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.card)
        .focused($focusedSearch)
        .accessibilityIdentifier("menu.address")
    }

    private func row(_ buttons: [AnyView]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 26) {
                HStack(spacing: 26) {
                    ForEach(buttons.indices, id: \.self) { buttons[$0] }
                }
            }
            .padding(.vertical, 24)
            .padding(.horizontal, 10)
        }
        .scrollClipDisabled()
    }

    private var navigationButtons: [AnyView] {
        [
            AnyView(
                ChromeButton(title: "Back", systemImage: "chevron.backward", isEnabled: state.canGoBack) {
                    onAction(.back)
                }.accessibilityIdentifier("menu.back")),
            AnyView(
                ChromeButton(title: "Forward", systemImage: "chevron.forward", isEnabled: state.canGoForward) {
                    onAction(.forward)
                }.accessibilityIdentifier("menu.forward")),
            state.isLoading
                ? AnyView(
                    ChromeButton(title: "Stop", systemImage: "xmark") { onAction(.stop) }.accessibilityIdentifier(
                        "menu.stop"))
                : AnyView(
                    ChromeButton(title: "Reload", systemImage: "arrow.clockwise", isEnabled: !state.isStartPage) {
                        onAction(.reload)
                    }.accessibilityIdentifier("menu.reload")),
            AnyView(
                ChromeButton(title: "Home", systemImage: "house.fill") { onAction(.home) }.accessibilityIdentifier(
                    "menu.home")),
            AnyView(
                ChromeButton(title: "Tabs", systemImage: "square.on.square") { onAction(.tabs) }
                    .accessibilityIdentifier("menu.tabs")),
            AnyView(
                ChromeButton(title: "New Tab", systemImage: "plus.square.on.square") { onAction(.newTab) }
                    .accessibilityIdentifier("menu.newTab")),
            AnyView(
                ChromeButton(title: "Private Tab", systemImage: "eye.slash.fill", tint: .purple) {
                    onAction(.newPrivateTab)
                }.accessibilityIdentifier("menu.newPrivateTab")),
            AnyView(
                ChromeButton(
                    title: state.isBookmarked ? "Favorited" : "Favorite",
                    systemImage: state.isBookmarked ? "star.fill" : "star",
                    tint: .yellow, isOn: state.isBookmarked,
                    isEnabled: state.url != nil
                ) { onAction(.toggleBookmark) }.accessibilityIdentifier("menu.toggleBookmark")),
            AnyView(
                ChromeButton(title: "Bookmarks", systemImage: "book.fill") { onAction(.bookmarks) }
                    .accessibilityIdentifier("menu.bookmarks")),
            AnyView(
                ChromeButton(title: "History", systemImage: "clock.fill") { onAction(.history) }
                    .accessibilityIdentifier("menu.history")),
            AnyView(
                ChromeButton(title: "Close Tab", systemImage: "xmark.square") { onAction(.closeTab) }
                    .accessibilityIdentifier("menu.closeTab")),
            AnyView(
                ChromeButton(
                    title: "Reopen Tab", systemImage: "arrow.uturn.backward.square",
                    isEnabled: state.canReopenTab
                ) { onAction(.reopenTab) }.accessibilityIdentifier("menu.reopenTab")),
        ]
    }

    private var toolButtons: [AnyView] {
        [
            AnyView(
                ChromeButton(
                    title: state.mode == .cursor ? "Scroll Mode" : "Cursor Mode",
                    systemImage: state.mode == .cursor ? "arrow.up.and.down" : "circle.circle"
                ) { onAction(.toggleMode) }.accessibilityIdentifier("menu.toggleMode")),
            AnyView(
                ChromeButton(
                    title: "Reader", systemImage: "doc.plaintext", isOn: state.isReaderActive,
                    isEnabled: !state.isStartPage
                ) { onAction(.reader) }.accessibilityIdentifier("menu.reader")),
            AnyView(
                ChromeButton(title: "Top", systemImage: "arrow.up.to.line", isEnabled: !state.isStartPage) {
                    onAction(.scrollToTop)
                }.accessibilityIdentifier("menu.scrollToTop")),
            AnyView(
                ChromeButton(title: "Bottom", systemImage: "arrow.down.to.line", isEnabled: !state.isStartPage) {
                    onAction(.scrollToBottom)
                }.accessibilityIdentifier("menu.scrollToBottom")),
            AnyView(
                ChromeButton(
                    title: "Find on Page", systemImage: "text.magnifyingglass",
                    isEnabled: !state.isStartPage
                ) { onAction(.find) }.accessibilityIdentifier("menu.find")),
            AnyView(
                ChromeButton(
                    title: "Play Video", systemImage: "play.rectangle.fill",
                    isEnabled: !state.isStartPage
                ) { onAction(.playVideo) }.accessibilityIdentifier("menu.playVideo")),
            AnyView(
                ChromeButton(title: "Send Enter", systemImage: "return", isEnabled: !state.isStartPage) {
                    onAction(.sendEnter)
                }.accessibilityIdentifier("menu.sendEnter")),
            AnyView(
                ChromeButton(title: "Zoom Out", systemImage: "minus.magnifyingglass") { onAction(.zoomOut) }
                    .accessibilityIdentifier("menu.zoomOut")),
            AnyView(
                ChromeButton(title: "\(Int((state.zoom * 100).rounded()))%", systemImage: "textformat.size") {
                    onAction(.zoomReset)
                }.accessibilityIdentifier("menu.zoomReset")),
            AnyView(
                ChromeButton(title: "Zoom In", systemImage: "plus.magnifyingglass") { onAction(.zoomIn) }
                    .accessibilityIdentifier("menu.zoomIn")),
            AnyView(
                ChromeButton(
                    title: state.siteBlocking == false ? "Blocking Off" : "Blocking On",
                    systemImage: state.siteBlocking == false ? "shield.slash" : "shield.fill", tint: .green,
                    isOn: state.siteBlocking == true, isEnabled: state.siteBlocking != nil
                ) { onAction(.toggleSiteBlocking) }.accessibilityIdentifier("menu.toggleSiteBlocking")),
            AnyView(
                ChromeButton(
                    title: "Dark Pages", systemImage: "moon.fill", tint: .indigo,
                    isOn: state.isDarkPages
                ) { onAction(.toggleDarkPages) }.accessibilityIdentifier("menu.toggleDarkPages")),
            AnyView(
                ChromeButton(
                    title: state.userAgent == .desktop ? "Mobile Site" : "Desktop Site",
                    systemImage: state.userAgent == .desktop ? "ipad" : "desktopcomputer"
                ) { onAction(.toggleDesktop) }.accessibilityIdentifier("menu.toggleDesktop")),
            AnyView(
                ChromeButton(
                    title: "Show QR Code", systemImage: "qrcode", isEnabled: PageQRCode.payload(for: state.url) != nil
                ) { onAction(.showQRCode) }.accessibilityIdentifier("menu.showQRCode")),
            AnyView(
                ChromeButton(title: "Controls", systemImage: "appletvremote.gen4.fill") { onAction(.controls) }
                    .accessibilityIdentifier("menu.controls")),
            AnyView(
                ChromeButton(title: "Settings", systemImage: "gearshape.fill") { onAction(.settings) }
                    .accessibilityIdentifier("menu.settings")),
        ]
    }
}
