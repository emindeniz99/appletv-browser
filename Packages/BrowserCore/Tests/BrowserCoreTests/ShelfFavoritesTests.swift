import BrowserCore
import Foundation
import Testing

/// What the app writes to the App Group is what the Top Shelf extension shows, and the group comes
/// from the bundle (`WBAppGroup`), never a name in code.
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

    @Test("What the app saves is what the extension loads")
    func roundTrip() throws {
        let (store, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        #expect(store.load() == nil)
        store.save(sample)
        #expect(store.load() == sample)
    }

    @Test("A bundle without WBAppGroup has no shelf store, rather than one in a made-up group")
    func noGroupWithoutTheKey() {
        // The test runner's bundle names no App Group.
        #expect(AppGroup.identifier(in: .main) == nil)
        #expect(ShelfStore.group(in: .main) == nil)
    }
}
