//
//  HandbackReattach.swift
//  BrowserCore
//
//  The page's video after the native player closes. The browser pauses it, suspends the page's
//  media while the player shows it, and moves it to the player's position on the way back
//  (docs/engine.md, Video). Two kinds of video did not come back from that: a live stream, paused
//  at the moment the player opened and useless there, and a video whose player freed it while it
//  was paused (`load()` on a `preload=none` video leaves no picture and loads nothing), which then
//  showed a black box. After the hand-back a short ladder checks the video and, while it is not
//  back, loads it again a few times.
//
//  The idea is jacknjill1689's Nebula branch `contrib/01-video-playback`
//  (github.com/jacknjill1689/appletv-nebula-browser, no licence, so no code of it is used): seek
//  to the live edge, then `load()` and `play()` at 1.5, 4 and 9 s. Here a video that is not live
//  stays paused, as every handed-back video did before, and is back once it shows a picture.
//

import Foundation

public enum HandbackReattach {
    /// When each step runs, in seconds after the hand-back: a check at once (a live stream that
    /// was playing also goes to its live edge and plays), a reload at 1.5, 4 and 9 s while the
    /// video is still not back, and a last look at 12 s that only reports.
    public static let schedule: [TimeInterval] = [0, 1.5, 4, 9, 12]

    /// `function(v, o) -> {state, live, acted, ready}`: one step for video `v`. `o` holds `step`
    /// (an index into `schedule`), `time` (the player's position to show, -1 for none), `live`
    /// (the native player played it as a live stream) and `play` (a live stream plays again: the
    /// player was playing when it closed).
    ///
    /// Back means: a live stream that should play is playing with data to play (`readyState` 3
    /// or more); any other video has its current frame (`readyState` 2 or more), with no error.
    /// Step 0 sends a live stream to its live edge and plays it. Steps 1 to 3 load the video
    /// again, unless it is seeking with its data on the way, and once its metadata is in, move it
    /// to the position (a live stream to its live edge); a `preload=none` video is switched to
    /// `auto` first, or the reload would load nothing. The last step only reports.
    public static let step = """
        function(v, o) {
          var live = !!o.live || v.duration === Infinity, wantsPlay = live && !!o.play;
          function report(state, acted) { return {state: state, live: live, acted: acted, ready: v.readyState}; }
          function edge() { return v.seekable && v.seekable.length ? v.seekable.end(v.seekable.length - 1) : -1; }
          function play() { try { var p = v.play(); if (p && p.catch) { p.catch(function() {}); } } catch (err) {} }
          var back = !v.error && (wantsPlay ? !v.paused && v.readyState >= 3 : v.readyState >= 2);
          if (back) { return report('back', false); }
          if (o.step >= \(schedule.count - 1)) { return report('waiting', false); }
          if (o.step === 0) {
            if (!live) { return report('waiting', false); }
            var e = edge();
            if (e > 0) { try { v.currentTime = e; } catch (err) {} }
            if (wantsPlay) { play(); }
            return report('waiting', true);
          }
          // Data on the way to a new position: give it until the next step.
          if (v.seeking && v.networkState === 2 && !v.error) { return report('waiting', false); }
          if (v.preload === 'none') { v.preload = 'auto'; }
          var time = o.time;
          v.addEventListener('loadedmetadata', function once() {
            v.removeEventListener('loadedmetadata', once);
            try {
              if (live || v.duration === Infinity) { var e = edge(); if (e > 0) { v.currentTime = e; } }
              else if (time >= 0) { v.currentTime = isFinite(v.duration) ? Math.min(time, v.duration) : time; }
            } catch (err) {}
          });
          try { v.load(); } catch (err) {}
          if (wantsPlay) { play(); }
          return report('waiting', true);
        }
        """

    /// What one step found, as the page script answers it.
    public struct Report: Decodable, Equatable, Sendable {
        public enum State: String, Decodable, Sendable {
            /// The video is back (see `step`).
            case back
            /// Not yet.
            case waiting
            /// No such video on the page any more, nor any other to take its place.
            case gone
        }

        public var state: State
        /// The video is a live stream.
        public var live: Bool
        /// The step sought, played or loaded the video.
        public var acted: Bool
        /// Its `readyState`.
        public var ready: Int

        public init(state: State, live: Bool = false, acted: Bool = false, ready: Int = 0) {
            self.state = state
            self.live = live
            self.acted = acted
            self.ready = ready
        }

        public init?(json: String?) {
            guard let json, let data = json.data(using: .utf8),
                let report = try? JSONDecoder().decode(Report.self, from: data)
            else { return nil }
            self = report
        }
    }

    /// Where the ladder stands after a step.
    public enum Outcome: Equatable, Sendable {
        /// The video is back; `step` is the step that found it so.
        case back(step: Int)
        /// Try the next step.
        case next
        /// The video is gone, or the page answered nothing (a new document): stop.
        case gone
        /// Still not back after the last step.
        case gaveUp
    }

    /// What follows `report`, the answer to step `step`. A missing answer is a page that moved on.
    public static func outcome(of report: Report?, step: Int) -> Outcome {
        guard let report, report.state != .gone else { return .gone }
        if report.state == .back { return .back(step: step) }
        return step >= schedule.count - 1 ? .gaveUp : .next
    }

    /// The diagnostics line for an outcome worth logging, with no address: nil for a video that
    /// was back without a reload (every ordinary hand-back) and for the steps in between. Found
    /// back at step `k`, the video had the reloads of steps 1 to `k - 1`.
    public static func logLine(for outcome: Outcome, live: Bool) -> String? {
        let what = live ? "live stream" : "video"
        switch outcome {
        case .back(let step) where step >= 2:
            let reloads = step - 1
            return "Hand-back: the page's \(what) came back after \(reloads) reload\(reloads == 1 ? "" : "s")"
        case .back(let step) where live && step == 1:
            return "Hand-back: the page's live stream went to its live edge"
        case .back, .next: return nil
        case .gone: return "Hand-back: the page's video is gone"
        case .gaveUp:
            return "Hand-back: the page's \(what) did not come back after \(schedule.count - 2) reloads"
        }
    }
}
