//
//  PhoneMediaScript.swift
//  BrowserCore
//
//  The page's main video for the phone remote's Now Playing (`PhoneRemote` in the app): the
//  largest playing one, else the largest one with data, among the videos the native player's
//  finder finds (`PageFunctions.deepVideos`: the document's and those in its shadow roots). The
//  app runs these in the video bridge's world (`BrowserTab.evaluateVideo`), so the page's own
//  scripts cannot answer for it, and a closed shadow root counts where that world reads one (tvOS
//  27). Until 2026-12-18 they asked the document only, in the client world, and a player built as
//  a web component had no video on the phone
//  (docs/bugs/2026-12-18-now-playing-misses-shadow-root-videos.md). Each answers where the video
//  then stands, as `MediaSeek.State(json:)` reads it, plus whether it plays and at what rate.
//
//  The phone's skip follows the TV's own rule (`MediaSeek.target`): it reads where the video
//  stands, then seeks to what the rule gives, so it stops at the video's end and stays inside a
//  live stream's seekable range like a skip on the TV.
//

public enum PhoneMediaScript {
    private static func script(_ command: String) -> String {
        """
        (function(){
          var all = (\(PageFunctions.deepVideos))(document);
          function area(v) { var r = v.getBoundingClientRect(); return r.width * r.height; }
          var playing = all.filter(function (v) { return !v.paused && !v.ended; });
          var pool = playing.length ? playing : all.filter(function (v) { return v.readyState > 0 && area(v) > 0; });
          if (!pool.length) { return ''; }
          pool.sort(function (a, b) { return area(b) - area(a); });
          var v = pool[0];
          \(command)
          var ranges = [];
          for (var i = 0; i < v.seekable.length; i++) { ranges.push([v.seekable.start(i), v.seekable.end(i)]); }
          return JSON.stringify({time: v.currentTime || 0, duration: isFinite(v.duration) ? v.duration : null,
                                 seekable: ranges, playing: !v.paused && !v.ended, rate: v.playbackRate || 1});
        })();
        """
    }

    /// Where the video stands, changing nothing.
    public static let state = script("")

    public static let toggle = script("if (v.paused || v.ended) { v.play(); } else { v.pause(); }")

    public static func seek(to seconds: Double) -> String {
        script("v.currentTime = \(seconds);")
    }

    /// Where a skip of `seconds` lands for the video `json` describes (the answer of `state`), or
    /// nil when it stays: no video, already at that end, or a live stream with nothing to seek in.
    public static func skipTarget(_ json: String?, by seconds: Double) -> Double? {
        MediaSeek.State(json: json).flatMap { MediaSeek.target($0, by: seconds) }
    }
}
