import BrowserCore
import Foundation
import Testing

@testable import BrowserStore

/// Add-on code lives in Caches, which tvOS may empty, so a copy is kept in UserDefaults. The copy
/// must give back the exact bytes the record's SHA-256 pins, and one large add-on must not take
/// room from the others.
@Suite struct FileVaultTests {
    private final class Places {
        let folder = FileManager.default.temporaryDirectory.appending(path: "FileVaultTests-\(UUID().uuidString)")
        let shelf = StoreShelf(
            suiteNames: (0..<10).map { "local.appletvbrowser.tests.vault.\(UUID().uuidString).addons\($0)" })
        var scripts: URL { folder.appending(path: "Userscripts") }
        var extensions: URL { folder.appending(path: "Extensions") }
        func vault(share: Int = 3 * 1024 * 1024) -> FileVault {
            FileVault(
                shelf: shelf,
                roots: [.init(prefix: "u", folder: scripts), .init(prefix: "e", folder: extensions)], share: share)
        }
        deinit {
            try? FileManager.default.removeItem(at: folder)
            shelf.removeAll()
        }
    }

    private func write(_ data: Data, _ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }

    private func random(_ count: Int, seed: UInt64) -> Data {
        var state = seed | 1
        return Data(
            (0..<count).map { _ in
                state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return UInt8(truncatingIfNeeded: state >> 33)
            })
    }

    @Test("A purge of Caches gives back every file byte for byte, a file larger than a suite included")
    func restoresAfterPurge() throws {
        let places = Places()
        let script = Data("// ==UserScript==\n// @name A\n// ==/UserScript==\nconsole.log('a · ş')\n".utf8)
        let require = Data(String(repeating: "function f() { return 1; }\n", count: 2_000).utf8)
        let extensionFile = random(900 * 1024, seed: 3)
        try write(script, places.scripts.appending(path: "s1/script.user.js"))
        try write(require, places.scripts.appending(path: "s1/require-0.js"))
        try write(extensionFile, places.extensions.appending(path: "x1.bin"))
        let report = places.vault().sync()
        #expect(report.written == 3 && report.cachesOnly.isEmpty)
        print(
            "vault: \(script.count + require.count + extensionFile.count) bytes of files, \(report.storedBytes) stored")

        try FileManager.default.removeItem(at: places.folder)
        let (restored, failed) = places.vault().restoreMissing()
        #expect(restored == 3 && failed.isEmpty)
        #expect(try Data(contentsOf: places.scripts.appending(path: "s1/script.user.js")) == script)
        #expect(try Data(contentsOf: places.scripts.appending(path: "s1/require-0.js")) == require)
        #expect(try Data(contentsOf: places.extensions.appending(path: "x1.bin")) == extensionFile)
        // Restored with their old times, a sync finds nothing to compress again.
        #expect(places.vault().sync().written == 0)
    }

    @Test("A deleted add-on's blobs go, and a changed file is written again")
    func followsChanges() throws {
        let places = Places()
        let file = places.scripts.appending(path: "s1/script.user.js")
        try write(Data("one".utf8), file)
        try write(Data("two".utf8), places.extensions.appending(path: "x1.bin"))
        places.vault().sync()
        try FileManager.default.removeItem(at: places.extensions.appending(path: "x1.bin"))
        try Data("one, edited".utf8).write(to: file)
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(10)], ofItemAtPath: file.path)
        let report = places.vault().sync()
        #expect(report.written == 1 && report.removed == 1)
        try FileManager.default.removeItem(at: places.folder)
        places.vault().restoreMissing()
        #expect(try Data(contentsOf: file) == Data("one, edited".utf8))
        #expect(!FileManager.default.fileExists(atPath: places.extensions.appending(path: "x1.bin").path))
    }

    @Test("An add-on larger than the share stays in Caches only and is named; the smaller ones are kept")
    func shareKeepsSmallOnes() throws {
        let places = Places()
        try write(Data("small".utf8), places.scripts.appending(path: "s1/script.user.js"))
        try write(random(600 * 1024, seed: 9), places.extensions.appending(path: "big.bin"))
        let vault = places.vault(share: 300 * 1024)
        let report = vault.sync()
        #expect(report.cachesOnly.keys.sorted() == ["e/big.bin"])
        #expect(vault.isCachesOnly(prefix: "e", item: "big.bin"))
        #expect(!vault.isCachesOnly(prefix: "u", item: "s1"))
        #expect(report.storedBytes < 300 * 1024)
        try FileManager.default.removeItem(at: places.folder)
        places.vault(share: 300 * 1024).restoreMissing()
        #expect(FileManager.default.fileExists(atPath: places.scripts.appending(path: "s1/script.user.js").path))
        #expect(!FileManager.default.fileExists(atPath: places.extensions.appending(path: "big.bin").path))
    }

    @Test("A damaged chunk restores nothing of its file, and an install's staging folder is not kept")
    func damageAndStaging() throws {
        let places = Places()
        try write(Data("keep".utf8), places.scripts.appending(path: "s1/script.user.js"))
        try write(Data("half-written".utf8), places.scripts.appending(path: "s2.new/script.user.js"))
        places.vault().sync()
        let suite = try #require(
            places.shelf.suiteNames.compactMap { UserDefaults(suiteName: $0) }
                .first { $0.data(forKey: "u/s1/script.user.js#0") != nil })
        var blob = try #require(suite.data(forKey: "u/s1/script.user.js#0"))
        blob[blob.count - 1] ^= 0xFF
        suite.set(blob, forKey: "u/s1/script.user.js#0")
        try FileManager.default.removeItem(at: places.folder)
        let (restored, failed) = places.vault().restoreMissing()
        #expect(restored == 0 && failed == ["u/s1/script.user.js"])
        #expect(!FileManager.default.fileExists(atPath: places.scripts.appending(path: "s2.new").path))
    }

    /// An add-on with no address (written on the phone, from a file) has nothing to be fetched from
    /// after a purge: the copy is all there is, so it must never be the one left out.
    @Test("Add-ons with no address go into the copy first, ahead of smaller ones from an address")
    func requiredFirst() throws {
        let places = Places()
        try write(Data("small, from an address".utf8), places.scripts.appending(path: "s1/script.user.js"))
        let file = random(250 * 1024, seed: 4)
        try write(file, places.extensions.appending(path: "file.bin"))
        // Room for the file and not a byte more: one of the two must wait in Caches.
        let vault = places.vault(share: FileVault.storedSize(of: file) + 10)
        let report = vault.sync(required: ["e/file.bin"])
        #expect(report.cachesOnly.keys.sorted() == ["u/s1"], "the one with an address waits in Caches")
        #expect(!vault.isCachesOnly(prefix: "e", item: "file.bin"))
    }

    @Test("Whether an add-on with no address fits counts only the others with none, as stored")
    func fitsCountsRequired() throws {
        let places = Places()
        try write(random(200 * 1024, seed: 5), places.extensions.appending(path: "file.bin"))
        try write(random(200 * 1024, seed: 6), places.extensions.appending(path: "address.bin"))
        let vault = places.vault(share: 300 * 1024)
        vault.sync(required: ["e/file.bin"])
        let size = FileVault.storedSize(of: random(90 * 1024, seed: 7))
        #expect(vault.fits(addOn: "e/new.bin", storedBytes: size, required: ["e/file.bin"]))
        #expect(!vault.fits(addOn: "e/new.bin", storedBytes: size + 20 * 1024, required: ["e/file.bin"]))
        // Its own earlier copy does not count against it (an edit of the same add-on).
        #expect(vault.fits(addOn: "e/file.bin", storedBytes: 290 * 1024, required: ["e/file.bin"]))
    }
}
