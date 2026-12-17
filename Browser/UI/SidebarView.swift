//
//  SidebarView.swift
//  Browser
//
//  The sidebar (DESIGN.md, The sidebar; design stage 6b): a glass panel on the leading edge that
//  lists the open tabs, one side of the "N Tabs | Private N" switch at a time, in All Tabs' order
//  (`TabOrder`). Top to bottom: the profile (from the second profile on), the switch, New Tab, the
//  tab rows, and Bookmarks, Save for Later, History and Settings pinned at the bottom
//  (`SidebarRows`). The page
//  under it is dimmed; the focused tab's saved picture shows large there.
//
//  The panel is drawn as the TV app's sidebar looks, not made from it: tvOS's own sidebar is a
//  `TabView` style for an app's sections, and cannot list a browser's tabs with a held menu on each.
//  Its rows are the system's own list rows (`SystemRows`): the system draws the focus platter, and
//  the app only the resting content and the current tab's accent wash.
//
//  Holding Select on a tab row offers Close Tab first, then Close Other Tabs, Move, Add Bookmark,
//  Save for Later and Show All Tabs. Move lifts the row: Up and Down carry it, Select drops it, Back puts it back.
//  A phone cannot hold Select or press arrows on a screen, so the same items are accessibility
//  actions, with Move as Move Up and Move Down (docs/remote.md, The screen list).
//

import BrowserCore
import SwiftUI

struct SidebarView: View {
    let tabManager: TabManager
    let library: LibraryStore
    let width: SidebarWidth
    /// Read as the panel draws, not when the sidebar opens: Settings opened from the sidebar
    /// closes back to it, and a profile added, renamed or deleted there shows at once
    /// (docs/bugs/2026-12-17-open-sidebar-misses-new-profile.md).
    let profiles: Profiles
    /// Shows the tab and closes the sidebar.
    let onSelect: (BrowserTab) -> Void
    /// A new tab on the side shown: a private one on the Private side.
    let onNewTab: (_ isPrivate: Bool) -> Void
    /// Closes the sidebar and opens Bookmarks, History, Settings, the profile menu (`.profiles`)
    /// or All Tabs (`.tabs`).
    let onOpen: (BrowserAction) -> Void
    /// Save for Later from a tab row's held menu (`BrowserViewController.saveForLater`, which says
    /// so in a toast).
    let onSave: (String, URL) -> Void
    /// Back: the sidebar closes and focus goes to the toolbar beside it (DESIGN.md, The remote).
    let onBack: () -> Void

    @State private var side: TabSide
    @FocusState private var focus: SidebarRow?
    /// VoiceOver starts on the current tab, as focus does (`accessibilityDefaultFocus`).
    @AccessibilityFocusState private var spokenFocus: SidebarRow?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// A row's symbol column grows with the text: at XXXL a fixed 40 points let the glyph touch its
    /// label (design check of stage 7 part B).
    @ScaledMetric(relativeTo: .body) private var symbolColumn = SpacingToken.faviconRow.value
    /// The row Move lifted, while it is carried.
    @State private var moving: TabMove?
    @State private var hintShown = false
    /// Where focus starts when the sidebar puts it there itself.
    private let openingFocus: SidebarRow
    /// False when a Left press opened the sidebar: the browser then puts focus on the row nearest,
    /// by height, to where the press came from (`SidebarEntry`), and the sidebar moves it nowhere,
    /// so it lands once, with no stop on the current tab's row first.
    private let focusesOpeningRow: Bool

    init(
        tabManager: TabManager, library: LibraryStore, width: SidebarWidth, profiles: Profiles,
        onSelect: @escaping (BrowserTab) -> Void, onNewTab: @escaping (_ isPrivate: Bool) -> Void,
        onOpen: @escaping (BrowserAction) -> Void, onSave: @escaping (String, URL) -> Void,
        onBack: @escaping () -> Void, focusesOpeningRow: Bool = true
    ) {
        self.tabManager = tabManager
        self.library = library
        self.width = width
        self.profiles = profiles
        self.onSelect = onSelect
        self.onNewTab = onNewTab
        self.onOpen = onOpen
        self.onSave = onSave
        self.onBack = onBack
        self.focusesOpeningRow = focusesOpeningRow
        let opening = SidebarRows.opening(order: tabManager.order, current: tabManager.selectedTab?.id)
        _side = State(initialValue: opening.side)
        openingFocus = opening.focus
    }

    private var isPrivateSide: Bool { side == .private }
    /// The active profile, nil for Guest; drawn only when `showsProfile`.
    private var profile: Profile? { profiles.active }
    private var showsProfile: Bool {
        SidebarRows.showsProfile(profileCount: profiles.list.profiles.count, isGuest: profiles.isGuest)
    }
    /// Rows slide to their places, or are put there at once under Reduce Motion (stage 7 audit, M3).
    private var motion: MotionPolicy { MotionPolicy(reduceMotion: reduceMotion) }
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
                isShown: $hintShown, overPage: true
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
        // Play/Pause is the browser's: the cycle's last step returns to the page, and a row being
        // carried stays where it was carried to.
        .onExitCommand(perform: back)
        .onMoveCommand(perform: carry)
        .onAppear {
            // A tab row takes focus once the list has scrolled to it (`tabList`).
            switch openingFocus {
            case .tab: break
            default: if focusesOpeningRow { focus = openingFocus }
            }
            if TeachingHintStore.takeFirstTime(.holdToCloseInSidebar) { withAnimation { hintShown = true } }
            // `-WBTestMove sidebar`: Move on the current tab's row, as its held menu would; the UI
            // tests cannot open a held menu (docs/testing.md).
            if TestMode.move == "sidebar", moving == nil, shown.count > 1, let current = tabManager.selectedTab,
                let index = shown.firstIndex(where: { $0 === current })
            {
                moving = TabMove(id: current.id, origin: index)
            }
        }
    }

    /// Back drops a carried row where it is now, as the Home Screen keeps an app where it was carried
    /// (owner, 2026-11-15); otherwise it closes the sidebar.
    private func back() {
        if let move = moving {
            moving = nil
            focus = .tab(move.id)
        } else {
            onBack()
        }
    }

    // MARK: The panel

    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsProfile {
                RowGroup(rows: 1, inset: width.inset) { profileRow }
                    .padding(.bottom, SpacingToken.md.value)
            }
            sideSwitch
                .padding(.horizontal, SpacingToken.lg.value)
                .padding(.bottom, SpacingToken.md.value)
            RowGroup(rows: 1, inset: width.inset) { newTabRow }
            tabList
            Rectangle()
                .fill(Theme.color(.hairline))
                .frame(width: width.content, height: 1)
                .padding(.leading, width.inset)
                .padding(.vertical, SpacingToken.md.value)
                .accessibilityHidden(true)
            RowGroup(rows: 4, inset: width.inset, below: CGFloat(SpacingToken.safeTop.value)) {
                pinnedRow(.bookmarks, "Bookmarks", "book", identifier: "sidebar.bookmarks")
                pinnedRow(.savedForLater, SavedPagesWords.title, "eyeglasses", identifier: "sidebar.savedForLater")
                pinnedRow(.history, "History", "clock", identifier: "sidebar.history")
                pinnedRow(.settings, "Settings", "gearshape", identifier: "sidebar.settings")
            }
        }
        .padding(.vertical, SidebarWidth.panelTop)
        // The first row (the switch, or the profile) on the toolbar's centre line, as iPadOS's
        // Safari keeps its sidebar's top controls: 66 pt from y 72, like the toolbar's controls.
        .padding(.top, SpacingToken.md.value)
        .frame(
            width: width.panel, height: SpacingToken.canvasHeight.value - 2 * SidebarWidth.panelTop, alignment: .top
        )
        // The chrome's glass over a page (`chromeSurface`: the one tint, its edge, opaque under
        // Reduce Transparency), the private one on the Private side. It is a layer
        // behind the rows, not an effect on them: with the rows inside the glass, the held menu
        // lifted the system's copy of a row and left the row itself drawn too, so its title showed
        // twice (simulator, 2026-11-14).
        .background {
            Color.clear.chromeSurface(RadiusToken.xl.shape, isPrivate: isPrivateSide)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(isPrivateSide ? Text("Sidebar, Private") : Text("Sidebar"))
    }

    private var sideSwitch: some View {
        SegmentSwitch(
            segments: [
                SwitchSegment(
                    id: TabSide.normal, title: TabSwitchWords.normal(tabManager.order.count(on: .normal)),
                    identifier: "sidebar.side.normal",
                    shortTitle: TabSwitchWords.short(tabManager.order.count(on: .normal))),
                SwitchSegment(
                    id: TabSide.private, title: TabSwitchWords.private(tabManager.order.count(on: .private)),
                    identifier: "sidebar.side.private", systemImage: TabSwitchWords.privateSymbol,
                    shortTitle: TabSwitchWords.short(tabManager.order.count(on: .private))),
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
                .accessibilityHidden(true)
                Text(verbatim: profileName).lineLimit(1)
                Spacer(minLength: SpacingToken.sm.value)
                Image(systemName: "chevron.forward").font(.callout).opacity(0.6).accessibilityHidden(true)
            }
        }
        .disabled(moving != nil)
        .focused($focus, equals: .profile)
        .accessibilityLabel(Text(String(localized: "profiles.menu.label", defaultValue: "Profile: \(profileName)")))
        .accessibilityIdentifier("sidebar.profile")
    }

    private var profileName: String {
        profile?.name ?? String(localized: "profiles.guest", defaultValue: "Guest")
    }

    /// The avatar's circle, in the icons' 40 pt column: a system row is 66 pt and keeps its content
    /// inside its own padding, so a larger picture was cut off.
    private static var avatarSize: CGFloat { CGFloat(SpacingToken.faviconRow.value) }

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
            case .savedForLater: onOpen(.savedForLater)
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
        .disabled(moving != nil)
        .focused($focus, equals: row)
        .accessibilityIdentifier(identifier)
    }

    /// A row's leading symbol, in the icon's 40 pt column so every title starts on one line.
    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.body)
            .frame(width: symbolColumn)
            .accessibilityHidden(true)
    }

    /// The current tab's wash: the accent at 18%, in the shape of the system's focus platter, a
    /// capsule (`SelectedWash`, with its outline under Increase Contrast).
    private static var wash: some View { SelectedWash(shape: Capsule()) }

    /// The space between a row's icon and its title.
    private static var labelGap: CGFloat { CGFloat(SpacingToken.md.value + SpacingToken.xs.value) }

    // MARK: The tab rows

    private var tabList: some View {
        ScrollViewReader { scroller in
            tabRows
                // The list builds only the rows near the screen: with a long list the current tab's
                // row did not exist yet when focus was asked for, and focus fell back to the switch
                // (docs/bugs/2026-11-15-sidebar-focus-misses-far-current-tab.md). Scroll to it first,
                // then focus it, as All Tabs does.
                .onAppear {
                    guard case .tab(let id) = openingFocus else { return }
                    scroller.scrollTo(id, anchor: .center)
                    guard focusesOpeningRow else { return }
                    DispatchQueue.main.async { focus = openingFocus }
                }
        }
    }

    private var tabRows: some View {
        List {
            ForEach(shown) { tab in
                tabRow(tab)
                    .focused($focus, equals: .tab(tab.id))
                    .accessibilityFocused($spokenFocus, equals: .tab(tab.id))
                    // The current tab's accent wash, behind the row, while focus is elsewhere: under
                    // the system's platter it tinted the focused row pale blue, where the focus look
                    // is the light platter (design check of stage 6b; DESIGN.md, Focus).
                    .listRowBackground(
                        tab.id == tabManager.selectedTab?.id && focus != .tab(tab.id)
                            ? Self.wash : nil)
            }
        }
        .modifier(SystemRows(inset: width.inset))
        // The gap the list leaves between its own rows, above the first as well.
        .padding(.top, SystemRows.rowGap)
        .focusSection()
        .defaultFocus($focus, openingFocus)
        .accessibilityDefaultFocus($spokenFocus, openingFocus)
        // Room under the last row for the focused platter's shadow, down to the divider, so the rows
        // stay where they are, and the shadow fades out over that room: the list cut it off in a
        // hard band at the pinned block, plain to see in Light (design review, 2026-11-16).
        .contentMargins(.bottom, Self.shadowRoom, for: .scrollContent)
        .frame(maxHeight: .infinity)
        .mask {
            // A mask reads only alpha: any opaque colour.
            VStack(spacing: 0) {
                Rectangle()
                LinearGradient(
                    colors: [Theme.color(.primary), Theme.color(.primary).opacity(0)], startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: Self.shadowRoom)
            }
        }
        .padding(.bottom, -Self.shadowRoom)
    }

    private static var shadowRoom: CGFloat { CGFloat(SpacingToken.md.value) }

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
            if canSave(tab) {
                Button {
                    save(tab)
                } label: {
                    Label("Save for Later", systemImage: "eyeglasses")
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
        .modifier(OptionalAction(title: Text("Save for Later"), isOn: canSave(tab)) { save(tab) })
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
                .symbolEffect(.rotate, isActive: !reduceMotion)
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
        withAnimation(motion.animation(.easeInOut(duration: 0.25))) { tabManager.close(tab) }
        focus = SidebarRows.focusAfterClose(at: index, remaining: shown.map(\.id))
    }

    private func closeOthers(than tab: BrowserTab) {
        withAnimation(motion.animation(.easeInOut(duration: 0.25))) {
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
        withAnimation(motion.animation(.easeInOut(duration: 0.2))) { tabManager.move(tab, toPosition: move.position) }
        focus = .tab(tab.id)
    }

    /// One place up or down at once, for the phone and VoiceOver.
    private func step(_ tab: BrowserTab, by delta: Int) {
        guard let index = shown.firstIndex(where: { $0 === tab }) else { return }
        var move = TabMove(id: tab.id, origin: index)
        guard move.carry(delta, count: shown.count) else { return }
        withAnimation(motion.animation(.easeInOut(duration: 0.2))) { tabManager.move(tab, toPosition: move.position) }
    }

    /// A page the person can keep: a normal tab with a page that is not a bookmark yet (as in All Tabs).
    private func canBookmark(_ tab: BrowserTab) -> Bool {
        !tab.isPrivate && tab.url != nil && !library.isBookmarked(tab.url) && !ProfileContext.current.isGuest
    }

    private func bookmark(_ tab: BrowserTab) {
        guard let url = tab.url, canBookmark(tab) else { return }
        _ = library.toggleBookmark(title: tab.displayTitle, url: url)
    }

    /// A page to keep for later: a normal tab with a web page that is not saved yet (as in All
    /// Tabs). A private tab's page is saved only from its own Share menu.
    private func canSave(_ tab: BrowserTab) -> Bool {
        !tab.isPrivate && PageQRCode.payload(for: tab.url) != nil && !library.isSaved(tab.url)
            && !ProfileContext.current.isGuest
    }

    private func save(_ tab: BrowserTab) {
        guard let url = tab.url, canSave(tab) else { return }
        onSave(tab.displayTitle, url)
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

/// The sidebar's rows are the system's own list rows (DESIGN.md, Focus: the system's focus effects).
/// The system draws the focus platter and its lift, and the copy it lifts under a held menu; the
/// app draws only the resting content and the current tab's accent wash. A row drawn by hand lost
/// its platter when the held menu took focus, and the system's lifted copy then showed its title a
/// second time beside it (simulator, 2026-11-14).
private struct SystemRows: ViewModifier {
    /// The panel's padding on each side of its content.
    let inset: CGFloat

    func body(content: Content) -> some View {
        content
            .listStyle(.plain)
            // A list row puts its content 20 pt inside its platter (measured in the tvOS 27.2
            // simulator), so the list sits that much outside the content and every glyph starts on
            // the content edge, the safe area.
            .padding(.horizontal, inset - Self.rowContentInset)
            .font(.body)
    }

    static let rowContentInset: CGFloat = 20
    /// The space a plain list leaves between two rows, measured the same way.
    static let rowGap: CGFloat = 14
}

/// Rows that never scroll (New Tab, the profile, the pinned block): a list of the system's rows of
/// a fixed height, so the tab list between them takes the rest.
private struct RowGroup<Content: View>: View {
    let rows: Int
    let inset: CGFloat
    /// Body's line, grown with Larger Text: a row is 66 points at the default size and grows by what
    /// its line grows, so the fixed group no longer cuts off its rows at the accessibility sizes
    /// (stage 7 audit, T4).
    @ScaledMetric(relativeTo: .body) private var line = TextStyleToken.body.lineHeight
    /// Room the list reaches past its rows, above and below, for the focused platter's lift, which
    /// the list would otherwise cut off. It overlaps what is around the group, so the rows stay where
    /// they are. The pinned block's list reaches out over the bottom safe area: stopping near it,
    /// tvOS drew Settings dimmed and cut its platter off (27.2 simulator, 2026-11-14; why is not
    /// known, and room past the top of the profile row dimmed that row instead).
    var above: CGFloat = SystemRows.rowGap / 2
    var below: CGFloat = SystemRows.rowGap / 2
    @ViewBuilder let content: Content

    var body: some View {
        List { content }
            .modifier(SystemRows(inset: inset))
            .scrollDisabled(true)
            .contentMargins(.top, above, for: .scrollContent)
            .contentMargins(.bottom, below, for: .scrollContent)
            .frame(height: rowHeight * CGFloat(rows) + SystemRows.rowGap * CGFloat(rows - 1) + above + below)
            .padding(.top, -above)
            .padding(.bottom, -below)
    }

    private var rowHeight: CGFloat {
        CGFloat(SpacingToken.rowHeight.value) + max(0, line - CGFloat(TextStyleToken.body.lineHeight))
    }
}
