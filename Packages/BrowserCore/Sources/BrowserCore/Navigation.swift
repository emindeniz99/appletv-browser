//
//  Navigation.swift
//  BrowserCore
//
//  Rules for the navigations the web engine asks about.
//

import Foundation

/// Why a navigation started, from WebKit's `WKNavigationType`.
public enum NavigationKind: Equatable, Sendable {
    case linkActivated, formSubmitted, backForward, reload, formResubmitted, other

    /// `webKitValue` is the raw `WKNavigationType`: 0 link, 1 form, 2 back/forward, 3 reload,
    /// 4 form resubmission, -1 other. Values WebKit may add later count as `other`.
    public init(webKitValue: Int) {
        switch webKitValue {
        case 0: self = .linkActivated
        case 1: self = .formSubmitted
        case 2: self = .backForward
        case 3: self = .reload
        case 4: self = .formResubmitted
        default: self = .other
        }
    }

    /// The user (or the page on the user's behalf) chose a new page, rather than moving
    /// through history or reloading.
    public var isUserNavigation: Bool { self == .linkActivated || self == .formSubmitted }
}

/// Where a navigation would load, from `WKNavigationAction.targetFrame`.
public enum NavigationTarget: Equatable, Sendable {
    case mainFrame, subframe
    /// No frame: the page asked for a new window (`target=_blank`, `window.open`). WebKit then
    /// asks the UI delegate for a web view; the current tab's page does not change.
    case newWindow

    /// `targetFrameIsMain` is the target frame's `isMainFrame`, or nil when the action has no
    /// target frame.
    public init(targetFrameIsMain: Bool?) {
        switch targetFrameIsMain {
        case .some(true): self = .mainFrame
        case .some(false): self = .subframe
        case .none: self = .newWindow
        }
    }
}

public enum NavigationPolicy {
    /// Schemes a page may navigate to. Others (tel:, mailto:, itms-apps:, app links) have
    /// nothing to open them on Apple TV, so the navigation is cancelled. `file:` is refused too:
    /// the browser shows no local files, and a page or link must not open the app's own.
    public static let allowedSchemes: Set<String> = ["http", "https", "about", "data", "blob"]

    public static func allows(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return allowedSchemes.contains(scheme)
    }
}

public enum LoadError {
    /// Load failures that are not worth showing: a load cancelled by a redirect, a new
    /// navigation or the user (`NSURLErrorCancelled`), WebKit's "frame load interrupted" (102,
    /// after a cancelled policy decision) and "plug-in handled load" (204, a media file the
    /// engine plays itself).
    public static func isSilent(domain: String, code: Int) -> Bool {
        switch domain {
        case NSURLErrorDomain: return code == NSURLErrorCancelled
        case "WebKitErrorDomain": return code == 102 || code == 204
        default: return false
        }
    }
}
