//
//  SponsorBlock.swift
//  BrowserCore
//
//  Skip Sponsored Segments: the parts of a YouTube video that SponsorBlock's community marked
//  (a sponsor read, self-promotion, a "like and subscribe" reminder) are skipped in the native
//  player and in the page's own (`PageSponsorSkipper`). The lookup sends only the first four hex digits of the SHA-256 of the video's id
//  (`GET /api/skipSegments/<prefix>`, wiki.sponsor.ajay.app/w/API_Docs); the server answers with
//  every video in that bucket, and only this video's segments are kept. The data is
//  CC BY-NC-SA 4.0 (sponsor.ajay.app/database), credited where the setting is
//  (docs/roadmap/done/2026-12-18-sponsorblock.md).
//
//  Written from the API documentation; no code of the extension (GPL-3.0) or the server
//  (AGPL-3.0) is in here.
//

import CryptoKit
import Foundation

/// A kind of segment SponsorBlock marks with a skip action (wiki.sponsor.ajay.app/w/Types), by
/// its API name. Highlights, chapters and whole-video labels are not skips and are not asked for.
public enum SponsorCategory: String, CaseIterable, Sendable {
    case sponsor, selfpromo, interaction, intro, outro, preview, hook, filler
    case musicOfftopic = "music_offtopic"

    /// On until the viewer changes them: paid and self-promotion reads and the "subscribe"
    /// reminders, which interrupt the video. Intros, previews and filler are part of a video for
    /// many viewers, and SponsorBlock's own docs call filler "very aggressive".
    public static let defaultOn: Set<SponsorCategory> = [.sponsor, .selfpromo, .interaction]

    /// Its switch in Settings and on the phone.
    public var settingID: SettingID {
        switch self {
        case .sponsor: .sponsorBlockSponsor
        case .selfpromo: .sponsorBlockSelfPromo
        case .interaction: .sponsorBlockInteraction
        case .intro: .sponsorBlockIntro
        case .outro: .sponsorBlockOutro
        case .preview: .sponsorBlockPreview
        case .hook: .sponsorBlockHook
        case .filler: .sponsorBlockFiller
        case .musicOfftopic: .sponsorBlockMusic
        }
    }
}

/// One marked part of a video, in seconds.
public struct SponsorSegment: Equatable, Sendable {
    public var start: Double
    public var end: Double
    public var category: SponsorCategory
    /// SponsorBlock's id for it: what the skipper remembers a segment by.
    public var id: String
    /// How long the video was when the segment was marked, nil when the server does not know. The
    /// page's player tells the video from an ad by it (`PageSponsorSkipper`).
    public var videoDuration: Double?

    public init(start: Double, end: Double, category: SponsorCategory, id: String, videoDuration: Double? = nil) {
        self.start = start
        self.end = end
        self.category = category
        self.id = id
        self.videoDuration = videoDuration
    }
}

public enum SponsorBlock {
    /// SponsorBlock's API server. Debug builds can point at the test server instead
    /// (`-WBTestSponsorBlock`).
    public static let server = URL(string: "https://sponsor.ajay.app")!

    /// Hex digits of the hash sent. The docs allow 4 to 32 and suggest 5; 4 is what the
    /// extension sends and gives a larger bucket (one video in 65,536 of the hash space), so the
    /// server learns less. The server answered 4 with 200 on 2026-12-18.
    public static let prefixLength = 4

    /// The largest answer read. A bucket of a 4-digit prefix came to 52 KB with every category
    /// (2026-12-18).
    public static let maxBytes = 1024 * 1024

    /// The longest the whole request may take. A slow answer only means the first segment may
    /// play; nothing waits on it.
    public static let timeout: TimeInterval = 8

    /// The first `prefixLength` hex digits of SHA-256 over the id's UTF-8 bytes.
    public static func hashPrefix(videoID: String) -> String {
        let digest = SHA256.hash(data: Data(videoID.utf8))
        return digest.map { String(format: "%02x", $0) }.joined().prefix(prefixLength).description
    }

    /// The lookup for `videoID` on `server`: the hash prefix in the path, every category the
    /// app knows and the skip action only. Asking for all categories lets a change of the
    /// switches use the answer already cached.
    public static func lookup(videoID: String, server: URL = server) -> URL {
        let categories = SponsorCategory.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ",")
        return server.appending(path: "api/skipSegments/" + hashPrefix(videoID: videoID)).appending(queryItems: [
            URLQueryItem(name: "categories", value: "[\(categories)]"),
            URLQueryItem(name: "actionTypes", value: "[\"skip\"]"),
        ])
    }

    /// `videoID`'s skip segments from an answer, sorted by start: the bucket's other videos,
    /// other actions, unknown categories and segments with no length are dropped. Nil when the
    /// answer is not the API's JSON.
    public static func segments(from data: Data, videoID: String) -> [SponsorSegment]? {
        struct Video: Decodable {
            var videoID: String
            var segments: [Segment]?
        }
        struct Segment: Decodable {
            var segment: [Double]
            var category: String
            var actionType: String?
            var uuid: String?
            var videoDuration: Double?

            enum CodingKeys: String, CodingKey {
                case segment, category, actionType, videoDuration
                case uuid = "UUID"
            }
        }
        guard let videos = try? JSONDecoder().decode([Video].self, from: data) else { return nil }
        let found = videos.filter { $0.videoID == videoID }.flatMap { $0.segments ?? [] }.compactMap {
            segment -> SponsorSegment? in
            guard segment.actionType ?? "skip" == "skip", segment.segment.count == 2,
                let category = SponsorCategory(rawValue: segment.category)
            else { return nil }
            let start = max(0, segment.segment[0])
            let end = segment.segment[1]
            // An end past any video's length is no segment, and not a time to seek to.
            guard start.isFinite, end > start, end <= PageVideo.longestPosition else { return nil }
            // 0 is the server's "unknown".
            let duration = segment.videoDuration.flatMap { $0 > 0 ? $0 : nil }
            return SponsorSegment(
                start: start, end: end, category: category, id: segment.uuid ?? "\(category.rawValue)@\(start)",
                videoDuration: duration)
        }
        return found.sorted { $0.start < $1.start }
    }

    /// The YouTube video a page shows (`YouTubeLink.videoID`), or with a test server
    /// (`-WBTestSponsorBlock`) a page on that server's host and port with an 11-character `v`.
    public static func videoID(onPage url: URL?, testServer: URL? = nil) -> String? {
        if let id = YouTubeLink.videoID(onPage: url) { return id }
        guard let url, isTestServer(host: url.host(), port: url.port, testServer),
            let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: {
                $0.name == "v"
            })?.value, YouTubeLink.isVideoID(id)
        else { return nil }
        return id
    }

    /// How far a video's length may be from the one a segment was marked in. The API gives it to
    /// about a second.
    public static let durationSlack = 2.0

    /// The segments that were marked in a video this long, each ending by its last second: a skip to
    /// the very end would end the video, which closes the native player and starts a site's next
    /// video before anyone sees Undo Skip. Nil when their
    /// lengths say they belong to another one (an ad plays, or another video). A segment marked in
    /// another cut would skip something nobody marked: its length says so, or, where the server
    /// does not know the length, an end past this video's.
    public static func segments(_ segments: [SponsorSegment], markedIn duration: Double) -> [SponsorSegment]? {
        let timed = segments.filter { $0.videoDuration != nil }
        let fitting = segments.filter {
            guard let marked = $0.videoDuration else { return $0.end <= duration + durationSlack }
            return abs(marked - duration) <= durationSlack
        }
        guard timed.isEmpty || fitting.contains(where: { $0.videoDuration != nil }) else { return nil }
        return fitting.map {
            var segment = $0
            segment.end = min(segment.end, duration - SponsorSkipper.lastSecond)
            return segment
        }
    }

    /// The video a frame's player shows. An embed's address names the video it was opened with; a
    /// playlist (`/embed/videoseries`) or a page that loads another video into it leaves the
    /// address as it was, and the player's title link (`playerLink`) names the one playing.
    public static func videoID(inFrame url: URL?, playerLink: URL?, testServer: URL? = nil) -> String? {
        let page = videoID(onPage: url, testServer: testServer)
        guard let url, YouTubeLink.isEmbed(url) else { return page }
        return YouTubeLink.videoID(onPage: playerLink) ?? page
    }

    /// Whether a frame from `host` may hold YouTube's player, so its video's time is worth asking
    /// for: a YouTube host, or the test server's host and port.
    public static func mayHoldPlayer(host: String, port: Int?, testServer: URL? = nil) -> Bool {
        YouTubeLink.isYouTubeHost(host.lowercased()) || isTestServer(host: host, port: port, testServer)
    }

    private static func isTestServer(host: String?, port: Int?, _ testServer: URL?) -> Bool {
        guard let testServer else { return false }
        return host == testServer.host() && port == testServer.port
    }
}

/// Which segment to skip as the player's time moves. The rules, each from the extension's
/// behaviour that viewers expect:
///
/// - Playback that reaches a segment skips it, to its end (and on through any segment that
///   starts where it ends).
/// - A seek into a segment is the viewer's choice: it plays, and is never skipped this session.
/// - Undo goes back to the segment's start and plays it; it is not skipped again either.
/// - Within the last second of a segment nothing is skipped: the jump would be shorter than the
///   seek's own stutter.
public struct SponsorSkipper: Sendable {
    /// The segments of the categories that are on, sorted by start.
    public private(set) var segments: [SponsorSegment]
    /// Segments the viewer chose to watch: sought into or undone.
    public private(set) var watched: Set<String> = []
    private var lastTime: Double?
    private var lastWall: Double?
    /// A skip is on its way (`moving`): times seen before it lands are of the old place.
    public private(set) var isMoving = false

    /// Seconds before a segment's end within which it is left alone.
    public static let lastSecond = 1.0
    /// A first sample this close to a segment's start counts as playback into it: a video whose
    /// sponsor read starts at 0.
    static let startSlack = 1.5

    public init(segments: [SponsorSegment] = [], categories: Set<SponsorCategory> = []) {
        self.segments = segments.filter { categories.contains($0.category) }.sorted { $0.start < $1.start }
    }

    /// The segments arrived (the lookup answers after the player opened). The time seen so far
    /// is kept, so a segment already playing is judged by how playback reached it.
    public mutating func set(segments: [SponsorSegment], categories: Set<SponsorCategory>) {
        self.segments = segments.filter { categories.contains($0.category) }.sorted { $0.start < $1.start }
    }

    /// What to skip at `time` (seconds of media) seen at `wall` (seconds of a monotonic clock) at
    /// `rate`: the segment and where playback goes, or nil.
    public mutating func observe(time: Double, wall: Double, rate: Double) -> (segment: SponsorSegment, to: Double)? {
        guard time.isFinite, !isMoving else { return nil }
        let continuous = lastTime.map { isContinuous(from: $0, to: time, wall: wall, rate: rate) }
        lastTime = time
        lastWall = wall
        guard let segment = segments.first(where: { $0.start <= time && time < $0.end }),
            !watched.contains(segment.id)
        else { return nil }
        let playedIn: Bool
        if let continuous {
            // Continuously from before it, or from inside it: the segments arrived while it
            // played (a slow lookup).
            playedIn = continuous
        } else {
            playedIn = time - segment.start < Self.startSlack
        }
        guard playedIn else {
            watched.insert(segment.id)
            return nil
        }
        guard segment.end - time > Self.lastSecond else { return nil }
        let target = chainedEnd(from: segment)
        lastTime = target
        return (segment, target)
    }

    /// The player starts to move to where a skip goes. AVPlayer can report its old time once more
    /// before it gets there, which is no move by the viewer.
    public mutating func moving() { isMoving = true }

    /// It got there, or another move took its place.
    public mutating func moved() { isMoving = false }

    /// The viewer undid the skip of `segment`: it plays from its start and stays.
    public mutating func undo(_ segment: SponsorSegment) -> Double {
        watched.insert(segment.id)
        lastTime = segment.start
        lastWall = nil
        return segment.start
    }

    /// The end of `segment`, carried through each segment to skip that starts where the last
    /// one ends, so a skip does not land in the next one (where it would count as a seek).
    private func chainedEnd(from segment: SponsorSegment) -> Double {
        var end = segment.end
        while let next = segments.first(where: {
            !watched.contains($0.id) && $0.start <= end && end < $0.end
        }) {
            end = next.end
        }
        return end
    }

    /// Whether the time went from `previous` to `time` by playing rather than a seek: forward by
    /// no more than the wall time since at the rate (with a second of slack for the sampling),
    /// or still. Paused, the rate is 0, so a seek made while paused is a seek however long the
    /// pause.
    private func isContinuous(from previous: Double, to time: Double, wall: Double, rate: Double) -> Bool {
        let elapsed = lastWall.map { max(0, wall - $0) } ?? 0
        let allowed = elapsed * max(rate, 0) + 1
        return time >= previous - 0.25 && time - previous <= allowed
    }
}

/// The lookups of this run, one per video: a second play of a video asks nothing, two players
/// opening at once ask once, and a failed lookup is not asked again for `retryAfter`, so an
/// unreachable server costs one request per video, not one per play.
@MainActor
public final class SponsorSegmentCache {
    private enum Entry {
        case found([SponsorSegment])
        case failed(at: Date)
    }

    public static let retryAfter: TimeInterval = 300

    private var entries: [String: Entry] = [:]
    private var pending: [String: Task<[SponsorSegment]?, Never>] = [:]

    public init() {}

    /// `videoID`'s segments: from the cache, else by `fetch` (nil: it failed).
    public func segments(
        for videoID: String, now: Date = Date(), fetch: @escaping @MainActor () async -> [SponsorSegment]?
    ) async -> [SponsorSegment]? {
        switch entries[videoID] {
        case .found(let segments): return segments
        case .failed(let at) where now.timeIntervalSince(at) < Self.retryAfter: return nil
        default: break
        }
        if let task = pending[videoID] { return await task.value }
        let task = Task { await fetch() }
        pending[videoID] = task
        let result = await task.value
        pending[videoID] = nil
        entries[videoID] = result.map(Entry.found) ?? .failed(at: now)
        return result
    }
}
