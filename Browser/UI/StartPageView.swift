//
//  StartPageView.swift
//  Browser
//
//  What a new tab shows (DESIGN.md, The start page): shelves on the grid over a solid backdrop,
//  Continue Watching first, then Favorites, Frequently Visited and Recently Closed. A shelf with
//  nothing in it is not drawn (`StartPageShelf`). Until the toolbar replaces the menu (stage 6) the
//  page keeps one search field at the top, in the toolbar's place.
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
    static let siteTileWidth = CGFloat(SpacingToken.col6.value)
    static let pageCardWidth = CGFloat(SpacingToken.col4.value)
    /// A page card is 16:9 (DESIGN.md, Layout: 410 × 231).
    static let pageCardHeight = (pageCardWidth * 9 / 16).rounded()
    static let textCellWidth = CGFloat(SpacingToken.col3.value)
    /// The gap between a picture and its title. The system's lift grows a 132-point icon by about 20
    /// points a side and a 410 × 231 card by about 12 downward, and adds a shadow; a smaller gap put
    /// the lifted picture on its own title (measured in the simulator, 2026-11-14). Plain constants:
    /// no other screen has a lifted picture over a title yet.
    static let tileTitleGap: CGFloat = 34
    static let cardTitleGap: CGFloat = 28
    /// A text cell's height.
    static let textCellHeight: CGFloat = 96

    static func columns(_ count: Int, width: CGFloat) -> [GridItem] {
        Array(repeating: GridItem(.fixed(width), spacing: gutter), count: count)
    }
}

struct StartPageView: View {
    let library: LibraryStore
    let settings: BrowserSettings
    /// The start page of a private tab: Favorites only, on the private backdrop, no icon requests.
    let isPrivate: Bool
    /// What Recently Closed lists, newest first (`TabManager.recentlyClosed`); never for a private tab.
    var recentlyClosed: [TabManager.ClosedTab] = []
    let onOpen: (URL) -> Void
    let onSearch: () -> Void
    /// A Continue Watching video was chosen: open its page and play it from where it stopped.
    var onResume: (URL) -> Void = { _ in }
    /// A closed tab was chosen: open it again.
    var onReopen: (TabManager.ClosedTab) -> Void = { _ in }
    /// The picture of a page an open tab still holds, for a Continue Watching card.
    var pageImage: (URL) -> UIImage? = { _ in nil }

    /// Read when the page is made: it is made again each time it shows. (A shelf with nothing to
    /// show has no view, so it would never get an `onAppear` to read them in.)
    @State private var watching: [WatchEntry] = BrowserStore.shared.continueWatching(
        limit: StartPageShelf.continueWatching.limit)

    /// Where focus starts (DESIGN.md, The start page): the first item of the first shelf, and with no
    /// shelf the search field, which stands in for the address until the toolbar comes (stage 6).
    @FocusState private var searchFocused: Bool
    @FocusState private var firstFocused: Bool
    /// Focus has been put on the first item once; after that the field's focus is the person's own.
    @State private var startedFocus = false

    private var frequentlyVisited: [HistoryEntry] {
        isPrivate ? [] : Array(library.topSites.prefix(StartPageShelf.frequentlyVisited.limit))
    }

    private var shelves: [StartPageShelf] {
        StartPageShelf.shelves(
            isPrivate: isPrivate, continueWatching: watching.count, favorites: library.favorites.count,
            frequentlyVisited: frequentlyVisited.count, recentlyClosed: recentlyClosed.count)
    }

    var body: some View {
        ZStack {
            // Solid: the content layer has no glow or gradient (DESIGN.md, Elevation & Depth).
            (isPrivate ? Theme.color(.surfacePrivate) : Theme.backdrop).ignoresSafeArea()

            // The scroll view starts inside the safe area's 60 points at the top and bottom.
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: StartPageGrid.shelfGap) {
                    VStack(alignment: .leading, spacing: StartPageGrid.shelfGap) {
                        searchField
                        if isPrivate { privateNotice }
                    }
                    .padding(.horizontal, StartPageGrid.safeSide)
                    ForEach(shelves, id: \.self) { shelf in
                        switch shelf {
                        case .continueWatching: continueWatchingShelf
                        case .favorites: favoritesShelf
                        case .frequentlyVisited: frequentlyVisitedShelf
                        case .recentlyClosed: recentlyClosedShelf
                        }
                    }
                }
            }
        }
        // `defaultFocus` did not move focus off the search field, which the focus engine picks by
        // position, so the page asks for the first item itself. Once it has faded in (a few tries,
        // for a page that appears while a panel closes over it) and, for a page under a PIN pad, the
        // first time the field gains focus after that (`onChange`). Later moves to the field are the
        // person's own (Up from the first shelf).
        .task {
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(350))
                if firstFocused || shelves.isEmpty { return }
                if searchFocused {
                    startedFocus = true
                    firstFocused = true
                    return
                }
            }
        }
        .onChange(of: searchFocused) { _, nowFocused in
            guard nowFocused, !startedFocus, !shelves.isEmpty else { return }
            startedFocus = true
            // Not in the same update: focus asked for as it lands elsewhere is dropped.
            Task {
                try? await Task.sleep(for: .milliseconds(350))
                if searchFocused { firstFocused = true }
            }
        }
    }

    // MARK: Top

    /// The toolbar's stand-in: the one control at the top, centred on the toolbar's width.
    private var searchField: some View {
        Button(action: onSearch) {
            HStack(spacing: 20) {
                Image(systemName: "magnifyingglass")
                    .accessibilityHidden(true)
                Text("Search \(settings.searchEngine.name) or enter a website")
                Spacer(minLength: 0)
            }
            .font(.body)
            .padding(.horizontal, 36)
            .frame(width: CGFloat(SpacingToken.toolbarWidth.value))
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .focused($searchFocused)
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("start.search")
    }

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
                        withAnimation {
                            watching = BrowserStore.shared.continueWatching(
                                limit: StartPageShelf.continueWatching.limit)
                        }
                    }
                }
            }
        }
    }

    private var favoritesShelf: some View {
        shelf("Favorites") {
            LazyVGrid(
                columns: StartPageGrid.columns(StartPageShelf.siteTileColumns, width: StartPageGrid.siteTileWidth),
                alignment: .leading, spacing: StartPageGrid.gutter
            ) {
                ForEach(library.favorites.prefix(StartPageShelf.favorites.limit)) { favorite in
                    let isFirstFavorite = favorite.id == library.favorites.first?.id
                    SiteTile(
                        title: favorite.tileTitle, url: favorite.url, subtitle: URLResolver.displayHost(favorite.url),
                        allowsNetwork: !isPrivate, icon: favorite.icon,
                        focus: firstBinding(.favorites, isFirstFavorite)
                    ) {
                        onOpen(favorite.url)
                    }
                    .contextMenu {
                        Button {
                            library.moveToFront(favorite)
                        } label: {
                            Label("Move to Front", systemImage: "arrow.left.to.line")
                        }
                        Button(role: .destructive) {
                            library.toggleFavorite(favorite)
                        } label: {
                            Label("Remove from Start Page", systemImage: "star.slash")
                        }
                    }
                }
            }
            .padding(.vertical, StartPageGrid.titleGap)
            .padding(.horizontal, StartPageGrid.safeSide)
        }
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
                    .frame(width: StartPageGrid.siteTileWidth)
                }
            }
        }
    }

    private var recentlyClosedShelf: some View {
        shelf("Recently Closed") {
            LazyVGrid(
                columns: StartPageGrid.columns(StartPageShelf.textCellColumns, width: StartPageGrid.textCellWidth),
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
                }
            }
            .padding(.vertical, StartPageGrid.titleGap)
            .padding(.horizontal, StartPageGrid.safeSide)
        }
    }
}

/// A text cell (DESIGN.md, Layout): a title and the host under it, 560 × 96, solid.
private struct TextCell: View {
    let title: String
    let detail: String
    var focus: FocusState<Bool>.Binding? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .lineLimit(1)
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(Theme.color(.secondary))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.horizontal, 28)
            .frame(
                width: StartPageGrid.textCellWidth, height: StartPageGrid.textCellHeight, alignment: .leading)
        }
        .buttonStyle(.card)
        .buttonBorderShape(.roundedRectangle(radius: RadiusToken.md.radius))
        .startFocus(focus)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Binds `focus` to this view when there is one, and names it `start.first` for the UI tests and
    /// the agent tool: it is where the start page's focus begins, and which item that is changes
    /// with the shelves, the name does not.
    @ViewBuilder
    func startFocus(_ focus: FocusState<Bool>.Binding?) -> some View {
        if let focus {
            self.focused(focus).accessibilityIdentifier("start.first")
        } else {
            self
        }
    }
}
