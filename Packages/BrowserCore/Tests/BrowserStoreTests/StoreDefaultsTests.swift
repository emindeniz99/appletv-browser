import BrowserCore
import Foundation
import Testing

@testable import BrowserStore

/// Every setting and list the app kept in UserDefaults now lives in the store, behind a UserDefaults
/// subclass. A subclass is where this could break quietly: a value that does not come back, a
/// change nobody hears about, a read at launch that finds nothing.
@MainActor @Suite struct StoreDefaultsTests {
    @Test("Every kind of value comes back from a relaunch, and a removed one stays gone")
    func roundTrip() throws {
        let shelf = TestShelf()
        let store = BrowserStore.open(shelf: shelf.store)
        let defaults = store.defaults
        defaults.set(true, forKey: "b")
        defaults.set(3, forKey: "i")
        defaults.set(1.25, forKey: "d")
        defaults.set("çay", forKey: "s")
        defaults.set(Data([1, 2, 3]), forKey: "data")
        defaults.set(["a", "b"], forKey: "array")
        defaults.set(["k": 1], forKey: "dict")
        defaults.set(Date(timeIntervalSinceReferenceDate: 5), forKey: "date")
        defaults.set("gone", forKey: "removed")
        defaults.removeObject(forKey: "removed")
        BrowserStore.open(shelf: shelf.store).flush()

        let reopened = BrowserStore.open(shelf: shelf.store)
        let again = reopened.defaults
        #expect(again.bool(forKey: "b"))
        #expect(again.integer(forKey: "i") == 3)
        #expect(again.double(forKey: "d") == 1.25)
        #expect(again.string(forKey: "s") == "çay")
        #expect(again.data(forKey: "data") == Data([1, 2, 3]))
        #expect(again.stringArray(forKey: "array") == ["a", "b"])
        #expect(again.dictionary(forKey: "dict")?["k"] as? Int == 1)
        #expect(again.object(forKey: "date") as? Date == Date(timeIntervalSinceReferenceDate: 5))
        #expect(again.object(forKey: "removed") == nil)
        #expect(again.ownValue(forKey: "removed") == nil)
    }

    @Test("A value is there the moment the store opens: nothing waits for history to load")
    func readableAtOpen() throws {
        let shelf = TestShelf()
        let first = BrowserStore.open(shelf: shelf.store)
        for n in 0..<StoreTables.visitsPerSegment * 2 {
            first.context.insert(
                VisitRecord(
                    number: n + 1, key: "p\(n)", address: "https://example.com/\(n)", title: "P", lastVisited: Date(),
                    visitCount: 1))
        }
        try first.save()
        first.defaults.set("Kagi", forKey: "settings.searchEngine")
        first.flush()

        let store = BrowserStore.open(shelf: shelf.store)
        // History decodes in the background; the preferences were decoded before `open` returned.
        #expect(store.defaults.string(forKey: "settings.searchEngine") == "Kagi")
    }

    @Test("A change posts UserDefaults' notification and the key's KVO, as UserDefaults does")
    func observation() throws {
        let shelf = TestShelf()
        let store = BrowserStore.open(shelf: shelf.store)
        let defaults = store.defaults
        final class Watcher: NSObject {
            var changes: [String] = []
            override func observeValue(
                forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?,
                context: UnsafeMutableRawPointer?
            ) { changes.append(keyPath ?? "") }
        }
        let watcher = Watcher()
        defaults.addObserver(watcher, forKeyPath: "settings.darkPages", options: [.new], context: nil)
        defer { defaults.removeObserver(watcher, forKeyPath: "settings.darkPages") }
        var notified = 0
        let token = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: defaults, queue: nil
        ) { _ in notified += 1 }
        defer { NotificationCenter.default.removeObserver(token) }
        defaults.set(true, forKey: "settings.darkPages")
        defaults.removeObject(forKey: "settings.darkPages")
        #expect(watcher.changes == ["settings.darkPages", "settings.darkPages"], "\(watcher.changes)")
        #expect(notified == 2)
    }

    @Test("A value UserDefaults would refuse is not written; a registered default is read, never stored")
    func refusesAndRegisters() throws {
        let shelf = TestShelf()
        let store = BrowserStore.open(shelf: shelf.store)
        let defaults = store.defaults
        defaults.set(NSObject(), forKey: "bad")
        #expect(defaults.object(forKey: "bad") == nil)
        defaults.register(defaults: ["settings.textSize": 125])
        #expect(defaults.integer(forKey: "settings.textSize") == 125)
        #expect(defaults.ownValue(forKey: "settings.textSize") == nil, "a backup must not take it for a setting")
    }

    @Test("Another profile's preferences read from its suites without opening its store")
    func readWithoutOpening() throws {
        let shelf = TestShelf()
        let store = BrowserStore.open(shelf: shelf.store)
        let defaults = store.defaults
        defaults.set(Data("{}".utf8), forKey: "blocking.lists")
        defaults.set(String(repeating: "x", count: 5_000), forKey: "library.bookmarks")
        BrowserStore.open(shelf: shelf.store).flush()
        let values = BrowserStore.preferences(in: shelf.store)
        #expect(values["blocking.lists"] as? Data == Data("{}".utf8))
        #expect((values["library.bookmarks"] as? String)?.count == 5_000, "large keys have blobs of their own")
        #expect(shelf.store.sizes.keys.contains("prefs.library.bookmarks"))
    }

    @Test("A change is written at once, not after the store's quiet time")
    func writesAtOnce() throws {
        let shelf = TestShelf()
        let store = BrowserStore.open(shelf: shelf.store)
        store.backend.quiet = 60
        store.defaults.set(true, forKey: "settings.showHints")
        store.backend.waitForWrites()
        #expect(BrowserStore.preferences(in: shelf.store)["settings.showHints"] as? Bool == true)
    }
}
