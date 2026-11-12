import BrowserCore
import Foundation
import Testing

/// The Top Shelf shows on the Home Screen to anyone in the room, so the owner's rule (2026-11-12)
/// is that a profile's favourites reach it only when the profile could be opened by anyone: never
/// Guest's, never a PIN profile's. What the app wrote to the App Group is what the extension shows,
/// so clearing must leave nothing behind for it to read.
@Suite struct ShelfFavoritesTests {
    private func store() throws -> (ShelfStore, String) {
        let suite = "BrowserTests.shelf.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appending(path: "shelf-\(UUID().uuidString)")
        return (ShelfStore(defaults: defaults, folder: folder), suite)
    }

    private let sample = ShelfFavorites(items: [
        .init(title: "Example", url: URL(string: "https://example.com")!, image: "1505.png"),
        .init(title: "Video", url: URL(string: "https://video.example/watch?v=1")!),
    ])

    @Test("Only a profile anyone can open shows on the Top Shelf: not Guest, not a profile with a PIN")
    func whoMayShow() {
        #expect(ShelfFavorites.mayShow(isGuest: false, hasPIN: false))
        #expect(!ShelfFavorites.mayShow(isGuest: false, hasPIN: true), "the PIN keeps children out")
        #expect(!ShelfFavorites.mayShow(isGuest: true, hasPIN: false), "Guest leaves nothing behind")
    }

    @Test("What the app saves is what the extension loads")
    func roundTrip() throws {
        let (store, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        #expect(store.load() == nil)
        store.save(sample)
        #expect(store.load() == sample)
    }

    @Test("Clearing removes both lists and every tile, so a PIN profile's shelf shows nothing of another's")
    func clearLeavesNothing() throws {
        let (store, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        try FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
        let tile = store.folder.appending(path: "1505.png")
        try Data([1, 2, 3]).write(to: tile)
        store.save(sample)
        store.save(watching)

        store.clear()

        #expect(store.load() == nil)
        #expect(store.loadWatching() == nil, "what the profile watched must not stay on the Home Screen")
        #expect(store.content() == .empty)
        #expect(!FileManager.default.fileExists(atPath: tile.path))
        #expect(!FileManager.default.fileExists(atPath: store.folder.path))
        store.clear()  // Clearing an empty shelf (a second PIN switch) is fine.
        #expect(store.load() == nil)
    }

    private let watching = ShelfWatching(items: [
        .init(title: "Film", url: URL(string: "https://video.example/watch?v=2")!, progress: 0.42, image: "w1.png")
    ])

    private func entry(_ n: Int, position: Double, duration: Double, title: String = "") -> WatchEntry {
        let page = URL(string: "https://video.example/watch?v=\(n)")!
        return WatchEntry(
            key: "\(page)\nvideo.example/v\(n).mp4", page: page, title: title, position: position, duration: duration,
            updated: Date(timeIntervalSinceReferenceDate: Double(n)))
    }

    @Test("Continue Watching keeps the row's order (newest first), at most 10, with progress in whole percent")
    func watchingItems() {
        let entries = (0..<14).map { entry($0, position: 600, duration: 1800, title: "Episode \($0)") }
        let items = ShelfWatching.items(from: entries)
        #expect(items.count == 10, "the shelf is small, and so is what it leaves in the App Group")
        #expect(items.map(\.title) == (0..<10).map { "Episode \($0)" })
        #expect(items.first?.progress == 0.33)
        #expect(items.first?.url == URL(string: "https://video.example/watch?v=0"))
    }

    @Test("A video of unknown length shows no progress bar, rather than an empty or a full one")
    func noProgressWithoutDuration() {
        let items = ShelfWatching.items(from: [
            entry(1, position: 600, duration: 0), entry(2, position: 900, duration: 1800),
        ])
        #expect(items.map(\.progress) == [nil, 0.5])
    }

    @Test("A checkpoint every 10 s that moves under a percent leaves the shelf as it was, so it is not rewritten")
    func checkpointsWithinAPercent() {
        let before = ShelfWatching.items(from: [entry(1, position: 1200, duration: 7200)])
        let after = ShelfWatching.items(from: [entry(1, position: 1210, duration: 7200)])
        #expect(before == after)
    }

    @Test("A page without a title is named by its site, not left blank on the shelf")
    func untitledPage() {
        #expect(ShelfWatching.items(from: [entry(1, position: 60, duration: 600)]).first?.title == "video.example")
    }

    @Test("The extension shows Continue Watching above the favourites, each item opening its page in the app")
    func sectionsOrder() throws {
        let sections = ShelfSection.sections(favorites: sample, watching: watching)
        #expect(sections.map(\.kind) == [.continueWatching, .favorites])
        let film = try #require(sections.first?.items.first)
        #expect(film.title == "Film")
        #expect(film.progress == 0.42)
        #expect(film.image == "w1.png")
        let link = try #require(film.link)
        #expect(ShelfLink.target(of: link) == URL(string: "https://video.example/watch?v=2"))
        #expect(sections[1].items.allSatisfy { $0.progress == nil }, "a favourite is not a video")
        let ids = sections.flatMap(\.items).map(\.identifier)
        #expect(Set(ids).count == ids.count, "tvOS needs every identifier on the shelf unique")
    }

    @Test("An empty section is left out: no Continue Watching heading over nothing")
    func emptySections() {
        #expect(
            ShelfSection.sections(favorites: sample, watching: ShelfWatching(items: [])).map(\.kind) == [.favorites])
        #expect(ShelfSection.sections(favorites: nil, watching: watching).map(\.kind) == [.continueWatching])
        #expect(ShelfSection.sections(favorites: nil, watching: nil).isEmpty)
    }

    @Test("What the app saves for Continue Watching is what the extension shows")
    func watchingRoundTrip() throws {
        let (store, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        store.save(watching)
        #expect(store.loadWatching() == watching)
        guard case .carousel(let items) = store.content() else {
            Issue.record("Automatic shows a carousel while something is to continue")
            return
        }
        #expect(items.first?.title == "Film")
    }

    @Test("A bundle without WBAppGroup has no shelf store, rather than one in a made-up group")
    func noGroupWithoutTheKey() {
        // The test runner's bundle names no App Group.
        #expect(AppGroup.identifier(in: .main) == nil)
        #expect(ShelfStore.group(in: .main) == nil)
    }
}
