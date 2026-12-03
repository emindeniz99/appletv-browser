//
//  ProfileLeave.swift
//  BrowserCore
//
//  The order in which a browser leaves its profile for another (docs/design/profiles.md,
//  Switching), which `BrowserViewController.leaveProfile` runs step by step. Silence comes first
//  and waits for nothing: every step that waits lets the run loop turn, and while one waited a
//  covering screen that had just closed lifted its suspension and the old page played again
//  (docs/bugs/2026-12-01-profile-switch-old-audio.md).
//

public enum ProfileLeave {
    public enum Step: Hashable, Sendable, CaseIterable {
        /// Every page's media stopped for good, page full screen ended, Read Aloud stopped, the
        /// native player ended without handing its video back. Sends its calls and returns.
        case silence
        /// The screens over the page close; waits for each dismissal.
        case dismissScreens
        /// Each live normal tab's session storage, read from WebKit.
        case readSessionStorage
        /// The session, the library and the store written.
        case save
        /// The Keychain copy of the cookies, read from WebKit's cookie store.
        case backUpCookies
        /// Every tab closes, and WebKit closes its page (`BrowserTab.close`).
        case closeTabs
        /// WebKit's web content processes are told to end, cached and prewarmed ones too, so its GPU
        /// process ends with them and its shader cache can go (`ProcessExit`). The next profile's
        /// pages then compile in a new process and find nothing this profile's pages compiled; a
        /// shared cache let a page time what the previous person's pages compiled. Sends and
        /// returns: the next profile's first web view waits for the GPU process instead, so the
        /// next profile shows at once.
        case endProcesses

        /// Whether the step waits for an answer, so the run loop turns before the next one.
        public var waits: Bool {
            switch self {
            case .silence, .save, .closeTabs, .endProcesses: false
            case .dismissScreens, .readSessionStorage, .backUpCookies: true
            }
        }
    }

    /// The steps, in the order they run.
    public static let steps: [Step] = [
        .silence, .dismissScreens, .readSessionStorage, .save, .backUpCookies, .closeTabs, .endProcesses,
    ]
}
