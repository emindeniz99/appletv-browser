//
//  TabSwitchMedia.swift
//  BrowserCore
//
//  What a tab's audio and video do when another tab is shown (owner, 2026-11-08): paused, as
//  they always were (suspended where WebKit can, so they play on from there when the tab comes
//  back), or kept playing, for music or a radio in one tab while browsing in another. Settings
//  holds the choice; a site may have its own (This Site), in private tabs in memory only.
//

import Foundation

public enum TabSwitchMedia: String, Codable, CaseIterable, Sendable {
    /// The tab's media is suspended while the tab is not shown (the default).
    case pause
    /// The tab's sound goes on while another tab is shown.
    case keepPlaying
}

/// The rules for a tab that keeps playing behind the one on screen.
public enum BackgroundMedia {
    /// The tab leaving the screen keeps its media going: its choice says so and it plays sound
    /// now. A tab with nothing audible playing is suspended as before, so a page that would
    /// start a sound later cannot start it unseen.
    public static func keepsPlaying(choice: TabSwitchMedia, playsAudio: Bool) -> Bool {
        choice == .keepPlaying && playsAudio
    }

    /// The tabs kept playing behind the shown one that must stop now. Two sounds at once are
    /// noise: when the shown tab plays sound, every tab behind it that plays sound is suspended,
    /// the newest choice winning. A muted tab, or one that has gone silent, disturbs no one and
    /// keeps going; a shown tab that is muted or silent stops none.
    public static func silenced<ID: Hashable>(shownPlaysAudio: Bool, behind: [(id: ID, playsAudio: Bool)]) -> [ID] {
        guard shownPlaysAudio else { return [] }
        return behind.filter(\.playsAudio).map(\.id)
    }

    /// The tab whose media the remote's Play/Pause, the phone and Now Playing act on: the shown
    /// tab when it has media of its own, else the tab playing behind it that played last (the
    /// first of `behind`, newest first), else the shown tab.
    public static func owner<ID: Hashable>(shown: ID?, shownHasMedia: Bool, behind: [ID]) -> ID? {
        if shownHasMedia { return shown }
        return behind.first ?? shown
    }
}
