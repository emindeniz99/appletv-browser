//
//  AppLinks.swift
//  BrowserCore
//
//  Addresses that open another app on the Apple TV: Infuse's play link (C21) and the YouTube
//  app at a video. The app asks `canOpenURL` first and opens nothing it cannot open; these only
//  build and read the addresses.
//

import Foundation

/// Infuse's documented play link (support.firecore.com, article 215090997, Infuse 8.4.7 and
/// later, Apple TV included): `infuse://x-callback-url/play?url=<video>`, with `position` in
/// whole seconds, `filename` for its metadata match and `sub` for a subtitle file. Every value is
/// percent-encoded, as the article asks. Only the address travels: the site's cookies, Referer
/// and user agent stay in the browser, so a video that needs the site's sign-in or a hotlink
/// Referer does not play there.
public enum InfuseLink {
    public static let scheme = "infuse"

    /// What `canOpenURL` asks about: whether Infuse is installed.
    public static let probe = URL(string: "infuse://")!

    /// The play link for `video`, or nil for an address Infuse cannot fetch (only http and https
    /// travel; a `blob:` source exists only inside the page). `position` under a second, or past
    /// what a video can stand at, is left out, so Infuse starts at the beginning (or its own resume point).
    public static func play(video: URL, position: Double? = nil, filename: String? = nil, subtitle: URL? = nil)
        -> URL?
    {
        guard let scheme = video.scheme?.lowercased(), scheme == "http" || scheme == "https", video.host() != nil
        else { return nil }
        var query = "url=" + encoded(video.absoluteString)
        if let position, position >= 1, position <= PageVideo.longestPosition {
            query += "&position=\(Int(saturating: position))"
        }
        if let filename = filename?.trimmingCharacters(in: .whitespacesAndNewlines), !filename.isEmpty {
            query += "&filename=" + encoded(filename)
        }
        if let subtitle, let subScheme = subtitle.scheme?.lowercased(), subScheme == "http" || subScheme == "https" {
            query += "&sub=" + encoded(subtitle.absoluteString)
        }
        return URL(string: "infuse://x-callback-url/play?" + query)
    }

    /// A query value with everything but unreserved characters encoded, so the video's own `&`,
    /// `=` and `?` stay inside `url`.
    static func encoded(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}

/// The YouTube app at one video. The app's link, `youtube://www.youtube.com/watch?v=<id>`, is
/// community-reported (YouTube documents no tvOS scheme); the simulator has no YouTube app, so
/// the app path is tested with a fake opener.
public enum YouTubeLink {
    public static let scheme = "youtube"

    /// What `canOpenURL` asks about: whether the YouTube app is installed.
    public static let probe = URL(string: "youtube://")!

    /// The YouTube app at video `id`.
    public static func app(videoID id: String) -> URL? {
        guard isVideoID(id) else { return nil }
        return URL(string: "youtube://www.youtube.com/watch?v=\(id)")
    }

    /// The video a YouTube page shows: `youtube.com/watch?v=`, `youtu.be/<id>`, `/shorts/<id>`,
    /// `/live/<id>`, `/embed/<id>` (youtube-nocookie.com too) and `/v/<id>`, on any youtube.com
    /// subdomain (www, m). Nil for any other page.
    public static func videoID(onPage url: URL?) -> String? {
        guard let url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        return videoID(host: url.host(percentEncoded: false), path: url.path(percentEncoded: false), query: url.query)
    }

    /// Where a page's navigation to the YouTube app should go, or nil when it is not one: a
    /// `youtube:` or `vnd.youtube:` address (YouTube's own "Open App" buttons), or an Android
    /// `intent://` address for the YouTube app or a YouTube page. With a video in it, the app's
    /// link for that video; without one, the YouTube app itself.
    public static func appAddress(forNavigationTo url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased() else { return nil }
        let text = url.absoluteString
        switch scheme {
        case "youtube", "vnd.youtube":
            // `youtube://www.youtube.com/watch?v=ID`, `youtube://watch?v=ID`, `vnd.youtube://ID`,
            // `vnd.youtube:ID`.
            let rest = String(text.dropFirst(scheme.count + 1)).trimmingPrefix("//")
            if let id = videoID(inAppRest: String(rest)) { return app(videoID: id) }
            return probe
        case "intent":
            return intentAddress(text)
        default:
            return nil
        }
    }

    /// `intent://<host><path>#Intent;scheme=<s>;package=<p>;...;end`: YouTube's when the package is
    /// the YouTube app's (`com.google.android.youtube`, its TV and Kids apps), the scheme is
    /// `vnd.youtube` or `youtube`, or the address is a YouTube page.
    private static func intentAddress(_ text: String) -> URL? {
        let body = text.dropFirst("intent:".count)
        let parts = body.split(separator: "#", maxSplits: 1)
        let target = parts.first.map(String.init) ?? ""
        var fields: [String: String] = [:]
        if parts.count > 1 {
            for item in parts[1].split(separator: ";") {
                let pair = item.split(separator: "=", maxSplits: 1).map(String.init)
                if pair.count == 2 { fields[pair[0]] = pair[1] }
            }
        }
        let package = fields["package"] ?? ""
        let innerScheme = (fields["scheme"] ?? "https").lowercased()
        let rest = String(target.trimmingPrefix("//"))
        let youtubeApp = package.hasPrefix("com.google.android.youtube")
        if innerScheme == "vnd.youtube" || innerScheme == "youtube" {
            return videoID(inAppRest: rest).flatMap(app(videoID:)) ?? probe
        }
        guard let page = URL(string: "https://" + rest) else { return youtubeApp ? probe : nil }
        if let id = videoID(onPage: page) { return app(videoID: id) }
        let host = page.host(percentEncoded: false)?.lowercased() ?? ""
        return youtubeApp || isYouTubeHost(host) ? probe : nil
    }

    /// The video in what follows an app scheme: a page address without its scheme
    /// (`www.youtube.com/watch?v=ID`, `watch?v=ID`) or a bare id.
    private static func videoID(inAppRest rest: String) -> String? {
        if isVideoID(rest) { return rest }
        if let page = URL(string: "https://" + rest), let id = videoID(onPage: page) { return id }
        // `watch?v=ID` with no host.
        if let parts = URLComponents(string: "https://www.youtube.com/" + rest),
            let id = parts.queryItems?.first(where: { $0.name == "v" })?.value, isVideoID(id)
        {
            return id
        }
        return nil
    }

    private static func videoID(host: String?, path: String, query: String?) -> String? {
        guard let host = host?.lowercased() else { return nil }
        let segments = path.split(separator: "/").map(String.init)
        if host == "youtu.be" || host == "www.youtu.be" {
            return segments.first.flatMap { isVideoID($0) ? $0 : nil }
        }
        guard isYouTubeHost(host) else { return nil }
        if segments.first == "watch" {
            var parts = URLComponents()
            parts.query = query
            return parts.queryItems?.first { $0.name == "v" }?.value.flatMap { isVideoID($0) ? $0 : nil }
        }
        if segments.count >= 2, ["shorts", "live", "embed", "v"].contains(segments[0]) {
            // `/embed/videoseries?list=` and `/embed/live_stream?channel=` have the length of an id
            // and are none.
            if segments[0] == "embed", ["videoseries", "live_stream"].contains(segments[1]) { return nil }
            return isVideoID(segments[1]) ? segments[1] : nil
        }
        return nil
    }

    /// A YouTube embed's page (`/embed/…`), which another site shows in a frame.
    static func isEmbed(_ url: URL) -> Bool {
        isYouTubeHost(url.host(percentEncoded: false)?.lowercased() ?? "") && url.path().hasPrefix("/embed/")
    }

    static func isYouTubeHost(_ host: String) -> Bool {
        for base in ["youtube.com", "youtube-nocookie.com"] where host == base || host.hasSuffix("." + base) {
            return true
        }
        return false
    }

    /// YouTube's video ids are 11 characters of letters, digits, `-` and `_`.
    static func isVideoID(_ id: String) -> Bool {
        id.count == 11 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }
}
