import BrowserCore
import Foundation
import Testing

/// Tab History's page snapshots (owner, 2026-11-09): normal tabs keep them in the profile's
/// Caches under a total cap, oldest out first; a private tab's never touch the disk; Guest, which
/// has no folder, keeps everything in memory.
@Suite struct PageSnapshotsTests {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let tab = UUID()

    private func folder() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "PageSnapshotsTests-\(UUID().uuidString)")
    }

    private func files(in folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
    }

    private func image(_ bytes: Int, _ fill: UInt8 = 1) -> Data { Data(repeating: fill, count: bytes) }

    @Test("A normal tab's snapshot goes to disk and is found again by a new instance")
    func normalOnDisk() throws {
        let place = folder()
        defer { try? FileManager.default.removeItem(at: place) }
        let snapshots = PageSnapshots(folder: place)
        snapshots.store(image(1_000), tab: tab, node: 3, isPrivate: false, at: start)
        #expect(files(in: place) == ["\(tab.uuidString)-3.jpg"])
        #expect(snapshots.bytesInMemory == 0)
        // After a relaunch the folder is read back.
        #expect(PageSnapshots(folder: place).snapshot(tab: tab, node: 3) == image(1_000))
        #expect(PageSnapshots(folder: place).snapshot(tab: tab, node: 4) == nil)
    }

    @Test("A private tab's snapshot stays in memory: nothing is written to disk")
    func privateInMemory() throws {
        let place = folder()
        defer { try? FileManager.default.removeItem(at: place) }
        let snapshots = PageSnapshots(folder: place)
        snapshots.store(image(2_000), tab: tab, node: 1, isPrivate: true, at: start)
        #expect(snapshots.snapshot(tab: tab, node: 1) == image(2_000))
        #expect(!FileManager.default.fileExists(atPath: place.path), "the folder is not even made")
        #expect(snapshots.bytesInMemory == 2_000)
        // The tab closes: its pictures go with it.
        snapshots.remove(tab: tab)
        #expect(snapshots.snapshot(tab: tab, node: 1) == nil)
        #expect(snapshots.bytesInMemory == 0)
        #expect(PageSnapshots(folder: place).snapshot(tab: tab, node: 1) == nil)
    }

    @Test("Without a folder (Guest) every snapshot is kept in memory only")
    func guestInMemory() {
        let snapshots = PageSnapshots(folder: nil)
        snapshots.store(image(500), tab: tab, node: 1, isPrivate: false, at: start)
        #expect(snapshots.snapshot(tab: tab, node: 1) == image(500))
        #expect(snapshots.bytesOnDisk == 0)
    }

    @Test("Past the disk cap the snapshots written longest ago go first")
    func diskCap() throws {
        let place = folder()
        defer { try? FileManager.default.removeItem(at: place) }
        let snapshots = PageSnapshots(folder: place, diskBudget: 10_000)
        for node in 0..<4 {
            snapshots.store(image(3_000), tab: tab, node: node, isPrivate: false, at: start + Double(node))
        }
        // 12 000 bytes against 10 000: node 0, the oldest, went.
        #expect(snapshots.bytesOnDisk == 9_000)
        #expect(snapshots.snapshot(tab: tab, node: 0) == nil)
        #expect(files(in: place).count == 3)
        // Writing node 1 again makes it the newest, so node 2 goes next.
        snapshots.store(image(3_000, 2), tab: tab, node: 1, isPrivate: false, at: start + 10)
        snapshots.store(image(3_000), tab: tab, node: 9, isPrivate: false, at: start + 11)
        #expect(snapshots.snapshot(tab: tab, node: 2) == nil)
        #expect(snapshots.snapshot(tab: tab, node: 1) == image(3_000, 2))
        #expect(snapshots.bytesOnDisk <= 10_000)
    }

    @Test("Memory is capped too, oldest first, and an oversized picture is not kept")
    func memoryCap() {
        let snapshots = PageSnapshots(folder: nil, memoryBudget: 5_000)
        for node in 0..<3 {
            snapshots.store(image(2_000), tab: tab, node: node, isPrivate: true, at: start + Double(node))
        }
        #expect(snapshots.snapshot(tab: tab, node: 0) == nil)
        #expect(snapshots.bytesInMemory == 4_000)
        snapshots.store(image(PageSnapshots.maxSnapshotBytes + 1), tab: tab, node: 7, isPrivate: true, at: start + 9)
        #expect(snapshots.snapshot(tab: tab, node: 7) == nil)
    }

    @Test("Pages the tree let go and tabs that are gone lose their snapshots")
    func retain() throws {
        let place = folder()
        defer { try? FileManager.default.removeItem(at: place) }
        let other = UUID()
        let snapshots = PageSnapshots(folder: place)
        for node in 0..<3 { snapshots.store(image(100), tab: tab, node: node, isPrivate: false, at: start) }
        snapshots.store(image(100), tab: other, node: 0, isPrivate: false, at: start)
        snapshots.retain(nodes: [1, 2], of: tab)
        #expect(snapshots.snapshot(tab: tab, node: 0) == nil)
        #expect(snapshots.snapshot(tab: other, node: 0) != nil, "another tab's node 0 is not this tab's")
        snapshots.retain(tabs: [tab])
        #expect(snapshots.snapshot(tab: other, node: 0) == nil)
        #expect(files(in: place).count == 2)
        snapshots.removeAll()
        #expect(files(in: place).isEmpty)
    }
}
