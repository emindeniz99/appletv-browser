//
//  StartPageView.swift
//  Browser
//
//  What a new tab shows (DESIGN.md, The start page): shelves on the grid over a solid backdrop,
//  Continue Watching first, then Favorites, Frequently Visited and Recently Closed. A shelf with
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
    /// The start page of a private tab: Favorites only, on the private backdrop, no icon requests.
    let isPrivate: Bool
    /// What Recently Closed lists, newest first (`TabManager.recentlyClosed`); never for a private tab.
    var recentlyClosed: [TabManager.ClosedTab] = []
    let onOpen: (URL) -> Void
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

    /// Where focus starts (DESIGN.md, The start page): the first item of the first shelf. With no
    /// shelf the page has nothing to focus, and the browser puts focus on the toolbar's address.
    @FocusState private var firstFocused: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                    // The toolbar's room: it floats over the page in its own host.
                    Color.clear.frame(height: CGFloat(SpacingToken.toolbarHeight.value))
                        .accessibilityHidden(true)
                    if isPrivate {
                        privateNotice.padding(.horizontal, StartPageGrid.safeSide)
                    }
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
                }
            }
        }
    }

    private var favoritesShelf: some View {
        shelf("Favorites") {
            LazyVGrid(
                columns: StartPageGrid.columns(.siteTile, typeSize), alignment: .leading,
                spacing: StartPageGrid.gutter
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
                    .frame(width: StartPageGrid.width(.siteTile, typeSize))
                }
            }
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
    @Environment(\.dynamicTypeSize) private var typeSize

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
            .padding(.vertical, typeSize.isAccessibilitySize ? CGFloat(SpacingToken.md.value) : 0)
            .frame(
                width: StartPageGrid.width(.textCell, typeSize), alignment: .leading
            )
            .frame(minHeight: StartPageGrid.textCellHeight)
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
