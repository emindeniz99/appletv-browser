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

    /// The header the engine sends, or nil for WebKit's own (Apple TV). Safari's version is the
    /// running system's (`SafariAgent.running`).
    public var userAgent: String? { userAgent(safariVersion: SafariAgent.running) }

    /// The header for Safari `safariVersion` ("27.2"); nil for Apple TV, which sends WebKit's own.
    public func userAgent(safariVersion: String) -> String? {
        switch self {
        case .desktop: return SafariAgent.mac(version: safariVersion)
        case .iPad: return SafariAgent.iOS(device: "iPad", system: "CPU OS", version: safariVersion)
        case .iPhone: return SafariAgent.iOS(device: "iPhone", system: "CPU iPhone OS", version: safariVersion)
        case .appleTV: return nil
        }
    }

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

/// Safari's user agent strings, built the way Safari 26 and later builds them (docs/engine.md,
/// User agent). Only the version comes from the running system; everything else Safari keeps
/// frozen on purpose, so it is frozen here too.
public enum SafariAgent {
    /// Frozen by Safari since macOS 11 (WebKit bug 217364): every Mac says 10.15.7.
    public static let macOS = "Intel Mac OS X 10_15_7"
    /// Frozen for years (WebKit bug 278284 calls it old and frozen): the real WebKit build
    /// (8625.2.8.13.1 in tvOS 27.2) is never in the string.
    public static let webKit = "605.1.15"
    /// The iOS version iOS Safari 26 and later reports whatever the system is: 18_6 in 26.0,
    /// 18_6_2 from 26.1 (WebKit bug 298473), 18_7 in iOS 27.2 Safari (measured 2026-11-15). The
    /// tvOS 27.2 WebKit's own string says 18_6, so this cannot be read from WebKit.
    public static let iOSVersion = "18_7"
    /// iOS Safari's frozen build and Safari tokens.
    public static let mobileBuild = "15E148"
    public static let mobileSafari = "604.1"

    /// Safari's version on `system`: since Safari 26 (2025) it is the OS release's, so tvOS 27.2
    /// runs Safari 27.2's WebKit. Major and minor, and the patch when there is one ("26.0.1"), as
    /// Safari writes its own.
    public static func version(of system: OperatingSystemVersion) -> String { system.release }

    /// The running system's Safari version.
    public static let running = version(of: ProcessInfo.processInfo.operatingSystemVersion)

    /// Mac Safari's string. iPad Safari sends the same by default (Request Desktop Website).
    public static func mac(version: String) -> String {
        "Mozilla/5.0 (Macintosh; \(macOS)) AppleWebKit/\(webKit) (KHTML, like Gecko) Version/\(version) Safari/\(webKit)"
    }

    /// iOS Safari's string for `device` ("iPhone", "iPad"), whose system is named `system`
    /// ("CPU iPhone OS", "CPU OS").
    public static func iOS(device: String, system: String, version: String) -> String {
        "Mozilla/5.0 (\(device); \(system) \(iOSVersion) like Mac OS X) AppleWebKit/\(webKit) (KHTML, like Gecko)"
            + " Version/\(version) Mobile/\(mobileBuild) Safari/\(mobileSafari)"
    }

    /// What `navigator.platform` must say for `agent`, as that Safari says it: "iPhone" and "iPad"
    /// for iOS Safari's strings, "MacIntel" for the Mac's (an iPad asking for desktop sites says
    /// the same). Nil for WebKit's own string (nil or empty), which keeps WebKit's own platform.
    public static func navigatorPlatform(for agent: String?) -> String? {
        guard let agent, !agent.isEmpty else { return nil }
        if agent.contains("(iPhone;") { return "iPhone" }
        if agent.contains("(iPad;") { return "iPad" }
        if agent.contains("(Macintosh;") { return "MacIntel" }
        return nil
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

    /// `current` is what the web view reports: WebKit answers an empty string, never nil, when
    /// it sends its own agent, so empty and nil are the same agent here.
    public static func decide(current: String?, wanted: String?, kind: NavigationKind, httpMethod: String?)
        -> Switch
    {
        guard (current ?? "") != (wanted ?? "") else { return .keep }
        let method = (httpMethod ?? "GET").uppercased()
        switch kind {
        case .backForward, .reload, .formResubmitted: return .change
        case .linkActivated, .formSubmitted, .other: return method == "GET" ? .changeAndRestart : .change
        }
    }
}

/// The agent of the app's own requests, outside WebKit (the update check, block lists, add-on
/// downloads, search suggestions, site icons): the app's name and version and the system, with no
/// pretence of being Safari. "Web Browser/0.1.0" on tvOS 27.2 is `WebBrowser/0.1.0 (tvOS 27.2)`.
public enum AppAgent {
    /// This app's: its display name (`APP_DISPLAY_NAME`) and version (`MARKETING_VERSION` in
    /// Config/Version.xcconfig) from the main bundle, and the running system.
    public static let running: String = {
        let info = Bundle.main.infoDictionary ?? [:]
        let name = info["CFBundleDisplayName"] as? String ?? info["CFBundleName"] as? String ?? ""
        #if os(tvOS)
            let systemName = "tvOS"
        #else
            let systemName = "macOS"
        #endif
        return string(
            name: name, version: info["CFBundleShortVersionString"] as? String ?? "", systemName: systemName,
            system: ProcessInfo.processInfo.operatingSystemVersion)
    }()

    public static func string(name: String, version: String, systemName: String, system: OperatingSystemVersion)
        -> String
    {
        // A product name is an HTTP token (RFC 9110): no spaces, slashes or brackets.
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "!#$%&'*+-.^_`|~"))
        let product = String(
            String.UnicodeScalarView(name.unicodeScalars.filter { $0.isASCII && allowed.contains($0) }))
        return
            "\(product.isEmpty ? "Browser" : product)/\(version.isEmpty ? "0" : version) (\(systemName) \(system.release))"
    }
}

extension OperatingSystemVersion {
    /// "27.2", or "26.0.1" with a patch.
    fileprivate var release: String {
        let base = "\(majorVersion).\(minorVersion)"
        return patchVersion > 0 ? "\(base).\(patchVersion)" : base
    }
}
