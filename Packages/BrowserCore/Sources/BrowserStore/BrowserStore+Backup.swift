//
//  BrowserStore+Backup.swift
//  BrowserStore
//
//  The store's part of a profile backup (docs/storage.md, Backup): every page of history, every
//  video position and subtitle delay out, and a restore's additions in, tabs included: a restore
//  writes the session the profile opens next. Script values go through `scriptValues` and
//  `setScriptValue`, as they always do.
//

import BrowserCore
import Foundation
import SwiftData

extension BrowserStore {
    /// Every page of history, newest first.
    public func allHistory() -> [BackupVisit] {
        let descriptor = FetchDescriptor<VisitRecord>(sortBy: [SortDescriptor(\.lastVisited, order: .reverse)])
        return ((try? context.fetch(descriptor)) ?? []).compactMap { record in
            URL(string: record.address).map {
                BackupVisit(
                    url: $0, title: record.title, lastVisited: record.lastVisited, visitCount: record.visitCount)
            }
        }
    }

    /// A restore's history: every visit first goes when `write.clear` (the video positions stay:
    /// they are a section of their own), then the visits are added. A page already here keeps its
    /// record; the plan leaves those out, and this checks again.
    public func restoreHistory(_ write: StoreWrite<BackupVisit>) {
        if write.clear { try? context.delete(model: VisitRecord.self) }
        let here = Set(((try? context.fetch(FetchDescriptor<VisitRecord>())) ?? []).map(\.key))
        for visit in write.add where !here.contains(visit.url.normalizedForComparison) {
            context.insert(
                VisitRecord(
                    number: nextVisitNumber(), key: visit.url.normalizedForComparison,
                    address: visit.url.absoluteString,
                    title: visit.title, lastVisited: visit.lastVisited, visitCount: visit.visitCount))
        }
        saveForBackup("restored history")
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
    }

    /// Every video position, newest first.
    public func allPlaybackPositions() -> [BackupVideoPosition] {
        let descriptor = FetchDescriptor<ResumeRecord>(sortBy: [SortDescriptor(\.updated, order: .reverse)])
        return ((try? context.fetch(descriptor)) ?? []).map {
            BackupVideoPosition(
                key: $0.key, position: $0.position, updated: $0.updated, page: $0.pageAddress, title: $0.title,
                duration: $0.duration)
        }
    }

    /// Every subtitle delay, newest first.
    public func allSubtitleDelays() -> [BackupSubtitleDelay] {
        let descriptor = FetchDescriptor<SubtitleDelayRecord>(sortBy: [SortDescriptor(\.updated, order: .reverse)])
        return ((try? context.fetch(descriptor)) ?? []).map {
            BackupSubtitleDelay(key: $0.key, delay: $0.delay, updated: $0.updated)
        }
    }

    /// A restore's video positions and subtitle delays, within their 500 each: the plan has
    /// counted the room, and a key already here keeps its record.
    public func restoreVideo(_ write: VideoWrite) {
        if write.clear {
            try? context.delete(model: ResumeRecord.self)
            try? context.delete(model: SubtitleDelayRecord.self)
        }
        let positions = Set(((try? context.fetch(FetchDescriptor<ResumeRecord>())) ?? []).map(\.key))
        for item in write.positions where !positions.contains(item.key) {
            let record = ResumeRecord(key: item.key, position: item.position, updated: item.updated)
            record.pageAddress = item.page
            record.title = item.title
            record.duration = item.duration
            context.insert(record)
        }
        let delays = Set(((try? context.fetch(FetchDescriptor<SubtitleDelayRecord>())) ?? []).map(\.key))
        for item in write.subtitleDelays where !delays.contains(item.key) {
            context.insert(
                SubtitleDelayRecord(key: item.key, delay: SubtitleDelay.clamped(item.delay), updated: item.updated))
        }
        saveForBackup("restored video positions")
    }

    private func saveForBackup(_ what: String) {
        do {
            try save()
        } catch {
            context.rollback()
            onError("Store could not save \(what): \(error)")
        }
    }
}
