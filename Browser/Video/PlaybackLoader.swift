//
//  PlaybackLoader.swift
//  Browser
//
//  Every request the native player makes for a page's video goes through the browser first
//  (Settings > Advanced > Check Video Streams, on by default;
//  docs/bugs/2026-12-04-playlist-file-addresses.md). AVFoundation gets the video under a scheme of
//  the loader's own (`MediaLoaderAddress`), so it asks this delegate for each address instead of
//  loading it: the video itself, every playlist, key and initialization section. The loader
//  fetches them with the player's request rules (the Referer, the cookies for the address, the
//  page's user agent, `MediaRedirects`' rule on every hop, the app's size and time limits), and
//  rewrites each playlist (`PlaylistRewrite`) so that what it names comes back here as well, as an
//  http(s) address, and nothing else.
//
//  Media segments are the exception the platform makes: AVFoundation takes a segment from a
//  loader only as a redirect (CoreMediaErrorDomain -12881, "custom url not redirect"; measured on
//  macOS 27.2 for TS and fMP4 segments and WebVTT subtitle segments). The loader answers with the
//  segment's http(s) address, and AVFoundation fetches it with the asset's options (the Referer,
//  the cookies, the agent) and follows that server's redirects itself, refusing one to `file:`
//  (-1102). A progressive file (an MP4) is streamed by the loader in the byte ranges AVFoundation
//  asks for.
//
//  A stream whose playlist spreads its segments over several hosts holding the same files gets a
//  check before a segment's redirect: the first segment on each of those hosts is asked for its
//  first byte, and a segment on a host that refused (429, 404, 5xx, no answer) is redirected to
//  the same path on another host the playlist named (`SegmentMirrors`;
//  docs/bugs/2026-12-13-segment-mirror-rate-limited.md). A stream on one host is not checked.
//
//  A DASH film (a manifest AVFoundation cannot read) is written as HLS (`DashStream`): the master
//  answers the video's own address, each track's playlist comes back under `MediaLoaderAddress`'s
//  `dash` kind and is written then, through the same rewrite, and its segments are redirects as
//  above. One the browser cannot convert (live, several periods, encrypted) says why
//  (`refusedDash`).
//
//  All of it runs on one serial queue (`queue`): AVFoundation calls the delegate there, the
//  streams' URLSession delivers there, and every answer to a loading request is made there.
//

import AVFoundation
import BrowserCore
import Foundation
import Synchronization

/// What the loader sends with each request: the same as the asset's options.
nonisolated struct PlaybackRequestRules: Sendable {
    /// The Referer, as `AVURLAssetHTTPHeaderFieldsKey` has it.
    var headers: [String: String]
    /// The tab's cookies for the video's own host; each request carries those that apply to it.
    var cookies: [HTTPCookie]
    var userAgent: String?
    /// `-WBMediaAddressLog YES`: log every address the loader handles and each playlist's first
    /// lines, in full (`PlaybackLoader.trace`). Testing only: addresses carry tokens.
    var logsAddresses = false

    func request(for url: URL, range: String?, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpShouldHandleCookies = false
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        for (field, value) in HTTPCookie.requestHeaderFields(with: MediaRequest.cookies(cookies, applyingTo: url)) {
            request.setValue(value, forHTTPHeaderField: field)
        }
        if let userAgent { request.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
        if let range { request.setValue(range, forHTTPHeaderField: "Range") }
        // Ranges count the bytes as stored; a compressed answer's length is not the file's (Fetch
        // sends the same with any Range; docs/research/2026-12-13-native-player-loading.md, gap 4).
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        return request
    }
}

/// A loading request, handed between the delegate's queue and the fetches that answer it.
/// AVFoundation's request classes are not marked Sendable; every call on one is made on
/// `PlaybackLoader.queue`.
nonisolated struct PendingLoad: @unchecked Sendable {
    let request: AVAssetResourceLoadingRequest
    var id: ObjectIdentifier { ObjectIdentifier(request) }
}

nonisolated final class PlaybackLoader: NSObject, AVAssetResourceLoaderDelegate, Sendable {
    static let queue = DispatchQueue(label: "Browser.playbackLoader", qos: .userInitiated)

    /// Playlists, keys, initialization sections and the first bytes of the video: held whole,
    /// within `PlaybackLoading.resourceTimeout` in all.
    private static let wholeSession = URLSession(
        configuration: .browserEphemeral(resourceTimeout: PlaybackLoading.resourceTimeout))
    /// A progressive file's byte ranges, delivered on `queue`; a stream may last as long as the
    /// film, so only silence ends it.
    private static let streamSession = makeStreamSession()

    private nonisolated static func makeStreamSession() -> URLSession {
        let configuration = URLSessionConfiguration.browserEphemeral(resourceTimeout: 6 * 3600)
        configuration.timeoutIntervalForRequest = PlaybackLoading.streamSilenceTimeout
        let delivery = OperationQueue()
        delivery.underlyingQueue = queue
        delivery.maxConcurrentOperationCount = 1
        return URLSession(configuration: configuration, delegate: nil, delegateQueue: delivery)
    }

    /// A loader for the video at `url` that has already found out whether the address holds a
    /// playlist or a file (`classify`). AVFoundation decides how to read the video's own address
    /// before it asks the loader anything, from the address's extension or
    /// `AVURLAssetOverrideMIMETypeKey` alone: a playlist under any other name (`.txt`, `.php`,
    /// none, `.mp4`) is read as a file's bytes and fails (AVFoundationErrorDomain -11828 or
    /// -11829), whatever type the loader answers with. So the loader reads the address first and
    /// `makeAsset` tells AVFoundation what it found
    /// (docs/bugs/2026-12-05-playlist-named-as-a-file.md).
    nonisolated static func prepare(url: URL, rules: PlaybackRequestRules) async -> PlaybackLoader {
        let loader = PlaybackLoader(rules: rules)
        let root = Task { await loader.classify(url) }
        loader.state.withLock { $0.root = root }
        switch await root.value {
        case .playlist, .dash: loader.state.withLock { $0.rootIsPlaylist = true }
        case .file, .refused: break
        }
        return loader
    }

    /// The asset for `url` with `options`: through `loader` (`prepare`, the setting on), else
    /// AVFoundation's own loading of `url`, as before the loader. The one place the app makes an
    /// `AVURLAsset` (scripts/lint/player-assets.py).
    nonisolated static func makeAsset(
        url: URL, options: [String: Any], loader: PlaybackLoader?
    ) -> (AVURLAsset, PlaybackLoader?) {
        guard let loader, let address = MediaLoaderAddress.loaderURL(for: url, kind: .root) else {
            return (AVURLAsset(url: url, options: options), nil)
        }
        // The type is the loader's to tell: a playlist's when its first bytes or its type said so,
        // else none, and AVFoundation goes by the extension.
        var options = options
        options[AVURLAssetOverrideMIMETypeKey] =
            loader.state.withLock(\.rootIsPlaylist) ? PlaylistSniff.hlsMIMEType : nil
        let asset = AVURLAsset(url: address, options: options)
        asset.resourceLoader.setDelegate(loader, queue: queue)
        return (asset, loader)
    }

    private let rules: PlaybackRequestRules
    private let state = Mutex(State())
    /// Whether the loader refused something the stream named (`hasRefused`). Its own object, so
    /// the redirect delegate below can mark it before the loader exists.
    private let refusals: Refusals
    /// The redirect rule for every fetch of this loader, marking a refused hop.
    private let hops: MediaRedirects.LoaderHops

    nonisolated private final class Refusals: Sendable {
        let marked = Mutex(false)
        func mark() { marked.withLock { $0 = true } }
    }

    private struct State {
        /// How to stop the work answering each loading request.
        var cancels: [ObjectIdentifier: @Sendable () -> Void] = [:]
        /// The video's own address: a playlist or a file, found out once, in `prepare`.
        var root: Task<Root, Never>?
        /// `root` found a playlist: AVFoundation is told so (`makeAsset`).
        var rootIsPlaylist = false
        /// The address that answered for the video's own, after the redirects `root` followed.
        var rootAddress: URL?
        /// What `root` found when it was DASH.
        var dash: DashStream?
        var dashRefusal: DashRefusal?
        /// The root playlist `root` fetched, until the first request for it takes it.
        var rootPlaylist: Fetched?
        /// Log lines already written by this loader: a live playlist is read every few seconds.
        var logged: Set<String> = []
        var isClosed = false
        /// The hosts the media playlists spread their segments over, and what each answered.
        var mirrors = SegmentMirrors()
        /// The first-byte check of each mirror host, shared by the segments waiting on it.
        var checks: [String: Task<Int?, Never>] = [:]
        /// Data requests logged so far (`logRequest`): the first few, then only the unusual.
        var requestsLogged = 0
        /// The file's length and ETag as its first answer gave them (`sameFile`).
        var fileTotal: Int64?
        var fileTag: String?
        /// `refusal`'s last status.
        var lastStatus: Int?
        /// A playlist named a FairPlay key (`PlaylistRewrite.Result.usesFairPlay`).
        var isProtected = false
        /// `whenFileChanges`, until it is called.
        var onFileChanged: (@Sendable () -> Void)?
        /// Each address and range AVFoundation asked for this second (`refusesRepeat`).
        var repeats = RequestRepeats()
        /// Range requests open now, and those waiting for one to end (`maxStreams`).
        var streams = 0
        var waiting: [(id: ObjectIdentifier, open: @Sendable () -> Void)] = []
    }

    /// Range requests open at once for one video. AVFoundation asks for several ranges at a time
    /// while it reads ahead and seeks; a server that limits each address's connections refuses the
    /// ones past its limit, so the rest wait for a request to end.
    nonisolated static let maxStreams = 4

    /// What the video's own address holds.
    private enum Root: Sendable {
        /// A playlist, held whole when its extension said so and the loader fetched it in `prepare`.
        case playlist(Fetched?)
        /// A file, with the answer to the first bytes when they came.
        case file(Probe?)
        /// A DASH film, converted, and the address its manifest came from.
        case dash(DashStream, base: URL)
        /// A DASH manifest the browser cannot convert.
        case refused(DashRefusal)
    }

    private struct Probe: Sendable {
        var data: Data
        var response: HTTPURLResponse
    }

    private typealias Fetched = Probe

    private init(rules: PlaybackRequestRules) {
        self.rules = rules
        let refusals = Refusals()
        self.refusals = refusals
        hops = MediaRedirects.LoaderHops { refusals.mark() }
        super.init()
    }

    /// The loader refused something the stream named: an address that is not http(s), a redirect
    /// to one, playlist bytes where a file was, or a playlist read as both kinds. The player then
    /// never plays the video without the loader (`PlaybackRecovery.Context.canPlayDirectly`).
    var hasRefused: Bool { refusals.marked.withLock { $0 } }

    /// The video's own address held a playlist (`prepare`): playing without the loader tells
    /// AVFoundation so, as `makeAsset` does for the loader's asset.
    var rootIsPlaylist: Bool { state.withLock(\.rootIsPlaylist) }

    /// The video is DASH: AVFoundation cannot play its address without this loader.
    var isDASH: Bool { state.withLock { $0.dash != nil || $0.dashRefusal != nil } }

    /// A DASH film's length and largest picture, from its manifest.
    var dashDetails: StreamDetails? { state.withLock(\.dash)?.details }

    /// The DASH film has subtitles, all in forms the player cannot show.
    var lacksSubtitles: Bool { state.withLock(\.dash)?.hasOnlyUnplayableSubtitles ?? false }

    /// Why the browser cannot convert the video's DASH manifest; nil when it can, or it is not DASH.
    var refusedDash: VideoReason? { state.withLock(\.dashRefusal)?.videoReason }

    /// The address that answered for the video's own once `prepare` returned, after the redirects
    /// the loader followed; nil when nothing answered. AVFoundation sends the asset's headers with
    /// the segments it fetches itself, so a root that moved to another host takes the redirect rule
    /// there (`MediaRequest.redirectHeaders`), as the hop did.
    var rootAddress: URL? { state.withLock(\.rootAddress) }

    /// The player closed: every fetch stops.
    func close() {
        let (cancels, loops) = state.withLock { state in
            state.isClosed = true
            defer { state.cancels = [:] }
            return (Array(state.cancels.values), state.repeats.ended(at: nil))
        }
        for cancel in cancels { cancel() }
        for loop in loops { Diagnostics.log(.video, loop.logLine) }
    }

    // MARK: AVAssetResourceLoaderDelegate

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        let pending = PendingLoad(request: loadingRequest)
        guard let url = loadingRequest.request.url, let (original, kind) = MediaLoaderAddress.original(of: url) else {
            // A refused address a playlist named (`MediaLoaderAddress.refused`).
            refusals.mark()
            logOnce("Native player: refused an address a playlist named")
            loadingRequest.finishLoading(with: URLError(.unsupportedURL))
            return true
        }
        guard !state.withLock({ $0.isClosed }) else { return false }
        if refusesRepeat(pending, of: original, kind: kind) { return true }
        trace("\(kind) \(original.absoluteString)")
        switch kind {
        case .segment:
            if state.withLock({ $0.mirrors.hasMirrors(original) }) {
                run(pending) { await self.redirectSegment(pending, to: original) }
            } else {
                redirect(pending, to: original)
            }
        case .playlist:
            run(pending) { await self.loadPlaylist(pending, from: original) }
        case .dash:
            run(pending) { await self.loadDashTrack(pending, MediaLoaderAddress.dashTrackIndex(of: original)) }
        case .resource:
            let (offset, length) = Self.range(of: pending)
            run(pending) { await self.loadWhole(pending, from: original, offset: offset, length: length) }
        case .root:
            run(pending) { await self.loadRoot(pending, from: original) }
        }
        return true
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader, didCancel loadingRequest: AVAssetResourceLoadingRequest
    ) {
        let cancel = state.withLock { $0.cancels.removeValue(forKey: ObjectIdentifier(loadingRequest)) }
        cancel?()
    }

    /// The same address and range asked for more than `RequestRepeats.limit` times this second: refused
    /// with an error instead of another answer, and left out of the address log, so a loop neither
    /// sends AVFoundation to the server dozens of times a second nor floods the diagnostics files
    /// (docs/bugs/2026-12-05-film-source-stalls-after-seek.md). The loop is logged once as it
    /// starts and once with its count when it ends.
    private func refusesRepeat(_ pending: PendingLoad, of url: URL, kind: MediaLoaderAddress.Kind) -> Bool {
        let (offset, length) = Self.range(of: pending)
        let key = url.absoluteString + " " + (PlaybackLoading.rangeHeader(offset: offset, length: length) ?? "whole")
        let now = ProcessInfo.processInfo.systemUptime
        let (verdict, ended) = state.withLock { state in
            (state.repeats.record(key, label: kind.rawValue, at: now), state.repeats.ended(at: now))
        }
        for loop in ended { Diagnostics.log(.video, loop.logLine) }
        guard case .refuse(let startsLoop) = verdict else { return false }
        if startsLoop { Diagnostics.log(.video, RequestRepeats.startLine(label: kind.rawValue)) }
        pending.request.finishLoading(with: URLError(.resourceUnavailable))
        return true
    }

    // MARK: Answers

    /// A segment: its http(s) address as a redirect, which AVFoundation fetches itself.
    private func redirect(_ pending: PendingLoad, to url: URL) {
        let request = pending.request
        request.redirect = URLRequest(url: url)
        if let from = request.request.url {
            request.response = HTTPURLResponse(
                url: from, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: ["Location": url.absoluteString])
        }
        request.finishLoading()
    }

    /// A segment of a stream on several hosts: redirected to the first of its addresses
    /// (`SegmentMirrors.candidates`) whose host answered, checking a host the first time one of
    /// its segments comes. When none answers, its own address, so AVFoundation meets the server's
    /// answer and the alert can say what it was.
    private func redirectSegment(_ pending: PendingLoad, to url: URL) async {
        var target = url
        for candidate in state.withLock({ $0.mirrors.candidates(for: url) }) {
            guard let origin = SegmentMirrors.origin(of: candidate) else { continue }
            if await isWorking(candidate, origin: origin) {
                target = candidate
                break
            }
            if Task.isCancelled { return }
        }
        if target != url { logOnce("Native player: a segment came from another of the stream's hosts") }
        Self.queue.async { [self, target] in
            guard state.withLock({ $0.cancels.removeValue(forKey: pending.id) }) != nil else { return }
            redirect(pending, to: target)
        }
    }

    /// Whether the host at `origin` serves segments: known, or found out by asking for the first
    /// byte of `url`, once per host however many segments wait on it.
    private func isWorking(_ url: URL, origin: String) async -> Bool {
        let task = state.withLock { state -> Task<Int?, Never>? in
            switch state.mirrors.health(of: origin) {
            case .working, .failed: return nil
            case .unknown: break
            }
            if let task = state.checks[origin] { return task }
            let task = Task { await self.firstByteStatus(of: url) }
            state.checks[origin] = task
            return task
        }
        if let task {
            let status = await task.value
            let recorded = state.withLock { state -> Bool in
                guard state.mirrors.health(of: origin) == .unknown else { return false }
                state.mirrors.record(origin, status: status)
                return true
            }
            if recorded, SegmentMirrors.isFailure(status: status) {
                logOnce(
                    "Native player: one of the stream's segment hosts answered \(status.map(String.init) ?? "nothing"); "
                        + "its segments come from the others")
            }
        }
        return state.withLock { $0.mirrors.health(of: origin) } == .working
    }

    /// The status a segment's first byte is answered with, nil for no answer: the check before a
    /// host of a stream on several hosts gets AVFoundation's requests.
    private func firstByteStatus(of url: URL) async -> Int? {
        await firstByteAnswer(of: url).status
    }

    /// A segment's first byte: the status (nil for no answer) and the `Retry-After` header.
    private func firstByteAnswer(of url: URL) async -> (status: Int?, retryAfter: String?) {
        trace("segment host check \(url.absoluteString)")
        let request = rules.request(for: url, range: "bytes=0-0", timeout: Self.hostCheckTimeout)
        let response = try? await CappedFetch.data(
            for: request, session: Self.wholeSession, maxBytes: 1, overflow: .keepPrefix, redirects: hops
        ).1
        let http = response as? HTTPURLResponse
        return (http?.statusCode, http?.value(forHTTPHeaderField: "Retry-After"))
    }

    /// The player failed on a segment at `url` (its address, or the loader's for it) and the server
    /// said "later" (429 or 503): asks the segment again and waits what its `Retry-After` says
    /// (`SegmentRetry`), twice at most. True when the segment answered in the end, or the last wait
    /// is over, so playing on from where the player stopped may work; false when the host refused
    /// for longer than the player waits, or answered something else.
    func waitOutRefusal(of url: URL) async -> Bool {
        let original = requested(url)
        for _ in 0..<2 {
            let answer = await firstByteAnswer(of: original)
            if let status = answer.status, (200..<300).contains(status) { return true }
            guard let wait = SegmentRetry.delay(status: answer.status, retryAfter: answer.retryAfter, now: Date())
            else {
                Diagnostics.log(
                    .video,
                    "Native player: the segment's host still answered \(answer.status.map(String.init) ?? "nothing")"
                        + (answer.retryAfter.map { ", Retry-After \(SegmentRetry.forLog(retryAfter: $0))" } ?? ""))
                return false
            }
            Diagnostics.log(
                .video,
                "Native player: the segment's host said later; waiting \(Int(saturating: wait.rounded(.up))) s")
            try? await Task.sleep(for: .seconds(wait))
            if Task.isCancelled { return false }
        }
        return true
    }

    /// Whether the host of `url` (its address, or the loader's for it) answers at all, any status:
    /// the network is back for this video (`PlaybackRecovery.Step.waitForNetwork`).
    func hostAnswers(_ url: URL) async -> Bool {
        await firstByteAnswer(of: requested(url)).status != nil
    }

    /// The address a server was asked for `url` (its address, or the loader's for it): a DASH
    /// track's own names nothing on the server, its manifest does.
    private func requested(_ url: URL) -> URL {
        guard let (original, kind) = MediaLoaderAddress.original(of: url) else { return url }
        return kind == .dash ? rootAddress ?? original : original
    }

    /// A new loader for `url` with this one's request rules, which reads the video's own address
    /// again (`prepare`): every playlist is fetched afresh, with new signed addresses in it
    /// (`PlaybackRecovery.Step.reloadFromRoot`).
    func renewed(for url: URL) async -> PlaybackLoader {
        await Self.prepare(url: url, rules: rules)
    }

    /// How long a segment host's check may take: the segment waits for it.
    private static let hostCheckTimeout: TimeInterval = 6

    /// The player failed on a segment at `url` (its address, or the loader's for it) with
    /// `status`. True when that host had not failed before and another of the stream's hosts may
    /// still work: playing again from where it stopped goes on there.
    func segmentFailed(_ url: URL, status: Int?) -> Bool {
        let original = MediaLoaderAddress.original(of: url)?.url ?? url
        return state.withLock { $0.mirrors.recordFailure(of: original, status: status) }
    }

    /// Runs `work` for `pending`, cancelled when AVFoundation cancels the request.
    private func run(_ pending: PendingLoad, _ work: @escaping @Sendable () async -> Void) {
        // On the list before the work starts, so an answer that comes at once finds it there.
        state.withLock { $0.cancels[pending.id] = {} }
        let task = Task { await work() }
        state.withLock { state in
            if state.cancels[pending.id] != nil { state.cancels[pending.id] = { task.cancel() } }
        }
    }

    /// Answers `pending` with `data`, a whole body whose first byte is at `start` of the resource
    /// (`total` bytes long), on the loader's queue.
    private func respond(
        _ pending: PendingLoad, data: Data, start: Int64 = 0, total: Int64, type: String, byteRanges: Bool = true
    ) {
        Self.queue.async { [self] in
            guard state.withLock({ $0.cancels.removeValue(forKey: pending.id) }) != nil else { return }
            let request = pending.request
            if let information = request.contentInformationRequest {
                information.contentType = type
                information.contentLength = total
                information.isByteRangeAccessSupported = byteRanges
            }
            if let dataRequest = request.dataRequest {
                let from = max(0, Int(dataRequest.requestedOffset - start))
                let to =
                    dataRequest.requestsAllDataToEndOfResource
                    ? data.count : min(data.count, from + dataRequest.requestedLength)
                if from < to { dataRequest.respond(with: data.subdata(in: from..<to)) }
            }
            request.finishLoading()
        }
    }

    private func fail(_ pending: PendingLoad, _ error: any Error) {
        trace("failed \(pending.request.request.url?.absoluteString ?? ""): \(error)")
        Self.queue.async { [self] in
            guard state.withLock({ $0.cancels.removeValue(forKey: pending.id) }) != nil else { return }
            pending.request.finishLoading(with: error)
        }
    }

    /// A line for `-WBMediaAddressLog`, with the address in full; nothing without the flag.
    private func trace(_ line: @autoclosure () -> String) {
        if rules.logsAddresses { Diagnostics.log(.video, "Media address log: " + line()) }
    }

    private func logOnce(_ line: String) {
        let isNew = state.withLock { $0.logged.insert(line).inserted }
        if isNew { Diagnostics.log(.video, line) }
    }

    /// A line about one data request the loader answered: what was asked, what the server
    /// answered, never the address. The first `loggedRequests` of a loader, then only `unusual`
    /// ones (an error, a range other than the one asked, fewer bytes than asked), since a film
    /// makes hundreds and the log keeps 128 KB.
    private func logRequest(_ line: String, unusual: Bool) {
        let logs = state.withLock { state -> Bool in
            state.requestsLogged += 1
            return unusual || state.requestsLogged <= Self.loggedRequests
        }
        if logs { Diagnostics.log(.video, "Native player loader: " + line) }
    }

    private static let loggedRequests = 12

    // MARK: Fetches

    /// The byte range AVFoundation asks for, as a Range header (nil for the whole file).
    private static func range(of pending: PendingLoad) -> (offset: Int64, length: Int64?) {
        guard let data = pending.request.dataRequest else { return (0, nil) }
        return (data.requestedOffset, data.requestsAllDataToEndOfResource ? nil : Int64(data.requestedLength))
    }

    /// `url` whole, at most `maxBytes`, with the request rules on every hop. A failure that may
    /// pass (a busy server, a dropped connection) is asked again after a wait, twice at most
    /// (`LoadRetry`), before the request fails with the last answer's status.
    private func fetchWhole(
        _ url: URL, range: String? = nil, maxBytes: Int, keepPrefix: Bool = false
    ) async throws -> (Data, HTTPURLResponse) {
        var attempt = 0
        while true {
            let status: Int?
            let error: URLError.Code?
            var retryAfter: String?
            do {
                let (data, http) = try await fetchOnce(url, range: range, maxBytes: maxBytes, keepPrefix: keepPrefix)
                guard !(200..<300).contains(http.statusCode) else { return (data, http) }
                status = http.statusCode
                error = nil
                retryAfter = http.value(forHTTPHeaderField: "Retry-After")
            } catch let failure as URLError {
                status = nil
                error = failure.code
            }
            let wait = LoadRetry.delay(
                attempt: attempt, status: status, error: error, retryAfter: retryAfter, now: Date())
            let answered = status.map(String.init) ?? error.map { "error \($0.rawValue)" } ?? "nothing"
            guard let wait, !Task.isCancelled else {
                logRequest("\(range ?? "whole") asked, answered \(answered)", unusual: true)
                if status == nil, let error { throw URLError(error) }
                throw refusal(status: status)
            }
            logRequest(
                "\(range ?? "whole") asked, answered \(answered); asking again in \(Int(saturating: wait)) s",
                unusual: true)
            attempt += 1
            try await Task.sleep(for: .seconds(wait))
        }
    }

    /// One request for `url`, its answer whatever the status.
    private func fetchOnce(
        _ url: URL, range: String?, maxBytes: Int, keepPrefix: Bool
    ) async throws -> (Data, HTTPURLResponse) {
        let request = rules.request(for: url, range: range, timeout: PlaybackLoading.resourceTimeout)
        let (data, response) = try await CappedFetch.data(
            for: request, session: Self.wholeSession, maxBytes: maxBytes, overflow: keepPrefix ? .keepPrefix : .fail,
            redirects: hops)
        guard let http = response as? HTTPURLResponse else { throw refusal(status: nil) }
        guard (200..<300).contains(http.statusCode) else { return (data, http) }
        logRequest(
            "\(range ?? "whole") asked, answered \(http.statusCode) "
                + "\(PlaybackLoading.contentRangeForLog(http.value(forHTTPHeaderField: "Content-Range"))), "
                + "\(data.count) bytes",
            unusual: false)
        return (data, http)
    }

    /// The error for a server's refusal, close to what AVFoundation says for it, so Can't Play This
    /// Video reads as before: not found, gone, not allowed, or a bad answer. The status is kept for
    /// the alert (`lastStatus`): AVFoundation hands the player its own copy of the error.
    private func refusal(status: Int?) -> URLError {
        if let status { state.withLock { $0.lastStatus = status } }
        return PlaybackFailure.loaderError(status: status)
    }

    /// Calls `handler` once if the video's file answers with another length than its first answer
    /// (`sameFile`). AVFoundation asks for a failed range again and again and never fails the item
    /// on it, so the player ends playback itself.
    func whenFileChanges(_ handler: @escaping @Sendable () -> Void) {
        state.withLock { $0.onFileChanged = handler }
    }

    /// The status of the last request a server refused, for Can't Play This Video.
    var lastStatus: Int? { state.withLock(\.lastStatus) }

    /// A playlist named a FairPlay key: the stream plays only in the page.
    var isProtected: Bool { state.withLock(\.isProtected) }

    /// A playlist: fetched whole, rewritten, handed over.
    private func loadPlaylist(_ pending: PendingLoad, from url: URL, fetched: Fetched? = nil) async {
        do {
            let (data, response) =
                if let fetched {
                    (fetched.data, fetched.response)
                } else {
                    try await fetchWhole(url, maxBytes: PlaybackLoading.maxPlaylistBytes)
                }
            trace(
                "playlist: \(response.statusCode) \(response.mimeType ?? "no type") \(response.url?.absoluteString ?? ""), "
                    + "\(data.count) bytes: " + String(decoding: data.prefix(600), as: UTF8.self).debugDescription)
            let result = try PlaylistRewrite.rewrite(data, base: response.url ?? url)
            hand(result, to: pending)
        } catch let failure as PlaylistRewrite.Failure {
            fail(pending, failure)
        } catch {
            fail(pending, error)
        }
    }

    /// A track of a DASH film: its playlist written from the manifest (reading its file's index when
    /// it has one), then rewritten as any playlist is, so the manifest's addresses meet the same
    /// checks.
    private func loadDashTrack(_ pending: PendingLoad, _ index: Int?) async {
        do {
            guard let index, case .dash(let stream, let base) = await state.withLock(\.root)?.value else {
                throw URLError(.unsupportedURL)
            }
            let text = try await stream.playlist(track: index) { address, offset, count in
                try await self.readIndex(address, base: base, offset: offset, count: count)
            }
            hand(try PlaylistRewrite.rewrite(Data(text.utf8), base: base), to: pending)
        } catch let refusal as DashRefusal {
            logOnce("Native player: a DASH track could not be converted (\(refusal.rawValue))")
            fail(pending, URLError(.cannotParseResponse))
        } catch let failure as PlaylistRewrite.Failure {
            fail(pending, failure)
        } catch {
            fail(pending, error)
        }
    }

    /// Bytes of a DASH representation's file, for its index: the address checked as a playlist's
    /// is, the range one the server must keep.
    private func readIndex(_ address: String, base: URL, offset: Int64, count: Int) async throws -> Data {
        guard case .load(let url, _) = PlaylistRewrite.address(address, base: base) else {
            refusals.mark()
            logOnce("Native player: refused an address a DASH manifest named")
            throw URLError(.unsupportedURL)
        }
        let (data, response) = try await fetchWhole(
            url, range: PlaybackLoading.rangeHeader(offset: offset, length: Int64(count)), maxBytes: count,
            keepPrefix: true)
        let start = PlaybackLoading.contentRange(response.value(forHTTPHeaderField: "Content-Range"))?.start
        guard (response.statusCode == 206 ? start ?? offset : 0) == offset else { throw URLError(.badServerResponse) }
        return data
    }

    /// Hands AVFoundation a playlist that went through the rewrite, and logs what the rewrite did.
    private func hand(_ result: PlaylistRewrite.Result, to pending: PendingLoad) {
        trace("rewritten: " + String(result.text.prefix(600)).debugDescription)
        if result.usesFairPlay {
            // Only an app's own content key session, or WebKit's with the page's key server,
            // opens it: the player hands the video back to the page (`isProtected`).
            state.withLock { $0.isProtected = true }
            logOnce("Native player: the stream uses FairPlay, which only the page's own player can open")
            fail(pending, URLError(.noPermissionsToReadFile))
            return
        }
        if !result.isMaster {
            let (before, after) = state.withLock { state in
                let before = state.mirrors
                state.mirrors.learn(segmentOrigins: result.segmentOrigins)
                return (before, state.mirrors)
            }
            if before != after {
                logOnce("Native player: a playlist spreads its segments over \(result.segmentOrigins.count) hosts")
            }
        }
        if !result.refused.isEmpty {
            refusals.mark()
            logOnce(
                "Native player: a playlist named \(result.refused.count) addresses the browser does not load ("
                    + Set(result.refused).sorted().joined(separator: ", ") + ")")
        }
        if result.upgraded > 0 {
            logOnce("Native player: a playlist named plain http addresses; loading them over https")
        }
        if !result.dropped.isEmpty {
            logOnce(
                "Native player: left out of a playlist: " + Set(result.dropped).sorted().joined(separator: ", "))
        }
        let text = Data(result.text.utf8)
        respond(pending, data: text, total: Int64(text.count), type: PlaybackLoading.playlistTypeIdentifier)
    }

    /// A playlist the rewrite will not read.
    private func fail(_ pending: PendingLoad, _ failure: PlaylistRewrite.Failure) {
        // Bytes that do not open a playlist are an error page, which AVFoundation would not
        // read as one either; a playlist the rewrite will not read could hide anything.
        if failure != .notAPlaylist { refusals.mark() }
        logOnce("Native player: a playlist could not be read (\(failure))")
        fail(pending, URLError(.cannotParseResponse))
    }

    /// A key, an initialization section or session data: the range asked for, held whole.
    private func loadWhole(_ pending: PendingLoad, from url: URL, offset: Int64, length: Int64?) async {
        do {
            let (data, response) = try await fetchWhole(
                url, range: PlaybackLoading.rangeHeader(offset: offset, length: length),
                maxBytes: PlaybackLoading.maxResourceBytes)
            guard
                let type = PlaybackLoading.mediaTypeIdentifier(
                    mimeType: response.mimeType, pathExtension: url.pathExtension, fallback: .data)
            else { throw URLError(.cannotDecodeContentData) }
            let range = PlaybackLoading.contentRange(response.value(forHTTPHeaderField: "Content-Range"))
            let start = response.statusCode == 206 ? range?.start ?? offset : 0
            respond(pending, data: data, start: start, total: range?.total ?? Int64(data.count), type: type)
        } catch {
            fail(pending, error)
        }
    }

    /// The video's own address: a playlist is loaded as one, anything else streamed as a file.
    private func loadRoot(_ pending: PendingLoad, from url: URL) async {
        let task = state.withLock { state in
            if let root = state.root { return root }
            let root = Task { await self.classify(url) }
            state.root = root
            return root
        }
        switch await task.value {
        case .playlist:
            // The fetch `prepare` made serves the first request; a live playlist's next reads fetch.
            let fetched = state.withLock { state in
                defer { state.rootPlaylist = nil }
                return state.rootPlaylist
            }
            await loadPlaylist(pending, from: url, fetched: fetched)
        case .file(let probe):
            Self.queue.async { [self] in stream(pending, from: url, probe: probe) }
        case .dash(let stream, _):
            trace("DASH as HLS: " + String(stream.master.prefix(600)).debugDescription)
            let text = Data(stream.master.utf8)
            respond(pending, data: text, total: Int64(text.count), type: PlaybackLoading.playlistTypeIdentifier)
        case .refused:
            // The browser says why before it opens the player (`refusedDash`).
            fail(pending, URLError(.cannotDecodeContentData))
        }
    }

    /// Whether the video's address holds a playlist: by its extension, else by its first bytes
    /// and their type, as `PlaylistSniff` reads them. A server that names an `.mp4` but answers a
    /// playlist is read as a playlist, rewritten, and AVFoundation is told it is one (`prepare`).
    private func classify(_ url: URL) async -> Root {
        if ["m3u8", "m3u"].contains(url.pathExtension.lowercased()) {
            // Fetched now, once: AVFoundation's first request takes it, so the address is not used
            // twice before playback (a counted token runs out), and the address that answered is
            // known before the player is made.
            guard let (data, response) = try? await fetchWhole(url, maxBytes: PlaybackLoading.maxPlaylistBytes)
            else { return .playlist(nil) }
            let fetched = Fetched(data: data, response: response)
            state.withLock { state in
                state.rootAddress = response.url ?? url
                state.rootPlaylist = fetched
            }
            return .playlist(fetched)
        }
        if PlaylistSniff.isDASH(url) { return await classifyDash(url) ?? .file(nil) }
        let prefix = PlaylistSniff.prefixLength
        guard
            let (data, response) = try? await fetchWhole(
                url, range: "bytes=0-\(prefix - 1)", maxBytes: prefix, keepPrefix: true)
        else {
            trace("root: first bytes did not come")
            return .file(nil)
        }
        state.withLock { $0.rootAddress = response.url ?? url }
        trace(
            "root: \(response.statusCode) \(response.mimeType ?? "no type") \(response.url?.absoluteString ?? ""), "
                + "first bytes " + String(decoding: data.prefix(120), as: UTF8.self).debugDescription)
        if PlaylistSniff.isHLSMIMEType(response.mimeType) || PlaylistSniff.isHLSPlaylist(data) {
            Diagnostics.log(.video, "Native player: the video's address holds an HLS playlist")
            return .playlist(nil)
        }
        if PlaylistSniff.isDASH(response.url ?? url, mimeType: response.mimeType) || PlaylistSniff.isDASHManifest(data),
            let dash = await classifyDash(url)
        {
            return dash
        }
        return .file(Probe(data: data, response: response))
    }

    /// The DASH film whose manifest is at `url`, converted, or why it cannot be; nil when the
    /// address did not answer, which then fails as a file's does, with the server's status.
    private func classifyDash(_ url: URL) async -> Root? {
        guard let (data, response) = try? await fetchWhole(url, maxBytes: PlaybackLoading.maxPlaylistBytes) else {
            return nil
        }
        let base = response.url ?? url
        state.withLock { $0.rootAddress = base }
        // A playlist under a manifest's name is still a playlist.
        if PlaylistSniff.isHLSPlaylist(data) { return .playlist(nil) }
        do {
            let stream = try DashStream(manifest: data, base: base) { AVURLAsset.isPlayableExtendedMIMEType($0) }
            state.withLock { $0.dash = stream }
            Diagnostics.log(.video, "Native player: the video is DASH, played as HLS: \(stream.summary)")
            return .dash(stream, base: base)
        } catch {
            state.withLock { $0.dashRefusal = error }
            Diagnostics.log(.video, "Native player: the video is DASH the browser cannot convert (\(error.rawValue))")
            return .refused(error)
        }
    }

    /// A progressive file: the range AVFoundation asks for, streamed as it arrives. The first
    /// request, for the type and length and a byte or two, is answered from the first bytes the
    /// loader already has.
    private func stream(_ pending: PendingLoad, from url: URL, probe: Probe?) {
        guard state.withLock({ $0.cancels[pending.id] != nil }) else { return }
        let (offset, length) = Self.range(of: pending)
        if let probe, let answer = Self.answer(pending, offset: offset, length: length, from: probe, url: url) {
            _ = sameFile(total: answer.total, tag: probe.response.value(forHTTPHeaderField: "ETag"))
            respond(
                pending, data: answer.data, start: 0, total: answer.total, type: answer.type, byteRanges: answer.ranges)
            return
        }
        startStream(pending, from: url, offset: offset, length: length, isFollowUp: false)
    }

    /// One request for `length` bytes of `url` from `offset` (to the end when nil), handed to
    /// `pending` as they arrive. A server may answer part of a range (RFC 9110), or drop the
    /// connection midway; AVFoundation takes a request finished early as the end of the file, so
    /// the rest is asked for again from the next byte (`isFollowUp`), for as long as each answer
    /// brings some bytes (docs/research/2026-12-13-native-player-loading.md, gap 3).
    private func startStream(
        _ pending: PendingLoad, from url: URL, offset: Int64, length: Int64?, isFollowUp: Bool, isRetry: Bool = false
    ) {
        let open: @Sendable () -> Void = { [self] in
            openStream(pending, from: url, offset: offset, length: length, isFollowUp: isFollowUp, isRetry: isRetry)
        }
        let now = state.withLock { state -> Bool in
            guard state.cancels[pending.id] != nil else { return false }
            if state.streams < Self.maxStreams {
                state.streams += 1
                return true
            }
            state.waiting.append((pending.id, open))
            state.cancels[pending.id] = { [self] in
                self.state.withLock { $0.waiting.removeAll { $0.id == pending.id } }
            }
            return false
        }
        if now { open() }
    }

    /// A range request ended: its place goes to the first one waiting.
    private func streamEnded() {
        let next = state.withLock { state -> (@Sendable () -> Void)? in
            guard !state.waiting.isEmpty else {
                state.streams -= 1
                return nil
            }
            return state.waiting.removeFirst().open
        }
        next?()
    }

    /// Whether an answer's length is the file's first answer's: a file replaced between two ranges
    /// would hand AVFoundation the bytes of two files as one. Another ETag alone is only logged: a
    /// CDN's servers may each give the same bytes their own ETag (one built from the file's inode,
    /// as Apache's default is), and failing on it would stop films that play.
    private func sameFile(total: Int64?, tag: String?) -> Bool {
        let (same, tagChanged, changed) = state.withLock { state -> (Bool, Bool, (@Sendable () -> Void)?) in
            if let total, let known = state.fileTotal, known != total {
                defer { state.onFileChanged = nil }
                return (false, false, state.onFileChanged)
            }
            let tagChanged = tag != nil && state.fileTag != nil && tag != state.fileTag
            state.fileTotal = state.fileTotal ?? total
            state.fileTag = state.fileTag ?? tag
            return (true, tagChanged, nil)
        }
        changed?()
        if tagChanged { logOnce("Native player: the video's file answered another ETag with the same length") }
        return same
    }

    /// `startStream`, once the request has a place among `maxStreams`.
    private func openStream(
        _ pending: PendingLoad, from url: URL, offset: Int64, length: Int64?, isFollowUp: Bool, isRetry: Bool
    ) {
        let request = rules.request(
            for: url, range: PlaybackLoading.rangeHeader(offset: offset, length: length),
            timeout: PlaybackLoading.streamSilenceTimeout)
        let task = Self.streamSession.dataTask(with: request)
        let refusals = refusals
        // A connection dropped before the first byte: the same request once more, as a browser
        // does for an idempotent request on a reused connection the server closed.
        var again: (@Sendable () -> Bool)?
        if !isRetry {
            again = { [self] in
                guard state.withLock({ $0.cancels[pending.id] != nil }) else { return false }
                startStream(pending, from: url, offset: offset, length: length, isFollowUp: isFollowUp, isRetry: true)
                return true
            }
        }
        let delivery = FileStream(
            pending: pending, offset: offset, length: length, url: url, hops: hops, isFollowUp: isFollowUp,
            refused: { refusals.mark() }, log: { [self] line, unusual in logRequest(line, unusual: unusual) },
            short: { [self] delivered in
                // Still AVFoundation's request: the rest from the next byte, in a new request.
                guard state.withLock({ $0.cancels[pending.id] != nil }) else { return false }
                startStream(
                    pending, from: url, offset: offset + delivered, length: length.map { $0 - delivered },
                    isFollowUp: true)
                return true
            },
            again: again,
            sameFile: { [self] total, tag in sameFile(total: total, tag: tag) },
            refusal: { [self] status in refusal(status: status) },
            ended: { [self] in streamEnded() },
            finish: { [self] in state.withLock { $0.cancels.removeValue(forKey: pending.id) } != nil })
        task.delegate = delivery
        // Cancelled while it waited for its place: the place goes on.
        let live = state.withLock { state -> Bool in
            guard state.cancels[pending.id] != nil else { return false }
            state.cancels[pending.id] = {
                delivery.stop()
                task.cancel()
            }
            return true
        }
        guard live else { return streamEnded() }
        task.resume()
    }

    /// The first request answered from the first bytes, when they hold all it asks for and say
    /// how long the file is.
    private static func answer(
        _ pending: PendingLoad, offset: Int64, length: Int64?, from probe: Probe, url: URL
    ) -> (data: Data, total: Int64, type: String, ranges: Bool)? {
        guard let length, offset + length <= Int64(probe.data.count),
            let type = PlaybackLoading.mediaTypeIdentifier(
                mimeType: probe.response.mimeType, pathExtension: url.pathExtension)
        else { return nil }
        let range = PlaybackLoading.contentRange(probe.response.value(forHTTPHeaderField: "Content-Range"))
        if probe.response.statusCode == 206, range?.start == 0, let total = range?.total {
            return (probe.data, total, type, true)
        }
        // A server that ignores Range sent the file from its start. Byte ranges stay on for the
        // asset: AVFoundation's later ranges are each answered, a 200 among them by skipping to the
        // offset, and Apple says false may make loading fail for media.
        guard probe.response.statusCode == 200, let total = FileStream.wholeLength(of: probe.response) else {
            return nil
        }
        return (probe.data, total, type, true)
    }
}

/// One byte range of a progressive file, handed to AVFoundation as it arrives (on
/// `PlaybackLoader.queue`). A file whose first bytes open a playlist is refused: the loader reads
/// playlists only as playlists, rewritten.
nonisolated private final class FileStream: NSObject, URLSessionDataDelegate, Sendable {
    private let pending: PendingLoad
    private let offset: Int64
    private let length: Int64?
    private let url: URL
    /// Takes the request off the loader's list; false when it was cancelled already.
    private let finish: @Sendable () -> Bool
    private let hops: MediaRedirects.LoaderHops
    /// Tells the loader a playlist came where a file was.
    private let onRefused: @Sendable () -> Void
    /// `PlaybackLoader.logRequest`.
    private let log: @Sendable (String, Bool) -> Void
    /// The answer ended with bytes still missing: asks for the rest from `offset` plus the bytes
    /// delivered, true when it did (the request was not cancelled meanwhile).
    private let short: @Sendable (Int64) -> Bool
    /// The rest of a range an earlier answer left short: AVFoundation has its type and length.
    private let isFollowUp: Bool
    /// Asks for the same range again after a connection dropped before its first byte, true when
    /// it did; nil on the retry itself, so a host that keeps dropping fails on the second drop.
    private let again: (@Sendable () -> Bool)?
    /// `PlaybackLoader.sameFile`.
    private let sameFile: @Sendable (Int64?, String?) -> Bool
    /// `PlaybackLoader.refusal`.
    private let refusal: @Sendable (Int?) -> URLError
    /// Gives the request's place to the next (`PlaybackLoader.maxStreams`); once, when the task ends.
    private let ended: @Sendable () -> Void

    private struct State {
        var delivered: Int64 = 0
        /// Bytes still to drop: a server that ignored Range sends the file from its start.
        var skip: Int64 = 0
        /// The file's first bytes, kept until there are enough to tell a playlist.
        var head = Data()
        var checksHead: Bool
        var isDone = false
        /// The file's length, from the answer's Content-Range or its length.
        var total: Int64?
    }

    private let state: Mutex<State>
    private static let headLength = 64

    /// A 200 answer's length as the whole file's: nil when unknown, or when the body was encoded
    /// (URLSession decodes it, so the length on the wire is not the file's).
    static func wholeLength(of response: HTTPURLResponse) -> Int64? {
        let encoding = response.value(forHTTPHeaderField: "Content-Encoding")?.lowercased() ?? "identity"
        guard encoding == "identity", response.expectedContentLength > 0 else { return nil }
        return response.expectedContentLength
    }

    init(
        pending: PendingLoad, offset: Int64, length: Int64?, url: URL, hops: MediaRedirects.LoaderHops,
        isFollowUp: Bool, refused: @escaping @Sendable () -> Void, log: @escaping @Sendable (String, Bool) -> Void,
        short: @escaping @Sendable (Int64) -> Bool, again: (@Sendable () -> Bool)?,
        sameFile: @escaping @Sendable (Int64?, String?) -> Bool,
        refusal: @escaping @Sendable (Int?) -> URLError, ended: @escaping @Sendable () -> Void,
        finish: @escaping @Sendable () -> Bool
    ) {
        self.pending = pending
        self.offset = offset
        self.length = length
        self.url = url
        self.hops = hops
        onRefused = refused
        self.log = log
        self.short = short
        self.isFollowUp = isFollowUp
        self.again = again
        self.sameFile = sameFile
        self.refusal = refusal
        self.ended = ended
        self.finish = finish
        state = Mutex(State(checksHead: offset == 0 && !isFollowUp))
    }

    /// AVFoundation cancelled the request: no byte goes to it after this returns.
    func stop() {
        state.withLock { $0.isDone = true }
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        let http = response as? HTTPURLResponse
        let range = PlaybackLoading.contentRange(http?.value(forHTTPHeaderField: "Content-Range"))
        log(
            "file \(asked) asked, answered \(http.map { String($0.statusCode) } ?? "nothing") "
                + PlaybackLoading.contentRangeForLog(http?.value(forHTTPHeaderField: "Content-Range")),
            !(http?.statusCode == 206 && range?.start == offset) && !(http?.statusCode == 200 && offset == 0))
        guard let http, http.statusCode == 200 || http.statusCode == 206 else {
            completionHandler(.cancel)
            end(refusal((response as? HTTPURLResponse)?.statusCode))
            return
        }
        guard let type = PlaybackLoading.mediaTypeIdentifier(mimeType: http.mimeType, pathExtension: url.pathExtension)
        else {
            // A playlist's type on a file the loader streams: refused, as its first bytes would be.
            onRefused()
            completionHandler(.cancel)
            end(URLError(.cannotDecodeContentData))
            return
        }
        if http.statusCode == 206, range?.start != offset {
            completionHandler(.cancel)
            end(URLError(.badServerResponse))
            return
        }
        // A part's own length is never the file's: a 206 without a total ("/*") leaves it unknown.
        let total = range?.total ?? (http.statusCode == 200 ? Self.wholeLength(of: http) : nil)
        if total == nil, !isFollowUp {
            log("file \(asked) answered without the file's length", true)
        }
        guard sameFile(total, http.value(forHTTPHeaderField: "ETag")) else {
            log("file \(asked) answered another length than before: the file changed", true)
            completionHandler(.cancel)
            end(URLError(.badServerResponse))
            return
        }
        state.withLock { state in
            state.skip = http.statusCode == 200 ? offset : 0
            state.total = total
        }
        if !isFollowUp, let information = pending.request.contentInformationRequest {
            information.contentType = type
            if let total { information.contentLength = total }
            // On whatever this answer was: the loader answers every range, a 200 by skipping to the
            // offset; one 200 must not turn ranges off for the whole film.
            information.isByteRangeAccessSupported = true
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        // Handed over inside the lock, so a `stop` (AVFoundation's cancel) never lands between the
        // check and the hand-over.
        let (refused, complete) = state.withLock { state -> (Bool, Bool) in
            let (chunk, refused, complete) = take(data, &state)
            if !chunk.isEmpty { pending.request.dataRequest?.respond(with: chunk) }
            return (refused, complete)
        }
        if refused {
            Diagnostics.log(.video, "Native player: a video's bytes opened a playlist; refused")
            onRefused()
            dataTask.cancel()
            end(URLError(.cannotDecodeContentData))
            return
        }
        if complete {
            dataTask.cancel()
            end(nil)
        }
    }

    /// The part of `data` that goes to AVFoundation, whether it opened a playlist, and whether the
    /// range is complete with it.
    private func take(_ data: Data, _ state: inout State) -> (Data, Bool, Bool) {
        guard !state.isDone else { return (Data(), false, false) }
        var chunk = data
        if state.skip > 0 {
            let dropped = min(Int64(chunk.count), state.skip)
            chunk = chunk.dropFirst(Int(dropped))
            state.skip -= dropped
        }
        if state.checksHead {
            state.head.append(chunk)
            guard state.head.count >= Self.headLength else { return (Data(), false, false) }
            state.checksHead = false
            if PlaylistSniff.isHLSPlaylist(state.head) { return (Data(), true, false) }
            chunk = state.head
            state.head = Data()
        }
        if let length {
            chunk = chunk.prefix(Int(max(0, length - state.delivered)))
        }
        state.delivered += Int64(chunk.count)
        return (chunk, false, length.map { state.delivered >= $0 } ?? false)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        ended()
        // An answer that ended early, by its own length or a dropped connection, has its bytes kept.
        let resumable = error == nil || [.networkConnectionLost, .timedOut].contains((error as? URLError)?.code)
        // A file shorter than the head check is still a file, unless it opens a playlist; so are the
        // first bytes of an answer that ended early (the one byte a dropped two-byte answer brought).
        let isPlaylist = state.withLock { state -> Bool in
            guard resumable, state.checksHead, !state.isDone else { return false }
            state.checksHead = false
            if PlaylistSniff.isHLSPlaylist(state.head) { return true }
            if !state.head.isEmpty {
                pending.request.dataRequest?.respond(with: state.head)
                state.delivered += Int64(state.head.count)
            }
            return false
        }
        if isPlaylist {
            onRefused()
            end(URLError(.cannotDecodeContentData))
            return
        }
        // Bytes still missing after an answer that brought some: the rest, from the next byte.
        let delivered = state.withLock { state -> Int64? in
            let wanted = length ?? state.total.map { $0 - offset }
            guard resumable, !state.isDone, state.delivered > 0, let wanted, state.delivered < wanted else {
                return nil
            }
            state.isDone = true
            return state.delivered
        }
        if let delivered {
            // Not unusual by itself: a server that caps its answers does this hundreds of times a film.
            log("file \(asked) answered \(delivered) bytes; asking for the rest", false)
            if short(delivered) { return }
        }
        let droppedEmpty = state.withLock { state -> Bool in
            guard let again, (error as? URLError)?.code == .networkConnectionLost, !state.isDone, state.delivered == 0
            else { return false }
            state.isDone = true
            return true
        }
        if droppedEmpty, let again {
            log("file \(asked) dropped before its first byte; asking once more", true)
            if again() { return }
        }
        end(error)
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        hops.urlSession(
            session, task: task, willPerformHTTPRedirection: response, newRequest: request,
            completionHandler: completionHandler)
    }

    /// The range asked for, for the log: `bytes 1000-1999` or `bytes 1000-end`.
    private var asked: String {
        "bytes \(offset)-\(length.map { String(offset + $0 - 1) } ?? "end")"
    }

    /// Answers the request once: done, or failed with `error`.
    private func end(_ error: (any Error)?) {
        let (first, delivered) = state.withLock { state in
            defer { state.isDone = true }
            return (!state.isDone, state.delivered)
        }
        guard first, finish() else { return }
        if (error as? URLError)?.code != .cancelled, error != nil || length.map({ delivered < $0 }) == true {
            log(
                "file \(asked) ended after \(delivered) bytes"
                    + (error.map { " with \(($0 as NSError).domain) \(($0 as NSError).code)" } ?? ""), true)
        }
        if let error {
            // A cancelled task is AVFoundation's own doing, or the player closing.
            if (error as? URLError)?.code == .cancelled { return }
            pending.request.finishLoading(with: error)
        } else {
            pending.request.finishLoading()
        }
    }
}
