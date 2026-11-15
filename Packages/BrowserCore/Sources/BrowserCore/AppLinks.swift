//
//  AppLinks.swift
//  BrowserCore
//
//  Addresses that open another app on the Apple TV: Infuse's play link (C21). The app asks
//  `canOpenURL` first and opens nothing it cannot open; this only builds the address.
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
    /// travel; a `blob:` source exists only inside the page). `position` under a second, or not
    /// finite, is left out, so Infuse starts at the beginning (or its own resume point).
    public static func play(video: URL, position: Double? = nil, filename: String? = nil, subtitle: URL? = nil)
        -> URL?
    {
        guard let scheme = video.scheme?.lowercased(), scheme == "http" || scheme == "https", video.host() != nil
        else { return nil }
        var query = "url=" + encoded(video.absoluteString)
        if let position, position.isFinite, position >= 1 {
            query += "&position=\(Int(position.rounded(.down)))"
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
