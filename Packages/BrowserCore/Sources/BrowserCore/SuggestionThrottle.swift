//
//  SuggestionThrottle.swift
//  BrowserCore
//
//  How often the search screen may ask an engine for suggestions (tracked-sources item 6, the
//  idea from TV Bro). With suggestions on by default, every TV running the app asks while it is
//  typed on. An engine that answers 429 (too many requests) or 403 (refused) is not asked again
//  for 10 minutes, and no more than 30 requests go in any minute. The 220 ms pause after a key
//  and the 2-character minimum (`SearchSuggestions`) come first; this is the cap behind them.
//

import Foundation

public struct SuggestionThrottle: Sendable {
    /// How long a host that refused is left alone, in seconds.
    public static let backOff: Double = 10 * 60
    /// The most requests in any 60 seconds, all engines together.
    public static let perMinute = 30

    /// When each request of the last minute went.
    private var sent: [Double] = []
    /// Until when each host that refused is left alone.
    private var refusedUntil: [String: Double] = [:]

    public init() {}

    /// Whether a request to `url`'s host may go at `now`, in seconds on a clock that only moves
    /// forward. A request that may go counts toward the minute's 30.
    public mutating func mayAsk(_ url: URL, at now: Double) -> Bool {
        let host = url.host() ?? ""
        if let until = refusedUntil[host] {
            guard now >= until else { return false }
            refusedUntil[host] = nil
        }
        sent.removeAll { now - $0 >= 60 }
        guard sent.count < Self.perMinute else { return false }
        sent.append(now)
        return true
    }

    /// Notes the status `url`'s host answered at `now`. True only when the answer starts a
    /// back-off, so the app logs it once; an answer to a request already in flight extends it.
    public mutating func answered(_ url: URL, status: Int, at now: Double) -> Bool {
        guard status == 403 || status == 429 else { return false }
        let host = url.host() ?? ""
        let alreadyBackingOff = refusedUntil[host].map { now < $0 } ?? false
        refusedUntil[host] = now + Self.backOff
        return !alreadyBackingOff
    }

    /// The diagnostics line for a back-off: the host and the status, never the address's query,
    /// which holds what was typed (a private tab's too).
    public static func logLine(_ url: URL, status: Int) -> String {
        "Search suggestions: \(url.host() ?? "-") answered \(status); none asked for 10 minutes"
    }
}
