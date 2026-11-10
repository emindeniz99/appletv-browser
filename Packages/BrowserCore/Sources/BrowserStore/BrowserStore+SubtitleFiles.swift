//
//  BrowserStore+SubtitleFiles.swift
//  BrowserStore
//
//  Subtitle files sent from the phone, one per video (`SubtitleFile` in BrowserCore, docs/storage.md,
//  The store in Caches): the newest `SubtitleFile.maxEntries`, and at most
//  `SubtitleFile.maxStoredBytes` in all. Like a video position, a file names what was watched, so
//  every history delete takes it too (BrowserStore+Library.swift).
//

import BrowserCore
import Foundation
import SwiftData

extension BrowserStore {
    /// The file sent for the video `key` (`PlaybackResume.key`), or nil.
    public func subtitleFile(forKey key: String) -> SubtitleFile.Entry? {
        guard let record = subtitleFileRecord(key: key) else { return nil }
        return SubtitleFile.Entry(name: record.name, encoded: record.cues)
    }

    /// Keeps `entry` for the video `key` as the newest; nil forgets it. Past `SubtitleFile.maxEntries`
    /// files, or `SubtitleFile.maxStoredBytes` in all, the oldest go; the newest stays.
    public func setSubtitleFile(_ entry: SubtitleFile.Entry?, forKey key: String, at date: Date = Date()) {
        try? context.delete(model: SubtitleFileRecord.self, where: #Predicate { $0.key == key })
        guard let entry else { return saveOrReport("a removed subtitle file") }
        context.insert(
            SubtitleFileRecord(key: key, name: entry.name, cues: entry.encoded, size: entry.size, updated: date))
        saveOrReport("a subtitle file")
        var sizes = FetchDescriptor<SubtitleFileRecord>(sortBy: [SortDescriptor(\.updated, order: .reverse)])
        sizes.propertiesToFetch = [\.key, \.size]
        var total = 0
        for (index, record) in ((try? context.fetch(sizes)) ?? []).enumerated() {
            total += record.size
            // The one just written stays, whatever its size.
            if record.key != key, index >= SubtitleFile.maxEntries || total > SubtitleFile.maxStoredBytes {
                context.delete(record)
            }
        }
        saveOrReport("the subtitle files' cap")
    }

    public func subtitleFileCount() -> Int {
        (try? context.fetchCount(FetchDescriptor<SubtitleFileRecord>())) ?? 0
    }

    /// The `SubtitleFile.Entry.size` of every kept file, added up.
    public func subtitleFileBytes() -> Int {
        var sizes = FetchDescriptor<SubtitleFileRecord>()
        sizes.propertiesToFetch = [\.size]
        return ((try? context.fetch(sizes)) ?? []).reduce(0) { $0 + $1.size }
    }

    private func subtitleFileRecord(key: String) -> SubtitleFileRecord? {
        var descriptor = FetchDescriptor<SubtitleFileRecord>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }
}
