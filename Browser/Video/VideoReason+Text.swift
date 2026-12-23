//
//  VideoReason+Text.swift
//  Browser
//
//  The one sentence for each reason the native player does not show a video (`VideoReason` in
//  BrowserCore): Can't Play This Video's message and the line shown when a video stays with the
//  site's player say it the same way (C22).
//

import BrowserCore
import Foundation

extension VideoReason {
    var text: String {
        switch self {
        case .format:
            String(
                localized: "Apple TV can't play this video's format.",
                comment: "Can't Play This Video: the video's container or codec is one Apple TV cannot decode")
        case .liveDash:
            String(
                localized: "Apple TV can't play this live stream's format.",
                comment:
                    "Can't Play This Video, and a toast: a live stream in a format (DASH) the browser can convert only for a whole film, not live"
            )
        case .severalParts:
            String(
                localized: "This video comes in several parts, which the player can't join.",
                comment:
                    "Can't Play This Video, and a toast: a DASH video made of several periods (often a film with ads between its parts), of which the player could take only one"
            )
        case .network:
            String(
                localized: "The network or the video's server stopped answering.",
                comment: "Can't Play This Video: the connection dropped and did not come back while the player waited")
        case .protected:
            String(
                localized: "This video is protected, so only the site's player can play it.",
                comment: "A toast when a video stays with the web page's own player: it is DRM-protected")
        case .pageOnly:
            String(
                localized: "This video exists only inside the page, so the site's player plays it.",
                comment:
                    "A toast when a video stays with the web page's own player: its source is a blob: address and the page loaded no stream the TV's player could open"
            )
        case .noSource:
            String(localized: "This video has no source the player can open")
        case .otherFrame:
            String(localized: "This video plays only in its frame on the page")
        case .shortClip:
            String(
                localized: "Clips under a minute stay in the site's player.",
                comment:
                    "A toast when a video started in the page's full screen stays with the web page's own player because it is shorter than a minute (it may be an ad before the film)"
            )
        }
    }
}
