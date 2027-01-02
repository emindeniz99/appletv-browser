//
//  StartPageView.swift
//  Browser
//
//  What a new tab shows (DESIGN.md, The start page): shelves on the grid over a solid backdrop,
//  in the profile's order (`BrowserSettings.shelfOrder`). A shelf with
//  nothing in it is not drawn (`StartPageShelf`). The toolbar stands over it, expanded, in its own
//  hosting controller (`ToolbarView`); the shelves start under it.
//

import BrowserCore
import BrowserStore
import SwiftUI

/// The grid's numbers (DESIGN.md, Layout), read from the tokens.
enum StartPageGrid {
    static let safeSide = CGFloat(SpacingToken.safeSide.value)
    static let safeTop = CGFloat(SpacingToken.safeTop.value)
    static let gutter = CGFloat(SpacingToken.gutter.value)
    static let shelfGap = CGFloat(SpacingToken.shelfGap.value)
    /// Between a shelf's title and its first row.
    static let titleGap = CGFloat(SpacingToken.lg.value)
    /// The gap between a picture and its title. The system's lift grows a 132-point icon by about 20
    /// points a side and a 410 × 231 card by about 12 downward, and adds a shadow; a smaller gap put
    /// the lifted picture on its own title (measured in the simulator, 2026-11-14). Plain constants:
    /// no other screen has a lifted picture over a title yet.
    static let tileTitleGap: CGFloat = 34
    static let cardTitleGap: CGFloat = 28
    /// A text cell's height; at the accessibility text sizes its lines may take more.
    static let textCellHeight: CGFloat = 96

    /// A cell's width at the text size it is drawn in: rows drop a column at the accessibility
    /// sizes and each cell takes the room (`GridCell`, DESIGN.md, Accessibility).
    static func width(_ cell: GridCell, _ typeSize: DynamicTypeSize) -> CGFloat {
        CGFloat(cell.width(accessibilitySize: typeSize.isAccessibilitySize))
    }

    /// A page card is 16:9 (DESIGN.md, Layout: 410 × 231).
    static func pageCardHeight(_ typeSize: DynamicTypeSize) -> CGFloat {
        (width(.pageCard, typeSize) * 9 / 16).rounded()
    }

    /// A grid's columns of `cell` at the text size it is drawn in.
    static func columns(_ cell: GridCell, _ typeSize: DynamicTypeSize) -> [GridItem] {
        Array(
            repeating: GridItem(.fixed(width(cell, typeSize)), spacing: gutter),
            count: cell.columns(accessibilitySize: typeSize.isAccessibilitySize))
    }
}

struct StartPageView: View {
    let library: LibraryStore
    let settings: BrowserSettings
    /// The start page of a private tab: Favorites and Suggested Sites only, on the private backdrop,
    /// no icon requests.
    let isPrivate: Bool
    /// Guest keeps no favourites: its Suggested Sites are the whole list, and Add to Favorites is
    /// dimmed there.
    var isGuest = false
    /// What Recently Closed lists, newest first (`TabManager.recentlyClosed`); never for a private tab.
    var recentlyClosed: [TabManager.ClosedTab] = []
    let onOpen: (URL) -> Void
    /// A favourite marked Open as App was chosen (C32): it opens in its own tab, with no toolbar.
    var onOpenApp: (Bookmark) -> Void = { _ in }
    /// A Continue Watching video was chosen: open its page and play it from where it stopped.
    var onResume: (URL) -> Void = { _ in }
    /// A closed tab was chosen: open it again.
    var onReopen: (TabManager.ClosedTab) -> Void = { _ in }
    /// The picture of a page an open tab still holds, for a Continue Watching card.
    var pageImage: (URL) -> UIImage? = { _ in nil }
    /// What a held menu's row did, where the page itself shows no change.
    var onNotice: (String) -> Void = { _ in }

    /// Read when the page is made: it is made again each time it shows. (A shelf with nothing to
    /// show has no view, so it would never get an `onAppear` to read them in.)
    @State private var watching: [WatchEntry] = BrowserStore.shared.continueWatching(
        limit: StartPageShelf.continueWatching.limit)

    /// Where focus starts (DESIGN.md, The start page): the first item of the first shelf. With no
    /// shelf the page has nothing to focus, and the browser puts focus on the toolbar's address.
    @FocusState private var firstFocused: Bool
    /// Move on a favourite (DESIGN.md, Edit in place).
    @State private var carry = TileCarry()
    /// Which tile has focus, so a carried tile keeps it as it moves (`carriedTile`).
    @FocusState private var focusedTile: UUID?
    /// The favourite that was first when the page showed, which keeps the start focus binding
    /// while tiles move: bound to whichever tile is first, the binding pulled focus onto the tile
    /// that a carry had just put first (simulator, 2026-11-15).
    @State private var firstFavoriteAtStart: UUID?
    /// Which item has focus, by shelf and id (`itemKey`), and the one it was last on: Up to the
    /// toolbar, then Down, comes back to that item, as a tvOS shelf remembers the item you left
    /// (focus audit, 2026-11-16: Down from the address landed on the item nearest its middle).
    @FocusState private var focusedItem: String?
    @State private var lastItem: String?
    /// The page Remove from Start Page was chosen for, while its held menu closes.
    @State private var removingSent: SentPage?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What Always Open as App says after a press.
    private static func appNotice(_ name: String, opensAsApp: Bool) -> String {
        opensAsApp
            ? String(
                localized: "\(name) now opens full screen, as an app.",
                comment: "Toast after Always Open as App was turned on; the argument is a favorite's name")
            : String(
                localized: "\(name) now opens as a page again.",
                comment: "Toast after Always Open as App was turned off; the argument is a favorite's name")
    }

    private var frequentlyVisited: [HistoryEntry] {
        isPrivate ? [] : Array(library.topSites.prefix(StartPageShelf.frequentlyVisited.limit))
    }

    /// The unread saved pages, newest saved first; never in a private tab.
    private var savedForLater: [SavedPage] {
        isPrivate ? [] : Array(library.savedPages.unread.prefix(StartPageShelf.savedForLater.limit))
    }

    /// The pages a phone sent, newest first; never in a private tab, and under Allowed Websites Only
    /// those it lets open: a cell that only says no helps nobody.
    private var sentFromPhone: [SentPage] {
        isPrivate ? [] : library.sentPages.filter { settings.navigationRules.admission(of: $0.url) == .allowed }
    }

    /// The suggested sites that are not favourites, until the profile hides them (`SuggestedSites`).
    private var suggestedSites: [SuggestedSites.Site] {
        let sites = SuggestedSites.shelf(
            SuggestedSites.all(language: Bundle.main.preferredLocalizations.first),
            favorites: library.favorites.map(\.url), isShown: settings.showSuggestedSites)
        return Array(sites.prefix(StartPageShelf.suggestedSites.limit))
    }

    private var shelves: [StartPageShelf] {
        StartPageShelf.shelves(
            isPrivate: isPrivate, continueWatching: watching.count, favorites: library.favorites.count,
            sentFromPhone: sentFromPhone.count, suggestedSites: suggestedSites.count,
            frequentlyVisited: frequentlyVisited.count,
            savedForLater: savedForLater.count, recentlyClosed: recentlyClosed.count,
            hidden: settings.hiddenShelves, order: settings.shelfOrder)
    }

    var body: some View {
        ZStack {
            // Solid: the content layer has no glow or gradient (DESIGN.md, Elevation & Depth).
            (isPrivate ? Theme.color(.surfacePrivate) : Theme.backdrop).ignoresSafeArea()

            // The scroll view starts inside the safe area's 60 points at the top and bottom.
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: StartPageGrid.shelfGap) {
                    // The toolbar's room: it floats over the page in its own host.
                    Color.clear.frame(height: CGFloat(SpacingToken.toolbarHeight.value))
                        .accessibilityHidden(true)
                    if isPrivate {
                        privateNotice.padding(.horizontal, StartPageGrid.safeSide)
                    }
                    // The shelves are one focus section under the toolbar's room, the same gap
                    // apart: a move into it from the toolbar lands on the item left.
                    VStack(alignment: .leading, spacing: StartPageGrid.shelfGap) {
                        ForEach(shelves, id: \.self) { shelf in
                            switch shelf {
                            case .continueWatching: continueWatchingShelf
                            case .favorites: favoritesShelf
                            case .sentFromPhone: sentFromPhoneShelf
                            case .suggestedSites: suggestedSitesShelf
                            case .frequentlyVisited: frequentlyVisitedShelf
                            case .savedForLater: savedForLaterShelf
                            case .recentlyClosed: recentlyClosedShelf
                            }
                        }
                    }
                    .focusSection()
                    .defaultFocus($focusedItem, lastItem, priority: .userInitiated)
                    .onChange(of: focusedItem) { _, item in
                        if let item { lastItem = item }
                        if let page = removingSent, item == Self.itemKey(.sentFromPhone, page.id) { removeSent(page) }
                    }
                }
            }
            // Shelves scrolled up end at the toolbar's foot and fade out over the 40 points under
            // it: tiles used to slide half under the toolbar and show through its glass (design
            // review, 2026-11-16). The system's scroll edge effect would do this, but SwiftUI's
            // (`safeAreaBar` with `scrollEdgeEffectStyle`) drew nothing here on tvOS 27.2, where the
            // toolbar is another host's view. The mask reaches past the sides and the bottom, so a
            // focused cell's lift and shadow are not cut there.
            .mask {
                // A mask reads only alpha: any opaque colour.
                VStack(spacing: 0) {
                    Color.clear.frame(height: CGFloat(SpacingToken.toolbarHeight.value))
                    LinearGradient(
                        colors: [Theme.color(.primary).opacity(0), Theme.color(.primary)], startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: StartPageGrid.gutter)
                    Rectangle()
                }
                .padding(.horizontal, -StartPageGrid.safeSide)
                .padding(.bottom, -StartPageGrid.shelfGap)
            }
        }
        // With the search field gone the first item is the page's own first focusable, and the
        // browser asks for this page first (`preferredFocusEnvironments`); `defaultFocus` names it.
        .defaultFocus($firstFocused, true)
    }

    // MARK: Top

    /// Say what a private tab keeps and what it does not, in words (DESIGN.md, Private browsing).
    private var privateNotice: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Private Browsing", systemImage: "hand.raised.fill")
                .font(.title3)
            Text("Pages in this tab leave no history, cookies or saved tabs.")
                .font(.body)
                .foregroundStyle(Theme.color(.secondary))
            Text("Cookies and website data are erased when the last private tab closes.")
                .font(.body)
                .foregroundStyle(Theme.color(.secondary))
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Shelves

    /// The name `focusedItem` knows an item by.
    private static func itemKey(_ shelf: StartPageShelf, _ id: some Hashable) -> String { "\(shelf)/\(id)" }

    /// The focus binding of the first item of the first shelf, where focus starts; nil for the rest.
    private func firstBinding(_ shelf: StartPageShelf, _ isFirstOfShelf: Bool) -> FocusState<Bool>.Binding? {
        isFirstOfShelf && shelves.first == shelf ? $firstFocused : nil
    }

    /// A shelf: its title on the safe area's edge, then its cells.
    private func shelf<Cells: View>(_ title: LocalizedStringKey, @ViewBuilder cells: () -> Cells) -> some View {
        VStack(alignment: .leading, spacing: StartPageGrid.titleGap) {
            SectionHeader(title: title)
                .padding(.horizontal, StartPageGrid.safeSide)
            cells()
        }
    }

    /// A row that scrolls sideways. It starts on the safe area and runs to the screen's edge, so an
    /// item cut off at the trailing edge says "this shelf scrolls" (DESIGN.md, Layout).
    private func scrollingRow<Cells: View>(@ViewBuilder cells: () -> Cells) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: StartPageGrid.gutter) { cells() }
                .padding(.vertical, StartPageGrid.titleGap)
        }
        .contentMargins(.horizontal, StartPageGrid.safeSide, for: .scrollContent)
        .scrollClipDisabled()
        .focusSection()
    }

    private var continueWatchingShelf: some View {
        shelf("Continue Watching") {
            scrollingRow {
                ForEach(watching) { entry in
                    WatchCard(
                        entry: entry, loadImage: pageImage, onResume: { onResume(entry.page) },
                        focus: firstBinding(.continueWatching, entry.id == watching.first?.id)
                    ) {
                        BrowserStore.shared.removeFromContinueWatching(page: entry.page)
                        withAnimation(MotionPolicy(reduceMotion: reduceMotion).animation(.default)) {
                            watching = BrowserStore.shared.continueWatching(
                                limit: StartPageShelf.continueWatching.limit)
                        }
                    }
                    .focused($focusedItem, equals: Self.itemKey(.continueWatching, entry.id))
                }
            }
        }
    }

    /// The favourites the shelf shows, as Move's grid (`TileCarry`): its places are the
    /// favourites' own, since the shelf shows the first of them.
    private var favoritesGrid: TileCarry.Grid {
        let library = library
        return TileCarry.Grid(
            ids: { StartPageShelf.shownFavorites(library.favorites).map(\.id) },
            columns: StartPageGrid.columns(.siteTile, typeSize).count,
            title: { id in library.favorites.first { $0.id == id }?.tileTitle ?? "" },
            place: { id, place in _ = library.moveFavorite(id, to: place, carrying: true) },
            dropped: { library.dropped() })
    }

    private var favoritesShelf: some View {
        shelf("Favorites") {
            let shown = StartPageShelf.shownFavorites(library.favorites)
            LazyVGrid(
                columns: StartPageGrid.columns(.siteTile, typeSize), alignment: .leading,
                spacing: StartPageGrid.gutter
            ) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, favorite in
                    let anchor = firstFavoriteAtStart.flatMap { id in shown.contains { $0.id == id } ? id : nil }
                    let isFirstFavorite = favorite.id == (anchor ?? library.favorites.first?.id)
                    SiteTile(
                        title: favorite.tileTitle, url: favorite.url, subtitle: URLResolver.displayHost(favorite.url),
                        allowsNetwork: !isPrivate, icon: favorite.icon,
                        focus: firstBinding(.favorites, isFirstFavorite), isLifted: carry.isLifted(favorite.id)
                    ) {
                        // Select drops a carried tile where it is (DESIGN.md, Edit in place).
                        if carry.isLifted(favorite.id) {
                            carry.drop()
                        } else if favorite.isWebApp {
                            onOpenApp(favorite)
                        } else {
                            onOpen(favorite.url)
                        }
                    }
                    // Move replaces Move to Front: Up and Left take a tile to the front in a few
                    // presses, and Move puts it anywhere, as the Home Screen does.
                    .contextMenu {
                        if shown.count > 1 {
                            Button {
                                carry.lift(favorite.id, in: favoritesGrid)
                            } label: {
                                Label("Move", systemImage: "arrow.up.and.down.and.arrow.left.and.right")
                            }
                        }
                        // Always Open as App (C32): full screen in its own tab, no toolbar until Back
                        // or Play/Pause. Checked while on, as a system menu checks a setting, and a
                        // toast says what it changed: the tile looks the same.
                        Button {
                            let opensAsApp = !favorite.isWebApp
                            library.setOpensAsApp(opensAsApp, for: favorite.id)
                            onNotice(Self.appNotice(favorite.tileTitle, opensAsApp: opensAsApp))
                        } label: {
                            Label(
                                "Always Open as App",
                                systemImage: favorite.isWebApp ? "checkmark" : "arrow.up.left.and.arrow.down.right")
                        }
                        Button(role: .destructive) {
                            library.toggleFavorite(favorite)
                        } label: {
                            Label("Remove from Start Page", systemImage: "star.slash")
                        }
                    }
                    .carriedTile(
                        favorite.id, carry: carry, grid: { favoritesGrid }, count: shown.count, index: index,
                        focus: $focusedTile
                    )
                    .focused($focusedItem, equals: Self.itemKey(.favorites, favorite.id))
                }
            }
            .onAppear {
                if firstFavoriteAtStart == nil { firstFavoriteAtStart = shown.first?.id }
                // `-WBTestMove favorites`: the UI tests cannot open a held menu (docs/testing.md).
                if TestMode.move == "favorites", !carry.isCarrying, let first = shown.first {
                    carry.lift(first.id, in: favoritesGrid)
                }
            }
            .onDisappear { carry.drop() }
            .padding(.vertical, StartPageGrid.titleGap)
            .padding(.horizontal, StartPageGrid.safeSide)
        }
    }

    /// Well-known sites worth opening on a TV, as tiles (owner, 2026-12-06). Select opens one; held
    /// Select adds it to Favorites, where it leaves this shelf, or hides the shelf, which Settings
    /// brings back. Real icons from the start, as Favorites have them: a friendly first page came
    /// before not contacting the sites (owner); a private tab still fetches none.
    private var suggestedSitesShelf: some View {
        shelf("Suggested Sites") {
            let sites = suggestedSites
            VStack(alignment: .leading, spacing: 0) {
                // How the profile's own sites get here; Guest keeps none, so it gets no hint.
                if !isGuest {
                    Text(
                        "To add a favorite, open a site and choose \(String(localized: "Share")) > \(String(localized: "Add to Favorites"))."
                    )
                    .font(.caption)
                    .foregroundStyle(Theme.color(.secondary))
                    .padding(.horizontal, StartPageGrid.safeSide)
                }
                LazyVGrid(
                    columns: StartPageGrid.columns(.siteTile, typeSize), alignment: .leading,
                    spacing: StartPageGrid.gutter
                ) {
                    ForEach(sites, id: \.name) { site in
                        SiteTile(
                            title: site.name, url: site.url, subtitle: URLResolver.displayHost(site.url),
                            allowsNetwork: !isPrivate, focus: firstBinding(.suggestedSites, site == sites.first)
                        ) {
                            onOpen(site.url)
                        }
                        .contextMenu {
                            Button {
                                addFavorite(site)
                            } label: {
                                Label("Add to Favorites", systemImage: "star")
                            }
                            .disabled(isGuest)
                            Button {
                                settings.showSuggestedSites = false
                            } label: {
                                Label("Hide Suggested Sites", systemImage: "eye.slash")
                            }
                        }
                        // The held menu's rows, for VoiceOver and the phone's screen list.
                        .accessibilityActions {
                            if !isGuest {
                                Button("Add to Favorites") { addFavorite(site) }
                            }
                            Button("Hide Suggested Sites") { settings.showSuggestedSites = false }
                        }
                        .focused($focusedItem, equals: Self.itemKey(.suggestedSites, site.name))
                    }
                }
                .padding(.vertical, StartPageGrid.titleGap)
                .padding(.horizontal, StartPageGrid.safeSide)
            }
        }
    }

    /// A suggested site becomes a favourite, first among them as Share's Add to Favorites puts one,
    /// and so leaves the suggestions.
    private func addFavorite(_ site: SuggestedSites.Site) {
        _ = library.addFavorite(title: site.name, url: site.url)
    }

    private var frequentlyVisitedShelf: some View {
        shelf("Frequently Visited") {
            scrollingRow {
                ForEach(frequentlyVisited) { entry in
                    SiteTile(
                        title: entry.title.isEmpty ? URLResolver.displayHost(entry.url) : entry.title, url: entry.url,
                        subtitle: URLResolver.displayHost(entry.url), allowsNetwork: !isPrivate,
                        focus: firstBinding(.frequentlyVisited, entry.id == frequentlyVisited.first?.id)
                    ) {
                        onOpen(entry.url)
                    }
                    .frame(width: StartPageGrid.width(.siteTile, typeSize))
                    .focused($focusedItem, equals: Self.itemKey(.frequentlyVisited, entry.id))
                }
            }
        }
    }

    /// The pages a phone sent (`SentPages`), newest first: text cells, as Save for Later's. Holding
    /// Select offers Remove from Start Page for one and Remove All, which VoiceOver and the phone get
    /// as actions; the pages stay in history.
    private var sentFromPhoneShelf: some View {
        shelf("From Your Phone") {
            LazyVGrid(
                columns: StartPageGrid.columns(.textCell, typeSize), alignment: .leading,
                spacing: StartPageGrid.gutter
            ) {
                ForEach(sentFromPhone) { page in
                    TextCell(
                        title: page.title.isEmpty ? URLResolver.displayHost(page.url) : page.title,
                        detail: URLResolver.displayHost(page.url),
                        // No `firstBinding`: a cell with it takes no focus through `focusedItem`, which
                        // `removeSent` needs. The page's focus starts on its first cell without it.
                        identifier: shelves.first == .sentFromPhone && page.id == sentFromPhone.first?.id
                            ? "start.first" : "start.sent"
                    ) {
                        onOpen(page.url)
                    }
                    .contextMenu {
                        Button(role: .destructive) {
                            removeSentOnceFocused(page)
                        } label: {
                            Label("Remove from Start Page", systemImage: "xmark")
                        }
                        Button(role: .destructive) {
                            library.removeSent()
                        } label: {
                            Label("Remove All", systemImage: "trash")
                        }
                    }
                    .accessibilityAction(named: Text("Remove All")) { library.removeSent() }
                    .accessibilityAction(named: Text("Remove from Start Page")) { removeSent(page) }
                    .focused($focusedItem, equals: Self.itemKey(.sentFromPhone, page.id))
                }
            }
            .padding(.vertical, StartPageGrid.titleGap)
            .padding(.horizontal, StartPageGrid.safeSide)
        }
    }

    /// Remove from Start Page in the held menu. The menu has focus until it has closed, then gives it
    /// back to this cell, and only then can it move on (`removeSent`); a cell that is gone by then got
    /// it all the same, and nothing on screen had focus until the next press (simulator and UI test,
    /// 2027-01-02).
    private func removeSentOnceFocused(_ page: SentPage) {
        removingSent = page
        // Should focus go elsewhere, the page still goes.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if removingSent == page { removeSent(page) }
        }
    }

    /// Takes `page` off the shelf. Focus on it first goes to the cell after it, or to the one before.
    private func removeSent(_ page: SentPage) {
        removingSent = nil
        let pages = sentFromPhone
        guard focusedItem == Self.itemKey(.sentFromPhone, page.id), pages.count > 1,
            let index = pages.firstIndex(where: { $0.id == page.id })
        else { return library.removeSent(page) }
        focusedItem = Self.itemKey(.sentFromPhone, pages[index + 1 < pages.count ? index + 1 : index - 1].id)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { library.removeSent(page) }
    }

    /// What is left to read, as Safari's start page shows its Reading List: text cells, two rows.
    /// Select opens the page and marks it read, so it leaves the shelf; holding Select offers Mark
    /// as Read and Remove, which VoiceOver and the phone get as actions.
    private var savedForLaterShelf: some View {
        shelf(SavedPagesWords.title) {
            LazyVGrid(
                columns: StartPageGrid.columns(.textCell, typeSize), alignment: .leading,
                spacing: StartPageGrid.gutter
            ) {
                ForEach(savedForLater) { page in
                    TextCell(
                        title: page.title, detail: URLResolver.displayHost(page.url),
                        focus: firstBinding(.savedForLater, page.id == savedForLater.first?.id),
                        identifier: "start.saved"
                    ) {
                        library.openedSaved(page.url)
                        onOpen(page.url)
                    }
                    .contextMenu {
                        Button {
                            library.setSavedRead(true, id: page.id)
                        } label: {
                            Label("Mark as Read", systemImage: "circle")
                        }
                        Button(role: .destructive) {
                            library.removeSaved(ids: [page.id])
                        } label: {
                            Label("Remove from Save for Later", systemImage: "eyeglasses.slash")
                        }
                    }
                    .accessibilityAction(named: Text("Remove from Save for Later")) {
                        library.removeSaved(ids: [page.id])
                    }
                    .accessibilityAction(named: Text("Mark as Read")) { library.setSavedRead(true, id: page.id) }
                    .focused($focusedItem, equals: Self.itemKey(.savedForLater, page.id))
                }
            }
            .padding(.vertical, StartPageGrid.titleGap)
            .padding(.horizontal, StartPageGrid.safeSide)
        }
    }

    private var recentlyClosedShelf: some View {
        shelf("Recently Closed") {
            LazyVGrid(
                columns: StartPageGrid.columns(.textCell, typeSize),
                alignment: .leading, spacing: StartPageGrid.gutter
            ) {
                ForEach(recentlyClosed.prefix(StartPageShelf.recentlyClosed.limit)) { closed in
                    TextCell(
                        title: closed.title.isEmpty ? URLResolver.displayHost(closed.url) : closed.title,
                        detail: URLResolver.displayHost(closed.url),
                        focus: firstBinding(.recentlyClosed, closed.id == recentlyClosed.first?.id)
                    ) {
                        onReopen(closed)
                    }
                    .focused($focusedItem, equals: Self.itemKey(.recentlyClosed, closed.id))
                }
            }
            .padding(.vertical, StartPageGrid.titleGap)
            .padding(.horizontal, StartPageGrid.safeSide)
        }
    }
}

/// A text cell (DESIGN.md, Layout): a title and the host under it, 560 × 96, solid, with the list
/// rows' focus look: one object, one focus look.
private struct TextCell: View {
    let title: String
    let detail: String
    var focus: FocusState<Bool>.Binding? = nil
    /// The cell's name for the UI tests when it is not where focus starts (`start.first`).
    var identifier: String? = nil
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .lineLimit(1)
                Text(detail)
                    .font(.caption2)
                    .onFocusPlatter(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, typeSize.isAccessibilitySize ? CGFloat(SpacingToken.md.value) : 0)
            .frame(
                width: StartPageGrid.width(.textCell, typeSize), alignment: .leading
            )
            .frame(minHeight: StartPageGrid.textCellHeight)
        }
        // The light platter when focused, as the same page's row in the Save for Later list has
        // (`SiteRowCard`): the system's card focus was a grey lift, 1.72:1 on the private backdrop
        // (design review, 2026-11-16).
        .buttonStyle(RowCardStyle(radius: .md))
        .startFocus(focus, otherwise: identifier)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Binds `focus` to this view when there is one, and names it `start.first` for the UI tests and
    /// the agent tool: it is where the start page's focus begins, and which item that is changes
    /// with the shelves, the name does not.
    @ViewBuilder
    func startFocus(_ focus: FocusState<Bool>.Binding?, otherwise identifier: String? = nil) -> some View {
        if let focus {
            self.focused(focus).accessibilityIdentifier("start.first")
        } else if let identifier {
            self.accessibilityIdentifier(identifier)
        } else {
            self
        }
    }
}
