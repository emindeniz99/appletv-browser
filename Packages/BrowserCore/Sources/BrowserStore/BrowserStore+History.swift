//
//  BrowserStore+History.swift
//  BrowserStore
//
//  History in two blobs (docs/storage.md, History: hot and cold). Hot, in the profile's hot suite,
//  holds the pages visited since the last merge and copies of the newest; it is all a launch
//  decodes and all a visit writes. Cold, in the churn suite, holds every page; it is decoded once
//  per run, off the main actor, when something needs more than hot, and written at a merge: once
//  hot holds `mergeAt` pages, and at once after a delete or a restore.
//
//  - A row's count is the page's whole count (`c`), or the visits since the last merge of a page
//    cold may hold (`p`, `VisitRow.delta`); reading cold adds them to its count. Of two rows of one
//    page, the one with the higher `lastVisitSequence` wins.
//  - A merge writes hot with every count whole, then cold (the writer makes it wait for that hot
//    write), then hot with the newest pages. A merge cut short after its cold write leaves hot rows
//    that cold holds at the same sequence, so reading cold again gives the same counts.
//

import BrowserCore
import Foundation

extension BrowserStore {
    /// How many pages `top` keeps: the start page's Frequently Visited shows 12.
    static let savedTopSites = 12

    struct PendingCold {
        let group: DispatchGroup
        let load: HistoryLoad
        let reason: String
    }

    // MARK: Opening

    /// Decodes hot and `top`, and keeps cold's bytes undecoded. Without a readable hot, cold holds
    /// the newest pages, so it is decoded now in the background, as all of history was before hot.
    func openHistory(hot domain: [String: Any], cold blob: Data?) {
        let hotBlob = domain[HotList.hot.rawValue] as? Data
        if let hotBlob {
            foundBlobs = true
            let start = ContinuousClock.now
            switch Self.decode(hotBlob, key: HotList.hot.rawValue, as: VisitRow.self) {
            case .success(let list):
                visits = Self.mergedVisits(list.r)
                coldOldest = list.oldest
                if list.dropped > 0 { loadLines.append("hot: \(list.dropped) rows did not read") }
            case .failure(let failure):
                markReadOnly(HotList.hot.rawValue, failure)
            }
            loadLines.append(Self.line("hot", rows: visits.count, bytes: hotBlob.count, since: start))
        }
        if let topBlob = domain[HotList.top.rawValue] as? Data {
            switch Self.decode(topBlob, key: HotList.top.rawValue, as: VisitRow.self) {
            case .success(let list): savedTop = list.r
            // Made from every page at each merge: a damaged one is replaced, not kept.
            case .failure(let failure): loadLines.append("top \(failure.description); made again at the next merge")
            }
        }
        nextSequence = (visits.last?.s ?? 0) + 1
        guard let blob else {
            return coldRead(.success(StoredList(version: ChurnList.version, rows: [])), reason: nil)
        }
        foundBlobs = true
        coldBlob = blob
        if hotBlob == nil || readOnly[HotList.hot.rawValue] != nil {
            coldAtOpen = true
            startCold(hotBlob == nil ? "no hot history" : "hot did not read")
        }
    }

    // MARK: Cold

    /// Cold was read and is not read-only: every count in memory is whole.
    var coldReadable: Bool { coldLoaded && readOnly[ChurnList.history.rawValue] == nil }

    /// Whether every page is in memory; until then history shows hot's pages.
    public var isAllHistoryLoaded: Bool { coldLoaded }

    /// Decodes cold off the main actor if it has not been read, then runs `then` (at once when it
    /// has). The History panel, the address bar and the phone's History page read it this way.
    public func loadAllHistory(reason: String, then body: (() -> Void)? = nil) {
        if let body { whenAllHistoryLoaded(body) }
        startCold(reason)
    }

    /// Runs `body` once cold is read, without reading it.
    public func whenAllHistoryLoaded(_ body: @escaping () -> Void) {
        guard !coldLoaded else { return body() }
        coldHandlers.append(body)
    }

    func startCold(_ reason: String) {
        guard !coldLoaded, coldLoad == nil, let blob = coldBlob else { return }
        coldDecodes += 1
        let load = HistoryLoad()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            load.run(blob)
            group.leave()
        }
        coldLoad = PendingCold(group: group, load: load, reason: reason)
        group.notify(queue: .main) { [weak self] in
            Task { @MainActor in self?.finishCold() }
        }
    }

    /// Takes cold's rows, waiting for its decode if it still runs.
    func finishCold() {
        guard let pending = coldLoad else { return }
        coldLoad = nil
        pending.group.wait()
        guard let (result, bytes, ms) = pending.load.take() else { return }
        coldRead(result, reason: pending.reason, bytes: bytes, ms: ms)
    }

    /// Reads cold now, on the main actor if its decode has not finished: a delete, a backup or a
    /// restore needs every page before it goes on.
    func waitForCold(_ reason: String) {
        guard !coldLoaded else { return }
        startCold(reason)
        finishCold()
    }

    /// Waits for cold when it is decoded at open (hot held no history); history queries wait for
    /// it then, as they did before hot.
    func finishHistory() {
        if coldAtOpen { finishCold() }
    }

    /// Whether history queries can answer; false only while cold is decoded at open.
    public var isHistoryLoaded: Bool { !coldAtOpen || coldLoaded }

    /// Runs `body` once history queries can answer: at once, unless cold is decoded at open. The
    /// start page fetches Frequently Visited again then.
    public func whenHistoryLoaded(_ body: @escaping () -> Void) {
        guard !isHistoryLoaded else { return body() }
        whenAllHistoryLoaded(body)
    }

    private func coldRead(
        _ result: Result<StoredList<VisitRow>, LoadFailure>, reason: String?, bytes: Int = 0, ms: Double = 0
    ) {
        coldBlob = nil
        coldLoaded = true
        switch result {
        case .success(let list):
            let cold = Self.mergedVisits(list.r)
            coldThrough = cold.last?.s ?? 0
            let hadDeltas = visits.contains(where: \.delta)
            visits = Self.joined(cold: cold, memory: visits)
            if list.dropped > 0 { note("history: \(list.dropped) rows did not read") }
            let oldest = cold.map(\.d).min()
            let staleOldest = oldest != coldOldest && hot != nil && readOnly[HotList.hot.rawValue] == nil
            coldOldest = oldest
            // Hot on disk still has `p` rows: written again whole before any merge writes cold.
            // Or its note of cold's oldest visit is missing or wrong: written again to carry it.
            if hadDeltas || staleOldest { changedHot() }
        case .failure(let failure):
            markReadOnly(ChurnList.history.rawValue, failure)
            note("history (cold) is \(failure.description); kept as it is, read-only this run")
        }
        nextSequence = max(nextSequence, (visits.last?.s ?? 0) + 1)
        if let reason {
            note(
                "cold history read, \(visits.count) pages, \((bytes + 1023) / 1024) KB, "
                    + String(format: "%.1f ms", ms) + " (\(reason))")
        }
        let handlers = coldHandlers
        coldHandlers.removeAll()
        for handler in handlers { handler() }
    }

    /// A line for the open's report while it is being made, else for the log.
    private func note(_ line: String) {
        if coldAtOpen { loadLines.append(line) } else { onError("Store: " + line) }
    }

    /// Cold's rows with the rows in memory: of two rows of one page the higher sequence wins, and
    /// a winning `p` row adds its visits to cold's count. A memory row not above cold's is in cold
    /// already (a copy, or a merge cut short) and goes.
    static func joined(cold: [VisitRow], memory: [VisitRow]) -> [VisitRow] {
        var rows = cold
        var index: [String: Int] = [:]
        for (position, row) in rows.enumerated() { index[row.key] = position }
        for row in memory {
            var row = row
            if let position = index[row.key] {
                let old = rows[position]
                guard row.s > old.s else { continue }
                if row.delta { row.c += old.c }
                if row.t.isEmpty {
                    row.t = old.t
                    row.refresh()
                }
                row.delta = false
                rows[position] = row
            } else {
                row.delta = false
                index[row.key] = rows.count
                rows.append(row)
            }
        }
        return rows.sorted { $0.s < $1.s }
    }

    // MARK: Writing

    /// What hot holds: every page above cold's largest sequence, and the `keepAfterMerge` newest
    /// below it (the copies the last merge kept). `visits` is in ascending sequence, so they are its
    /// last rows; before cold is read, every row in memory.
    func hotRows() -> [VisitRow] {
        let own = visits.count - (visits.firstIndex { $0.s > coldThrough } ?? visits.count)
        return Array(visits.suffix(own + keepAfterMerge))
    }

    /// Hot changed: written a second after the last change. Without a hot to write (it did not
    /// read), history is written to cold alone, as before hot.
    func changedHot() {
        guard churn != nil else { return }
        guard hot != nil, readOnly[HotList.hot.rawValue] == nil else { return changed(.history) }
        generations[HotList.hot.rawValue, default: 0] += 1
        dirtyHot.insert(.hot)
        scheduleHot()
    }

    func changedTop() {
        guard churn != nil, hot != nil else { return }
        generations[HotList.top.rawValue, default: 0] += 1
        dirtyHot.insert(.top)
        scheduleHot()
    }

    func scheduleHot(after delay: TimeInterval? = nil) {
        hotItem?.cancel()
        // Held strongly, as the churn suite's: a store let go writes what waits first.
        let item = DispatchWorkItem { self.writeHot(wait: false) }
        hotItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + (delay ?? hotQuiet), execute: item)
    }

    func hotJob(_ list: HotList) -> StoreWriter.Job {
        let key = list.rawValue
        let generation = generations[key, default: 0]
        switch list {
        case .top:
            return Self.rowsJob(key, generation, list.share, savedTop, codec: HotList.codec, suite: hot)
        case .hot:
            let rows = hotRows()
            let oldest = coldOldest
            let report: @Sendable (Int) -> Void = { [weak self] dropped in
                Task { @MainActor in
                    self?.onError("Store: hot history past its share; its \(dropped) oldest pages were not written")
                }
            }
            return StoreWriter.Job(key: key, generation: generation, suite: hot) {
                let (blob, dropped) = try Self.hotBlob(rows, share: list.share, oldest: oldest)
                if dropped > 0 { report(dropped) }
                return .blob(blob)
            }
        }
    }

    /// Hot's rows as a blob within `share`: past it the oldest are left out, the newest always kept.
    /// `oldest` is cold's oldest last visit (`coldOldest`), carried beside the rows.
    nonisolated static func hotBlob(_ rows: [VisitRow], share: Int, oldest: Int? = nil) throws -> (
        Data?, dropped: Int
    ) {
        guard !rows.isEmpty else { return (nil, 0) }
        let key = HotList.hot.rawValue
        var kept = rows[...]
        while true {
            let json = try StoredList.json(Array(kept), version: ChurnList.version, oldest: oldest)
            let blob = CompactBlob.encode(json, codec: HotList.codec, key: key)
            guard blob.count > share, kept.count > 1 else { return (blob, rows.count - kept.count) }
            let excess = Double(blob.count - share) / Double(blob.count)
            kept = kept.dropFirst(min(kept.count - 1, max(1, Int(excess * Double(kept.count) * 1.1) + 1)))
        }
    }

    /// Starts a merge once hot holds `mergeAt` pages.
    func mergeIfHotIsFull() {
        if hotRows().count >= mergeAt { requestMerge() }
    }

    /// Merges hot into cold soon, reading cold first when it has not been. Never over a cold or a
    /// hot that did not read, and not while a merge is under way.
    func requestMerge() {
        guard churn != nil, hot != nil, readOnly[ChurnList.history.rawValue] == nil,
            readOnly[HotList.hot.rawValue] == nil, !mergeRequested, mergeMarks.isEmpty,
            !dirtyChurn.contains(.history)
        else { return }
        guard coldLoaded else {
            mergeRequested = true
            return loadAllHistory(reason: "merge") { [weak self] in
                self?.mergeRequested = false
                self?.requestMerge()
            }
        }
        changed(.history)
        schedule(after: 0)
    }

    /// A delete or a restore: hot and cold are written at once. The caller read cold first.
    func historyRewritten() {
        changedHot()
        changed(.history)
        schedule(after: 0)
    }

    /// A merge's writes, in order: hot as it is now, every count whole; then cold, every page
    /// within the cap, made only once that hot write has landed. Cold's commit (`coldWritten`)
    /// then writes hot again with the newest pages.
    func mergeJobs() -> [StoreWriter.Job] {
        if visits.count > Self.maxHistoryPages { visits.removeFirst(visits.count - Self.maxHistoryPages) }
        mergeStart = mergeStart ?? .now
        var jobs: [StoreWriter.Job] = []
        var after: (key: String, generation: Int)?
        if hot != nil, readOnly[HotList.hot.rawValue] == nil {
            generations[HotList.hot.rawValue, default: 0] += 1
            dirtyHot.remove(.hot)
            let job = hotJob(.hot)
            after = (job.key, job.generation)
            jobs.append(job)
        }
        let key = ChurnList.history.rawValue
        let generation = generations[key, default: 0]
        mergeMarks[generation] = (visits.last?.s ?? 0, visits.map(\.d).min())
        jobs.append(Self.rowsJob(key, generation, ChurnList.history.share, visits, after: after))
        return jobs
    }

    /// How a cold write ended. Written, it moves cold's mark to what it holds, makes `top` again
    /// and writes hot with the newest pages; past its share, the oldest pages go and it merges again.
    func coldWritten(_ generation: Int, _ outcome: StoreWriter.Outcome) {
        let mark = mergeMarks.removeValue(forKey: generation)
        switch outcome {
        case .written, .removed:
            guard let mark, generation > committedCold else { return }
            committedCold = generation
            coldThrough = mark.through
            coldOldest = mark.oldest
            let bytes: Int
            if case .written(let written) = outcome { bytes = written } else { bytes = 0 }
            let ms = mergeStart.map(Self.milliseconds(since:)) ?? 0
            mergeStart = nil
            guard !stopsAfterColdWrite, hot != nil, readOnly[HotList.hot.rawValue] == nil else { return }
            savedTop = Self.ranked(visits, limit: Self.savedTopSites)
            changedTop()
            changedHot()
            scheduleHot(after: 0)
            onError(
                "Store: history merged, \(visits.count) pages, cold \((bytes + 1023) / 1024) KB, "
                    + "hot keeps \(hotRows().count), " + String(format: "%.0f ms", ms))
        case .overShare(let bytes):
            trim(.history, storedBytes: bytes)
        case .waiting:
            mergeStart = nil
            onError("Store: history was not merged; its hot write had not landed, and hot keeps every page")
        case .skipped:
            break
        case .refused(let bytes):
            mergeStart = nil
            onError("Store: the history blob (\(bytes / 1024) KB) was refused; its suite would pass its cap")
        case .failed(let error):
            mergeStart = nil
            onError("Store could not encode history: \(error)")
        }
    }

    // MARK: Visits

    /// Counts a visit to `url`; one row per page however often it is visited, and the page becomes
    /// the newest whatever the clock says. Cold is not read: a page not in memory starts a row
    /// that counts this run's visits, added to cold's count when cold is read.
    public func recordVisit(title: String, url: URL, at date: Date = Date()) {
        finishHistory()
        let key = url.normalizedForComparison
        var row: VisitRow
        if let index = visits.lastIndex(where: { $0.key == key }) {
            row = visits.remove(at: index)
            row.u = url.absoluteString
            if !title.isEmpty { row.t = title }
            row.d = StoredTime.seconds(date)
            row.c += 1
            row.s = nextSequence
            row.refresh()
        } else {
            row = VisitRow(
                address: url.absoluteString, title: title, seconds: StoredTime.seconds(date), count: 1,
                sequence: nextSequence)
            row.delta = !coldReadable
        }
        nextSequence += 1
        visits.append(row)
        if coldReadable, visits.count > Self.maxHistoryPages {
            visits.removeFirst(visits.count - Self.maxHistoryPages)
        }
        changedHot()
    }

    /// Sets the title of the page `url`, when there is one in memory and the title differs. Returns
    /// true when it changed. A page whose title arrives after its load finished gets it here
    /// (`HistoryTitle` in BrowserCore decides when); it was just visited, so it is in hot.
    @discardableResult
    public func updateTitle(_ title: String, for url: URL) -> Bool {
        finishHistory()
        let key = url.normalizedForComparison
        // A page a phone sent has its own title, which can lack one that history knew from before.
        if !title.isEmpty, let index = sent.lastIndex(where: { URL(string: $0.a)?.normalizedForComparison == key }),
            sent[index].t != title
        {
            sent[index].t = title
            changed(.sent)
        }
        guard !title.isEmpty, let index = visits.lastIndex(where: { $0.key == key }), visits[index].t != title else {
            return false
        }
        visits[index].t = title
        visits[index].refresh()
        changedHot()
        return true
    }

    public func removeVisit(id: UUID) {
        waitForCold("delete")
        guard let index = visits.firstIndex(where: { $0.id == id }) else { return }
        let page = visits.remove(at: index).key
        removeSentPages { $0.normalizedForComparison == page }
        historyRewritten()
        flush()
    }

    /// Clears every visit, every video position, every subtitle delay and every subtitle file from
    /// the phone: where a video stopped, that its subtitles were moved, or which film a subtitle
    /// file is for, tells what was watched. Asked for by the user, it also removes a blob of these
    /// that did not read. Cold is not read: both history blobs go. Written before it returns, as
    /// every deletion is (`flush`).
    public func clearHistory() {
        coldLoad = nil
        coldBlob = nil
        coldLoaded = true
        coldAtOpen = false
        coldThrough = 0
        coldOldest = nil
        visits.removeAll()
        savedTop.removeAll()
        positions.removeAll()
        delays.removeAll()
        subtitleRows.removeAll()
        searches.removeAll()
        sent.removeAll()
        for list in HotList.allCases { readOnly[list.rawValue] = nil }
        for list in [ChurnList.history, .positions, .delays, .subtitles, .searches, .sent] {
            readOnly[list.rawValue] = nil
            changed(list)
        }
        changedTop()
        historyRewritten()
        flush()
        let handlers = coldHandlers
        coldHandlers.removeAll()
        for handler in handlers { handler() }
    }

    public func historyCount() -> Int {
        waitForCold("count")
        return visits.count
    }

    /// The newest `limit` pages from `offset`, of those in memory: hot's until cold is read (they
    /// are the newest of all, in order), so this never reads cold.
    public func recentHistory(limit: Int, offset: Int = 0) -> [HistoryEntry] {
        finishHistory()
        return visits.reversed().dropFirst(offset).prefix(limit).compactMap(\.entry)
    }

    /// The newest `limit` pages whose title or address contains `query`, ignoring case and
    /// diacritics, after the first `offset` that match, of those in memory. A search starts reading
    /// cold; the caller hears when it is in through `whenAllHistoryLoaded`.
    public func historyMatches(_ query: String, limit: Int, offset: Int = 0) -> [HistoryEntry] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return recentHistory(limit: limit, offset: offset) }
        finishHistory()
        startCold("search")
        let folded = VisitRow.fold(query)
        var skipped = 0
        var entries: [HistoryEntry] = []
        for row in visits.reversed() where row.folded.contains(folded) {
            if skipped < offset {
                skipped += 1
                continue
            }
            guard let entry = row.entry else { continue }
            entries.append(entry)
            if entries.count >= limit { break }
        }
        return entries
    }

    /// The pages that can complete `typed` (`AddressCompletion.typedAddress`), of those in memory:
    /// every page whose host starts with it, or whose address does when it has a "/"
    /// (`AddressCompletion.matches`). Not cut to the newest, since the completion weighs every page
    /// of a host. Like a search, it starts reading cold; the caller hears when it is in through
    /// `whenAllHistoryLoaded`.
    public func historyCompletions(_ typed: String) -> [HistoryEntry] {
        guard !typed.isEmpty else { return [] }
        finishHistory()
        startCold("completion")
        return visits.filter { AddressCompletion.matches(key: $0.key, typed: typed) }.compactMap(\.entry)
    }

    /// The most visited pages, one per host, for "Frequently Visited": of the `scanLimit` most
    /// visited, newest first among equals. Until cold is read, from `top` and the rows in memory: a
    /// `p` row adds its visits to its page's count in `top`.
    public func topSites(limit: Int, scanLimit: Int = 2_000) -> [HistoryEntry] {
        finishHistory()
        let rows = coldReadable ? visits : estimatedTop()
        return Self.ranked(rows, limit: limit, scanLimit: scanLimit).compactMap(\.entry)
    }

    private func estimatedTop() -> [VisitRow] {
        var byKey: [String: VisitRow] = [:]
        for row in savedTop { byKey[row.key] = row }
        for row in visits {
            var row = row
            if row.delta { row.c += byKey[row.key]?.c ?? 0 }
            byKey[row.key] = row
        }
        return Array(byKey.values)
    }

    /// The most visited of `rows`, one per host, newest first among equals.
    static func ranked(_ rows: [VisitRow], limit: Int, scanLimit: Int = 2_000) -> [VisitRow] {
        let order = rows.indices.sorted { (rows[$0].c, rows[$0].s) > (rows[$1].c, rows[$1].s) }
        var seenHosts = Set<String>()
        var sites: [VisitRow] = []
        for index in order.prefix(scanLimit) where sites.count < limit {
            guard let url = URL(string: rows[index].u) else { continue }
            if seenHosts.insert(url.host ?? url.absoluteString).inserted { sites.append(rows[index]) }
        }
        return sites
    }
}
