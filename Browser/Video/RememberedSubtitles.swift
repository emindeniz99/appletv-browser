//
//  RememberedSubtitles.swift
//  Browser
//
//  The subtitle file sent from the phone for a video, kept under the video's key
//  (`PlaybackResume.key`, the same as its position and its Subtitle Delay): in the profile's store
//  for a normal tab, in `PrivateSession` (memory only) for a private one, so a private tab's film
//  leaves nothing behind (docs/privacy.md). Clear History and its Library deletes take the stored
//  ones; the last private tab takes the others.
//

import BrowserCore
import BrowserStore

@MainActor
enum RememberedSubtitles {
    static func file(forKey key: String, isPrivate: Bool) -> SubtitleFile.Entry? {
        isPrivate ? PrivateSession.subtitleFiles.entry(forKey: key) : BrowserStore.shared.subtitleFile(forKey: key)
    }

    /// Keeps `file` for the video, or forgets it (nil).
    static func set(_ file: SubtitleFile.Entry?, forKey key: String, isPrivate: Bool) {
        if isPrivate {
            PrivateSession.subtitleFiles.set(file, forKey: key)
        } else {
            BrowserStore.shared.setSubtitleFile(file, forKey: key)
        }
    }
}
