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

    /// Where normal tabs' snapshots go; nil keeps every snapshot in memory.
    public let folder: URL?
    private let diskBudget: Int
    private let memoryBudget: Int
    private let fileManager: FileManager

    private var memory: [Key: (data: Data, written: Date)] = [:]
    /// What is on disk, read from the folder at first use.
    private var disk: [Key: Entry]?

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
        guard !isPrivate, let folder else {
            memory[key] = (data, now)
            Self.trim(&memory, to: memoryBudget)
            return
        }
        var index = diskIndex()
        do {
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: folder.appending(path: key.fileName), options: .atomic)
        } catch {
            return
        }
        // A key kept in memory earlier (the tab was private) is now on disk only.
        memory[key] = nil
        index[key] = Entry(bytes: data.count, written: now)
        for gone in Self.evictions(index, budget: diskBudget) {
            try? fileManager.removeItem(at: folder.appending(path: gone.fileName))
            index[gone] = nil
        }
        disk = index
    }

    /// Node `node`'s snapshot in `tab`, from memory or disk; nil when there is none.
    public func snapshot(tab: UUID, node: Int) -> Data? {
        let key = Key(tab: tab, node: node)
        if let kept = memory[key] { return kept.data }
        guard let folder, diskIndex()[key] != nil else { return nil }
        return try? Data(contentsOf: folder.appending(path: key.fileName))
    }

    /// Drops every snapshot of `tab`: it closed, or its history was cleared.
    public func remove(tab: UUID) {
        memory = memory.filter { $0.key.tab != tab }
        remove { $0.tab == tab }
    }

    /// Drops the snapshots of `tab` whose node is not in `nodes` (the tree let them go).
    public func retain(nodes: Set<Int>, of tab: UUID) {
        memory = memory.filter { $0.key.tab != tab || nodes.contains($0.key.node) }
        remove { $0.tab == tab && !nodes.contains($0.node) }
    }

    /// Drops every snapshot on disk of a tab not in `tabs` (one closed while the app was not
    /// running to see it, or a session not restored).
    public func retain(tabs: Set<UUID>) {
        memory = memory.filter { tabs.contains($0.key.tab) }
        remove { !tabs.contains($0.tab) }
    }

    /// Drops every snapshot, in memory and on disk (Clear History).
    public func removeAll() {
        memory = [:]
        remove { _ in true }
    }

    /// What the snapshots take on disk and in memory, in bytes.
    public var bytesOnDisk: Int { diskIndex().values.reduce(0) { $0 + $1.bytes } }
    public var bytesInMemory: Int { memory.values.reduce(0) { $0 + $1.data.count } }

    // MARK: Budget

    /// The keys to drop so the rest fit in `budget`: the ones written longest ago first.
    static func evictions(_ entries: [Key: Entry], budget: Int) -> [Key] {
        var total = entries.values.reduce(0) { $0 + $1.bytes }
        guard total > budget else { return [] }
        var gone: [Key] = []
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

    private func diskIndex() -> [Key: Entry] {
        if let disk { return disk }
        var index: [Key: Entry] = [:]
        if let folder,
            let files = try? fileManager.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])
        {
            for file in files {
                guard let key = Key(fileName: file.lastPathComponent) else { continue }
                let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                index[key] = Entry(
                    bytes: values?.fileSize ?? 0, written: values?.contentModificationDate ?? .distantPast)
            }
        }
        disk = index
        return index
    }

    private func remove(where gone: (Key) -> Bool) {
        guard let folder else { return }
        var index = diskIndex()
        for key in index.keys where gone(key) {
            try? fileManager.removeItem(at: folder.appending(path: key.fileName))
            index[key] = nil
        }
        disk = index
    }
}
