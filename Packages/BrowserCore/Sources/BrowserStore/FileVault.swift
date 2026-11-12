//
//  FileVault.swift
//  BrowserStore
//
//  A copy of files under some folders in Caches (the profile's add-on code: userscripts with their
//  `@require` and `@resource` files, extensions' downloaded files) kept as compressed blobs in
//  UserDefaults suites of their own (docs/storage.md, Add-on code). tvOS may empty Caches; it
//  keeps UserDefaults, and unlike the Keychain, UserDefaults goes with the app when it is deleted.
//  The files in Caches stay the working copy the app reads and checks against each record's
//  SHA-256; the vault only puts back what a purge took (`restoreMissing`) and follows what changed
//  (`sync`).
//
//  - Each file is one LZMA `CompactBlob`, cut into chunks of `chunkBytes` (`<name>#0`, `#1`, ...)
//    so a file larger than a suite's room still fits the share.
//  - The share is the vault's own, so a large extension never pushes history out of the store.
//    Add-ons with no address to fetch them from again (`required`) go in first, then the others
//    from the smallest while they fit; one that does not stays in Caches only, and `cachesOnly`
//    names it (Settings says so, the log too). `fits` tells, before an add-on with no address is
//    saved, whether the copy can hold it.
//  - An index blob keeps each file's size, modification time and chunk count, so a sync compresses
//    only files that changed.
//

import BrowserCore
import Foundation
import Synchronization

public final class FileVault: Sendable {
    /// A folder whose files are kept, under a short prefix in blob names.
    public struct Root: Sendable {
        public let prefix: String
        public let folder: URL

        public init(prefix: String, folder: URL) {
            self.prefix = prefix
            self.folder = folder
        }
    }

    /// Stored bytes of all files together.
    public let share: Int
    public static let chunkBytes = 400 * 1024

    private let shelf: StoreShelf
    private let roots: [Root]
    private let state = Mutex(State())

    private struct State {
        var cachesOnly: Set<String> = []
    }

    struct Entry: Codable, Equatable {
        var size: Int
        var modified: Double
        var chunks: Int
        var stored: Int
    }

    private static let indexName = "index"

    public init(shelf: StoreShelf, roots: [Root], share: Int) {
        self.shelf = shelf
        self.roots = roots
        self.share = share
    }

    /// The add-ons (a root's prefix and the first part of their path, `u/<id>`, `e/<id>`) that
    /// stay in Caches only, as the last sync left them.
    public var cachesOnly: Set<String> { state.withLock { $0.cachesOnly } }

    /// Whether the add-on at `folder` + `item` (a userscript's folder name, an extension's file
    /// name) stays in Caches only.
    public func isCachesOnly(prefix: String, item: String) -> Bool { cachesOnly.contains(prefix + "/" + item) }

    /// Bytes the vault keeps in its suites.
    public var storedBytes: Int { shelf.storedBytes }

    // MARK: Restoring

    /// Writes back every kept file that is missing from Caches (tvOS emptied it), with the
    /// modification time it had, so the next sync sees it unchanged. Returns the files restored and
    /// the ones whose blobs did not read.
    @discardableResult
    public func restoreMissing() -> (restored: Int, failed: [String]) {
        let blobs = shelf.loadAll()
        guard let indexBlob = blobs[Self.indexName], let index = Self.decodeIndex(indexBlob) else { return (0, []) }
        var restored = 0
        var failed: [String] = []
        let files = FileManager.default
        for (name, entry) in index {
            guard let url = url(of: name), !files.fileExists(atPath: url.path) else { continue }
            let chunks = (0..<entry.chunks).map { blobs["\(name)#\($0)"] }
            guard chunks.allSatisfy({ $0 != nil }),
                let data = try? CompactBlob.decode(Data(chunks.compactMap { $0 }.joined())),
                data.count == entry.size
            else {
                failed.append(name)
                continue
            }
            do {
                try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: url, options: .atomic)
                try files.setAttributes(
                    [.modificationDate: Date(timeIntervalSinceReferenceDate: entry.modified)], ofItemAtPath: url.path)
                restored += 1
            } catch {
                failed.append(name)
            }
        }
        return (restored, failed)
    }

    // MARK: Following changes

    public struct Report: Sendable, Equatable {
        /// Files compressed and written this time.
        public var written = 0
        /// Files whose blobs went (the file went, or its add-on no longer fits).
        public var removed = 0
        /// Add-ons kept in Caches only, with their files' size.
        public var cachesOnly: [String: Int] = [:]
        public var storedBytes = 0
    }

    /// Brings the blobs in line with the files: new or changed files compressed and written, gone
    /// ones removed, the `required` add-ons (`u/<id>`, `e/<id>.bin`: those with no address) first
    /// and then the others from the smallest while the share holds them. Runs off the main actor;
    /// it reads files and compresses.
    @discardableResult
    public func sync(required: Set<String> = []) -> Report {
        var report = Report()
        let blobs = shelf.loadAll()
        let old = blobs[Self.indexName].flatMap(Self.decodeIndex) ?? [:]
        // Every file under the roots, by name; staging folders of an install in progress are left out.
        var current: [String: (url: URL, size: Int, modified: Double)] = [:]
        let files = FileManager.default
        for root in roots {
            guard let walker = files.enumerator(at: root.folder, includingPropertiesForKeys: [.isRegularFileKey]) else {
                continue
            }
            // The walker gives paths with links resolved (`/private/var` for `/var`); so must the root.
            let base = root.folder.resolvingSymlinksInPath().path
            for case let url as URL in walker {
                guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                let path = url.resolvingSymlinksInPath().path
                guard path.hasPrefix(base) else { continue }
                let relative = String(path.dropFirst(base.count)).trimmingCharacters(in: ["/"])
                guard !relative.split(separator: "/").contains(where: { $0.hasSuffix(".new") }) else { continue }
                let attributes = try? files.attributesOfItem(atPath: url.path)
                let size = (attributes?[.size] as? Int) ?? 0
                let modified = (attributes?[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0
                current[root.prefix + "/" + relative] = (url, size, modified)
            }
        }
        // Encode what changed, then choose the add-ons that fit, smallest first.
        var encoded: [String: [Data]] = [:]
        var entries: [String: Entry] = [:]
        for (name, file) in current {
            // Times survive a restore to within a microsecond or so, not to the last bit.
            if let known = old[name], known.size == file.size, abs(known.modified - file.modified) < 0.01,
                (0..<known.chunks).allSatisfy({ blobs["\(name)#\($0)"] != nil })
            {
                entries[name] = known
                continue
            }
            guard let data = try? Data(contentsOf: file.url) else { continue }
            let blob = CompactBlob.encode(data, codec: .lzma)
            let chunks = stride(from: 0, to: blob.count, by: Self.chunkBytes).map {
                blob.subdata(in: $0..<min(blob.count, $0 + Self.chunkBytes))
            }
            encoded[name] = chunks
            entries[name] = Entry(size: file.size, modified: file.modified, chunks: chunks.count, stored: blob.count)
        }
        var byAddOn: [String: [String]] = [:]
        for name in entries.keys { byAddOn[Self.addOn(of: name), default: []].append(name) }
        let order = byAddOn.keys.sorted {
            let first = byAddOn[$0, default: []].reduce(0) { $0 + (entries[$1]?.stored ?? 0) }
            let second = byAddOn[$1, default: []].reduce(0) { $0 + (entries[$1]?.stored ?? 0) }
            return (required.contains($0) ? 0 : 1, first, $0) < (required.contains($1) ? 0 : 1, second, $1)
        }
        var kept: [String: Entry] = [:]
        var total = 0
        for addOn in order {
            let names = byAddOn[addOn] ?? []
            let bytes = names.reduce(0) { $0 + (entries[$1]?.stored ?? 0) }
            guard total + bytes <= share else {
                report.cachesOnly[addOn] = names.reduce(0) { $0 + (entries[$1]?.size ?? 0) }
                continue
            }
            total += bytes
            for name in names { kept[name] = entries[name] }
        }
        // Remove what goes first, so the suites have room for what comes.
        for (name, entry) in old {
            // Gone or left out: every chunk; written again with fewer chunks: the ones past them.
            let from = kept[name] == nil ? 0 : (encoded[name] == nil ? entry.chunks : kept[name]?.chunks ?? 0)
            for chunk in from..<max(from, entry.chunks) { shelf.write("\(name)#\(chunk)", nil) }
            if kept[name] == nil { report.removed += 1 }
        }
        for (name, entry) in kept {
            guard let chunks = encoded[name] else { continue }
            var stored = true
            for (index, chunk) in chunks.enumerated() where !shelf.write("\(name)#\(index)", chunk) { stored = false }
            if stored {
                report.written += 1
            } else {
                // The suites' room is cut up: this one stays in Caches only until the next sync.
                kept[name] = nil
                report.cachesOnly[Self.addOn(of: name)] = entry.size
                for index in chunks.indices { shelf.write("\(name)#\(index)", nil) }
            }
        }
        // A file of an add-on that did not fit takes its whole add-on out.
        for name in kept.keys where report.cachesOnly[Self.addOn(of: name)] != nil {
            for index in 0..<(kept[name]?.chunks ?? 0) { shelf.write("\(name)#\(index)", nil) }
            kept[name] = nil
        }
        if let index = try? JSONEncoder().encode(kept) {
            shelf.write(Self.indexName, CompactBlob.encode(index, codec: .lzma))
        }
        report.storedBytes = shelf.storedBytes
        let only = Set(report.cachesOnly.keys)
        state.withLock { $0.cachesOnly = only }
        return report
    }

    /// Whether the add-on `addOn` (`u/<id>`, `e/<id>.bin`) with `files` (their sizes as stored,
    /// `storedSize(of:)`) fits the share beside the other `required` add-ons as the copy holds them:
    /// an add-on with no address has no other copy, so one that would not fit is refused before it
    /// is saved.
    public func fits(addOn: String, storedBytes: Int, required: Set<String>) -> Bool {
        let index = shelf.loadAllReadOnly()[Self.indexName].flatMap(Self.decodeIndex) ?? [:]
        let others = index.filter { required.contains(Self.addOn(of: $0.key)) && Self.addOn(of: $0.key) != addOn }
        return others.values.reduce(storedBytes) { $0 + $1.stored } <= share
    }

    /// The bytes `data` takes as the copy stores it.
    public static func storedSize(of data: Data) -> Int { CompactBlob.encode(data, codec: .lzma).count }

    /// Removes every blob (a profile deleted).
    public func removeAll() { shelf.removeAll() }

    // MARK: Names

    /// `u/<id>/script.user.js` belongs to `u/<id>`; `e/<id>.bin` to `e/<id>.bin`.
    static func addOn(of name: String) -> String {
        let parts = name.split(separator: "/", maxSplits: 2)
        return parts.prefix(2).joined(separator: "/")
    }

    private func url(of name: String) -> URL? {
        guard let slash = name.firstIndex(of: "/") else { return nil }
        let prefix = String(name[..<slash])
        let relative = String(name[name.index(after: slash)...])
        // A name is never trusted to leave its folder.
        guard !relative.split(separator: "/").contains(".."), let root = roots.first(where: { $0.prefix == prefix })
        else { return nil }
        return root.folder.appending(path: relative)
    }

    private static func decodeIndex(_ blob: Data) -> [String: Entry]? {
        (try? CompactBlob.decode(blob)).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) }
    }
}
