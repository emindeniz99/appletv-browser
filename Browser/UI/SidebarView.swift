//
//  SidebarView.swift
//  Browser
//
//  The sidebar (DESIGN.md, The sidebar; design stage 6b): a glass panel on the leading edge that
//  lists the open tabs, one side of the "N Tabs | Private N" switch at a time, in All Tabs' order
//  (`TabOrder`). Top to bottom: the profile (from the second profile on), the switch, New Tab, the
//  tab rows, and Bookmarks, History and Settings pinned at the bottom (`SidebarRows`). The page
//  under it is dimmed; the focused tab's saved picture shows large there.
//
//  It is drawn as the TV app's sidebar looks, not made from it: tvOS's own sidebar is a `TabView`
//  style for an app's sections, and cannot list a browser's tabs with a held menu on each. The rows
//  copy the system's drawing as the page menu's do: nothing behind a row until it has focus, then a
//  light platter with dark content; the current tab carries the accent wash.
//
//  Holding Select on a tab row offers Close Tab first, then Close Other Tabs, Move, Add Bookmark
//  and Show All Tabs. Move lifts the row: Up and Down carry it, Select drops it, Back puts it back.
//  A phone cannot hold Select or press arrows on a screen, so the same items are accessibility
//  actions, with Move as Move Up and Move Down (docs/remote.md, The screen list).
//

import BrowserCore
import SwiftUI

struct SidebarView: View {
    let tabManager: TabManager
    let library: LibraryStore
    let width: SidebarWidth
    /// The active profile, nil for Guest; drawn only when `showsProfile`.
    let profile: Profile?
    let showsProfile: Bool
    /// Shows the tab and closes the sidebar.
    let onSelect: (BrowserTab) -> Void
    /// A new tab on the side shown: a private one on the Private side.
    let onNewTab: (_ isPrivate: Bool) -> Void
    /// Closes the sidebar and opens Bookmarks, History, Settings, the profile menu (`.profiles`)
    /// or All Tabs (`.tabs`).
    let onOpen: (BrowserAction) -> Void
    let dismiss: () -> Void

    @State private var side: TabSide
    @FocusState private var focus: SidebarRow?
    /// The row Move lifted, while it is carried.
    @State private var moving: TabMove?
    @State private var hintShown = false
    /// The phone remote's Back closes the sidebar through the dismiss registered under this
    /// (`PanelDismissals`).
    @State private var dismissalID = UUID()
    /// Where focus starts.
    private let openingFocus: SidebarRow

    init(
        tabManager: TabManager, library: LibraryStore, width: SidebarWidth, profile: Profile?, showsProfile: Bool,
        onSelect: @escaping (BrowserTab) -> Void, onNewTab: @escaping (_ isPrivate: Bool) -> Void,
        onOpen: @escaping (BrowserAction) -> Void, dismiss: @escaping () -> Void
    ) {
        self.tabManager = tabManager
        self.library = library
        self.width = width
        self.profile = profile
        self.showsProfile = showsProfile
        self.onSelect = onSelect
        self.onNewTab = onNewTab
        self.onOpen = onOpen
        self.dismiss = dismiss
        let opening = SidebarRows.opening(order: tabManager.order, current: tabManager.selectedTab?.id)
        _side = State(initialValue: opening.side)
        openingFocus = opening.focus
    }

    private var isPrivateSide: Bool { side == .private }
    private var shown: [BrowserTab] { tabManager.tabs(on: side) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // The page stays where it is, dimmed (DESIGN.md, Elevation & Depth).
            Theme.color(.scrimModal)
            picture
            panel
                .padding(.leading, SidebarWidth.panelLeading)
                .padding(.top, SidebarWidth.panelTop)
            HintToast(
                text: "Hold Select to close a tab", spoken: String(localized: "Hold Select to close a tab"),
                isShown: $hintShown
            )
            // At the foot of the dimmed area, under the picture's middle.
            .frame(
                width: pictureWidth, height: SpacingToken.canvasHeight.value - SpacingToken.safeTop.value,
                alignment: .bottom
            )
            .padding(.leading, pictureLeading)
        }
        .frame(width: SpacingToken.canvasWidth.value, height: SpacingToken.canvasHeight.value, alignment: .topLeading)
        .ignoresSafeArea()
        .onExitCommand(perform: back)
        // The cycle's last step: Play/Pause returns to the page (DESIGN.md, The remote). A row being
        // carried stays where it was carried to.
        .onPlayPauseCommand {
            moving = nil
            dismiss()
        }
        .onMoveCommand(perform: carry)
        .onAppear {
            PanelDismissals.add(dismissalID, back)
            focus = openingFocus
            if TeachingHintStore.takeFirstTime(.holdToCloseInSidebar) { withAnimation { hintShown = true } }
        }
        .onDisappear { PanelDismissals.remove(dismissalID) }
    }

    /// Back puts a carried row back where it was lifted; otherwise it closes the sidebar.
    private func back() {
        if let move = moving, let tab = shown.first(where: { $0.id == move.id }) {
            withAnimation(.easeInOut(duration: 0.2)) { tabManager.move(tab, toPosition: move.origin) }
            moving = nil
            focus = .tab(move.id)
        } else {
            dismiss()
        }
    }

    // MARK: The panel

    private var panel: some View {
        VStack(alignment: .leading, spacing: SpacingToken.md.value) {
            if showsProfile {
                profileRow.padding(.horizontal, SpacingToken.md.value)
            }
            sideSwitch
                .padding(.horizontal, SpacingToken.lg.value)
            VStack(spacing: 0) {
                newTabRow.padding(.horizontal, SpacingToken.md.value)
                tabList
            }
            Rectangle()
                .fill(Theme.color(.hairline))
                .frame(width: width.content, height: 1)
                .padding(.leading, width.inset)
                .accessibilityHidden(true)
            VStack(spacing: SpacingToken.xs.value) {
                pinnedRow(.bookmarks, "Bookmarks", "book", identifier: "sidebar.bookmarks")
                pinnedRow(.history, "History", "clock", identifier: "sidebar.history")
                pinnedRow(.settings, "Settings", "gearshape", identifier: "sidebar.settings")
            }
            .padding(.horizontal, SpacingToken.md.value)
            .focusSection()
        }
        .padding(.vertical, SidebarWidth.panelTop)
        .frame(
            width: width.panel, height: SpacingToken.canvasHeight.value - 2 * SidebarWidth.panelTop, alignment: .top
        )
        // The system's glass, tinted as the page menu is: grey on the Private side.
        .glassEffect(
            .regular.tint(Theme.color(isPrivateSide ? .chromeTintPrivate : .chromeTint)), in: RadiusToken.xl.shape
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel(isPrivateSide ? Text("Sidebar, Private") : Text("Sidebar"))
    }

    private var sideSwitch: some View {
        SegmentSwitch(
            segments: [
                SwitchSegment(
                    id: TabSide.normal, title: TabSwitchWords.normal(tabManager.order.count(on: .normal)),
                    identifier: "sidebar.side.normal"),
                SwitchSegment(
                    id: TabSide.private, title: TabSwitchWords.private(tabManager.order.count(on: .private)),
                    identifier: "sidebar.side.private", systemImage: TabSwitchWords.privateSymbol),
            ], selection: $side, fillsWidth: true
        )
        .disabled(moving != nil)
    }

    private var profileRow: some View {
        Button {
            onOpen(.profiles)
        } label: {
            HStack(spacing: Self.labelGap) {
                Group {
                    if let profile {
                        ProfileAvatarView(avatar: profile.avatar, size: Self.avatarSize)
                    } else {
                        GuestAvatarView(size: Self.avatarSize)
                    }
                }
                .frame(width: SpacingToken.faviconRow.value)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: profileName).font(.body).lineLimit(1)
                    Text("Profile").font(.caption2).opacity(0.6).lineLimit(1)
                }
                Spacer(minLength: SpacingToken.sm.value)
                Image(systemName: "chevron.forward").font(.callout).opacity(0.6).accessibilityHidden(true)
            }
        }
        .buttonStyle(SidebarRowStyle())
        .disabled(moving != nil)
        .focused($focus, equals: .profile)
        .accessibilityLabel(Text(String(localized: "profiles.menu.label", defaultValue: "Profile: \(profileName)")))
        .accessibilityIdentifier("sidebar.profile")
    }

    private var profileName: String {
        profile?.name ?? String(localized: "profiles.guest", defaultValue: "Guest")
    }

    /// The avatar's circle: a little smaller than the row, inside the 66 pt platter.
    private static var avatarSize: CGFloat { CGFloat(SpacingToken.controlMin.value) }

    private var newTabRow: some View {
        Button {
            onNewTab(isPrivateSide)
        } label: {
            HStack(spacing: Self.labelGap) {
                symbol("plus")
                Text(isPrivateSide ? "New Private Tab" : "New Tab").lineLimit(1)
                Spacer(minLength: 0)
            }
        }
        .buttonStyle(SidebarRowStyle())
        .disabled(moving != nil)
        .focused($focus, equals: .newTab)
        .accessibilityIdentifier("sidebar.newTab")
    }

    private func pinnedRow(
        _ row: SidebarRow, _ title: LocalizedStringKey, _ systemImage: String, identifier: String
    ) -> some View {
        Button {
            switch row {
            case .bookmarks: onOpen(.bookmarks)
            case .history: onOpen(.history)
            default: onOpen(.settings)
            }
        } label: {
            HStack(spacing: Self.labelGap) {
                symbol(systemImage)
                Text(title).lineLimit(1)
                Spacer(minLength: 0)
            }
        }
        .buttonStyle(SidebarRowStyle())
        .disabled(moving != nil)
        .focused($focus, equals: row)
        .accessibilityIdentifier(identifier)
    }

    /// A row's leading symbol, in the icon's 40 pt column so every title starts on one line.
    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.body)
            .frame(width: SpacingToken.faviconRow.value)
            .accessibilityHidden(true)
    }

    /// The space between a row's icon and its title.
    private static var labelGap: CGFloat { CGFloat(SpacingToken.md.value + SpacingToken.xs.value) }

    // MARK: The tab rows

    private var tabList: some View {
        ScrollView {
            VStack(spacing: SpacingToken.xs.value) {
                ForEach(shown) { tab in
                    tabRow(tab)
                        .focused($focus, equals: .tab(tab.id))
                        .transition(.opacity)
                }
            }
            // Room for the focused row's lift inside the clipped list.
            .padding(.horizontal, SpacingToken.md.value)
            .padding(.vertical, SpacingToken.sm.value)
        }
        .focusSection()
        .defaultFocus($focus, openingFocus)
        .frame(maxHeight: .infinity)
    }

    private func tabRow(_ tab: BrowserTab) -> some View {
        let isLifted = moving?.id == tab.id
        let index = shown.firstIndex { $0 === tab } ?? 0
        return Button {
            if isLifted {
                moving = nil
            } else {
                onSelect(tab)
            }
        } label: {
            rowLabel(tab, isLifted: isLifted)
        }
        .buttonStyle(SidebarRowStyle(isCurrent: tab.id == tabManager.selectedTab?.id, isLifted: isLifted))
        // While a row is carried, it is the only thing focus can be on, so Up and Down move it.
        .disabled(moving != nil && !isLifted)
        .contextMenu {
            Button(role: .destructive) {
                close(tab)
            } label: {
                Label("Close Tab", systemImage: "xmark")
            }
            Button {
                closeOthers(than: tab)
            } label: {
                Label("Close Other Tabs", systemImage: "xmark.square")
            }
            if shown.count > 1 {
                Button {
                    moving = TabMove(id: tab.id, origin: index)
                } label: {
                    Label("Move", systemImage: "arrow.up.arrow.down")
                }
            }
            if canBookmark(tab) {
                Button {
                    bookmark(tab)
                } label: {
                    Label("Add Bookmark", systemImage: "book")
                }
            }
            Button {
                onOpen(.tabs)
            } label: {
                Label("Show All Tabs", systemImage: "square.grid.2x2")
            }
        }
        // The same items for VoiceOver and the phone remote, which cannot hold Select. SwiftUI
        // lists the last one first, so they are declared in the menu's order backwards.
        .accessibilityAction(named: Text("Show All Tabs")) { onOpen(.tabs) }
        .modifier(OptionalAction(title: Text("Add Bookmark"), isOn: canBookmark(tab)) { bookmark(tab) })
        .modifier(OptionalAction(title: Text("Move Down"), isOn: index < shown.count - 1) { step(tab, by: 1) })
        .modifier(OptionalAction(title: Text("Move Up"), isOn: index > 0) { step(tab, by: -1) })
        .accessibilityAction(named: Text("Close Other Tabs")) { closeOthers(than: tab) }
        .accessibilityAction(named: Text("Close Tab")) { close(tab) }
        .accessibilityIdentifier("sidebar.tab")
        .accessibilityAddTraits(tab.id == tabManager.selectedTab?.id ? .isSelected : [])
    }

    /// The icon, the title on one line and the trailing glyph.
    private func rowLabel(_ tab: BrowserTab, isLifted: Bool) -> some View {
        HStack(spacing: Self.labelGap) {
            TabRowIcon(tab: tab)
            Text(verbatim: tab.displayTitle).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: SpacingToken.sm.value)
            trailingGlyph(tab, isLifted: isLifted)
        }
    }

    /// Sound or loading, else nothing; a carried row shows that Up and Down move it.
    @ViewBuilder
    private func trailingGlyph(_ tab: BrowserTab, isLifted: Bool) -> some View {
        if isLifted {
            Image(systemName: "arrow.up.arrow.down").font(.callout).accessibilityHidden(true)
        } else if tab.isLoading {
            Image(systemName: "arrow.trianglehead.2.clockwise")
                .font(.callout).opacity(0.6)
                .symbolEffect(.rotate, isActive: true)
                .accessibilityLabel("Loading")
        } else if tab.playsAudio {
            Image(systemName: "speaker.wave.2.fill").font(.callout).opacity(0.6)
                .accessibilityLabel("Playing Sound")
        }
    }

    // MARK: Actions

    /// Closes `tab`; focus goes to the row that takes its place, and the sidebar stays open.
    private func close(_ tab: BrowserTab) {
        guard let index = shown.firstIndex(where: { $0 === tab }) else { return }
        withAnimation(.easeInOut(duration: 0.25)) { tabManager.close(tab) }
        focus = SidebarRows.focusAfterClose(at: index, remaining: shown.map(\.id))
    }

    private func closeOthers(than tab: BrowserTab) {
        withAnimation(.easeInOut(duration: 0.25)) {
            for other in shown where other !== tab { tabManager.close(other) }
        }
        focus = .tab(tab.id)
    }

    /// Up and Down while a row is lifted carry it one place.
    private func carry(_ direction: MoveCommandDirection) {
        guard var move = moving, let tab = shown.first(where: { $0.id == move.id }) else { return }
        let delta =
            switch direction {
            case .up: -1
            case .down: 1
            default: 0
            }
        guard delta != 0, move.carry(delta, count: shown.count) else { return }
        moving = move
        withAnimation(.easeInOut(duration: 0.2)) { tabManager.move(tab, toPosition: move.position) }
        focus = .tab(tab.id)
    }

    /// One place up or down at once, for the phone and VoiceOver.
    private func step(_ tab: BrowserTab, by delta: Int) {
        guard let index = shown.firstIndex(where: { $0 === tab }) else { return }
        var move = TabMove(id: tab.id, origin: index)
        guard move.carry(delta, count: shown.count) else { return }
        withAnimation(.easeInOut(duration: 0.2)) { tabManager.move(tab, toPosition: move.position) }
    }

    /// A page the person can keep: a normal tab with a page that is not a bookmark yet (as in All Tabs).
    private func canBookmark(_ tab: BrowserTab) -> Bool {
        !tab.isPrivate && tab.url != nil && !library.isBookmarked(tab.url) && !ProfileContext.current.isGuest
    }

    private func bookmark(_ tab: BrowserTab) {
        guard let url = tab.url, canBookmark(tab) else { return }
        _ = library.toggleBookmark(title: tab.displayTitle, url: url)
    }

    // MARK: The picture behind

    /// The focused tab's saved picture, in the dimmed area beside the panel, so a title can be
    /// checked against its page. The current tab's page is the one under the sidebar already, and a
    /// tab without a picture changes nothing there.
    @ViewBuilder
    private var picture: some View {
        if case .tab(let id) = focus, id != tabManager.selectedTab?.id,
            let tab = shown.first(where: { $0.id == id }), tab.url != nil, let snapshot = tab.snapshot
        {
            Image(uiImage: snapshot)
                .resizable()
                .scaledToFill()
                .frame(width: pictureWidth, height: pictureWidth * 9 / 16)
                .clipShape(RadiusToken.md.shape)
                .shadow(color: Theme.color(.scrimModal), radius: 30, y: 16)
                .padding(.leading, pictureLeading)
                .padding(.top, Self.pictureTop)
                .transition(.opacity)
                .id(id)
                .accessibilityHidden(true)
        }
    }

    /// Half a gutter past the panel: where the toolbar starts beside the wide sidebar (DESIGN.md,
    /// The toolbar: 1140 pt from x 700).
    private var pictureLeading: CGFloat {
        CGFloat(SidebarWidth.panelLeading + width.panel + SpacingToken.gutter.value / 2)
    }

    /// To the trailing safe area.
    private var pictureWidth: CGFloat {
        CGFloat(SpacingToken.canvasWidth.value - SpacingToken.safeSide.value) - pictureLeading
    }

    /// Under where the toolbar sits, a gutter below it.
    private static var pictureTop: CGFloat {
        CGFloat(SpacingToken.safeTop.value + SpacingToken.toolbarHeight.value + SpacingToken.gutter.value)
    }
}

/// A tab row's icon: the site's icon at 40 pt, the start page's house (the hand in a private tab).
private struct TabRowIcon: View {
    let tab: BrowserTab

    var body: some View {
        let size = CGFloat(SpacingToken.faviconRow.value)
        if let url = tab.url {
            FaviconView(url: url, size: size, allowsNetwork: !tab.isPrivate)
        } else {
            Image(systemName: tab.isPrivate ? TabSwitchWords.privateSymbol : "house.fill")
                .font(.body)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        }
    }
}

/// A sidebar row: 66 pt high, its content 28 pt inside a platter with the `lg` corner, so the icon
/// lines up with the safe area (DESIGN.md, Shapes and Layout). Nothing behind it at rest; the
/// current tab has the accent's 18% wash; focus is a light platter with dark content and a small
/// lift; a row lifted by Move lifts further. Rows sit on the panel's glass and draw none of their own.
struct SidebarRowStyle: ButtonStyle {
    var isCurrent = false
    var isLifted = false

    func makeBody(configuration: Configuration) -> some View {
        RowBody(configuration: configuration, isCurrent: isCurrent, isLifted: isLifted)
    }

    private struct RowBody: View {
        let configuration: ButtonStyleConfiguration
        let isCurrent: Bool
        let isLifted: Bool
        @Environment(\.isFocused) private var isFocused
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .font(.body)
                .foregroundStyle(isFocused ? Theme.color(.labelOnFocus) : Theme.color(.primary))
                .padding(.horizontal, RadiusToken.lg.radius)
                .frame(maxWidth: .infinity, minHeight: SpacingToken.rowHeight.value, alignment: .leading)
                .background {
                    if isFocused {
                        RadiusToken.lg.shape.fill(Color.white)
                    } else if isCurrent {
                        RadiusToken.lg.shape.fill(Theme.accent.opacity(FocusToken.selectedWash.value))
                    }
                }
                .shadow(
                    color: isFocused ? Theme.color(.scrimModal) : .clear, radius: isLifted ? 24 : 10,
                    y: isLifted ? 14 : 6
                )
                .scaleEffect(
                    configuration.isPressed ? 0.98 : isFocused && !reduceMotion ? (isLifted ? 1.03 : 1.015) : 1
                )
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isFocused)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isLifted)
                .contentShape(RadiusToken.lg.shape)
        }
    }
}
