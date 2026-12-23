//
//  SponsorBlockLookup.swift
//  Browser
//
//  Skip Sponsored Segments (SponsorBlock, docs/roadmap/done/2026-12-18-sponsorblock.md): the
//  names of the kinds of segment, and the one request, for a YouTube video the native player
//  opens or the page plays (`PageSponsorSkips`). The rules (hash prefix, filtering, what to skip) are BrowserCore's `SponsorBlock`.
//

import BrowserCore
import Foundation

extension SponsorCategory {
    /// The name Settings and the skip notice show, after SponsorBlock's own.
    var localizedName: String {
        switch self {
        case .sponsor: String(localized: "Sponsor", comment: "SponsorBlock: a paid promotion in a video")
        case .selfpromo:
            String(
                localized: "Unpaid or Self Promotion",
                comment: "SponsorBlock: the maker's own merchandise, donations or another of their channels")
        case .interaction:
            String(
                localized: "Interaction Reminder",
                comment: "SponsorBlock: a reminder to like, subscribe or follow, within the video")
        case .intro: String(localized: "Intermission or Intro", comment: "SponsorBlock: an intro animation or pause")
        case .outro: String(localized: "End Cards or Credits", comment: "SponsorBlock: credits or end cards")
        case .preview:
            String(localized: "Preview or Recap", comment: "SponsorBlock: a preview of what comes, or a recap")
        case .hook: String(localized: "Hook or Greetings", comment: "SponsorBlock: a teaser or greeting at the start")
        case .filler:
            String(localized: "Filler Tangent", comment: "SponsorBlock: a tangent not needed for the main content")
        case .musicOfftopic:
            String(
                localized: "Non-Music Section", comment: "SponsorBlock: talk or other non-music part of a music video")
        }
    }

    /// The line that says what its switch skips, in Settings and on the phone: SponsorBlock's names are
    /// its own words, which a viewer cannot be expected to know.
    var about: String {
        switch self {
        case .sponsor:
            String(localized: "Skips a part the maker of the video was paid for, such as an ad they read out.")
        case .selfpromo:
            String(
                localized:
                    "Skips a part about the maker's own shop, donations or other channels, or someone they recommend without being paid."
            )
        case .interaction: String(localized: "Skips a short reminder to like, subscribe or follow.")
        case .intro: String(localized: "Skips an opening animation, a title card or a pause where nothing happens.")
        case .outro: String(localized: "Skips the credits and the cards for other videos at the end.")
        case .preview:
            String(localized: "Skips clips of what comes later in the video, or of what happened in an earlier one.")
        case .hook: String(localized: "Skips a teaser meant to keep you watching, a greeting or a goodbye.")
        case .filler:
            String(localized: "Skips jokes and side stories the video does not need. This can take out a lot.")
        case .musicOfftopic: String(localized: "In a music video, skips the parts without music, such as talking.")
        }
    }

    /// The line under Skip Sponsored Segments, with the credit SponsorBlock's licence asks for.
    static var settingAbout: String {
        String(
            localized:
                "Skips parts of YouTube videos that SponsorBlock's community marked. Asks sponsor.ajay.app with only part of a hash of the video's ID. Uses SponsorBlock data from https://sponsor.ajay.app, CC BY-NC-SA 4.0."
        )
    }
}

/// The lookups, one per video per run (`SponsorSegmentCache`), against SponsorBlock's server or
/// the test server (`-WBTestSponsorBlock`).
@MainActor
enum SponsorBlockLookup {
    private static let cache = SponsorSegmentCache()
    private static let session = URLSession(
        configuration: .browserEphemeral(resourceTimeout: SponsorBlock.timeout))

    /// The test server's address in a Debug run that names one.
    static var testServer: URL? { TestMode.sponsorBlockServer.flatMap(URL.init(string:)) }

    /// The server asked.
    static var server: URL { testServer ?? SponsorBlock.server }

    /// The video `pageURL` shows, when Skip Sponsored Segments has a video to ask about there.
    static func videoID(onPage pageURL: URL?) -> String? {
        SponsorBlock.videoID(onPage: pageURL, testServer: testServer)
    }

    /// `videoID`'s segments, or nil when the server could not be asked. The log gets a line for a
    /// normal tab's video only.
    static func segments(for videoID: String, isPrivate: Bool) async -> [SponsorSegment]? {
        await cache.segments(for: videoID) { await fetch(videoID, isPrivate: isPrivate) }
    }

    private static func fetch(_ videoID: String, isPrivate: Bool) async -> [SponsorSegment]? {
        let server = server
        var request = URLRequest(url: SponsorBlock.lookup(videoID: videoID, server: server))
        request.timeoutInterval = SponsorBlock.timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let host = server.host()
        do {
            // Only SponsorBlock's own host: a redirect elsewhere ends the lookup.
            let (data, response) = try await CappedFetch.data(
                for: request, session: session, maxBytes: SponsorBlock.maxBytes, onlyTo: { $0.host() == host })
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            // 404 is the server's answer for a bucket with no segments.
            if status == 404 {
                Diagnostics.log(.video, isPrivate: isPrivate, "SponsorBlock: no segments for this video")
                return []
            }
            guard status == 200, let segments = SponsorBlock.segments(from: data, videoID: videoID) else {
                Diagnostics.log(.video, isPrivate: isPrivate, "SponsorBlock: the server answered \(status)")
                return nil
            }
            Diagnostics.log(.video, isPrivate: isPrivate, "SponsorBlock: \(segments.count) segment(s) for this video")
            return segments
        } catch {
            Diagnostics.log(
                .video, isPrivate: isPrivate, "SponsorBlock: the lookup failed (\((error as NSError).code))")
            return nil
        }
    }
}
