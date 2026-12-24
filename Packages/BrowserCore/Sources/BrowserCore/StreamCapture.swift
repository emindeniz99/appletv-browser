//
//  StreamCapture.swift
//  BrowserCore
//
//  The media addresses a page loaded, kept per tab as a fallback source for the native player.
//  A video whose source is `blob:` (a Media Source stream or a file the page fetched) has no
//  address AVPlayer can open, but the page usually fetched an HLS manifest or an MP4 to fill it,
//  and that address plays. After Eugene's AppleTVBrowser (`BrowserMediaStreamCaptureScript` and
//  `preferredCapturedMediaStream` in its BrowserWebView.m).
//

import Foundation

/// One media address a page loaded.
public struct CapturedStream: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        /// The `src` of a `<video>` or of a `<source>` in one.
        case element
        /// An HLS playlist (`.m3u8`), master or variant.
        case manifest
        /// A DASH manifest (`.mpd`), which the loader turns into HLS (`DashStream`).
        case dash
        /// A whole file (`.mp4`, `.m4v`, `.mov`).
        case progressive
    }

    public var url: URL
    public var kind: Kind
    /// The host of the frame that loaded it, as WebKit reports the frame (never what the page
    /// says), for the diagnostics log.
    public var frameHost: String
    /// The address of the subframe's document that loaded it, as WebKit reports the frame
    /// (`MediaRequest.frameDocumentURL`); nil for the main frame. The native player sends it as
    /// the Referer's source, as the frame's own request did.
    public var frameURL: URL?
    public var date: Date

    public init(url: URL, kind: Kind, frameHost: String = "", frameURL: URL? = nil, date: Date) {
        self.url = url
        self.kind = kind
        self.frameHost = frameHost
        self.frameURL = frameURL
        self.date = date
    }

    /// What the player calls a stream that no page gave a title, one a phone sent: its file's name, as
    /// browsers title a page that is only a video, and its site under it. An address without a file
    /// is named by its site alone.
    public static func names(for url: URL) -> (title: String, site: String?) {
        let site = URLResolver.displayHost(url)
        let file = url.lastPathComponent
        return file.isEmpty || file == "/" ? (site, nil) : (file, site)
    }
}

public struct StreamCapture: Sendable {
    /// The newest this many addresses are kept per tab.
    public static let capacity = 50
    /// The same address of the same kind again within this many seconds is one load.
    public static let repeatWindow: TimeInterval = 1
    /// Manifests requested within this many seconds of each other are one burst: a player loads
    /// the master playlist, then its variants right after it.
    public static let burstWindow: TimeInterval = 3

    public private(set) var entries: [CapturedStream] = []

    public init() {}

    /// What a request for `url` (from `fetch` or `XMLHttpRequest`) loaded, judged by the
    /// extension of its path: a manifest, a DASH manifest, a whole file, or nil for anything
    /// else, segments (`.ts`, `.m4s`, `.aac`, `.vtt`, `.key`) included.
    public static func requestKind(_ url: URL) -> CapturedStream.Kind? {
        guard isWeb(url) else { return nil }
        switch url.pathExtension.lowercased() {
        case "m3u8": return .manifest
        case "mpd": return .dash
        case "mp4", "m4v", "mov": return .progressive
        default: return nil
        }
    }

    /// Records a message from the capture script: `{url, kind}`, where `kind` is "element" for a
    /// video's or source's `src` and "request" for a fetch or XHR, with the frame WebKit says
    /// sent it. Returns false for a message
    /// that is not one, an address that is not http(s), a request that is no stream, and a
    /// repeat within `repeatWindow`.
    @discardableResult
    public mutating func record(message body: Any, frameHost: String, frameURL: URL? = nil, at date: Date) -> Bool {
        guard let message = body as? [String: Any], let string = message["url"] as? String,
            let source = message["kind"] as? String, let url = URL(string: string), isWeb(url)
        else { return false }
        let kind: CapturedStream.Kind
        switch source {
        case "element": kind = .element
        case "request":
            guard let requestKind = Self.requestKind(url) else { return false }
            kind = requestKind
        default: return false
        }
        return record(CapturedStream(url: url, kind: kind, frameHost: frameHost, frameURL: frameURL, date: date))
    }

    /// Adds `stream` as the newest entry. A repeat of the same address and kind within
    /// `repeatWindow` is dropped; a later one moves to the end with its new time. Past
    /// `capacity` the oldest go.
    @discardableResult
    public mutating func record(_ stream: CapturedStream) -> Bool {
        if let index = entries.lastIndex(where: { $0.url == stream.url && $0.kind == stream.kind }) {
            if stream.date.timeIntervalSince(entries[index].date) < Self.repeatWindow { return false }
            entries.remove(at: index)
        }
        entries.append(stream)
        if entries.count > Self.capacity { entries.removeFirst(entries.count - Self.capacity) }
        return true
    }

    /// A navigation committed: what the old page loaded no longer belongs to the tab.
    public mutating func clear() {
        entries.removeAll()
    }

    /// The stream to play when the page's video has no address of its own: the newest `<video>`
    /// source, else the first manifest of the newest burst (the master playlist, not one of its
    /// variants), else the newest whole file, else the newest DASH manifest: last, since the browser
    /// cannot convert every one, and a page that offers both offers the same film.
    public var preferred: CapturedStream? {
        if let element = entries.last(where: { $0.kind == .element }) { return element }
        var burstStart: CapturedStream?
        for entry in entries.reversed() where entry.kind == .manifest {
            if let start = burstStart, start.date.timeIntervalSince(entry.date) > Self.burstWindow { break }
            burstStart = entry
        }
        if let burstStart { return burstStart }
        return entries.last { $0.kind == .progressive } ?? entries.last { $0.kind == .dash }
    }

    /// What the page loaded after `asked`, when the native player asked it for a fresh address
    /// (its frame reloaded, `PlaybackRecovery.Step.freshLink`), from the frame of `frameHost` when
    /// given: a `<video>` source at once, else the first manifest or file of what came since, once
    /// nothing new has come for `settle` seconds, so a master playlist and its variants are all
    /// in (AirSurf waits one second the same way). Nil while there is nothing yet. DASH only when
    /// nothing else came, as in `preferred`.
    public func fresh(since asked: Date, frameHost: String? = nil, now: Date, settle: TimeInterval = 1)
        -> CapturedStream?
    {
        let new = entries.filter {
            $0.date >= asked && (frameHost == nil || $0.frameHost == frameHost)
        }
        if let element = new.last(where: { $0.kind == .element }) { return element }
        guard let newest = new.last, now.timeIntervalSince(newest.date) >= settle else { return nil }
        return new.first { $0.kind == .manifest } ?? new.first { $0.kind != .dash } ?? new.first
    }

    /// Where the native player gets its address when the user asks to play `video` (nil when the
    /// page has none the browser can reach): the video's own http(s) source; else, for a video
    /// whose source is `blob:` or missing, or no video at all, the captured stream; else the
    /// page's own enlarged video for a `blob:` source, else nothing.
    public static func source(for video: PageVideo?, captured: CapturedStream?) -> PlaybackSource {
        if case .native(let url) = video?.playback { return .video(url) }
        // A protected video's captured stream is protected too.
        if video?.isEncrypted == true { return .inPage }
        if let captured { return .stream(captured) }
        if video?.playback == .inPage { return .inPage }
        return .unavailable
    }

    private static func isWeb(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return false }
        return url.host() != nil
    }

    private func isWeb(_ url: URL) -> Bool { Self.isWeb(url) }
}

/// What the native player plays (`StreamCapture.source(for:captured:)`).
public enum PlaybackSource: Equatable, Sendable {
    /// The video's own source.
    case video(URL)
    /// A stream the page loaded, for a video whose own source AVPlayer cannot open.
    case stream(CapturedStream)
    /// Nothing for the player: the page's own `blob:` video is enlarged instead.
    case inPage
    /// Nothing at all.
    case unavailable
}

extension StreamCapture {
    /// The newest `limit` captured addresses, newest first: what the diagnostics log names
    /// (`DiagnosticsLog.streams`), and the list a chooser of captured streams would offer.
    public func recent(_ limit: Int) -> [CapturedStream] {
        Array(entries.suffix(max(0, limit)).reversed())
    }
}
