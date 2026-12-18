//
//  TopShelfPublisher.swift
//  Browser
//
//  Keeps the Top Shelf in step with Continue Watching, the favourites and Settings > Top Shelf:
//  draws the pictures the chosen layout needs into the App Group shared with the Top Shelf
//  extension (`ShelfStore`) and tells tvOS the shelf changed. Only the active profile's, and only
//  when `ShelfFavorites.mayShow` allows it; otherwise the shelf is cleared
//  (`ProfileContext.updateTopShelf`). Continue Watching comes from the profile's store, which
//  keeps positions for normal tabs only, so a private tab's video never reaches the shelf.
//
//  Pictures, each drawn once and kept under a name that changes with what it shows:
//  - rows: a 16:9 tile per video (the page's snapshot when an open normal tab has one, else its
//    site's tile) and a square tile per favourite: the site's colour with its icon at its own size,
//    never a small icon enlarged (DESIGN.md, Top Shelf);
//  - carousel: a 1920 × 1080 picture per item (the page's snapshot, else the site's colour with
//    its icon and the title), as JPEG to keep the group small.
//  Only what the layout shows is drawn; the rest is deleted.
//

import BrowserCore
import BrowserStore
import Observation
import SwiftUI
import TVServices

@MainActor
final class TopShelfPublisher {
    static let shared = TopShelfPublisher()

    private var observation: Task<Void, Never>?
    private var publishTask: Task<Void, Never>?
    /// The store whose position changes the shelf follows, to stop following it.
    private weak var watchedStore: BrowserStore?
    /// The favourites, for a tile's colour and large icon (`FavoriteIcon`).
    private weak var library: LibraryStore?
    private let maxItems = 12
    /// The favourites and the layout; nil until first read, so nothing is published before.
    private var observed: Observed?
    private var watching: [ShelfWatching.Item] = []

    private struct Observed: Equatable {
        var favorites: [ShelfFavorites.Item]
        /// Each favourite's large icon, so one that arrives publishes the shelf again.
        var icons: [FavoriteIcon?]
        var layout: ShelfLayout
    }

    /// Publishes the shelf a second after it starts, and again after every change to the
    /// favourites, Continue Watching or the layout once they have been still for a second.
    func start(library: LibraryStore, store: BrowserStore, settings: BrowserSettings) {
        stop()
        watchedStore = store
        self.library = library
        watching = Self.watching(in: store)
        store.onPositionsChange = { [weak self, weak store] in
            guard let self, let store else { return }
            let items = Self.watching(in: store)
            guard items != watching else { return }
            watching = items
            publishSoon()
        }
        observation = Task { [weak self, maxItems] in
            let changes = Observations {
                let favorites = library.favorites.prefix(maxItems)
                return Observed(
                    // A favourite marked Open as App opens as the app from the shelf too (C32).
                    favorites: favorites.map {
                        ShelfFavorites.Item(title: $0.title, url: $0.url, opensAsApp: $0.isWebApp)
                    },
                    icons: favorites.map(\.icon), layout: settings.topShelf)
            }
            for await value in changes where value != self?.observed {
                self?.observed = value
                self?.publishSoon()
            }
        }
    }

    /// Guest, or a profile with a PIN: nothing of it reaches the Top Shelf, and what another
    /// profile published goes too, so the shelf shows tvOS's empty state.
    func clear() {
        stop()
        ShelfStore.group()?.clear()
        TVTopShelfContentProvider.topShelfContentDidChange()
    }

    private func stop() {
        observation?.cancel()
        observation = nil
        publishTask?.cancel()
        publishTask = nil
        watchedStore?.onPositionsChange = {}
        watchedStore = nil
        observed = nil
        watching = []
    }

    private static func watching(in store: BrowserStore) -> [ShelfWatching.Item] {
        ShelfWatching.items(from: store.continueWatching(limit: ShelfWatching.maxItems))
    }

    private func publishSoon() {
        guard let observed else { return }
        let watching = self.watching
        publishTask?.cancel()
        publishTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self, let store = ShelfStore.group() else { return }
            let folder = store.folder
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // What the extension will show, from the same function it uses.
            let content = ShelfContent.make(
                layout: observed.layout, mayShow: true, favorites: ShelfFavorites(items: observed.favorites),
                watching: ShelfWatching(items: watching))
            let tabs = Self.openTabs()
            var videos = watching
            var sites = observed.favorites
            for index in videos.indices {
                let item = videos[index]
                let snapshot = Self.snapshot(for: item.url, in: tabs)
                if content.isCarousel {
                    let caption = Caption(
                        title: item.title, site: URLResolver.displayHost(item.url), progress: item.progress,
                        duration: item.duration)
                    videos[index].artwork = await picture(.carousel, item.url, caption, snapshot, in: folder)
                } else {
                    videos[index].image = await picture(.wide, item.url, nil, snapshot, in: folder)
                }
                guard !Task.isCancelled else { return }
            }
            // The carousel shows the favourites only when nothing is to continue.
            let carouselSites = content.isCarousel && watching.isEmpty
            if !content.isCarousel || carouselSites {
                for index in sites.indices {
                    let item = sites[index]
                    if carouselSites {
                        let snapshot = Self.snapshot(for: item.url, in: tabs)
                        let caption = Caption(
                            title: item.title, site: URLResolver.displayHost(item.url), progress: nil, duration: nil)
                        sites[index].artwork = await picture(.carousel, item.url, caption, snapshot, in: folder)
                    } else {
                        sites[index].image = await picture(.square, item.url, nil, nil, in: folder)
                    }
                    guard !Task.isCancelled else { return }
                }
            }
            let used = videos.flatMap { [$0.image, $0.artwork] } + sites.flatMap { [$0.image, $0.artwork] }
            Self.removeUnused(in: folder, keeping: Set(used.compactMap { $0 }))
            store.save(observed.layout)
            store.save(ShelfFavorites(items: sites))
            store.save(ShelfWatching(items: videos))
            TVTopShelfContentProvider.topShelfContentDidChange()
        }
    }

    // MARK: Pictures

    enum PictureKind {
        /// 16:9 for a video in the rows.
        case wide
        /// 1:1 for a site in the rows.
        case square
        /// The carousel's full-width picture.
        case carousel

        var size: CGSize {
            switch self {
            case .wide: CGSize(width: 800, height: 450)
            case .square: CGSize(width: 400, height: 400)
            case .carousel: CGSize(width: 1920, height: 1080)
            }
        }
    }

    /// What the carousel's picture says: tvOS's actions style draws only its Play and More Info
    /// buttons over the picture, no title (seen in the simulator), so the picture carries the
    /// title, the site and, for a video, how far it was watched.
    struct Caption: Hashable {
        var title: String
        var site: String
        var progress: Double?
        var duration: Double?

        /// The minutes left, as the start page's Continue Watching row says them.
        var minutesLeft: Int? {
            guard let progress, let duration, duration > 0 else { return nil }
            return max(1, Int(saturating: (duration * (1 - progress) / 60).rounded(.up)))
        }
    }

    /// The open normal tabs' pages, for `ShelfSnapshot`.
    private static func openTabs() -> [ShelfSnapshot.Tab] {
        let browser = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.windows.first?.rootViewController as? BrowserViewController }.first
        return (browser?.tabManager.tabs ?? []).map {
            ShelfSnapshot.Tab(id: $0.id, isPrivate: $0.isPrivate, nodes: $0.navigationTree.nodes)
        }
    }

    private static func snapshot(for page: URL, in tabs: [ShelfSnapshot.Tab]) -> (PageSnapshots.Key, UIImage)? {
        guard let key = ShelfSnapshot.key(for: page, in: tabs),
            let data = ProfileStorage.current.pageSnapshots.snapshot(tab: key.tab, node: key.node),
            let image = UIImage(data: data)
        else { return nil }
        return (key, image)
    }

    /// The picture's file name in `folder`, drawn when it is not there yet; nil when it could not
    /// be made. The name changes with what the picture shows (`ShelfPictureName`): the site's tiles
    /// are shared by its pages and carry the icon they show (a monogram tile is named apart, so
    /// it is drawn again once an icon comes), a snapshot's picture is the snapshot's, and a
    /// carousel picture carries its caption (so it is drawn again as the progress moves, about
    /// once per percent).
    private func picture(
        _ kind: PictureKind, _ url: URL, _ caption: Caption?, _ snapshot: (PageSnapshots.Key, UIImage)?,
        in folder: URL
    ) async -> String? {
        let host = URLResolver.displayHost(url)
        var seed: String
        switch (kind, snapshot) {
        case (.square, _): seed = "square:" + host
        case (_, .some((let key, _))): seed = "\(kind):\(key.tab.uuidString)-\(key.node)"
        case (_, nil): seed = "\(kind):\(host)"
        }
        if let caption {
            seed += "\n\(caption.title)\n\(caption.progress.map { String($0) } ?? "")\n\(caption.minutesLeft ?? 0)"
        }
        let jpeg = kind == .carousel || snapshot != nil
        // Looked up for every publish: a site icon comes from the cache once fetched, and a site
        // with none is asked again (once a session, `FaviconStore`).
        let icon = snapshot == nil ? await siteIcon(for: url) : nil
        guard !Task.isCancelled else { return nil }
        let name = ShelfPictureName.make(
            seed: seed, icon: snapshot == nil ? icon?.tile ?? .monogram : nil, version: Self.drawingVersion,
            jpeg: jpeg)
        let file = folder.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: file.path) {
            // Drawn once and kept, so in one appearance: the tokens' colours are dynamic, and the
            // renderer would otherwise take whatever its environment says.
            let view = ShelfPicture(kind: kind, host: host, caption: caption, icon: icon, snapshot: snapshot?.1)
                .environment(\.colorScheme, Theme.topShelfAppearance == .light ? .light : .dark)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            let data = jpeg ? renderer.uiImage?.jpegData(compressionQuality: 0.7) : renderer.uiImage?.pngData()
            if let data { try? data.write(to: file) }
        }
        return FileManager.default.fileExists(atPath: file.path) ? name : nil
    }

    /// The site's icon for its tile: the favourite's large icon from its manifest when there is
    /// one, else the site icon (`FaviconStore`).
    private func siteIcon(for url: URL) async -> ShelfIcon? {
        let favorite = library?.favorites.first { $0.url.normalizedForComparison == url.normalizedForComparison }
        if let large = favorite?.icon, let image = FavoriteIconStore.shared.image(file: large.file) {
            return ShelfIcon(
                image: image, isLarge: true, color: large.color.flatMap(SiteColor.init(hex:)),
                tile: .large(file: large.file, color: large.color))
        }
        guard let image = await FaviconStore.shared.image(for: url, allowsNetwork: true), let png = image.pngData()
        else { return nil }
        return ShelfIcon(image: image, isLarge: false, color: nil, tile: .siteIcon(png: png))
    }

    /// Part of every picture's name. tvOS keeps a shelf picture by its address and does not read
    /// the file again (seen in the simulator: a picture drawn anew under the same name kept
    /// showing the old one), so a change to how pictures are drawn must change their names.
    private static let drawingVersion = 5

    private static func removeUnused(in folder: URL, keeping names: Set<String>) {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for file in files where !names.contains(file) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
        }
    }
}

/// A site's icon as the Top Shelf draws it (`TopShelfPublisher.siteIcon`).
struct ShelfIcon {
    let image: UIImage
    /// The site's large icon (drawn for a home screen, edge to edge), not a site icon.
    let isLarge: Bool
    /// The site's own colour (its manifest's `theme_color`), behind a large icon's transparent parts.
    let color: SiteColor?
    /// What the tile shows, for its name.
    let tile: ShelfTileIcon
}

/// A Top Shelf picture: the page's snapshot filling it, or the site's tile (DESIGN.md, Top Shelf):
/// the site's colour with its icon at its own size, never a small icon enlarged, and the monogram
/// where there is no icon. A carousel picture also carries its caption. The picture is rendered at
/// the system's pixel size and scaled by the system, so its text takes the text styles at the default
/// size (pinned below: Larger Text must not change a picture that is drawn once and kept).
private struct ShelfPicture: View {
    let kind: TopShelfPublisher.PictureKind
    let host: String
    let caption: TopShelfPublisher.Caption?
    let icon: ShelfIcon?
    let snapshot: UIImage?

    private var monogram: SiteMonogram { SiteMonogram.of(host: host) }

    /// The tile's colour: the site's own where its manifest gave one, else its monogram colour.
    private var tileColor: Color {
        if let site = icon?.color { return site.color }
        return Theme.color(monogram.background)
    }

    /// The caption's ink on the tile: white over a snapshot's scrim, else black or white by contrast.
    private var ink: Color {
        if snapshot != nil || icon?.color != nil { return Theme.ink(isDark: false).color }
        return Theme.ink(isDark: monogram.labelIsDark(in: Theme.topShelfAppearance)).color
    }

    /// The icon's room on a tile: the share of the tile a 132-point icon takes in a 260-point cell
    /// (DESIGN.md, Layout), or a 16:9 card's 96 in 410.
    private var iconRoom: CGFloat {
        switch kind {
        case .square: kind.size.width * 132 / 260
        case .wide: kind.size.width * 96 / 410
        case .carousel: 240
        }
    }

    var body: some View {
        let size = kind.size
        ZStack {
            if let snapshot {
                Image(uiImage: snapshot).resizable().interpolation(.high).scaledToFill()
                    .frame(width: size.width, height: size.height).clipped()
                // tvOS draws the row's progress bar in white over the bottom, and the carousel's
                // caption is white: a white page would hide both (seen in the simulator).
                if kind == .carousel {
                    Rectangle().fill(Theme.color(.scrimModal))
                } else {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.5), .init(color: Theme.color(.scrimModal), location: 1),
                        ],
                        startPoint: .top, endPoint: .bottom)
                }
            } else {
                Rectangle().fill(tileColor)
                if kind != .carousel { siteIcon }
            }
            if let caption, kind == .carousel { captionView(caption) }
        }
        .frame(width: size.width, height: size.height)
        .dynamicTypeSize(.large)
    }

    /// Centred in the upper part: tvOS puts its Play and More Info buttons at the bottom centre
    /// and its arrows at the middle of both edges.
    private func captionView(_ caption: TopShelfPublisher.Caption) -> some View {
        VStack(spacing: 28) {
            if snapshot == nil { siteIcon }
            Text(caption.title)
                .font(.title)
                .multilineTextAlignment(.center)
                .lineLimit(2)
            Text(caption.site)
                .font(.headline)
                .opacity(0.85)
            if let progress = caption.progress {
                VStack(spacing: 14) {
                    // Drawn by hand: a ProgressView drawn off screen came out in the accent colour
                    // with no fill (seen in the simulator).
                    ZStack(alignment: .leading) {
                        Capsule().fill(ink.opacity(0.35)).frame(width: 560, height: 12)
                        Capsule().fill(ink).frame(width: 560 * min(1, max(0, progress)), height: 12)
                    }
                    if let minutes = caption.minutesLeft {
                        Text("\(minutes) min left").font(.callout).opacity(0.85)
                    }
                }
                .padding(.top, 8)
            }
        }
        .foregroundStyle(ink)
        .frame(width: 1400)
        .padding(.top, 110)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// The icon at its own size, at most the room the cell rules give it: a site icon is never drawn
    /// larger than its pixels, a large icon fills the room (it is drawn for one). Without an icon, or
    /// with one too small to stand alone, the monogram takes the room (`SiteMonogram.iconSide`).
    @ViewBuilder private var siteIcon: some View {
        if let icon,
            let side = SiteMonogram.iconSide(
                pixels: Double(
                    max(icon.image.size.width * icon.image.scale, icon.image.size.height * icon.image.scale)),
                room: Double(iconRoom), isLarge: icon.isLarge)
        {
            let side = CGFloat(side)
            ZStack {
                if !icon.isLarge {
                    // A site icon is drawn for a white page: it keeps one under it.
                    RoundedRectangle(cornerRadius: Theme.iconCorner(side + 32), style: .continuous)
                        .fill(.white)
                        .frame(width: side + 32, height: side + 32)
                }
                Image(uiImage: icon.image).resizable().interpolation(.high).scaledToFit()
                    .frame(width: side, height: side)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.iconCorner(side), style: .continuous))
            }
        } else {
            MonogramGlyph(monogram: monogram, size: iconRoom)
        }
    }
}
