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
/// holding Select offers Close Tab first, then Close Other Tabs and Add Bookmark. Play/Pause
/// returns to the page. No swipe closes a card and no close button shows on focus: a hold teaches
/// itself the first time the screen opens ("Hold Select to close a tab").
struct TabSwitcherView: View {
    let tabManager: TabManager
    let library: LibraryStore
    let onSelect: (BrowserTab) -> Void
    /// A new tab on the side being shown: a private one on the private side.
    let onNewTab: (_ isPrivate: Bool) -> Void
    let onReopen: () -> Void
    let dismiss: () -> Void

    @State private var side: TabSide
    @FocusState private var focusedCard: UUID?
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
        dismiss: @escaping () -> Void
    ) {
        self.tabManager = tabManager
        self.library = library
        self.onSelect = onSelect
        self.onNewTab = onNewTab
        self.onReopen = onReopen
        self.dismiss = dismiss
        _side = State(initialValue: tabManager.order.openingSide(current: tabManager.selectedTab?.id))
    }

    private var isPrivateSide: Bool { side == .private }
    private var shown: [BrowserTab] { tabManager.tabs(on: side) }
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
            focusedCard = startCard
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
                        identifier: "tabs.side.normal"),
                    SwitchSegment(
                        id: TabSide.private, title: TabSwitchWords.private(tabManager.order.count(on: .private)),
                        identifier: "tabs.side.private", systemImage: TabSwitchWords.privateSymbol),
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
            ScrollView {
                // Every card is laid out, not only those on screen as in a lazy grid: focus can then
                // open on the current tab's card however far down it is, and the phone's screen list
                // holds every card (docs/bugs/2026-11-14-held-menu-rows-missing.md).
                CardGrid(
                    columns: GridCell.pageCard.columns(accessibilitySize: typeSize.isAccessibilitySize),
                    spacing: StartPageGrid.gutter
                ) {
                    ForEach(shown) { tab in
                        TabCard(
                            tab: tab, isCurrent: tab.id == tabManager.selectedTab?.id, canBookmark: canBookmark(tab),
                            onOpen: { onSelect(tab) }, onClose: { close(tab) },
                            onCloseOthers: { closeOthers(than: tab) }, onBookmark: { bookmark(tab) }
                        )
                        .focused($focusedCard, equals: tab.id)
                        .transition(.asymmetric(insertion: .opacity, removal: .opacity))
                    }
                }
                .padding(.vertical, StartPageGrid.titleGap)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Let the focused card's lift draw past the scroll view's sides and foot, but not over
            // the header: scrolled up, the cards covered the title and the switch.
            .scrollClipDisabled()
            .mask {
                Rectangle().padding(.horizontal, -StartPageGrid.safeSide).padding(.bottom, -StartPageGrid.safeTop)
            }
            .focusSection()
            .defaultFocus($focusedCard, startCard)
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

}

/// A page card (DESIGN.md, Layout: 410 × 231 with its title under it): the page's picture, else its
/// site's colour and icon, the system's lift on the picture alone. The current tab has an accent dot
/// before its title and nothing else: it does not grow and has no outline. A private tab's card is
/// the same card, on the private side; it carries no badge and its picture is not tinted.
private struct TabCard: View {
    let tab: BrowserTab
    let isCurrent: Bool
    let canBookmark: Bool
    let onOpen: () -> Void
    let onClose: () -> Void
    let onCloseOthers: () -> Void
    let onBookmark: () -> Void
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
        }
        // ...and the same as accessibility actions, which VoiceOver lists and the phone remote
        // presses: a phone cannot hold Select (docs/remote.md, The screen list).
        // SwiftUI lists the last one first, so these are declared in the menu's order backwards.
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

/// A grid of equal cells, `columns` to a row, that lays out every cell (`LazyVGrid` makes only those
/// near the screen). All Tabs needs each card to exist: the focus engine cannot open on a card that
/// was never made, and the phone's screen list reads the cards' accessibility elements.
struct CardGrid: Layout {
    let columns: Int
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let cell = subviews.first?.sizeThatFits(.unspecified) else { return .zero }
        let rows = (subviews.count + columns - 1) / columns
        return CGSize(
            width: CGFloat(min(columns, subviews.count)) * (cell.width + spacing) - spacing,
            height: CGFloat(rows) * (cell.height + spacing) - spacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let cell = subviews.first?.sizeThatFits(.unspecified) else { return }
        for (index, subview) in subviews.enumerated() {
            let column = CGFloat(index % columns)
            let row = CGFloat(index / columns)
            subview.place(
                at: CGPoint(
                    x: bounds.minX + column * (cell.width + spacing), y: bounds.minY + row * (cell.height + spacing)),
                proposal: .unspecified)
        }
    }
}

/// An accessibility action that is there only while it applies (All Tabs' cards, the sidebar's rows).
struct OptionalAction: ViewModifier {
    let title: Text
    let isOn: Bool
    let action: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if isOn { content.accessibilityAction(named: title, action) } else { content }
    }
}

// MARK: - Bookmarks

struct BookmarksView: View {
    let library: LibraryStore
    let onOpen: (URL) -> Void
    let dismiss: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        PanelContainer(title: "Bookmarks", dismiss: dismiss) {
            if library.bookmarks.isEmpty {
                emptyState(icon: "star", text: "Press Play/Pause on any page and choose Favorite to save it here.")
            } else {
                ScrollView {
                    // The shared cell (DESIGN.md, Layout): the start page's six 260 pt columns.
                    LazyVGrid(
                        columns: StartPageGrid.columns(.siteTile, typeSize),
                        alignment: .leading, spacing: StartPageGrid.gutter
                    ) {
                        ForEach(library.bookmarks) { bookmark in
                            SiteTile(
                                title: bookmark.tileTitle, url: bookmark.url,
                                subtitle: URLResolver.displayHost(bookmark.url),
                                badge: bookmark.isFavorite ? "star.fill" : nil, icon: bookmark.icon
                            ) { onOpen(bookmark.url) }
                            .contextMenu {
                                Button {
                                    library.toggleFavorite(bookmark)
                                } label: {
                                    Label(
                                        bookmark.isFavorite ? "Remove from Start Page" : "Show on Start Page",
                                        systemImage: bookmark.isFavorite ? "star.slash" : "star")
                                }
                                Button {
                                    library.moveToFront(bookmark)
                                } label: {
                                    Label("Move to Front", systemImage: "arrow.left.to.line")
                                }
                                Button(role: .destructive) {
                                    library.remove(bookmark)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .padding(.vertical, StartPageGrid.titleGap)
                    // Under the grid, inside the scroll view: outside it, the grid's last rows drew
                    // over it at the larger text sizes (design stage 7 review).
                    Text("Press and hold a bookmark for more options.")
                        .font(.caption2)
                        .foregroundStyle(Theme.color(.secondary))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, StartPageGrid.gutter)
                        .padding(.bottom, StartPageGrid.gutter)
                }
                .scrollClipDisabled()
            }
        }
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
                List {
                    ForEach(groups, id: \.title) { group in
                        Section {
                            ForEach(group.entries) { entry in
                                Button {
                                    onOpen(entry.url)
                                } label: {
                                    row(entry)
                                }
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
                        } header: {
                            FormNote {
                                groupHeader(group.title)
                            }
                        }
                    }
                    if entries.count == limit {
                        Button("Show Older Pages") {
                            limit += Self.pageSize
                            reload()
                        }
                    }
                }
            }
        }
        .overlay {
            if entries.isEmpty {
                emptyState(icon: "clock", text: "Pages you visit will appear here.")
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

    /// The look of Settings' list headers (uppercase, secondary, 29 pt) with room above the first
    /// row, so the focus platter never touches a descender. A `List` draws its own header large.
    private func groupHeader(_ title: String) -> some View {
        Text(title)
            .textCase(.uppercase)
            .font(.subheadline)
            .foregroundStyle(Theme.color(.secondary))
            .padding(.bottom, 24)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ entry: HistoryEntry) -> some View {
        HStack(spacing: 24) {
            FaviconView(url: entry.url, size: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.title.isEmpty ? URLResolver.displayHost(entry.url) : entry.title)
                    .font(.body).lineLimit(1)
                Text(entry.url.absoluteString).font(.caption2).foregroundStyle(Theme.color(.secondary)).lineLimit(1)
            }
            Spacer()
            Text(entry.lastVisited, style: .time).font(.caption2).foregroundStyle(Theme.color(.secondary))
        }
        .padding(.vertical, 6)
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

@ViewBuilder
func emptyState(icon: String, text: LocalizedStringKey) -> some View {
    VStack(spacing: 26) {
        Spacer()
        Image(systemName: icon).font(.title).imageScale(.large).foregroundStyle(Theme.color(.secondary))
        Text(text).font(.callout).foregroundStyle(Theme.color(.secondary)).multilineTextAlignment(.center)
        Spacer()
    }
    .frame(maxWidth: .infinity)
}
