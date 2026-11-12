//
//  ShelfLayout.swift
//  BrowserCore
//
//  How the Top Shelf lays out Continue Watching and the favourites (owner, 2026-11-12): both
//  layouts stay in the code, and one function picks between them from the state, so the design
//  can change later without rewriting either.
//
//  - Rows (`TVTopShelfSectionedContent`): Continue Watching in 16:9 tiles with a progress bar,
//    then the favourites as small square tiles.
//  - Carousel (`TVTopShelfCarouselContent`, actions style): one large picture per video, with
//    its title, site and length and a Play button that opens the page and plays the video on.
//
//  Settings > Top Shelf chooses: Automatic (the carousel while something is to continue, the
//  rows otherwise), Rows, or Carousel (the favourites become the carousel when nothing is to
//  continue).
//

import Foundation

/// Settings > Top Shelf.
public enum ShelfLayout: String, Codable, CaseIterable, Sendable {
    case automatic, rows, carousel
}

/// What the Top Shelf shows, decided in one place (`make`) from the layout chosen and the state.
public enum ShelfContent: Equatable, Sendable {
    /// tvOS's own picture: Guest, a profile with a PIN, or nothing to show.
    case empty
    case rows([ShelfSection])
    case carousel([ShelfCarouselItem])

    /// `mayShow` is `ShelfFavorites.mayShow` for the active profile.
    public static func make(
        layout: ShelfLayout, mayShow: Bool, favorites: ShelfFavorites?, watching: ShelfWatching?
    ) -> ShelfContent {
        let videos = watching?.items ?? []
        let sites = favorites?.items ?? []
        guard mayShow, !videos.isEmpty || !sites.isEmpty else { return .empty }
        switch layout {
        case .rows:
            break
        case .automatic:
            if !videos.isEmpty { return .carousel(ShelfCarouselItem.items(videos: videos, sites: [])) }
        case .carousel:
            return .carousel(ShelfCarouselItem.items(videos: videos, sites: videos.isEmpty ? sites : []))
        }
        return .rows(ShelfSection.sections(favorites: favorites, watching: watching))
    }

    /// Whether the app must draw the carousel's large pictures: only for what it shows, so the
    /// App Group holds no 1920 × 1080 picture the shelf does not use.
    public var isCarousel: Bool {
        if case .carousel = self { return true }
        return false
    }
}

/// One item of the carousel, as the extension builds it.
public struct ShelfCarouselItem: Equatable, Sendable {
    /// Unique on the whole shelf.
    public var identifier: String
    public var title: String
    /// The site, shown above the title (`contextTitle`).
    public var site: String
    /// The large picture's file name in the store's folder.
    public var artwork: String?
    /// The Play button: a video's page opens and the video plays from where it stopped; a site
    /// opens.
    public var playLink: URL?
    /// Selecting the item outside its buttons, and More Info: the page opens, nothing plays.
    public var openLink: URL?
    /// How much was watched, from 0 to 1; nil for a site or an unknown length.
    public var progress: Double?
    /// The video's length in seconds; nil for a site or an unknown length.
    public var duration: Double?
    /// A Continue Watching video, not a favourite site.
    public var isVideo: Bool

    static func items(videos: [ShelfWatching.Item], sites: [ShelfFavorites.Item]) -> [ShelfCarouselItem] {
        let watched = videos.enumerated().map { index, item in
            ShelfCarouselItem(
                identifier: "watch-\(index)-\(item.url.absoluteString)", title: item.title,
                site: URLResolver.displayHost(item.url), artwork: item.artwork,
                playLink: ShelfLink.openLink(for: item.url, resume: true), openLink: ShelfLink.openLink(for: item.url),
                progress: item.progress, duration: item.duration, isVideo: true)
        }
        let favorites = sites.enumerated().map { index, item in
            ShelfCarouselItem(
                identifier: "\(index)-\(item.url.absoluteString)", title: item.title,
                site: URLResolver.displayHost(item.url), artwork: item.artwork,
                playLink: ShelfLink.openLink(for: item.url), openLink: ShelfLink.openLink(for: item.url),
                progress: nil, duration: nil, isVideo: false)
        }
        return watched + favorites
    }
}

/// Which page snapshot, if any, can stand for a shelf item's page. Snapshots are kept per tab and
/// node (`PageSnapshots`), not by address, so this searches the open normal tabs' histories for
/// the page and takes the visit seen last. A private tab's never: its snapshots stay in memory
/// and its pages must not reach the Home Screen.
public enum ShelfSnapshot {
    public struct Tab: Sendable {
        public var id: UUID
        public var isPrivate: Bool
        public var nodes: [NavigationTree.Node]

        public init(id: UUID, isPrivate: Bool, nodes: [NavigationTree.Node]) {
            self.id = id
            self.isPrivate = isPrivate
            self.nodes = nodes
        }
    }

    /// The snapshot's key for `page`, compared as history compares pages, without the fragment.
    public static func key(for page: URL, in tabs: [Tab]) -> PageSnapshots.Key? {
        let target = comparable(page)
        var best: (key: PageSnapshots.Key, seen: Date)?
        for tab in tabs where !tab.isPrivate {
            for node in tab.nodes where comparable(node.url) == target {
                if best.map({ node.lastVisited > $0.seen }) ?? true {
                    best = (PageSnapshots.Key(tab: tab.id, node: node.id), node.lastVisited)
                }
            }
        }
        return best?.key
    }

    private static func comparable(_ url: URL) -> String {
        guard url.fragment != nil, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url.normalizedForComparison
        }
        components.fragment = nil
        return (components.url ?? url).normalizedForComparison
    }
}
