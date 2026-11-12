//
//  BrowserStore+SubtitleFiles.swift
//  BrowserStore
//
//  Subtitle files sent from the phone, one per video (`SubtitleFile` in BrowserCore,
//  docs/storage.md, The churn suite): the newest `SubtitleFile.maxEntries`, and at most
//  `SubtitleFile.maxStoredBytes` in all, in memory; written, the newest that fit the list's share.
//  Like a video position, a file names what was watched, so every history delete takes it too
//  (BrowserStore+Library.swift).
//

import BrowserCore
import Foundation

extension BrowserStore {
    /// The file sent for the video `key` (`PlaybackResume.key`), or nil.
    public func subtitleFile(forKey key: String) -> SubtitleFile.Entry? {
        subtitleRows.last { $0.k == key }.flatMap { SubtitleFile.Entry(name: $0.n, encoded: Data($0.c.utf8)) }
    }

    /// Keeps `entry` for the video `key` as the newest; nil forgets it. Past
    /// `SubtitleFile.maxEntries` files, or `SubtitleFile.maxStoredBytes` in all, the oldest go;
    /// the newest stays.
    public func setSubtitleFile(_ entry: SubtitleFile.Entry?, forKey key: String, at date: Date = Date()) {
        subtitleRows.removeAll { $0.k == key }
        if let entry {
            subtitleRows.append(
                SubtitleRow(
                    k: key, n: entry.name, c: String(decoding: entry.encoded, as: UTF8.self), s: entry.size,
                    u: StoredTime.seconds(date)))
            var total = 0
            var kept: [SubtitleRow] = []
            // Newest first; the one just written stays, whatever its size.
            for row in subtitleRows.reversed() {
                total += row.s
                guard row.k == key || (kept.count < SubtitleFile.maxEntries && total <= SubtitleFile.maxStoredBytes)
                else { continue }
                kept.append(row)
            }
            subtitleRows = kept.reversed()
        }
        changed(.subtitles)
    }

    public func subtitleFileCount() -> Int { subtitleRows.count }

    /// The `SubtitleFile.Entry.size` of every kept file, added up.
    public func subtitleFileBytes() -> Int { subtitleRows.reduce(0) { $0 + $1.s } }
}
