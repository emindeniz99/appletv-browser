//
//  StreamChoice+Text.swift
//  Browser
//
//  How a row of Video Streams (C20, `StreamChooser`) reads: its length, its picture size when
//  known and its host, never its path or query ("1:32:10 · 720p · media.example"), and Playing Now
//  on the stream the player plays.
//

import BrowserCore
import Foundation

extension StreamChoice {
    var label: String {
        var parts: [String] = []
        if details.isLive {
            parts.append(String(localized: "Live"))
        } else if let duration = details.duration {
            // Rounded, not floored: segment lengths add up to a hair under the whole, and a
            // 90-minute film should read 1:30:00, not 1:29:59.
            parts.append(MediaSeek.clock(duration.rounded()))
        } else {
            parts.append(
                String(
                    localized: "Length unknown",
                    comment: "Video Streams: a stream the page loaded whose length could not be read in time"))
        }
        if let resolution = details.resolutionName { parts.append(resolution) }
        parts.append(host)
        if isPlaying {
            parts.append(
                String(localized: "Playing now", comment: "Video Streams: marks the stream the TV's player plays now"))
        }
        return parts.joined(separator: " · ")
    }
}
