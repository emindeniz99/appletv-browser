//
//  UserAgent.swift
//  BrowserCore
//
//  Which browser the engine claims to be. The user picks one for every site; a few sites get
//  a mobile one regardless, because their desktop page cannot play video in this WebKit.
//

import Foundation

/// The raw values are stored in settings, so they must never change.
public enum UserAgentMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case desktop, iPad, iPhone, appleTV

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .desktop: return "Desktop (Mac Safari)"
        case .iPad: return "iPad"
        case .iPhone: return "iPhone"
        case .appleTV: return "Apple TV (default)"
        }
    }

    public var shortName: String {
        switch self {
        case .desktop: return "Desktop"
        case .iPad: return "iPad"
        case .iPhone: return "Mobile"
        case .appleTV: return "Apple TV"
        }
    }

    /// The header the engine sends, or nil for WebKit's own (a Mac Safari string without a
    /// version on tvOS).
    public var userAgent: String? {
        switch self {
        case .desktop:
            return
                "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
        case .iPad:
            return
                "Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        case .iPhone:
            return
                "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        case .appleTV:
            return nil
        }
    }

    /// Whether this mode asks sites for their mobile pages (the menu's Mobile switch is on).
    /// Apple TV's own agent is a Mac string, so it counts as desktop.
    public var isMobile: Bool { self == .iPad || self == .iPhone }

    /// The menu's Mobile switch: a mobile mode goes back to Desktop, anything else to iPad,
    /// the mobile agent whose pages suit a TV screen best.
    public var toggledMobile: UserAgentMode { isMobile ? .desktop : .iPad }

    /// The mode to use for a page at `url` when the user chose this one. Sites in
    /// `SiteUserAgent.mobileDomains` get the iPhone agent instead of a desktop one (Desktop or
    /// Apple TV, which is also a Mac string); an iPad or iPhone choice stands everywhere.
    public func effective(for url: URL?) -> UserAgentMode {
        switch self {
        case .desktop, .appleTV: return SiteUserAgent.needsMobile(url) ? .iPhone : self
        case .iPad, .iPhone: return self
        }
    }
}

public enum SiteUserAgent {
    /// Sites whose desktop page needs Media Source Extensions, which this WebKit lacks. Desktop
    /// YouTube says the browser can't play its videos; its mobile site plays a progressive MP4
    /// (engine.md, Video). Each entry covers the domain and its subdomains.
    public static let mobileDomains: Set<String> = ["youtube.com"]

    /// Whether `url` is on one of `mobileDomains` (www., m., music. and so on included).
    public static func needsMobile(_ url: URL?) -> Bool {
        guard let url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
            var host = url.host()?.lowercased()
        else { return false }
        if host.hasSuffix(".") { host.removeLast() }
        return mobileDomains.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// What a main-frame navigation must do when the page it goes to wants another agent than
    /// the one the view sends now.
    public enum Switch: Equatable, Sendable {
        /// The agent is already right.
        case keep
        /// Change the agent and let the navigation go on: going back or forward, reloading,
        /// or a request with a body, which a restart would turn into a new history entry or lose.
        case change
        /// Change the agent, cancel this request and send it again, so the page's server sees
        /// the new agent on the very first request.
        case changeAndRestart
    }

    public static func decide(current: String?, wanted: String?, kind: NavigationKind, httpMethod: String?)
        -> Switch
    {
        guard current != wanted else { return .keep }
        let method = (httpMethod ?? "GET").uppercased()
        switch kind {
        case .backForward, .reload, .formResubmitted: return .change
        case .linkActivated, .formSubmitted, .other: return method == "GET" ? .changeAndRestart : .change
        }
    }
}
