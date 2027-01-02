//
//  BrowserStore+HistoryLimit.swift
//  BrowserStore
//
//  Remove History Items (docs/storage.md, Remove History Items): the pages whose last visit is
//  older than `historyLimit` leave history, hot and cold; Frequently Visited is counted again from
//  what is left; video positions, subtitle delays and subtitle files from the phone last saved
//  before the limit go too (each row's `u`), so Continue Watching and the Top Shelf follow, and
//  so do Recent Searches made and pages sent from a phone before it.
//
//  It runs when the app sets the limit (at launch, and at once when the setting changes) and
//  before every hot or churn write: a visit's save, a merge, a restore. It reads cold only when
//  cold may hold a page past the limit, which hot's note of cold's oldest visit (`coldOldest`)
//  tells without decoding cold.
//

import BrowserCore
import Foundation

extension BrowserStore {
    /// Removes what is older than `historyLimit` now. Nothing under Manually.
    public func applyHistoryLimit() {
        guard let cutoff = historyLimit.cutoff(now: clock()) else { return }
        pruneVideo(before: cutoff)
        pruneSearches(before: cutoff)
        pruneSent(before: cutoff)
        pruneHistory(before: cutoff)
    }

    /// Recent Searches made before `cutoff`: a search says what the profile looked for, as a page
    /// says where it went, so it ages out with history.
    private func pruneSearches(before cutoff: Int) {
        let count = searches.count
        searches.removeAll { $0.u < cutoff }
        guard searches.count != count else { return }
        changed(.searches)
        schedule(after: 0)
    }

    /// Pages a phone sent before `cutoff`, so the start page does not name what history forgot.
    private func pruneSent(before cutoff: Int) {
        let count = sent.count
        sent.removeAll { $0.u < cutoff }
        guard sent.count != count else { return }
        changed(.sent)
        schedule(after: 0)
    }

    /// Video positions, subtitle delays and subtitle files last saved before `cutoff`: each row's
    /// `u`, the time it was last written, as the Library's "since a moment" delete uses it.
    private func pruneVideo(before cutoff: Int) {
        let counts = (positions.count, delays.count, subtitleRows.count)
        positions.removeAll { $0.u < cutoff }
        delays.removeAll { $0.u < cutoff }
        subtitleRows.removeAll { $0.u < cutoff }
        if positions.count != counts.0 { changed(.positions) }
        if delays.count != counts.1 { changed(.delays) }
        if subtitleRows.count != counts.2 { changed(.subtitles) }
        guard (positions.count, delays.count, subtitleRows.count) != counts else { return }
        schedule(after: 0)
    }

    private func pruneHistory(before cutoff: Int) {
        guard coldLoaded else {
            // Every page is needed to remove the old ones: cold is read off the main actor first,
            // unless nothing in memory is old and hot says cold holds nothing old either.
            let old =
                visits.contains { $0.d < cutoff } || savedTop.contains { $0.d < cutoff }
                || (coldBlob != nil && (coldOldest ?? Int.min) < cutoff)
            guard old, !limitWaitsForCold else { return }
            limitWaitsForCold = true
            return loadAllHistory(reason: "history limit") { [weak self] in
                self?.limitWaitsForCold = false
                self?.applyHistoryLimit()
            }
        }
        let count = visits.count
        let topCount = savedTop.count
        visits.removeAll { $0.d < cutoff }
        savedTop.removeAll { $0.d < cutoff }
        guard visits.count != count || savedTop.count != topCount else { return }
        if coldReadable {
            // Frequently Visited from what is left, and both blobs written at once, as a delete is.
            savedTop = Self.ranked(visits, limit: Self.savedTopSites)
            changedTop()
            historyRewritten()
        } else {
            // A cold that did not read is kept as it is; what is in memory goes from hot.
            changedTop()
            changedHot()
        }
        onError("Store: Remove History Items (\(historyLimit.rawValue)) removed \(count - visits.count) pages")
        onHistoryPruned()
    }
}
