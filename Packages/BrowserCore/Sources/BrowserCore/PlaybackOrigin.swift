//
//  PlaybackOrigin.swift
//  BrowserCore
//
//  Whose the native player's video is: the page's on screen, or an address a phone sent (Play Stream
//  Address), which plays over whatever page happens to be on the TV. The player loads a sent address as
//  that page would (Referer, cookies), and takes nothing else from it. What it must not take was named
//  one by one at first, and two were left: a sent address that failed had the page loaded again and
//  played the page's own film under the sent name
//  (docs/bugs/2027-01-02-dead-sent-address-plays-the-pages-film.md). So each thing that belongs to the
//  page or to the address is asked for here.
//

import Foundation

public enum PlaybackOrigin: Equatable, Sendable {
    /// A video of the page on screen, or a stream that page loaded; nil for a page with no address.
    case page(URL?)
    /// An address a phone sent.
    case sent(URL)

    /// The page Continue Watching opens for the video; nil leaves it out: no page holds a sent address.
    public var listedPage: URL? {
        if case .page(let page) = self { return page }
        return nil
    }

    /// The address whose site's remembered choices (the speed) the video starts with and adds to.
    public var choicesURL: URL? {
        switch self {
        case .page(let page): page
        case .sent(let address): address
        }
    }

    /// Whether the page may be loaded again for a fresh address when this one is refused
    /// (`PlaybackRecovery.Step.freshLink`).
    public var canAskPage: Bool {
        if case .page = self { return true }
        return false
    }

    /// The key the position, the subtitle delay and a subtitle file of `video` are kept under. A sent
    /// address is its own page, without its query, so it is found again whatever page is on the TV, and
    /// no token in it is kept.
    public func key(for video: URL) -> String? {
        switch self {
        case .page(let page): return PlaybackResume.key(pageURL: page, videoURL: video)
        case .sent(let address):
            var parts = URLComponents(url: address, resolvingAgainstBaseURL: false)
            parts?.query = nil
            return PlaybackResume.key(pageURL: parts?.url, videoURL: video)
        }
    }
}
