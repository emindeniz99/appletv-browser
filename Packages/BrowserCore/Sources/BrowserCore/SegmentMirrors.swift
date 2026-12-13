//
//  SegmentMirrors.swift
//  BrowserCore
//
//  Some streams spread one media playlist's segments over several hosts that hold the same files
//  under the same path (a film site's player frame named nine). When one of those hosts refuses
//  (429 when it rate-limits, 404, 5xx), the site's own player fetches the segment from another;
//  AVFoundation ends playback at the first failed segment, with `NSURLErrorDomain -1008` or
//  `-1100` (docs/bugs/2026-12-13-segment-mirror-rate-limited.md). The native player's loader
//  (`PlaybackLoader` in the app) keeps this table: the hosts each media playlist named, joined
//  when two playlists share one, and what each answered when the loader checked it. A segment on
//  a host that failed goes to the same path and query on another host of its group. Only hosts
//  the stream itself named are used, with the segment's own scheme, so the player never contacts
//  a host the stream did not, and never moves from https to http.
//

import Foundation

public struct SegmentMirrors: Sendable, Equatable {
    public enum Health: Sendable, Equatable {
        case unknown
        case working
        /// The status the host answered, nil when it did not answer.
        case failed(Int?)
    }

    /// Groups of origins whose segments are the same files, each in the order first named.
    private var groups: [[String]] = []
    private var healths: [String: Health] = [:]

    public init() {}

    /// `scheme://host[:port]`, lower-cased, without the scheme's default port; nil for an address
    /// that is not http(s) with a host.
    public static func origin(of url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = url.host(percentEncoded: false)?.lowercased(), !host.isEmpty
        else { return nil }
        let defaultPort = scheme == "https" ? 443 : 80
        let port = url.port.flatMap { $0 == defaultPort ? nil : $0 }
        let hostPart = host.contains(":") ? "[\(host)]" : host
        return port.map { "\(scheme)://\(hostPart):\($0)" } ?? "\(scheme)://\(hostPart)"
    }

    /// A media playlist put its segments on `origins`. Two or more make a group; a group that
    /// shares an origin with another is joined to it.
    public mutating func learn(segmentOrigins origins: [String]) {
        var joined: [String] = []
        for origin in origins where !joined.contains(origin) { joined.append(origin) }
        guard joined.count > 1 else { return }
        var kept: [[String]] = []
        for group in groups {
            if group.contains(where: joined.contains) {
                joined = group + joined.filter { !group.contains($0) }
            } else {
                kept.append(group)
            }
        }
        groups = kept + [joined]
    }

    /// Whether a segment at `url` has another host to go to.
    public func hasMirrors(_ url: URL) -> Bool { !others(of: url).isEmpty }

    public func health(of origin: String) -> Health { healths[origin] ?? .unknown }

    /// The host at `origin` answered `status` (nil: no answer).
    public mutating func record(_ origin: String, status: Int?) {
        healths[origin] = Self.isFailure(status: status) ? .failed(status) : .working
    }

    /// The player reports that a segment at `url` failed with `status`. True when this is news
    /// and another host of its group may still work, so playing again from where it stopped can
    /// go on; false for a host it knew had failed, a host without mirrors, or the last one left.
    public mutating func recordFailure(of url: URL, status: Int?) -> Bool {
        guard let origin = Self.origin(of: url), hasMirrors(url) else { return false }
        if case .failed = health(of: origin) { return false }
        healths[origin] = .failed(status)
        return candidates(for: url).first.map { $0 != url } ?? false
    }

    /// Where to send a segment at `url`, in order: its own address unless its host failed, then
    /// the same path and query on the group's hosts that answered, then those not yet checked.
    /// When every host failed, `url` alone, so AVFoundation meets and reports the server's answer.
    public func candidates(for url: URL) -> [URL] {
        guard let origin = Self.origin(of: url) else { return [url] }
        let others = others(of: url)
        guard !others.isEmpty else { return [url] }
        var working: [URL] = []
        var unchecked: [URL] = []
        switch health(of: origin) {
        case .working: working.append(url)
        case .unknown: unchecked.append(url)
        case .failed: break
        }
        for other in others {
            guard let moved = Self.moving(url, to: other) else { continue }
            switch health(of: other) {
            case .working: working.append(moved)
            case .unknown: unchecked.append(moved)
            case .failed: break
            }
        }
        // Its own address first while nothing is known about it: no detour before a failure.
        var ordered = working + unchecked
        if health(of: origin) == .unknown { ordered = [url] + working + unchecked.dropFirst() }
        return ordered.isEmpty ? [url] : ordered
    }

    /// Whether an answer means the host cannot serve the segment: no answer, or any status
    /// outside 2xx (a redirect is followed before the status is read).
    public static func isFailure(status: Int?) -> Bool {
        guard let status else { return true }
        return !(200..<300).contains(status)
    }

    /// The other origins of `url`'s group with its scheme.
    private func others(of url: URL) -> [String] {
        guard let origin = Self.origin(of: url), let group = groups.first(where: { $0.contains(origin) }) else {
            return []
        }
        let scheme = origin.prefix(while: { $0 != ":" })
        return group.filter { $0 != origin && $0.hasPrefix(scheme + "://") }
    }

    /// `url` with its scheme, host and port taken from `origin`.
    private static func moving(_ url: URL, to origin: String) -> URL? {
        guard let target = URL(string: origin), var components = URLComponents(url: url, resolvingAgainstBaseURL: true)
        else { return nil }
        components.scheme = target.scheme
        components.host = target.host(percentEncoded: false)
        components.port = target.port
        return components.url
    }
}
