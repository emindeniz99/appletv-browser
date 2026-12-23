//
//  StreamProbe.swift
//  Browser
//
//  Reads how long each stream a page loaded lasts and how large its picture is, for Video Streams
//  (C20, `StreamChooser`). A captured stream is only an address: its length is in its playlist (or
//  a file's header), which the page fetched from its own world, where the browser does not read
//  responses (`PageScripts.streamCapture`). So each is asked for once more, only when the viewer
//  opens the chooser, through the native player's loader with the player's request rules: the
//  Referer, the page's cookies for it, the tab's agent, and the loader's refusals (`file:` and
//  `data:` addresses, the app's size and time limits). AVFoundation reads the playlists (a master
//  names its variants' sizes) or a file's header.
//

import AVFoundation
import BrowserCore
import Foundation

enum StreamProbe {
    /// How long reading all of them may take; what has not answered by then has no details.
    static let timeout: Duration = .seconds(4)

    /// The details of each stream that answered in time, by address. All are read at once.
    nonisolated static func details(of streams: [(stream: CapturedStream, rules: PlaybackRequestRules)]) async
        -> [URL: StreamDetails]
    {
        await withTaskGroup(of: (URL, StreamDetails?)?.self) { group in
            for (stream, rules) in streams {
                group.addTask { (stream.url, await read(stream.url, rules: rules)) }
            }
            // The clock: when it ends first, the rest are cancelled.
            group.addTask {
                try? await Task.sleep(for: timeout)
                return nil
            }
            var found: [URL: StreamDetails] = [:]
            var left = streams.count
            while left > 0, let next = await group.next() {
                guard let (url, details) = next else { break }
                left -= 1
                if let details { found[url] = details }
            }
            group.cancelAll()
            return found
        }
    }

    /// One stream's length and largest picture, nil when it could not be read.
    nonisolated private static func read(_ url: URL, rules: PlaybackRequestRules) async -> StreamDetails? {
        let loader = await PlaybackLoader.prepare(url: url, rules: rules)
        defer { loader.close() }
        // A DASH manifest says both itself; one the browser cannot convert has no details, and
        // choosing it says why.
        if let details = loader.dashDetails { return details }
        if loader.refusedDash != nil { return nil }
        // The same options the player gives its asset, for what AVFoundation fetches itself.
        var options: [String: Any] = [:]
        if !rules.headers.isEmpty { options["AVURLAssetHTTPHeaderFieldsKey"] = rules.headers }
        if !rules.cookies.isEmpty { options[AVURLAssetHTTPCookiesKey] = rules.cookies }
        if let userAgent = rules.userAgent { options[AVURLAssetHTTPUserAgentKey] = userAgent }
        let (asset, _) = PlaybackLoader.makeAsset(url: url, options: options, loader: loader)
        guard let duration = try? await asset.load(.duration) else { return nil }
        var details = StreamDetails()
        if duration.isIndefinite {
            details.isLive = true
        } else if duration.seconds.isFinite, duration.seconds > 0 {
            details.duration = duration.seconds
        }
        // A playlist names its variants' sizes; a file has its picture track's.
        var sizes = (try? await asset.load(.variants))?.compactMap { $0.videoAttributes?.presentationSize } ?? []
        if sizes.isEmpty, let track = try? await asset.loadTracks(withMediaType: .video).first,
            let size = try? await track.load(.naturalSize)
        {
            sizes = [size]
        }
        if let largest = sizes.max(by: { $0.width * $0.height < $1.width * $1.height }) {
            details.width = Int(saturating: largest.width.rounded())
            details.height = Int(saturating: largest.height.rounded())
        }
        return details
    }
}
