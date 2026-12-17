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
//  Each step that waits has a limit. Past it the leave goes on without that answer: a dismissal
//  or a WebKit call that never answered held the switch, and `ProfileSwitch.isSwitching` stayed
//  set, so no later switch, deletion of the open profile or restore could leave the profile
//  either. Going on loses at most a copy that WebKit still holds (the bug file, "The leave's
//  waits", compares this with cancelling the switch).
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

        /// How long the leave waits for the step's answer; nil for a step that waits for nothing.
        /// A non-animated dismissal ends on the next frame, and WebKit hands over a page's session
        /// storage and the store's cookies in milliseconds; the limits are for an answer that never
        /// comes, and together keep a stuck switch under 10 s. The cookie read has the launch
        /// restore's limit (`CookieVault.restoreTimeout`).
        public var limit: Duration? {
            switch self {
            case .silence, .save, .closeTabs, .endProcesses: nil
            case .dismissScreens: .seconds(2)
            case .readSessionStorage, .backUpCookies: .seconds(3)
            }
        }

        /// Whether the step waits for an answer, so the run loop turns before the next one.
        public var waits: Bool { limit != nil }
    }

    /// The steps, in the order they run.
    public static let steps: [Step] = [
        .silence, .dismissScreens, .readSessionStorage, .save, .backUpCookies, .closeTabs, .endProcesses,
    ]

    /// Runs the steps in order through `perform`. A step that waits gets at most `limit(step)`;
    /// past it the leave goes on to the next step and `timedOut` hears which one. Its work is not
    /// cancelled (a UIKit or WebKit callback cannot be interrupted) and may still finish after the
    /// leave, with the next profile active: `timedOut` makes that late answer harmless. A step
    /// that waits for nothing runs in line, so every save and close is done before this returns.
    @MainActor
    public static func run(
        limit: (Step) -> Duration? = \.limit,
        perform: @escaping @MainActor (Step) async -> Void,
        timedOut: @MainActor (Step) -> Void
    ) async {
        for step in steps {
            guard let bound = limit(step) else {
                await perform(step)
                continue
            }
            let work = Task { await perform(step) }
            if await !Deadline.wait(for: work, atMost: bound) { timedOut(step) }
        }
    }
}
