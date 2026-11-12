import BrowserCore
import Foundation
import Testing

@testable import BrowserStore

/// The keep suite holds what the user chose (settings, bookmarks, per-site lists) and is never trimmed.
/// So a write it cannot take must reach the caller instead of vanishing, and a list it cannot read must
/// never be written over by the empty list a feature starts with.
@Suite(.serialized) struct KeepDefaultsTests {
    private final class Place {
        let suite = "local.appletvbrowser.tests.keep.\(UUID().uuidString)"
        let copy = FileManager.default.temporaryDirectory.appending(path: "keep-\(UUID().uuidString).plist")

        func open(cap: Int = KeepDefaults.defaultCap, copy: Bool = true) throws -> KeepDefaults {
            try #require(KeepDefaults(suite: suite, cap: cap, copyFile: copy ? self.copy : nil))
        }

        var raw: [String: Any] { UserDefaults.standard.persistentDomain(forName: suite) ?? [:] }

        func setRaw(_ value: Any, forKey key: String) {
            var domain = raw
            domain[key] = value
            UserDefaults.standard.setPersistentDomain(domain, forName: suite)
        }

        deinit {
            UserDefaults.standard.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: copy)
        }
    }

    private let json = Data(#"{"v":1,"r":[{"n":1,"t":"Example","u":"https://example.com/","d":800000000}]}"#.utf8)

    @Test("A list is sealed under its key in the suite, and reads back as the JSON written")
    func sealedUnderItsKey() throws {
        let place = Place()
        let keep = try place.open()
        #expect(keep.save(json, forKey: "library.bookmarks"))
        let stored = try #require(place.raw["library.bookmarks"] as? Data)
        #expect(CompactBlob.isBlob(stored))
        #expect(try CompactBlob.decode(stored, key: "library.bookmarks") == json)
        #expect(keep.data(forKey: "library.bookmarks") == json)
        #expect(keep.ownValue(forKey: "library.bookmarks") as? Data == json)
        // Read again by a fresh instance (the next launch), and by another profile's reader.
        #expect(try place.open().data(forKey: "library.bookmarks") == json)
        #expect(KeepDefaults.storedValues(inSuite: place.suite)["library.bookmarks"] as? Data == json)
    }

    @Test("Settings stay plain keys, with registered defaults under them as in UserDefaults")
    func plainSettings() throws {
        let place = Place()
        let keep = try place.open()
        keep.register(defaults: ["settings.showHints": true, "settings.cursorSpeed": 1.0])
        #expect(keep.bool(forKey: "settings.showHints"))
        keep.set(false, forKey: "settings.showHints")
        keep.set(2.5, forKey: "settings.cursorSpeed")
        #expect(!keep.bool(forKey: "settings.showHints"))
        #expect(place.raw["settings.showHints"] as? Bool == false)
        #expect(place.raw["settings.cursorSpeed"] as? Double == 2.5)
        keep.removeObject(forKey: "settings.showHints")
        #expect(keep.bool(forKey: "settings.showHints"), "the registered default shows again")
    }

    @Test("A write past the cap is refused: the caller hears it, the TV is told, the stored value stays")
    func refusalReachesTheCaller() throws {
        let place = Place()
        let keep = try place.open(cap: 2 * 1024)
        #expect(keep.save("first", forKey: "settings.homePage"))
        var heard: [String] = []
        let observer = NotificationCenter.default.addObserver(
            forName: KeepDefaults.writeRefused, object: keep, queue: nil
        ) { note in
            if let key = note.userInfo?["key"] as? String { heard.append(key) }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        // Random bytes do not compress, so the sealed list stays about this large.
        var state: UInt64 = 3
        let big = Data(
            (0..<3_000).map { _ in
                state = state &* 6_364_136_223_846_793_005 &+ 1
                return UInt8(truncatingIfNeeded: state >> 33)
            })
        #expect(!keep.save(big, forKey: "library.bookmarks"))
        keep.set("second", forKey: "settings.homePage")
        #expect(heard == ["library.bookmarks"])
        #expect(keep.data(forKey: "library.bookmarks") == nil)
        #expect(place.raw["library.bookmarks"] == nil)
        #expect(keep.string(forKey: "settings.homePage") == "second", "a write that fits still goes through")
    }

    @Test("A damaged list is put back from the last good copy")
    func damagedFromCopy() throws {
        let place = Place()
        let keep = try place.open()
        #expect(keep.save(json, forKey: "library.bookmarks"))
        keep.flushCopy()
        var blob = try #require(place.raw["library.bookmarks"] as? Data)
        blob[blob.count - 1] ^= 0xFF
        place.setRaw(blob, forKey: "library.bookmarks")

        let reopened = try place.open()
        #expect(reopened.data(forKey: "library.bookmarks") == json)
        #expect(reopened.findings.contains { $0.contains("put back from the last good copy") })
        #expect(
            try CompactBlob.decode(try #require(place.raw["library.bookmarks"] as? Data), key: "library.bookmarks")
                == json)
        #expect(
            reopened.save(json + Data(" ".utf8), forKey: "library.bookmarks"), "once repaired it is written as usual")
    }

    /// The reviewed bug: an older build met data it could not read, started empty, and saved the empty
    /// list over it.
    @Test("A damaged list with no good copy reads as missing and is never written over")
    func damagedWithoutCopyIsKept() throws {
        let place = Place()
        #expect(try place.open(copy: false).save(json, forKey: "library.bookmarks"))
        var blob = try #require(place.raw["library.bookmarks"] as? Data)
        blob[20] ^= 0xFF
        place.setRaw(blob, forKey: "library.bookmarks")

        let reopened = try place.open(copy: false)
        #expect(reopened.data(forKey: "library.bookmarks") == nil)
        #expect(reopened.readOnlyKeys["library.bookmarks"] == "damaged")
        #expect(!reopened.save(Data("[]".utf8), forKey: "library.bookmarks"))
        #expect(!reopened.save(nil, forKey: "library.bookmarks"))
        #expect(place.raw["library.bookmarks"] as? Data == blob, "the stored bytes are exactly as they were")
    }

    @Test("A list a newer build wrote is kept as it is, even when an older copy exists")
    func newerIsKept() throws {
        let place = Place()
        let keep = try place.open()
        #expect(keep.save(json, forKey: "library.bookmarks"))
        keep.flushCopy()
        var newer = try #require(place.raw["library.bookmarks"] as? Data)
        newer[4] = 2  // format version 2
        place.setRaw(newer, forKey: "library.bookmarks")

        let reopened = try place.open()
        #expect(reopened.readOnlyKeys["library.bookmarks"] == "written by a newer build")
        #expect(reopened.data(forKey: "library.bookmarks") == json, "the run shows the last good copy")
        #expect(!reopened.save(json, forKey: "library.bookmarks"))
        #expect(place.raw["library.bookmarks"] as? Data == newer, "an older copy must not replace newer data")
    }

    @Test("A blob moved under another key is refused there, and the list under its own key still reads")
    func wrongKeyRefused() throws {
        let place = Place()
        let keep = try place.open(copy: false)
        #expect(keep.save(json, forKey: "library.bookmarks"))
        place.setRaw(try #require(place.raw["library.bookmarks"]), forKey: "blocking.offSites")
        let reopened = try place.open(copy: false)
        #expect(reopened.data(forKey: "library.bookmarks") == json)
        #expect(reopened.data(forKey: "blocking.offSites") == nil)
        #expect(reopened.readOnlyKeys["blocking.offSites"] != nil)
    }

    @Test("A list a feature cannot read is read-only for the run, so its empty start is never saved over it")
    func unreadableByTheFeature() throws {
        let place = Place()
        let keep = try place.open()
        #expect(keep.save(Data(#"{"v":7,"r":[]}"#.utf8), forKey: "library.bookmarks"))
        let read = keep.storedList(forKey: "library.bookmarks", decode: BookmarkRows.decode)
        #expect(read == nil)
        #expect(!keep.save(BookmarkRows.encode([]), forKey: "library.bookmarks"))
        #expect(try place.open().data(forKey: "library.bookmarks") == Data(#"{"v":7,"r":[]}"#.utf8))
    }
}
