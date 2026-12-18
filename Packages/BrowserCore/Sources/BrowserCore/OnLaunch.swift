//
//  OnLaunch.swift
//  BrowserCore
//
//  What the browser opens with: the tabs of the last session, one tab on the home page (the Start
//  Page when no home page is set), or the last session with a favourite that opens as an app in
//  front (C32). The switch between the first two is stored in the old Restore Tabs on Launch
//  switch's key, so a TV that had the switch off keeps opening on the home page; the app is a
//  bookmark's id in a key of its own (`settings.launchApp`).
//

import Foundation

public enum OnLaunch: Hashable, Sendable {
    case lastSession
    case homePage
    /// The last session's tabs, and this favourite's app in front of them: its own tab when the
    /// session has one, a new one otherwise (`WebApp`). The tabs stay, as with Last Session: an
    /// app that took the place of every tab at each launch would lose them.
    case app(UUID)

    /// The default for a new install.
    public static let `default` = OnLaunch.lastSession

    /// The choices every profile has; Settings adds one for each favourite that opens as an app.
    public static let fixed: [OnLaunch] = [.lastSession, .homePage]

    /// Settings' choices: the fixed two, then one per app favourite in the favourites' order.
    public static func choices(apps: [UUID]) -> [OnLaunch] { fixed + apps.map(OnLaunch.app) }

    /// The choice the stored switch and app stand for. An app that is not one of `apps` any more
    /// (deleted, no longer a favourite, Open as App turned off) reads as Last Session, which is
    /// what launch then does: nothing points at a bookmark that is gone.
    public init(restoresSession: Bool, app: UUID? = nil, apps: Set<UUID> = []) {
        if restoresSession, let app, apps.contains(app) {
            self = .app(app)
        } else {
            self = restoresSession ? .lastSession : .homePage
        }
    }

    /// The value written to the old switch's key.
    public var restoresSession: Bool { self != .homePage }

    /// The value written to `settings.launchApp`: the app's id, or nil for the other two.
    public var app: UUID? {
        if case .app(let id) = self { return id }
        return nil
    }

    /// The choice on the phone's wire: "lastSession", "homePage" or "app:" and the bookmark's id.
    public var rawValue: String {
        switch self {
        case .lastSession: "lastSession"
        case .homePage: "homePage"
        case .app(let id): Self.appPrefix + id.uuidString
        }
    }

    public init?(rawValue: String) {
        switch rawValue {
        case "lastSession": self = .lastSession
        case "homePage": self = .homePage
        default:
            guard rawValue.hasPrefix(Self.appPrefix),
                let id = UUID(uuidString: String(rawValue.dropFirst(Self.appPrefix.count)))
            else { return nil }
            self = .app(id)
        }
    }

    private static let appPrefix = "app:"
}
