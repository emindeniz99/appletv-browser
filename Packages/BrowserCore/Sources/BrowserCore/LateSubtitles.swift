import Foundation

/// Subtitles that reach a page video after the native player opened for it: a file the page's
/// script fetched (`FetchedSubtitles`) or a `<track>` it added. A player opened by When You Start
/// a Video opens within a fraction of a second of the site's play button, before the site's
/// player has fetched its file or added its track (on the Apple TV, 2026-12-17: 43 ms after the
/// button, so that opening had no subtitles). The video's bridge tells the browser of each such
/// change while the native player shows the video (`watch`), and the player adds what it did not
/// have (`plan`).
public enum LateSubtitles {
    /// What the bridge posts: `{via: 'subtitles', video: {...}}`, the video as `__wbVideo.info`
    /// reads it now. Nil for any other message.
    public static func video(message json: String) -> PageVideo? {
        struct Message: Decodable {
            var via: String
            var video: PageVideo
        }
        guard let message = try? JSONDecoder().decode(Message.self, from: Data(json.utf8)), message.via == "subtitles"
        else { return nil }
        return message.video
    }

    /// The name of a track across updates: its address, else its kind, label and language (a
    /// track whose cues the page built in script has no address).
    public static func key(of track: PageTextTrack) -> String {
        if let src = track.src, !src.isEmpty { return src }
        return "\(track.kind.lowercased())|\(track.label)|\(track.language)"
    }

    /// A track the player has: its key and whether it is a file the page fetched.
    public struct Offered: Equatable, Sendable {
        public var key: String
        public var isFetched: Bool

        public init(key: String, isFetched: Bool) {
            self.key = key
            self.isFetched = isFetched
        }
    }

    /// What the player does with an update.
    public struct Plan: Equatable, Sendable {
        /// The tracks to add, in the video's order.
        public var added: [PageTextTrack]
        /// The page's own track came after the player took its fetched files: those go, so the
        /// same subtitles are not listed twice (`PageVideo.subtitleTracks` offers fetched files
        /// only for a video without a track of its own).
        public var dropsFetched: Bool
        /// The index in `added` to turn on, or nil to leave the choice as it is.
        public var turnsOn: Int?

        public init(added: [PageTextTrack] = [], dropsFetched: Bool = false, turnsOn: Int? = nil) {
            self.added = added
            self.dropsFetched = dropsFetched
            self.turnsOn = turnsOn
        }

        public var changesNothing: Bool { added.isEmpty && !dropsFetched }
    }

    /// What to do with `update`, the video as the page has it now, for a player that has
    /// `offered` and shows `shown` (an index into `offered`, nil for off). A new track is turned
    /// on only while nothing shows and the viewer has not picked anything in this player
    /// (`viewerChose`: Off included). Which one: one the page shows (over the remembered choice,
    /// Off included), else the remembered language, else none under a remembered Off, else the
    /// newest file it fetched (the one it draws), else the first.
    public static func plan(
        update: PageVideo, offered: [Offered], shown: Int?, viewerChose: Bool, remembered: PlayerChoices.Subtitles?
    ) -> Plan {
        let tracks = update.subtitleTracks
        let ownArrived = tracks.contains { !$0.isFetched }
        let dropsFetched = ownArrived && offered.contains(where: \.isFetched)
        let kept = dropsFetched ? offered.filter { !$0.isFetched } : offered
        var known = Set(kept.map(\.key))
        let added = tracks.filter { known.insert(key(of: $0)).inserted }
        guard !added.isEmpty || dropsFetched else { return Plan() }
        // A fetched file that showed and goes counts as nothing showing: its track takes over.
        let showsKept = shown.map { offered.indices.contains($0) && !(dropsFetched && offered[$0].isFetched) } ?? false
        guard !added.isEmpty, !showsKept, !viewerChose else { return Plan(added: added, dropsFetched: dropsFetched) }
        // A track the page shows is the viewer's choice on that site: it wins over the remembered
        // choice, Off included (2026-12-17), as in `PageVideo.startingSubtitles`.
        if let showing = added.firstIndex(where: \.showing) {
            return Plan(added: added, dropsFetched: dropsFetched, turnsOn: showing)
        }
        let turnsOn: Int?
        switch PlayerChoices.subtitleStart(remembered: remembered, languages: added.map(\.language)) {
        case .off?: turnsOn = nil
        case .track(let index)?: turnsOn = index
        case nil: turnsOn = added.lastIndex(where: \.isFetched) ?? 0
        }
        return Plan(added: added, dropsFetched: dropsFetched, turnsOn: turnsOn)
    }

    /// The bridge's watch on a video the native player shows:
    /// `function(v, watched, isNative, changed)`. Calls `changed(v)` when a text track is added to
    /// the video or a `<track>` in it loads, while `isNative(v)` holds. Each video is watched
    /// once (`watched`, a WeakSet of the bridge's); answers whether this call began a watch.
    public static let watch = #"""
        function(v, watched, isNative, changed) {
          if (!v || watched.has(v)) { return false; }
          watched.add(v);
          function tell() { if (isNative(v)) { changed(v); } }
          var list = v.textTracks;
          if (list && list.addEventListener) { list.addEventListener('addtrack', tell); }
          // A <track>'s load does not bubble; its parent, the video, sees it on the way down.
          v.addEventListener('load', function(e) { if (e.target && e.target.tagName === 'TRACK') { tell(); } }, true);
          return true;
        }
        """#
}
