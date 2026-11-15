//
//  PageSnapshots.swift
//  BrowserCore
//
//  A small picture of each page in Tab History (owner, 2026-11-09), best effort: the tab takes one
//  when a page is shown and when it is left, as a JPEG of about 320 × 180 (some 15 KB), keyed by
//  the tab and the page's node in its `NavigationTree`.
//
//  A normal tab's go to a folder of the profile's Caches (`ProfilePaths.cachesTabSnapshots`),
//  which tvOS may empty, held to `diskBudget` bytes in all: past it the snapshots written longest
//  ago go first. A private tab's stay in memory, never on disk, and go with the tab; so does every
//  snapshot when there is no folder (Guest writes no file). Memory is held to `memoryBudget`.
//
//  Each normal tab's latest picture, the one All Tabs and the sidebar show (`BrowserTab.snapshot`),
//  goes to the same folder as `<tab>.jpg` (owner, 2026-11-15), so it is there again after a
//  relaunch. It is a JPEG of the picture as WebKit drew it (640 points wide), replaced at each new
//  one, under the same cap and with the same clean-up as the snapshots of its pages: it goes when
//  the tab closes, with Clear History, and with the profile's Caches. A private tab's, and every
//  one without a folder, is the tab's own image in memory and is never given here.
//
//  Not Sendable: the app keeps one per profile, on the main actor.
//

import Foundation

public final class PageSnapshots {
    public struct Key: Hashable, Sendable {
        public var tab: UUID
        public var node: Int

        public init(tab: UUID, node: Int) {
            self.tab = tab
            self.node = node
        }

        /// `<tab>-<node>.jpg`.
        var fileName: String { "\(tab.uuidString)-\(node).jpg" }

        init?(fileName: String) {
            guard fileName.hasSuffix(".jpg") else { return nil }
            let stem = fileName.dropLast(4)
            guard let dash = stem.lastIndex(of: "-"), let node = Int(stem[stem.index(after: dash)...]),
                let tab = UUID(uuidString: String(stem[..<dash]))
            else { return nil }
            self.init(tab: tab, node: node)
        }
    }

    /// A file in the folder: a page's snapshot (`<tab>-<node>.jpg`) or a tab's latest picture
    /// (`<tab>.jpg`).
    enum Slot: Hashable {
        case page(Key)
        case preview(UUID)

        var tab: UUID {
            switch self {
            case .page(let key): key.tab
            case .preview(let tab): tab
            }
        }

        var fileName: String {
            switch self {
            case .page(let key): key.fileName
            case .preview(let tab): "\(tab.uuidString).jpg"
            }
        }

        init?(fileName: String) {
            // A tab's picture first: its name is a UUID alone, which `Key` would not read.
            if fileName.hasSuffix(".jpg"), let tab = UUID(uuidString: String(fileName.dropLast(4))) {
                self = .preview(tab)
            } else if let key = Key(fileName: fileName) {
                self = .page(key)
            } else {
                return nil
            }
        }
    }

    /// What one entry takes and when it was written.
    struct Entry {
        var bytes: Int
        var written: Date
    }

    /// The most a profile's snapshots take on disk.
    public static let diskBudget = 50 * 1024 * 1024
    /// The most private (and Guest) snapshots take in memory.
    public static let memoryBudget = 12 * 1024 * 1024
    /// A snapshot larger than this is not kept: something went wrong making it.
    public static let maxSnapshotBytes = 96 * 1024
    /// The same for a tab's latest picture, which is larger: 640 points wide, so 1,280 pixels on a
    /// 4K TV.
    public static let maxPreviewBytes = 512 * 1024

    /// Where normal tabs' snapshots go; nil keeps every snapshot in memory.
    public let folder: URL?
    private let diskBudget: Int
    private let memoryBudget: Int
    private let fileManager: FileManager

    private var memory: [Key: (data: Data, written: Date)] = [:]
    /// What is on disk, read from the folder at first use.
    private var disk: [Slot: Entry]?

    public init(
        folder: URL?, diskBudget: Int = PageSnapshots.diskBudget, memoryBudget: Int = PageSnapshots.memoryBudget,
        fileManager: FileManager = .default
    ) {
        self.folder = folder
        self.diskBudget = diskBudget
        self.memoryBudget = memoryBudget
        self.fileManager = fileManager
    }

    /// Keeps `data` as node `node`'s snapshot in `tab`, replacing any before it: in memory for a
    /// private tab or without a folder, else on disk.
    public func store(_ data: Data, tab: UUID, node: Int, isPrivate: Bool, at now: Date = Date()) {
        guard !data.isEmpty, data.count <= Self.maxSnapshotBytes else { return }
        let key = Key(tab: tab, node: node)
        guard !isPrivate, folder != nil else {
            memory[key] = (data, now)
            Self.trim(&memory, to: memoryBudget)
            return
        }
        guard write(data, as: .page(key), at: now) else { return }
        // A key kept in memory earlier (the tab was private) is now on disk only.
        memory[key] = nil
    }

    /// Keeps `data` as `tab`'s latest picture, replacing the one before. Only a normal tab's with a
    /// folder: a private tab's (and Guest's) is the tab's image in memory, so nothing happens.
    public func storePreview(_ data: Data, tab: UUID, isPrivate: Bool, at now: Date = Date()) {
        guard !isPrivate, folder != nil, !data.isEmpty, data.count <= Self.maxPreviewBytes else { return }
        write(data, as: .preview(tab), at: now)
    }

    /// `tab`'s latest picture from disk, or nil: none yet, tvOS emptied Caches, or no folder.
    public func preview(tab: UUID) -> Data? {
        guard let folder, diskIndex()[.preview(tab)] != nil else { return nil }
        return try? Data(contentsOf: folder.appending(path: Slot.preview(tab).fileName))
    }

    /// Node `node`'s snapshot in `tab`, from memory or disk; nil when there is none.
    public func snapshot(tab: UUID, node: Int) -> Data? {
        let key = Key(tab: tab, node: node)
        if let kept = memory[key] { return kept.data }
        guard let folder, diskIndex()[.page(key)] != nil else { return nil }
        return try? Data(contentsOf: folder.appending(path: key.fileName))
    }

    /// Drops every snapshot of `tab`, its latest picture too: it closed, or its history was cleared.
    public func remove(tab: UUID) {
        memory = memory.filter { $0.key.tab != tab }
        remove { $0.tab == tab }
    }

    /// Drops the snapshots of `tab` whose node is not in `nodes` (the tree let them go).
    public func retain(nodes: Set<Int>, of tab: UUID) {
        memory = memory.filter { $0.key.tab != tab || nodes.contains($0.key.node) }
        remove { slot in
            guard case .page(let key) = slot else { return false }
            return key.tab == tab && !nodes.contains(key.node)
        }
    }

    /// Drops every snapshot and picture on disk of a tab not in `tabs` (one closed while the app
    /// was not running to see it, or a session not restored).
    public func retain(tabs: Set<UUID>) {
        memory = memory.filter { tabs.contains($0.key.tab) }
        remove { !tabs.contains($0.tab) }
    }

    /// Drops every snapshot and picture, in memory and on disk (Clear History).
    public func removeAll() {
        memory = [:]
        remove { _ in true }
    }

    /// What the snapshots (and the tabs' latest pictures) take on disk and in memory, in bytes.
    public var bytesOnDisk: Int { diskIndex().values.reduce(0) { $0 + $1.bytes } }
    /// What the tabs' latest pictures alone take on disk, in bytes.
    public var previewBytesOnDisk: Int {
        diskIndex().reduce(0) { total, item in
            guard case .preview = item.key else { return total }
            return total + item.value.bytes
        }
    }
    public var bytesInMemory: Int { memory.values.reduce(0) { $0 + $1.data.count } }

    // MARK: Budget

    /// The keys to drop so the rest fit in `budget`: the ones written longest ago first.
    static func evictions<Item: Hashable>(_ entries: [Item: Entry], budget: Int) -> [Item] {
        var total = entries.values.reduce(0) { $0 + $1.bytes }
        guard total > budget else { return [] }
        var gone: [Item] = []
        for (key, entry) in entries.sorted(by: { $0.value.written < $1.value.written }) {
            if total <= budget { break }
            gone.append(key)
            total -= entry.bytes
        }
        return gone
    }

    private static func trim(_ memory: inout [Key: (data: Data, written: Date)], to budget: Int) {
        let entries = memory.mapValues { Entry(bytes: $0.data.count, written: $0.written) }
        for key in evictions(entries, budget: budget) { memory[key] = nil }
    }

    // MARK: Disk

    /// Writes `data` as `slot`, then drops what the cap no longer has room for. False when the
    /// file could not be written.
    @discardableResult
    private func write(_ data: Data, as slot: Slot, at now: Date) -> Bool {
        guard let folder else { return false }
        var index = diskIndex()
        do {
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: folder.appending(path: slot.fileName), options: .atomic)
        } catch {
            return false
        }
        index[slot] = Entry(bytes: data.count, written: now)
        for gone in Self.evictions(index, budget: diskBudget) {
            try? fileManager.removeItem(at: folder.appending(path: gone.fileName))
            index[gone] = nil
        }
        disk = index
        return true
    }

    private func diskIndex() -> [Slot: Entry] {
        if let disk { return disk }
        var index: [Slot: Entry] = [:]
        if let folder,
            let files = try? fileManager.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])
        {
            for file in files {
                guard let slot = Slot(fileName: file.lastPathComponent) else { continue }
                let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                index[slot] = Entry(
                    bytes: values?.fileSize ?? 0, written: values?.contentModificationDate ?? .distantPast)
            }
        }
        disk = index
        return index
    }

    private func remove(where gone: (Slot) -> Bool) {
        guard let folder else { return }
        var index = diskIndex()
        for key in index.keys where gone(key) {
            try? fileManager.removeItem(at: folder.appending(path: key.fileName))
            index[key] = nil
        }
        disk = index
    }
}
