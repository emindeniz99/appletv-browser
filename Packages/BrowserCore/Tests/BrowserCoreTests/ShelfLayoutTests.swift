import Foundation
import Testing

@testable import BrowserCore

/// The owner (2026-11-12) found the 16:9 favourites "huge buttons" and wants videos big and sites
/// small, with both layouts kept and one place choosing between them: Automatic is the carousel
/// while something is to continue and the rows otherwise; Rows and Carousel force one. Guest and
/// a profile with a PIN show nothing, whatever the setting.
@Suite struct ShelfLayoutTests {
    private let film = ShelfWatching.Item(
        title: "Film", url: URL(string: "https://video.example/watch?v=1")!, progress: 0.42, duration: 5_400,
        image: "w.jpg", artwork: "c.jpg")
    private let site = ShelfFavorites.Item(
        title: "Example", url: URL(string: "https://example.com/")!, image: "s.png", artwork: "cs.jpg")

    private func make(
        _ layout: ShelfLayout, mayShow: Bool = true, videos: [ShelfWatching.Item], sites: [ShelfFavorites.Item]
    ) -> ShelfContent {
        ShelfContent.make(
            layout: layout, mayShow: mayShow, favorites: ShelfFavorites(items: sites),
            watching: ShelfWatching(items: videos))
    }

    private func carouselTitles(_ content: ShelfContent) -> [String]? {
        guard case .carousel(let items) = content else { return nil }
        return items.map(\.title)
    }

    private func rowKinds(_ content: ShelfContent) -> [ShelfSection.Kind]? {
        guard case .rows(let sections) = content else { return nil }
        return sections.map(\.kind)
    }

    @Test("Automatic shows the carousel of videos while something is to continue")
    func automaticWithVideos() {
        #expect(carouselTitles(make(.automatic, videos: [film], sites: [site])) == ["Film"])
    }

    @Test("Automatic falls back to the rows when nothing is to continue: a carousel of sites is not the default")
    func automaticWithoutVideos() {
        #expect(rowKinds(make(.automatic, videos: [], sites: [site])) == [.favorites])
    }

    @Test("Rows keeps both rows, videos first, whatever is to continue")
    func rowsAlways() {
        #expect(rowKinds(make(.rows, videos: [film], sites: [site])) == [.continueWatching, .favorites])
    }

    @Test("Carousel shows the videos, and the favourites only when nothing is to continue")
    func carouselForced() {
        #expect(carouselTitles(make(.carousel, videos: [film], sites: [site])) == ["Film"])
        #expect(carouselTitles(make(.carousel, videos: [], sites: [site])) == ["Example"])
    }

    @Test("Guest and a profile with a PIN show nothing in any layout: the shelf is on the Home Screen for anyone")
    func pinOrGuestShowsNothing() {
        for layout in ShelfLayout.allCases {
            #expect(make(layout, mayShow: false, videos: [film], sites: [site]) == .empty)
            #expect(make(layout, videos: [], sites: []) == .empty, "no heading over nothing")
        }
    }

    @Test("Videos are wide with their progress, sites square: the owner's 'videos big, sites small'")
    func shapes() {
        #expect(ShelfSection.Kind.continueWatching.shape == .hdtv)
        #expect(ShelfSection.Kind.favorites.shape == .square)
    }

    @Test("A carousel video plays on from where it stopped; More Info only opens the page")
    func carouselActions() throws {
        guard case .carousel(let items) = make(.carousel, videos: [film], sites: []) else {
            Issue.record("not a carousel")
            return
        }
        let item = try #require(items.first)
        #expect(item.isVideo && item.progress == 0.42 && item.duration == 5_400)
        #expect(item.site == "video.example")
        #expect(item.artwork == "c.jpg", "the carousel uses the large picture, not the row's tile")
        let play = try #require(item.playLink)
        let open = try #require(item.openLink)
        #expect(ShelfLink.resumes(play))
        #expect(!ShelfLink.resumes(open))
        #expect(ShelfLink.target(of: play) == film.url && ShelfLink.target(of: open) == film.url)
    }

    @Test("A favourite in the carousel is a site, not a video: no resume, no progress")
    func carouselSites() throws {
        guard case .carousel(let items) = make(.carousel, videos: [], sites: [site]) else {
            Issue.record("not a carousel")
            return
        }
        let item = try #require(items.first)
        #expect(!item.isVideo && item.progress == nil && item.duration == nil)
        #expect(!ShelfLink.resumes(try #require(item.playLink)))
    }

    @Test("In the rows, Play on a video resumes it and selecting it opens the page")
    func rowActions() throws {
        guard case .rows(let sections) = make(.rows, videos: [film], sites: [site]) else {
            Issue.record("not rows")
            return
        }
        let video = try #require(sections.first?.items.first)
        #expect(ShelfLink.resumes(try #require(video.playLink)))
        #expect(!ShelfLink.resumes(try #require(video.link)))
        let favorite = try #require(sections.last?.items.first)
        #expect(!ShelfLink.resumes(try #require(favorite.playLink)), "a site has no video to play")
    }

    @Test("A link with resume still opens only http and https pages")
    func resumeLinkIsStillChecked() throws {
        let link = try #require(ShelfLink.openLink(for: URL(string: "javascript:alert(1)")!, resume: true))
        #expect(ShelfLink.target(of: link) == nil)
        #expect(!ShelfLink.resumes(link))
    }

    @Test("The layout chosen is saved for the extension, and clearing forgets it")
    func layoutRoundTrip() throws {
        let suite = "BrowserTests.shelfLayout.\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = ShelfStore(
            defaults: defaults, folder: FileManager.default.temporaryDirectory.appending(path: "shelf-\(UUID())"))
        #expect(store.loadLayout() == .automatic)
        store.save(.rows)
        store.save(ShelfWatching(items: [film]))
        store.save(ShelfFavorites(items: [site]))
        #expect(store.loadLayout() == .rows)
        #expect(rowKinds(store.content()) == [.continueWatching, .favorites])
        store.clear()
        #expect(store.loadLayout() == .automatic)
        #expect(store.content() == .empty)
    }
}

/// The carousel's picture is the page's own snapshot when an open tab has one; a private tab's
/// never, since what it showed must not reach the Home Screen.
@Suite struct ShelfSnapshotTests {
    private func tab(_ pages: [String], isPrivate: Bool = false, at start: Date) -> ShelfSnapshot.Tab {
        var tree = NavigationTree()
        for (index, _) in pages.enumerated() {
            let list = pages.prefix(index + 1).map { NavigationTree.Entry(url: URL(string: $0)!, title: $0) }
            tree.sync(list: list, current: index, at: start + Double(index))
        }
        return ShelfSnapshot.Tab(id: UUID(), isPrivate: isPrivate, nodes: tree.nodes)
    }

    @Test("The page's node in an open tab is found, its fragment ignored")
    func findsPage() throws {
        let open = tab(["https://example.com/", "https://video.example/watch?v=1"], at: Date(timeIntervalSince1970: 0))
        let key = try #require(ShelfSnapshot.key(for: URL(string: "https://video.example/watch?v=1#t=30")!, in: [open]))
        #expect(key.tab == open.id)
        #expect(open.nodes.first { $0.id == key.node }?.url.absoluteString == "https://video.example/watch?v=1")
    }

    @Test("Of two tabs with the page, the one that showed it last wins")
    func newestWins() throws {
        let page = "https://video.example/watch?v=1"
        let old = tab([page], at: Date(timeIntervalSince1970: 0))
        let new = tab([page], at: Date(timeIntervalSince1970: 1_000))
        #expect(ShelfSnapshot.key(for: URL(string: page)!, in: [new, old])?.tab == new.id)
        #expect(ShelfSnapshot.key(for: URL(string: page)!, in: [old, new])?.tab == new.id)
    }

    @Test("A private tab's page is never used, and a page in no tab has no snapshot")
    func privateAndMissing() {
        let page = "https://video.example/watch?v=1"
        let hidden = tab([page], isPrivate: true, at: Date(timeIntervalSince1970: 0))
        #expect(ShelfSnapshot.key(for: URL(string: page)!, in: [hidden]) == nil)
        #expect(ShelfSnapshot.key(for: URL(string: "https://other.example/")!, in: []) == nil)
    }
}
