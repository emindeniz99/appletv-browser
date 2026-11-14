//
//  GeneratedSubtitles.swift
//  BrowserCore
//
//  tvOS 27 can draw machine-generated English subtitles in AVKit playback when a video has no
//  subtitles of its own (Settings > Accessibility > Subtitles and Captioning > Show Generated
//  Subtitles). The native player's page subtitles are drawn by the browser over the picture
//  (`CaptionStyle`, `SubtitleTimeline`), not carried as a player track, so to the system such a
//  video has none, and it may draw its own lines on top of ours. While one of our tracks shows,
//  a legible option marked machine generated is turned off; otherwise the player's choice stands.
//

import Foundation

public enum GeneratedSubtitles {
    /// Whether the player's legible selection must be turned off. `pageTrackShown`: one of the
    /// browser's own tracks is on (Off in our Subtitles menu is false). `selectedIsMachineGenerated`:
    /// whether the legible option the item has selected now has `AVMediaCharacteristic.machineGenerated`
    /// (tvOS 26.0); nil when none is selected. A stream's own text track (not generated) is the viewer's or the stream's
    /// choice and stays, even under ours.
    public static func deselects(pageTrackShown: Bool, selectedIsMachineGenerated: Bool?) -> Bool {
        pageTrackShown && selectedIsMachineGenerated == true
    }
}
