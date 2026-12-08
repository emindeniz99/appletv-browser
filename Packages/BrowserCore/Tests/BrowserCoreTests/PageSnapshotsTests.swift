import BrowserCore
import Foundation
import Testing

/// Tab History's page snapshots (owner, 2026-11-09): normal tabs keep them in the profile's
/// Caches under a total cap, oldest out first; a private tab's never touch the disk; Guest, which
/// has no folder, keeps everything in memory. Each normal tab's latest picture (owner, 2026-11-15)
/// lives in the same folder, under the same cap and clean-up.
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

    // MARK: A tab's latest picture (All Tabs, the sidebar)

    /// The owner saw All Tabs and the sidebar lose every picture at each restart (2026-11-15): the
    /// picture lived only in the tab's memory. It now outlives the instance, as a relaunch reads it.
    @Test("A normal tab's latest picture goes to disk as <tab>.jpg and a new instance reads it back")
    func previewSurvives() throws {
        let place = folder()
        defer { try? FileManager.default.removeItem(at: place) }
        let snapshots = PageSnapshots(folder: place)
        snapshots.store(image(1_000), tab: tab, node: 2, isPrivate: false, at: start)
        snapshots.storePreview(image(4_000, 7), tab: tab, isPrivate: false, at: start)
        #expect(files(in: place) == ["\(tab.uuidString)-2.jpg", "\(tab.uuidString).jpg"].sorted())
        // After a relaunch each file is read as what it is: the picture is not taken for a page's
        // snapshot, nor the page's for the picture.
        let relaunched = PageSnapshots(folder: place)
        #expect(relaunched.preview(tab: tab) == image(4_000, 7))
        #expect(relaunched.snapshot(tab: tab, node: 2) == image(1_000))
        #expect(relaunched.previewBytesOnDisk == 4_000)
        #expect(relaunched.bytesOnDisk == 5_000)
        #expect(relaunched.preview(tab: UUID()) == nil)
    }

    @Test("A new picture replaces the tab's last one: one file per tab")
    func previewReplaced() throws {
        let place = folder()
        defer { try? FileManager.default.removeItem(at: place) }
        let snapshots = PageSnapshots(folder: place)
        snapshots.storePreview(image(4_000, 1), tab: tab, isPrivate: false, at: start)
        snapshots.storePreview(image(3_000, 2), tab: tab, isPrivate: false, at: start + 5)
        #expect(files(in: place) == ["\(tab.uuidString).jpg"])
        #expect(PageSnapshots(folder: place).preview(tab: tab) == image(3_000, 2))
        #expect(snapshots.previewBytesOnDisk == 3_000, "the old picture's bytes are not counted twice")
    }

    /// Private tabs leave nothing behind (AGENTS.md), and Guest writes nothing: their picture stays
    /// the tab's image in memory, so the store keeps none of it, not even in memory.
    @Test("A private tab's picture and Guest's are never written, nor kept here")
    func previewPrivateAndGuest() {
        let place = folder()
        defer { try? FileManager.default.removeItem(at: place) }
        let snapshots = PageSnapshots(folder: place)
        snapshots.storePreview(image(4_000), tab: tab, isPrivate: true, at: start)
        #expect(!FileManager.default.fileExists(atPath: place.path), "the folder is not even made")
        #expect(snapshots.preview(tab: tab) == nil)
        #expect(snapshots.bytesInMemory == 0)
        let guest = PageSnapshots(folder: nil)
        guest.storePreview(image(4_000), tab: tab, isPrivate: false, at: start)
        #expect(guest.preview(tab: tab) == nil)
        #expect(guest.bytesInMemory == 0 && guest.bytesOnDisk == 0)
    }

    /// The picture is 640 points wide, so 1,280 pixels on a 4K TV: larger than a page's 320 × 180
    /// snapshot may be, and still bounded.
    @Test("A picture past a page snapshot's limit is kept; one past its own limit is not")
    func previewSizeLimit() throws {
        let place = folder()
        defer { try? FileManager.default.removeItem(at: place) }
        let snapshots = PageSnapshots(folder: place)
        snapshots.storePreview(image(PageSnapshots.maxSnapshotBytes * 2), tab: tab, isPrivate: false, at: start)
        #expect(snapshots.preview(tab: tab)?.count == PageSnapshots.maxSnapshotBytes * 2)
        snapshots.storePreview(image(PageSnapshots.maxPreviewBytes + 1), tab: tab, isPrivate: false, at: start + 1)
        #expect(
            snapshots.preview(tab: tab)?.count == PageSnapshots.maxSnapshotBytes * 2, "the bad one replaced nothing")
        snapshots.storePreview(Data(), tab: tab, isPrivate: false, at: start + 2)
        #expect(snapshots.preview(tab: tab) != nil, "an empty picture replaced nothing")
    }

    @Test("Closing the tab, Clear History and a tab gone at launch take its picture; the tree does not")
    func previewCleanup() throws {
        let place = folder()
        defer { try? FileManager.default.removeItem(at: place) }
        let other = UUID()
        let third = UUID()
        let snapshots = PageSnapshots(folder: place)
        for id in [tab, other, third] {
            snapshots.store(image(100), tab: id, node: 0, isPrivate: false, at: start)
            snapshots.storePreview(image(200), tab: id, isPrivate: false, at: start)
        }
        // The tree letting pages go is about pages, not the tab's picture.
        snapshots.retain(nodes: [], of: tab)
        #expect(snapshots.snapshot(tab: tab, node: 0) == nil)
        #expect(snapshots.preview(tab: tab) != nil, "the tree let a page go and the tab lost its picture")
        // The tab closes (or Clear History forgets its history).
        snapshots.remove(tab: tab)
        #expect(snapshots.preview(tab: tab) == nil)
        #expect(snapshots.preview(tab: other) != nil, "another tab's picture went too")
        // At launch, a tab that is no longer in the session.
        snapshots.retain(tabs: [other])
        #expect(snapshots.preview(tab: third) == nil)
        #expect(files(in: place).sorted() == ["\(other.uuidString)-0.jpg", "\(other.uuidString).jpg"].sorted())
        // Clear History, Clear History & Website Data.
        snapshots.removeAll()
        #expect(files(in: place).isEmpty)
        #expect(PageSnapshots(folder: place).preview(tab: other) == nil)
    }

    /// One cap per profile for everything in the folder, so the pictures cannot grow Caches past it.
    @Test("Pictures count against the folder's cap and go oldest first with the page snapshots")
    func previewCap() throws {
        let place = folder()
        defer { try? FileManager.default.removeItem(at: place) }
        let snapshots = PageSnapshots(folder: place, diskBudget: 10_000)
        let tabs = (0..<4).map { _ in UUID() }
        for (index, id) in tabs.enumerated() {
            snapshots.storePreview(image(3_000), tab: id, isPrivate: false, at: start + Double(index))
        }
        #expect(snapshots.preview(tab: tabs[0]) == nil, "the picture written longest ago went")
        #expect(snapshots.bytesOnDisk == 9_000)
        // A page snapshot written later pushes out the next oldest picture.
        snapshots.store(image(2_000), tab: tabs[3], node: 1, isPrivate: false, at: start + 10)
        #expect(snapshots.preview(tab: tabs[1]) == nil)
        #expect(snapshots.preview(tab: tabs[3]) != nil)
        #expect(snapshots.bytesOnDisk <= 10_000)
    }
}
