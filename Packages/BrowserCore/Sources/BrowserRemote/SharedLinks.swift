//
//  SharedLinks.swift
//  BrowserRemote
//
//  Open on TV (docs/design/open-on-tv.md): a phone's iOS Shortcut hands the remote's page a link,
//  and the page sends it as `{"t":"open","share":true,"text","newTab"}`. `SharedLink` is such a
//  link once the TV has checked it; `ShareQueue` holds the links that wait for the TV's question
//  "Open a link from <phone>?" (Settings > Phone Remote > Ask Before Opening Shared Links), one on
//  screen at a time. Both are plain values: the app owns the clock and the screen.
//

import Foundation

/// A link a phone shared to the TV, checked: an `http` or `https` address with a host, at most
/// `maxLength` characters, with no spaces or control characters.
public struct SharedLink: Sendable, Equatable {
    public let url: URL
    /// Open it in a new tab (the default), or in the tab on screen.
    public let newTab: Bool
    /// The phone that shared it (`RemoteKeys`' id).
    public let phone: String

    public static let maxLength = RemoteCommand.maxText

    public init?(_ text: Any?, newTab: Bool, phone: String) {
        guard let text = text as? String, let url = Self.url(text) else { return nil }
        self.url = url
        self.newTab = newTab
        self.phone = phone
    }

    /// The address in `text`, or nil when the TV would not open it from a share. A share never
    /// opens a search, a `javascript:` or `file:` address, or one without a host.
    public static func url(_ text: String) -> URL? {
        guard !text.isEmpty, text.count <= maxLength,
            !text.unicodeScalars.contains(where: {
                CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0)
            }),
            let components = URLComponents(string: text),
            let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = components.host, !host.isEmpty, let url = components.url
        else { return nil }
        return url
    }

    /// The site, as the TV's question shows it in large type.
    public var host: String { url.host() ?? url.absoluteString }
}

/// What the phone hears about its share (`notice` codes; docs/design/open-on-tv.md).
public enum ShareNotice {
    /// Done: the TV opened it. A `warn: false` notice.
    public static let opened = "opened"
    public static let rejected = "share-rejected"
    /// Nobody answered the TV's question in time, or it waited too long behind others.
    public static let timeout = "share-timeout"
    /// Not an address the TV opens from a share.
    public static let invalid = "share-invalid"
}

/// The four answers of the TV's question, from the Siri Remote only.
public enum ShareAnswer: String, Sendable, CaseIterable {
    /// Accept Once.
    case once
    /// Accept for a Day: this phone's shares open without asking for a day
    /// (`PairedPhoneList.shareTrust`).
    case day
    case reject
    /// Reject and Remove Phone: the phone is removed as Settings' Remove does.
    case remove

    public var opens: Bool { self == .once || self == .day }

    /// The notice for the phone; nil for `remove`, whose session closes with 4401 instead.
    public var notice: String? {
        switch self {
        case .once, .day: ShareNotice.opened
        case .reject: ShareNotice.rejected
        case .remove: nil
        }
    }
}

/// The shares waiting for the TV's question, oldest first. The first one is the one on screen once
/// `showNext` has shown it; the others wait behind it.
public struct ShareQueue: Sendable {
    public struct Request: Sendable, Equatable {
        public let id: Int
        public let link: SharedLink
        /// The connections that asked: the same link again from the same phone joins the request,
        /// and every one of them gets the answer.
        public fileprivate(set) var clients: [Int]
        /// When it arrived and when its question appeared, on the caller's monotonic clock.
        public let arrived: Double
        public fileprivate(set) var shown: Double?
    }

    public enum Added: Sendable, Equatable {
        /// A new request, with its id.
        case queued(Int)
        /// The same link from the same phone was already waiting: this joins it.
        case joined(Int)
        /// The queue is full; the phone gets `busy`.
        case full
    }

    /// Shares at once, the one on screen included: a fifth gets `busy`.
    public static let capacity = 4
    /// Seconds the question stays on screen before it counts as rejected (`share-timeout`).
    public static let answerTime = 30.0
    /// Seconds a share waits in line behind other questions before it gives up.
    public static let waitLimit = 60.0

    public private(set) var requests: [Request] = []
    private var nextID = 1
    /// What `answerTime` and `waitLimit` are multiplied by: 1, or a test launch's time scale
    /// (`-WBTestTimeScale`, docs/testing.md).
    public let scale: Double

    public init(scale: Double = 1) {
        self.scale = scale
    }

    public var isEmpty: Bool { requests.isEmpty }

    /// The request whose question is on screen.
    public var shown: Request? { requests.first.flatMap { $0.shown == nil ? nil : $0 } }

    public mutating func add(_ link: SharedLink, from client: Int, at time: Double) -> Added {
        if let index = requests.firstIndex(where: { $0.link == link }) {
            if !requests[index].clients.contains(client) { requests[index].clients.append(client) }
            return .joined(requests[index].id)
        }
        guard requests.count < Self.capacity else { return .full }
        let id = nextID
        nextID += 1
        requests.append(Request(id: id, link: link, clients: [client], arrived: time, shown: nil))
        return .queued(id)
    }

    /// Shows the oldest request when no question is on screen: returns it, marked shown at `time`.
    public mutating func showNext(at time: Double) -> Request? {
        guard !requests.isEmpty, requests[0].shown == nil else { return nil }
        requests[0].shown = time
        return requests[0]
    }

    /// Takes out request `id` (answered); nil when it is gone already.
    public mutating func take(_ id: Int) -> Request? {
        guard let index = requests.firstIndex(where: { $0.id == id }) else { return nil }
        return requests.remove(at: index)
    }

    /// Takes out the requests whose time is up at `time`: the one on screen `answerTime` after it
    /// appeared, a waiting one `waitLimit` after it arrived.
    public mutating func expired(at time: Double) -> [Request] {
        let (gone, kept) = requests.reduce(into: ([Request](), [Request]())) { result, request in
            let due =
                request.shown.map { time - $0 >= Self.answerTime * scale }
                ?? (time - request.arrived >= Self.waitLimit * scale)
            if due { result.0.append(request) } else { result.1.append(request) }
        }
        requests = kept
        return gone
    }

    /// Takes out every request from `phone` (it was removed); with no phone, every request.
    public mutating func removeAll(from phone: String? = nil) -> [Request] {
        let gone = requests.filter { phone == nil || $0.link.phone == phone }
        requests.removeAll { phone == nil || $0.link.phone == phone }
        return gone
    }
}

/// What the phone hears about a stream address it sent for the TV's player (Play Stream
/// Address, C22; `notice` codes).
public enum StreamNotice {
    /// Not an http or https address with a host (`SharedLink.url`).
    public static let invalid = "stream-invalid"
}
