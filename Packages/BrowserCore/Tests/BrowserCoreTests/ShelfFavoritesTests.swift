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

    @Test("Clearing removes the list and every tile, so a PIN profile's shelf shows nothing of another's")
    func clearLeavesNothing() throws {
        let (store, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        try FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
        let tile = store.folder.appending(path: "1505.png")
        try Data([1, 2, 3]).write(to: tile)
        store.save(sample)

        store.clear()

        #expect(store.load() == nil)
        #expect(!FileManager.default.fileExists(atPath: tile.path))
        #expect(!FileManager.default.fileExists(atPath: store.folder.path))
        store.clear()  // Clearing an empty shelf (a second PIN switch) is fine.
        #expect(store.load() == nil)
    }

    @Test("A bundle without WBAppGroup has no shelf store, rather than one in a made-up group")
    func noGroupWithoutTheKey() {
        // The test runner's bundle names no App Group.
        #expect(AppGroup.identifier(in: .main) == nil)
        #expect(ShelfStore.group(in: .main) == nil)
    }
}
