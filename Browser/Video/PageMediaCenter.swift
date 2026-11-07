//
//  PageMediaCenter.swift
//  Browser
//
//  What the system hears about the shown tab's audio and video (`PageMediaSession`):
//
//  - The screen stays awake (`isIdleTimerDisabled`) while a page video or audio plays that
//    someone is watching, and only while the app is in front.
//
//  While the native player is on screen AVKit does this itself, so the page's part steps aside.
//

import BrowserCore
import UIKit

final class PageMediaCenter {
    private weak var tab: BrowserTab?

    /// Brings the system up to date with `tab` (the one on screen). `isAppActive` is false while
    /// the app is in the background; `isNativePlayerShown` while AVKit's player has the media.
    func update(tab: BrowserTab?, isAppActive: Bool, isNativePlayerShown: Bool) {
        self.tab = tab
        let media = tab?.media ?? PageMediaSession()
        UIApplication.shared.isIdleTimerDisabled = isAppActive && !isNativePlayerShown && media.keepsScreenAwake
    }
}
