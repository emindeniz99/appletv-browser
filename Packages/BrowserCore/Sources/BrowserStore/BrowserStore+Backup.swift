//
//  BrowserStore+Backup.swift
//  BrowserStore
//
//  The store's part of a profile backup (docs/storage.md, Backup): every page of history, every
//  video position and subtitle delay out, and a restore's additions in, tabs included: a restore
//  writes the session the profile opens next. Script values go through `scriptValues` and
//  `setScriptValue`, as they always do. A restore's writes are handed to the writer at once, so
//  they land even when the store is let go right after (a copy into a closed profile).
//

import BrowserCore
import Foundation

extension BrowserStore {
    /// Every page of history, newest first.
    public func allHistory() -> [BackupVisit] {
        waitForCold("backup")
        return visits.reversed().compactMap { row in
            URL(string: row.u).map {
                BackupVisit(url: $0, title: row.t, lastVisited: StoredTime.date(row.d), visitCount: row.c)
            }
        }
    }

    /// A restore's history: every page first goes when `write.clear` (the video positions stay:
    /// they are a section of their own), then the pages are added. A page already here keeps its
    /// row; the plan leaves those out, and this checks again. A backup lists its pages newest first
    /// and has no visit sequence, so the added pages keep that order and go below the pages here,
    /// and the whole history is numbered again from 1.
    public func restoreHistory(_ write: StoreWrite<BackupVisit>) {
        waitForCold("restore")
        if write.clear {
            visits.removeAll()
            removeSentPages { _ in true }
        }
        var keys = Set(visits.map(\.key))
        var added: [VisitRow] = []
        for visit in write.add {
            let row = VisitRow(
                address: visit.url.absoluteString, title: visit.title, seconds: StoredTime.seconds(visit.lastVisited),
                count: visit.visitCount, sequence: 0)
            guard keys.insert(row.key).inserted else { continue }
            added.append(row)
        }
        visits = (added.reversed() + visits).enumerated().map { number, row in
            var row = row
            row.s = number + 1
            return row
        }
        if visits.count > Self.maxHistoryPages { visits.removeFirst(visits.count - Self.maxHistoryPages) }
        nextSequence = (visits.last?.s ?? 0) + 1
        // Numbered again: hot holds the newest until the merge below writes every page to cold.
        coldThrough = nextSequence - 1
        historyRewritten()
        flush()
    }

    /// A restore's tabs, into the saved session: after the tabs there are, or in place of them.
    /// They come back with their address and title; Back and Forward stayed on the TV they left.
    /// The selected tab stays selected, or after Replace the file's selected one.
    public func restoreTabs(_ write: TabWrite) {
        let current = write.closeAll ? nil : session()
        var tabs = current?.tabs ?? []
        var opened = (tabs.compactMap(\.opened).max() ?? (tabs.count - 1)) + 1
        var selected = current?.selected
        for tab in write.open {
            let id = UUID()
            tabs.append(SavedSession.Tab(id: id, url: tab.url, title: tab.title, opened: opened))
            opened += 1
            if write.closeAll, tab.selected == true, selected == nil { selected = id }
        }
        guard !tabs.isEmpty else { return }
        saveSession(SavedSession(tabs: tabs, selected: selected ?? tabs.first?.id))
        flush()
    }

    /// Recent Searches for a backup, newest first, in the history section.
    public func allRecentSearches() -> [RecentSearch] { recentSearches() }

    /// A restore's Recent Searches (`RecentSearches.restored`): with Replace the file's alone,
    /// with Merge both, newest first and at most `RecentSearches.limit`.
    public func restoreSearches(_ write: StoreWrite<RecentSearch>) {
        setRecentSearches(RecentSearches.restored(write.add, here: recentSearches(), replace: write.clear))
        flush()
    }

    /// Every video position, newest first.
    public func allPlaybackPositions() -> [BackupVideoPosition] {
        positions.reversed().map {
            BackupVideoPosition(
                key: $0.k, position: $0.p, updated: StoredTime.date($0.u), page: $0.a, title: $0.t, duration: $0.d)
        }
    }

    /// Every subtitle delay, newest first.
    public func allSubtitleDelays() -> [BackupSubtitleDelay] {
        delays.reversed().map { BackupSubtitleDelay(key: $0.k, delay: $0.d, updated: StoredTime.date($0.u)) }
    }

    /// A restore's video positions and subtitle delays, within their 500 each: the plan has
    /// counted the room, and a key already here keeps its row.
    public func restoreVideo(_ write: VideoWrite) {
        if write.clear {
            positions.removeAll()
            delays.removeAll()
        }
        let positionKeys = Set(positions.map(\.k))
        var newPositions = write.positions.filter { !positionKeys.contains($0.key) }.map { item in
            var row = PositionRow(key: item.key, position: item.position, seconds: StoredTime.seconds(item.updated))
            row.a = item.page
            row.t = item.title
            row.d = item.duration
            return row
        }
        newPositions = Self.newestByKey(newPositions, \.k)
        positions = (newPositions + positions).sorted { $0.u < $1.u }
        if positions.count > PlaybackResume.maxEntries {
            positions.removeFirst(positions.count - PlaybackResume.maxEntries)
        }
        let delayKeys = Set(delays.map(\.k))
        let newDelays = write.subtitleDelays.filter { !delayKeys.contains($0.key) && $0.delay != 0 }.map {
            DelayRow(k: $0.key, d: SubtitleDelay.clamped($0.delay), u: StoredTime.seconds($0.updated))
        }
        delays = (Self.newestByKey(newDelays, \.k) + delays).sorted { $0.u < $1.u }
        if delays.count > SubtitleDelay.maxEntries { delays.removeFirst(delays.count - SubtitleDelay.maxEntries) }
        changed(.positions)
        changed(.delays)
        flush()
    }
}
