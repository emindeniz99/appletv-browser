//
//  LibraryViews.swift
//  Browser
//
//  Tab switcher, bookmarks and history panels.
//

import BrowserCore
import SwiftUI
import UIKit

// MARK: - Tabs

/// All Tabs (DESIGN.md, All Tabs): a grid of page cards, four to a row, one side of the
/// "N Tabs | Private N" switch at a time. Focus opens on the current tab's card. Select opens a tab;
/// holding Select offers Close Tab first, then Close Other Tabs, Add Bookmark and Save for Later. Play/Pause
/// returns to the page. No swipe closes a card and no close button shows on focus: a hold teaches
/// itself the first time the screen opens ("Hold Select to close a tab").
struct TabSwitcherView: View {
    let tabManager: TabManager
    let library: LibraryStore
    let onSelect: (BrowserTab) -> Void
    /// A new tab on the side being shown: a private one on the private side.
    let onNewTab: (_ isPrivate: Bool) -> Void
    let onReopen: () -> Void
    /// Save for Later from a card's held menu (`BrowserViewController.saveForLater`).
    let onSave: (String, URL) -> Void
    let dismiss: () -> Void

    @State private var side: TabSide
    @FocusState private var focusedCard: UUID?
    /// The card focus was last on: Down from the header comes back to it, as a tvOS shelf
    /// remembers the item you left (focus audit, 2026-11-16: it went to the current tab's card).
    @State private var lastCard: UUID?
    /// VoiceOver starts on the current tab's card too (`accessibilityDefaultFocus`).
    @AccessibilityFocusState private var spokenCard: UUID?
    @State private var confirmCloseAll = false
    @State private var hintShown = false
    /// The phone remote's Back closes a panel through the dismiss registered under this
    /// (`PanelDismissals`).
    @State private var dismissalID = UUID()
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Closing a card slides the others into its place, or puts them there at once under Reduce Motion.
    private var closing: Animation? { MotionPolicy(reduceMotion: reduceMotion).animation(.easeInOut(duration: 0.25)) }

    init(
        tabManager: TabManager, library: LibraryStore, onSelect: @escaping (BrowserTab) -> Void,
        onNewTab: @escaping (_ isPrivate: Bool) -> Void, onReopen: @escaping () -> Void,
        onSave: @escaping (String, URL) -> Void, dismiss: @escaping () -> Void
    ) {
        self.tabManager = tabManager
        self.library = library
        self.onSelect = onSelect
        self.onNewTab = onNewTab
        self.onReopen = onReopen
        self.onSave = onSave
        self.dismiss = dismiss
        _side = State(initialValue: tabManager.order.openingSide(current: tabManager.selectedTab?.id))
    }

    private var isPrivateSide: Bool { side == .private }
    private var shown: [BrowserTab] { tabManager.tabs(on: side) }
    /// The card left, while it is still on this side.
    private var rememberedCard: UUID? {
        shown.contains { $0.id == lastCard } ? lastCard : nil
    }

    /// Where focus starts: the current tab's card when it is on this side, else the first card.
    private var startCard: UUID? {
        let current = tabManager.selectedTab?.id
        return shown.contains { $0.id == current } ? current : shown.first?.id
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            (isPrivateSide ? Theme.color(.surfacePrivate) : Theme.backdrop).ignoresSafeArea()
            // The one panel style: the title on the safe area's top leading corner, the controls
            // trailing on its line, the grid under it on the full 1760 pt.
            PanelLayout(title: Text("All Tabs"), width: .full, accessory: { headerControls }, content: { content })
            HintToast(
                text: "Hold Select to close a tab", spoken: String(localized: "Hold Select to close a tab"),
                isShown: $hintShown
            )
            .padding(.bottom, StartPageGrid.safeTop)
        }
        .onExitCommand(perform: dismiss)
        .onPlayPauseCommand(perform: dismiss)
        .onAppear {
            PanelDismissals.add(dismissalID, dismiss)
            if TeachingHintStore.takeFirstTime(.holdToCloseInAllTabs) { withAnimation { hintShown = true } }
        }
        .onDisappear { PanelDismissals.remove(dismissalID) }
        .alert(closeAllTitle, isPresented: $confirmCloseAll) {
            Button(closeAllName, role: .destructive) {
                tabManager.closeAll(on: side)
                dismiss()
            }
            .accessibilityIdentifier("tabs.closeAllConfirm.destructive")
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: Header

    private var headerControls: some View {
        HStack(spacing: 30) {
            SegmentSwitch(
                segments: [
                    SwitchSegment(
                        id: TabSide.normal, title: TabSwitchWords.normal(tabManager.order.count(on: .normal)),
                        identifier: "tabs.side.normal",
                        shortTitle: TabSwitchWords.short(tabManager.order.count(on: .normal))),
                    SwitchSegment(
                        id: TabSide.private, title: TabSwitchWords.private(tabManager.order.count(on: .private)),
                        identifier: "tabs.side.private", systemImage: TabSwitchWords.privateSymbol,
                        shortTitle: TabSwitchWords.short(tabManager.order.count(on: .private))),
                ], selection: $side)
            Button {
                onNewTab(isPrivateSide)
            } label: {
                Label("New Tab", systemImage: "plus").lineLimit(1).fixedSize()
            }
            .accessibilityIdentifier("tabs.newTab")
            Menu {
                Button {
                    onReopen()
                } label: {
                    Label("Reopen Closed Tab", systemImage: "arrow.uturn.backward")
                }
                .disabled(isPrivateSide || tabManager.recentlyClosed.isEmpty)
                Button(role: .destructive) {
                    confirmCloseAll = true
                } label: {
                    Label(closeAllName, systemImage: "xmark")
                }
                .disabled(shown.isEmpty)
            } label: {
                Label("More", systemImage: "ellipsis").lineLimit(1).fixedSize()
            }
            .accessibilityLabel("More")
            // A phone cannot open the system's menu (activating it does nothing), so its two items are
            // accessibility actions too, which the phone lists under More (docs/remote.md).
            .modifier(
                OptionalAction(title: Text(closeAllName), isOn: !shown.isEmpty) { confirmCloseAll = true }
            )
            .modifier(
                OptionalAction(
                    title: Text("Reopen Closed Tab"), isOn: !isPrivateSide && !tabManager.recentlyClosed.isEmpty,
                    action: onReopen)
            )
            .accessibilityIdentifier("tabs.more")
        }
    }

    /// What Close All closes, said in the button: "Close All 2 Tabs", or "Close All Private Tabs" on the
    /// private side.
    private var closeAllName: String {
        isPrivateSide
            ? String(localized: "Close All Private Tabs") : String(localized: "Close All \(shown.count) Tabs")
    }

    private var closeAllTitle: LocalizedStringKey {
        isPrivateSide ? "Close all private tabs?" : "Close all tabs?"
    }

    // MARK: Cards

    @ViewBuilder
    private var content: some View {
        if shown.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Spacer()
                Label("Private Browsing", systemImage: "hand.raised.fill").font(.title3)
                Text("Pages in this tab leave no history, cookies or saved tabs.")
                    .font(.body).foregroundStyle(Theme.color(.secondary))
                Spacer()
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .accessibilityElement(children: .combine)
        } else {
            ScrollViewReader { scroller in
                ScrollView {
                    LazyVGrid(
                        columns: StartPageGrid.columns(.pageCard, typeSize), alignment: .leading,
                        spacing: StartPageGrid.gutter
                    ) {
                        ForEach(shown) { tab in
                            TabCard(
                                tab: tab, isCurrent: tab.id == tabManager.selectedTab?.id,
                                canBookmark: canBookmark(tab), canSave: canSave(tab), onOpen: { onSelect(tab) },
                                onClose: { close(tab) }, onCloseOthers: { closeOthers(than: tab) },
                                onBookmark: { bookmark(tab) }, onSave: { save(tab) }
                            )
                            .focused($focusedCard, equals: tab.id)
                            .accessibilityFocused($spokenCard, equals: tab.id)
                            .transition(.asymmetric(insertion: .opacity, removal: .opacity))
                        }
                    }
                    .padding(.vertical, StartPageGrid.titleGap)
                }
                // Let the focused card's lift draw past the scroll view's sides and foot, but not over
                // the header: scrolled up, the cards covered the title and the switch.
                .scrollClipDisabled()
                .mask {
                    Rectangle().padding(.horizontal, -StartPageGrid.safeSide).padding(.bottom, -StartPageGrid.safeTop)
                }
                .focusSection()
                .defaultFocus($focusedCard, rememberedCard ?? startCard, priority: .userInitiated)
                .onChange(of: focusedCard) { _, card in
                    if let card { lastCard = card }
                }
                .accessibilityDefaultFocus($spokenCard, startCard)
                // The grid is lazy: past 12 tabs the current tab's card is not made until the grid
                // scrolls to it, and focus cannot open on a card that does not exist
                // (docs/bugs/2026-11-14-held-menu-rows-missing.md). Scroll first, then focus it.
                .onAppear {
                    guard let startCard else { return }
                    scroller.scrollTo(startCard, anchor: .center)
                    DispatchQueue.main.async { focusedCard = startCard }
                }
            }
        }
    }

    /// Closes `tab`, and keeps focus in the grid on the card that takes its place (the last card
    /// when it was the last).
    private func close(_ tab: BrowserTab) {
        guard let index = shown.firstIndex(where: { $0 === tab }) else { return }
        withAnimation(closing) { tabManager.close(tab) }
        let rest = shown
        guard !rest.isEmpty else {
            // The last card of the private side: back to the tabs that are left.
            side = tabManager.tabs(on: .normal).isEmpty ? side : .normal
            focusedCard = startCard
            return
        }
        focusedCard = rest[min(index, rest.count - 1)].id
    }

    private func closeOthers(than tab: BrowserTab) {
        withAnimation(closing) {
            for other in shown where other !== tab { tabManager.close(other) }
        }
        focusedCard = tab.id
    }

    /// A page the person can keep: a normal tab with a page that is not a bookmark yet. A private
    /// tab leaves nothing behind unless the person bookmarks it from its own page.
    private func canBookmark(_ tab: BrowserTab) -> Bool {
        !tab.isPrivate && tab.url != nil && !library.isBookmarked(tab.url)
            && !ProfileContext.current.isGuest
    }

    private func bookmark(_ tab: BrowserTab) {
        guard let url = tab.url, canBookmark(tab) else { return }
        _ = library.toggleBookmark(title: tab.displayTitle, url: url)
    }

    /// A web page of a normal tab that is not saved for later yet, as `canBookmark`.
    private func canSave(_ tab: BrowserTab) -> Bool {
        !tab.isPrivate && PageQRCode.payload(for: tab.url) != nil && !library.isSaved(tab.url)
            && !ProfileContext.current.isGuest
    }

    private func save(_ tab: BrowserTab) {
        guard let url = tab.url, canSave(tab) else { return }
        onSave(tab.displayTitle, url)
    }
}

/// A page card (DESIGN.md, Layout: 410 × 231 with its title under it): the page's picture, else its
/// site's colour and icon, the system's lift on the picture alone. The current tab has an accent dot
/// before its title and nothing else: it does not grow and has no outline. A private tab's card is
/// the same card, on the private side; it carries no badge and its picture is not tinted.
private struct TabCard: View {
    let tab: BrowserTab
    let isCurrent: Bool
    let canBookmark: Bool
    let canSave: Bool
    let onOpen: () -> Void
    let onClose: () -> Void
    let onCloseOthers: () -> Void
    let onBookmark: () -> Void
    let onSave: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: StartPageGrid.cardTitleGap) {
                art
                    .frame(
                        width: StartPageGrid.width(.pageCard, typeSize), height: StartPageGrid.pageCardHeight(typeSize)
                    )
                    .clipShape(RadiusToken.md.shape)
                    .surfaceEdge(RadiusToken.md.shape)
                    // The system's lift and highlight on the card alone; the title stays put.
                    .contentShape(.hoverEffect, RadiusToken.md.shape)
                    .hoverEffectDisabled()
                    .hoverEffect(.highlight)
                HStack(spacing: 12) {
                    if isCurrent {
                        Circle().fill(Theme.accent).frame(width: 12, height: 12)
                            .accessibilityHidden(true)
                    }
                    Text(tab.displayTitle).font(.caption).lineLimit(1)
                }
                .frame(width: StartPageGrid.width(.pageCard, typeSize), alignment: .leading)
            }
        }
        .buttonStyle(.borderless)
        // What holding Select offers, as the system's own menu...
        .contextMenu {
            Button(role: .destructive, action: onClose) {
                Label("Close Tab", systemImage: "xmark")
            }
            Button(action: onCloseOthers) {
                Label("Close Other Tabs", systemImage: "xmark.square")
            }
            if canBookmark {
                Button(action: onBookmark) {
                    Label("Add Bookmark", systemImage: "book")
                }
            }
            if canSave {
                Button(action: onSave) {
                    Label("Save for Later", systemImage: "eyeglasses")
                }
            }
        }
        // ...and the same as accessibility actions, which VoiceOver lists and the phone remote
        // presses: a phone cannot hold Select (docs/remote.md, The screen list).
        // SwiftUI lists the last one first, so these are declared in the menu's order backwards.
        .modifier(OptionalAction(title: Text("Save for Later"), isOn: canSave, action: onSave))
        .modifier(OptionalAction(title: Text("Add Bookmark"), isOn: canBookmark, action: onBookmark))
        .accessibilityAction(named: Text("Close Other Tabs"), onCloseOthers)
        .accessibilityAction(named: Text("Close Tab"), onClose)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("tabs.card")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    private var art: some View {
        ZStack {
            if let snapshot = tab.snapshot, tab.url != nil {
                Image(uiImage: snapshot).resizable().scaledToFill().accessibilityHidden(true)
            } else if let url = tab.url {
                Theme.color(SiteMonogram.of(host: URLResolver.displayHost(url)).background)
                FaviconView(url: url, size: 96, allowsNetwork: !tab.isPrivate)
            } else {
                // A card with no page yet. In Light a white card on `neutral` is a blank slab, so it
                // takes `surface-raised-2` there (design stage 7 review).
                Theme.color(scheme == .light ? .surfaceRaised2 : .surfaceRaised)
                Image(systemName: tab.isPrivate ? "hand.raised.fill" : "house.fill")
                    .font(.title2).foregroundStyle(Theme.color(.secondary))
                    .accessibilityHidden(true)
            }
        }
    }
}

/// An accessibility action that is there only while it applies (All Tabs' cards, the sidebar's rows,
/// a carried tile's Move Left and Move Right).
///
/// The condition is inside the actions, never around the view. As `if isOn { content.… } else {
/// content }` it gave the view another identity whenever `isOn` changed, so a tile whose Move Left
/// came or went (places 1 and 2) or whose Move Right did (the last two) was built again instead of
/// moved: it faded in place where the others slid (owner, on the TV, 2026-11-15). `mise run
/// lint:conditional-modifier` refuses that shape.
struct OptionalAction: ViewModifier {
    let title: Text
    let isOn: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        content.accessibilityActions {
            if isOn { Button(action: action) { title } }
        }
    }
}

// MARK: - Bookmarks

struct BookmarksView: View {
    let library: LibraryStore
    let onOpen: (URL) -> Void
    let dismiss: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The hint line shows the first time Bookmarks opens in this profile only (`TeachingHint`).
    @State private var showsHint = false
    /// Move on a bookmark (DESIGN.md, Edit in place).
    @State private var carry = TileCarry()
    /// Which tile has focus, so a carried tile keeps it as it moves (`carriedTile`).
    @FocusState private var focusedTile: UUID?

    var body: some View {
        PanelContainer(title: "Bookmarks", dismiss: dismiss) {
            if library.bookmarks.isEmpty {
                emptyState(
                    icon: "book", title: "No Bookmarks", text: "Choose Add Bookmark in Share to keep a page here.")
            } else {
                ScrollView {
                    // Favorites, the bookmarks the start page shows, in a section of their own rather
                    // than marked with a star on a shared grid (design check of stage 4).
                    VStack(alignment: .leading, spacing: StartPageGrid.titleGap) {
                        section("Favorites", library.bookmarks.filter(\.isFavorite))
                        section("Bookmarks", library.bookmarks.filter { !$0.isFavorite })
                    }
                    .padding(.vertical, StartPageGrid.titleGap)
                    // Under the grid, inside the scroll view: outside it, the grid's last rows drew
                    // over it at the larger text sizes (design stage 7 review).
                    if showsHint {
                        Text("Press and hold a bookmark for more options.")
                            .font(.caption2)
                            .foregroundStyle(Theme.color(.secondary))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, StartPageGrid.gutter)
                            .padding(.bottom, StartPageGrid.gutter)
                    }
                }
                .scrollClipDisabled()
                .onAppear { showsHint = TeachingHintStore.takeFirstTime(.holdForBookmarkOptions) }
                .onDisappear { carry.drop() }
            }
        }
    }

    /// One section's tiles as Move's grid (`TileCarry`): a tile moves among its own section, the
    /// favourites through `moveFavorite` (the start page's order), the others through `moveBookmark`.
    private func grid(favorites: Bool) -> TileCarry.Grid {
        let library = library
        return TileCarry.Grid(
            ids: { library.bookmarks.filter { $0.isFavorite == favorites }.map(\.id) },
            columns: StartPageGrid.columns(.siteTile, typeSize).count,
            title: { id in library.bookmarks.first { $0.id == id }?.tileTitle ?? "" },
            place: { id, place in
                _ =
                    favorites
                    ? library.moveFavorite(id, to: place, carrying: true)
                    : library.moveBookmark(id, to: place, carrying: true)
            },
            dropped: { library.dropped() })
    }

    /// A titled grid of bookmarks; nothing when there are none.
    @ViewBuilder
    private func section(_ title: LocalizedStringKey, _ bookmarks: [Bookmark]) -> some View {
        if !bookmarks.isEmpty {
            let isFavorites = bookmarks[0].isFavorite
            SectionHeader(title: title)
            // The shared cell (DESIGN.md, Layout): the start page's six 260 pt columns.
            LazyVGrid(
                columns: StartPageGrid.columns(.siteTile, typeSize),
                alignment: .leading, spacing: StartPageGrid.gutter
            ) {
                ForEach(Array(bookmarks.enumerated()), id: \.element.id) { index, bookmark in
                    SiteTile(
                        title: bookmark.tileTitle, url: bookmark.url,
                        subtitle: URLResolver.displayHost(bookmark.url), icon: bookmark.icon,
                        isLifted: carry.isLifted(bookmark.id)
                    ) {
                        if carry.isLifted(bookmark.id) {
                            carry.drop()
                        } else {
                            onOpen(bookmark.url)
                        }
                    }
                    .contextMenu {
                        Button {
                            library.toggleFavorite(bookmark)
                        } label: {
                            Label(
                                bookmark.isFavorite ? "Remove from Start Page" : "Show on Start Page",
                                systemImage: bookmark.isFavorite ? "star.slash" : "star")
                        }
                        // Move replaces Move to Front, as on the start page (DESIGN.md, Edit in place).
                        if bookmarks.count > 1 {
                            Button {
                                carry.lift(bookmark.id, in: grid(favorites: isFavorites))
                            } label: {
                                Label("Move", systemImage: "arrow.up.and.down.and.arrow.left.and.right")
                            }
                        }
                        Button(role: .destructive) {
                            library.remove(bookmark)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                    .carriedTile(
                        bookmark.id, carry: carry, grid: { grid(favorites: isFavorites) }, count: bookmarks.count,
                        index: index, focus: $focusedTile)
                }
            }
            .padding(.bottom, StartPageGrid.titleGap)
            .onAppear {
                // `-WBTestMove bookmarks`: the UI tests cannot open a held menu (docs/testing.md).
                if TestMode.move == "bookmarks", !isFavorites, !carry.isCarrying, bookmarks.count > 1 {
                    carry.lift(bookmarks[0].id, in: grid(favorites: false))
                }
            }
        }
    }
}

// MARK: - Save for Later

/// Save for Later (DESIGN.md, Panels and Settings; Safari's Reading List): the saved pages, newest
/// saved first, on the search screen's cards in the leading 1160 pt column, as History lists its
/// visits. An unread page has the accent dot; Show Unread hides the read ones, as Safari's
/// Reading List does. Select opens the page and marks it read; holding Select offers Mark as Read
/// or Mark as Unread, and Remove from Save for Later, which VoiceOver and the phone get as actions.
struct SavedForLaterView: View {
    let library: LibraryStore
    let onOpen: (URL) -> Void
    let dismiss: () -> Void

    @State private var unreadOnly = false

    private var shown: [SavedPage] { unreadOnly ? library.savedPages.unread : library.savedPages.pages }

    var body: some View {
        PanelContainer(title: SavedPagesWords.title, width: .list, dismiss: dismiss) {
            if !library.savedPages.pages.isEmpty {
                Button {
                    unreadOnly.toggle()
                } label: {
                    Label(unreadOnly ? "Show All" : "Show Unread", systemImage: "line.3.horizontal.decrease")
                        .lineLimit(1).fixedSize()
                }
                .accessibilityIdentifier("saved.filter")
            }
        } content: {
            if !shown.isEmpty {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        ForEach(shown) { page in
                            row(page)
                        }
                    }
                    .frame(width: CGFloat(SpacingToken.listColumn.value), alignment: .leading)
                    .padding(.vertical, SpacingToken.lg.value)
                }
                .scrollClipDisabled()
            }
        }
        .overlay {
            if library.savedPages.pages.isEmpty {
                emptyState(
                    icon: "eyeglasses", title: "No Saved Pages",
                    text: "Choose Save for Later in Share to keep a page here to read or watch later.")
            } else if shown.isEmpty {
                emptyState(icon: "eyeglasses", title: "No Unread Pages", text: "You have read every page you saved.")
            }
        }
    }

    private func row(_ page: SavedPage) -> some View {
        SiteRowCard(url: page.url, title: page.title) {
            onOpen(page.url)
        } trailing: {
            if !page.isRead {
                Circle().fill(Theme.accent).frame(width: 14, height: 14)
                    .accessibilityLabel(Text("Unread"))
            }
        }
        .contextMenu {
            Button {
                library.setSavedRead(!page.isRead, id: page.id)
            } label: {
                Label(
                    page.isRead ? "Mark as Unread" : "Mark as Read",
                    systemImage: page.isRead ? "circle.fill" : "circle")
            }
            // The words Share and the start page's shelf use for the same act (design review,
            // 2026-11-16): the page leaves a list, nothing of it is deleted, and the TV app says
            // Remove from Up Next the same way.
            Button(role: .destructive) {
                library.removeSaved(ids: [page.id])
            } label: {
                Label("Remove from Save for Later", systemImage: "eyeglasses.slash")
            }
        }
        // The same items for VoiceOver and the phone, which cannot hold Select; declared backwards,
        // as SwiftUI lists the last one first.
        .accessibilityAction(named: Text("Remove from Save for Later")) { library.removeSaved(ids: [page.id]) }
        .accessibilityAction(named: Text(page.isRead ? "Mark as Unread" : "Mark as Read")) {
            library.setSavedRead(!page.isRead, id: page.id)
        }
        .accessibilityIdentifier("saved.row")
    }
}

// MARK: - History

struct HistoryView: View {
    let library: LibraryStore
    let onOpen: (URL) -> Void
    /// Clears history, per-site zoom and Recently Closed together.
    let onClear: () -> Void
    let dismiss: () -> Void

    @State private var confirmClear = false
    /// The newest visits shown; history has no count limit, so the panel shows a page at a time.
    @State private var entries: [HistoryEntry] = []
    @State private var limit = Self.pageSize
    /// The rows that read the rest of history when they appear: from the 40th, or the last one when
    /// fewer are in memory (docs/storage.md, History: hot and cold).
    @State private var readAllIDs: Set<UUID> = []

    private static let pageSize = 300
    private static let readAllFrom = 40

    var body: some View {
        // The list keeps the leading 1160 pt column; nothing to list centres on the screen, so its
        // message is drawn over the whole panel, not under the header.
        PanelContainer(title: "History", width: .list, dismiss: dismiss) {
            if !entries.isEmpty {
                Button {
                    confirmClear = true
                } label: {
                    DestructiveLabel("Clear History", systemImage: "trash")
                }
                .accessibilityIdentifier("history.clear.destructive")
            }
        } content: {
            if !entries.isEmpty {
                // The search screen's cards in its 1160 pt column, under sentence-case group titles:
                // one style for both lists (design check of stage 4), and the column's edge on the
                // safe area, where Settings' list starts its rows too.
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        ForEach(groups, id: \.title) { group in
                            Text(verbatim: group.title)
                                .font(.callout)
                                .foregroundStyle(Theme.color(.primary))
                                .padding(.top, SpacingToken.lg.value)
                                .accessibilityAddTraits(.isHeader)
                            ForEach(group.entries) { entry in
                                row(entry)
                                    .onAppear {
                                        if readAllIDs.contains(entry.id), !library.isAllHistoryLoaded {
                                            library.loadAllHistory()
                                        }
                                    }
                                    .contextMenu {
                                        Button(role: .destructive) {
                                            library.remove(entry)
                                        } label: {
                                            Label("Delete", systemImage: "trash")
                                        }
                                    }
                            }
                        }
                        if entries.count == limit {
                            Button("Show Older Pages") {
                                limit += Self.pageSize
                                reload()
                            }
                            .buttonStyle(RowCardStyle())
                        }
                    }
                    .frame(width: CGFloat(SpacingToken.listColumn.value), alignment: .leading)
                    .padding(.vertical, SpacingToken.lg.value)
                }
                .scrollClipDisabled()
            }
        }
        .overlay {
            if entries.isEmpty {
                emptyState(icon: "clock", title: "No History", text: "Pages you visit will appear here.")
            }
        }
        .onAppear(perform: reload)
        .onChange(of: library.historyRevision) { reload() }
        .alert("Clear all browsing history?", isPresented: $confirmClear) {
            Button("Clear", role: .destructive) { onClear() }
                .accessibilityIdentifier("history.clearConfirm.destructive")
            Button("Cancel", role: .cancel) {}
        }
    }

    private func reload() {
        entries = library.history(limit: limit)
        readAllIDs = Set(entries.dropFirst(min(Self.readAllFrom, max(0, entries.count - 1))).map(\.id))
    }

    /// A visit on the search screen's card (`SiteRowCard`), with the time it was last visited.
    private func row(_ entry: HistoryEntry) -> some View {
        SiteRowCard(url: entry.url, title: entry.title.isEmpty ? URLResolver.displayHost(entry.url) : entry.title) {
            onOpen(entry.url)
        } trailing: {
            Text(entry.lastVisited, style: .time).font(.caption2).onFocusPlatter(.secondary)
        }
    }

    private struct HistoryGroup {
        let title: String
        let entries: [HistoryEntry]
    }

    private var groups: [HistoryGroup] {
        let calendar = Calendar.current
        var today: [HistoryEntry] = []
        var yesterday: [HistoryEntry] = []
        var week: [HistoryEntry] = []
        var older: [HistoryEntry] = []
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        for entry in entries {
            if calendar.isDateInToday(entry.lastVisited) {
                today.append(entry)
            } else if calendar.isDateInYesterday(entry.lastVisited) {
                yesterday.append(entry)
            } else if entry.lastVisited > weekAgo {
                week.append(entry)
            } else {
                older.append(entry)
            }
        }
        return [
            HistoryGroup(title: String(localized: "Today"), entries: today),
            HistoryGroup(title: String(localized: "Yesterday"), entries: yesterday),
            HistoryGroup(title: String(localized: "This Week"), entries: week),
            HistoryGroup(title: String(localized: "Older"), entries: older),
        ]
        .filter { !$0.entries.isEmpty }
    }
}

/// A screen with nothing to list, centred on the screen: a symbol, a title that says what is
/// missing and a description that says how it fills, as the system's own empty screens have
/// (`ContentUnavailableView`, drawn here with the tokens' colours). The title is Title 3, as the
/// error screen's; the description is Subtitle 1 (DESIGN.md, Typography: Headline at Regular).
@ViewBuilder
func emptyState(icon: String, title: LocalizedStringKey, text: LocalizedStringKey) -> some View {
    VStack(spacing: SpacingToken.lg.value) {
        Spacer()
        Image(systemName: icon).font(.title).imageScale(.large).foregroundStyle(Theme.color(.secondary))
            .accessibilityHidden(true)
        Text(title).font(.title3).foregroundStyle(Theme.color(.primary)).multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
        Text(text).font(.headline.weight(.regular)).foregroundStyle(Theme.color(.secondary))
            .multilineTextAlignment(.center)
            .frame(maxWidth: SpacingToken.listColumn.value)
        Spacer()
    }
    .frame(maxWidth: .infinity)
}

/// The list's name, apart from the command with the same English words: a language may name the
/// list and the action differently ("Für später" and "Für später speichern").
enum SavedPagesWords {
    static var name: String {
        String(
            localized: "savedPages.title", defaultValue: "Save for Later",
            comment:
                "The name of the list of pages kept to read or watch later, as Safari's Reading List. The command that adds a page is the key \"Save for Later\"."
        )
    }

    static var title: LocalizedStringKey { LocalizedStringKey(name) }
}
