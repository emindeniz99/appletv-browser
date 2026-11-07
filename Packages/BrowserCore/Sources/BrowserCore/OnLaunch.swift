//
//  OnLaunch.swift
//  BrowserCore
//
//  What the browser opens with: the tabs of the last session, or one tab on the home page (the
//  Start Page when no home page is set). Stored in the old Restore Tabs on Launch switch's key,
//  so a TV that had the switch off keeps opening on the home page.
//

public enum OnLaunch: String, CaseIterable, Sendable {
    case lastSession
    case homePage

    /// The default for a new install.
    public static let `default` = OnLaunch.lastSession

    /// The choice the old switch's value stands for.
    public init(restoresSession: Bool) {
        self = restoresSession ? .lastSession : .homePage
    }

    /// The value written to the old switch's key.
    public var restoresSession: Bool { self == .lastSession }
}
