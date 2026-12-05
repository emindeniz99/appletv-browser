//
//  BrowserStore+HistoryLimit.swift
//  BrowserStore
//
//  Remove History Items (docs/storage.md, Remove History Items): the pages whose last visit is
//  older than `historyLimit` leave history, hot and cold; Frequently Visited is counted again from
//  what is left; video positions last saved before the limit leave Continue Watching. Subtitle
//  delays and subtitle files are not touched (owner, 2026-12-05: only these three).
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
        prunePositions(before: cutoff)
        pruneHistory(before: cutoff)
    }

    private func prunePositions(before cutoff: Int) {
        let count = positions.count
        positions.removeAll { $0.u < cutoff }
        guard positions.count != count else { return }
        changed(.positions)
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
