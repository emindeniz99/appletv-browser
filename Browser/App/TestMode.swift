//
//  TestMode.swift
//  Browser
//
//  Launch arguments that only testing passes (docs/testing.md). Nothing in the app's own UI sets
//  them, and a normal launch has none.
//
//  Every testing flag is read here (scripts/lint/launch-flags.py), so the distribution build
//  (docs/testing.md, The distribution build) leaves this file out and compiles
//  TestModeDistribution.swift in its place: the same names, each with its normal value, and no
//  flag's name anywhere in the binary. A new flag needs its value there too, or that build stops.
//

import BrowserCore
import BrowserRemote
import Foundation

enum TestMode {
    /// `-WBTestPrivate YES`: pages opened from outside (`appletvbrowser://open`) open in a new
    /// private tab, userscripts run in private tabs whatever their switch says, and
    /// `-WBPageProbe` reads private tabs too. For checks on the owner's Apple TV that must
    /// leave no history, tabs or stored values behind.
    static let privateTabs = LaunchArguments.current.bool("WBTestPrivate")

    /// `-WBProfile <id>`: opens that profile at launch without the picker (and without its PIN),
    /// made with a test name when no profile has the id; `default` is the default profile and
    /// `guest` Guest. For tests that keep two profiles' data apart (docs/testing.md).
    static let profile = LaunchArguments.current.string("WBProfile")

    /// `-WBReducedResourceUsage YES`: the app behaves as while the system prefers reduced resource
    /// usage (`SystemResources`), which nothing known turns on for a simulator or an Apple TV.
    static let reducedResourceUsage = LaunchArguments.current.bool("WBReducedResourceUsage")

    /// `-WBAppearance light|dark|system`: the windows draw Light or Dark for this launch, whatever the
    /// system's appearance, so tests and design checks see one appearance (`system` is the default
    /// since design stage 7 part B; docs/testing.md).
    static let appearance = LaunchArguments.current.string("WBAppearance").flatMap(
        AppearanceChoice.init(rawValue:))

    /// `-WBTestSiriOnReturn start|private|<address>`: a second after each return to the front, the
    /// app runs that Siri command (Go to Start Page, New Private Tab, Open Website) as an intent
    /// does (`SiriRouter.run`), so a UI test can check that it waits behind the locked picker
    /// (`ProfileTests.testSiriWaitsForThePIN`): XCUITest on tvOS cannot speak to Siri. Read from the
    /// launch's own arguments, never from stored defaults.
    static let siriOnReturn: SiriCommand? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-WBTestSiriOnReturn"), index + 1 < arguments.count else {
            return nil
        }
        switch arguments[index + 1] {
        case "start": return .startPage
        case "private": return .newPrivateTab
        case let address: return URL(string: address).map(SiriCommand.open)
        }
    }()

    /// `-WBTestSlowSwitch <seconds>`: a profile switch waits that long before it saves the old
    /// profile's tabs (below 3, that step's limit), so a UI test can act while a profile is left.
    static let slowSwitch: Double? = LaunchArguments.current.string("WBTestSlowSwitch").flatMap(Double.init)

    /// `-WBTestSwitchLink <address>`: with `-WBTestSlowSwitch`, opens the address during that wait,
    /// as a Top Shelf tile does: XCUITest on tvOS cannot open a link in the app. Without it, opens the
    /// address each time the app returns to the front.
    static let switchLink = LaunchArguments.current.string("WBTestSwitchLink").flatMap(URL.init(string:))

    /// `-WBTestDeleteLink <address>`: when a profile's deletion is asked for, opens the address one turn
    /// of the main queue later, as a Top Shelf tile does, where what a phone sent right behind its
    /// Delete runs too. Two messages cannot be timed that closely from a test.
    static let deleteLink = LaunchArguments.current.string("WBTestDeleteLink").flatMap(URL.init(string:))

    /// `-WBTestICloudDelete YES` or `<profile id>`: each return to the front acts as if iCloud said that
    /// another Apple TV deleted the open profile, or that one; a simulator has no second TV.
    static let iCloudDelete = LaunchArguments.current.string("WBTestICloudDelete")

    /// `-WBTestSlowDeletion <seconds>`: deleting a profile for good waits that long before WebKit removes
    /// its website data, so a UI test can choose the profile meanwhile.
    static let slowDeletion: Double? = LaunchArguments.current.string("WBTestSlowDeletion").flatMap(Double.init)

    /// `-WBTestDownAsSwipe YES`: the Down press over the raised toolbar goes to the focus engine, as
    /// a touch-surface swipe down does, so a UI test reaches the strip under the toolbar
    /// (`ToolbarDownCatcher`): XCUIRemote cannot swipe.
    static let downAsSwipe = LaunchArguments.current.bool("WBTestDownAsSwipe")

    /// `-WBThirdPartyProbe YES`: at the first web view, compiles the two ways of Third-Party
    /// Requests (a small list per choice, and one list for every site with `if-domain`) at a few
    /// sizes in a store of its own, logs each compile time, and deletes the store (C26's numbers,
    /// docs/engine.md, Third-party requests).
    static let thirdPartyProbe = LaunchArguments.current.bool("WBThirdPartyProbe")

    /// `-WBTestTabs <n>`: at launch, new tabs (start pages) until the side the launch opened on has
    /// n, the last one current; private ones with `-WBTestPrivate`. For UI tests of a long All Tabs
    /// (`AllTabsTests`): XCUIRemote opens a few tabs a minute. 0 without the flag.
    static let tabs = LaunchArguments.current.integer("WBTestTabs")

    /// `-WBTestTabPages icons|pictures`: the tabs `-WBTestTabs` adds hold a page of their own
    /// (`site<n>.example`, not loaded until chosen) instead of the start page, as restored tabs do:
    /// `icons` shows the site's colour and icon on their cards, `pictures` gives each a 640 × 360
    /// page picture as a visited tab has. For measuring a long All Tabs.
    static let tabPages = LaunchArguments.current.string("WBTestTabPages")

    /// `-WBIdleTabSeconds <n>`: a tab unseen this many seconds gives up its engine, instead of
    /// five minutes (`IdleTabs.limit`), so a check need not wait.
    static let idleTabSeconds: TimeInterval? = {
        let value = LaunchArguments.current.double("WBIdleTabSeconds")
        return value > 0 ? value : nil
    }()

    /// `-WBPointerIdleSeconds <n>`: Hide Pointer When Idle fades the pointer after `n` seconds,
    /// instead of five (`PointerIdle.delay`), so a check need not wait.
    static let pointerIdleSeconds: TimeInterval? = {
        let value = LaunchArguments.current.double("WBPointerIdleSeconds")
        return value > 0 ? value : nil
    }()

    /// `-WBTestGamepad <script>`: a made-up game controller (`GamepadScript`) stands in for a real
    /// one, its script starting once the first page has loaded, for the UI tests of C2 and C46: the
    /// simulator passes no controller on (docs/testing.md). Read from the arguments, not
    /// UserDefaults. A script that does not parse gives no controller, and the test's checks
    /// fail on a pointer that never moved.
    static let gamepadScript = LaunchArguments.current.values("WBTestGamepad").first.flatMap(GamepadScript.init)

    /// `-WBTestFreshUpdates YES`: the update check starts this launch from nothing (no request
    /// made, nothing shown or skipped), as on a new install, so each UI test of it starts the same
    /// (`UpdateCheckTests`).
    static let freshUpdates = LaunchArguments.current.bool("WBTestFreshUpdates")

    /// `-WBTestNoRemoteGuide YES`: the first launch's guide to the remote (`FirstLaunchGuide`) does
    /// not show and is not marked shown. Every test launch passes it (BrowserUITests/TestLaunch.swift,
    /// scripts/test-launch.mts), since the guide would take a fresh install's first press; the test
    /// of the guide passes `NO` after them, and the last value wins.
    static let noRemoteGuide = LaunchArguments.current.bool("WBTestNoRemoteGuide")

    /// `-WBWebGPU YES`: WebKit's WebGPU feature on in every web view of this launch, a probe of
    /// whether pages can draw with it on tvOS (C53; docs/engine.md, WebGPU).
    static let webGPU = LaunchArguments.current.bool("WBWebGPU")

    /// `-WBTestNoColorFilter YES`: Dark Pages acts as on a WebKit without the colour filter and
    /// inverts pages instead (`DarkPagesStyle`), so the fallback can be tested where the filter is.
    static let noColorFilter = LaunchArguments.current.bool("WBTestNoColorFilter")

    /// `-WBTestNoUserStyleSheets YES`: the app acts as on a WebKit without `_WKUserStyleSheet`
    /// (`WebKitRuntime.userStyleSheet`): no site rules, no block-list CSS, Dark Pages inverts.
    static let noUserStyleSheets = LaunchArguments.current.bool("WBTestNoUserStyleSheets")

    /// `-WBScrollEdgeEffect YES`: the probe of the scroll edge effect under the toolbar.
    static let scrollEdgeEffect = LaunchArguments.current.bool("WBScrollEdgeEffect")

    /// `-WBProfilePIN <4 digits>` with `-WBProfile <id>`: that profile gets this PIN at launch (`none`
    /// removes it, so a run an interruption left with a PIN starts clean), for
    /// checks of a profile with a PIN that cannot set one through Edit Profile (e2e-secure's
    /// per-session lock). Never the default profile.
    static let profilePIN = LaunchArguments.current.string("WBProfilePIN")

    /// `-WBProfileLockSeconds <n>`: a profile with a PIN locks after the app was away this many
    /// seconds, whatever Lock After says, so a UI test need not wait 5 minutes.
    static let profileLockSeconds: TimeInterval? = {
        let value = LaunchArguments.current.double("WBProfileLockSeconds")
        return value > 0 ? value : nil
    }()

    /// `-WBTestSleepSeconds <n>`: every return from the background counts as if the Apple TV slept
    /// `n` seconds while the app was away (the continuous clock moves on that much more than the
    /// uptime; `ProfileLock`), for the UI test that a sleep locks the profile: a simulator never
    /// sleeps. It can only make a profile lock, never keep one open.
    static let sleepSeconds: TimeInterval? = {
        let value = LaunchArguments.current.double("WBTestSleepSeconds")
        return value > 0 ? value : nil
    }()

    /// `-WBTestTimeScale <factor>` with a valid `-WBPhoneRemoteSecret`: the remote's and the
    /// profiles' waits (the code's rotation and graces, a shared link's question and queue, the
    /// typed code's approval, the PIN pad's waits, Lock After, the auto-answers) at that fraction
    /// of their length, so the end-to-end checks need not sit through them (`TestTimeScale` in
    /// BrowserCore); 1 in every other launch.
    static let timeScale = TestTimeScale.factor(
        argument: LaunchArguments.current.string("WBTestTimeScale"), isTestLaunch: PhoneRemote.hasTestSecret)

    /// `-WBTestPurgeCaches YES`: deletes everything in `Library/Caches` and `tmp` at launch, before
    /// anything opens a file there, as tvOS may while the app is not running (docs/storage.md, What
    /// a purge takes). For the UI test that history and tabs survive it, and for trying the same
    /// on the TV. Returns how many items went, or nil when not asked.
    static func purgeCachesIfAsked() -> Int? {
        guard LaunchArguments.current.bool("WBTestPurgeCaches") else { return nil }
        let files = FileManager.default
        let folders: [URL] = files.urls(for: .cachesDirectory, in: .userDomainMask) + [files.temporaryDirectory]
        var removed = 0
        for folder in folders {
            for item in (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
                if (try? files.removeItem(at: item)) != nil { removed += 1 }
            }
        }
        return removed
    }

    /// `-WBTestSidebar narrow`: the sidebar opens at the narrow width, to compare with the wide one
    /// on the TV in stage 7 (DESIGN.md, Layout); `wide` is the default anyway.
    static let sidebar = LaunchArguments.current.string("WBTestSidebar").flatMap(SidebarWidth.init(rawValue:))

    /// `-WBLogPresses YES`: every remote press the window sees, the Siri Remote's Play/Pause and
    /// Select as GameController reports them, and what the browser did with Play/Pause, go to the
    /// diagnostics log (`PressLog`). Buttons and times only, nothing of the page.
    static let logPresses = LaunchArguments.current.bool("WBLogPresses")

    /// `-WBTestMove favorites|bookmarks|sidebar`: Move starts on the start page's first favourite,
    /// on the first tile of Bookmarks' own section, or on the current tab's row in the sidebar, when
    /// it shows: XCUIRemote's long press does not open a held menu (docs/testing.md, Focus tests in
    /// the simulator).
    static let move = LaunchArguments.current.string("WBTestMove")

    /// `-WBTestBookmarks <n>`: at launch, bookmarks that are not favourites
    /// (`https://bookmark<i>.example/`, 1 to n) are added where missing, so Bookmarks' own section
    /// has tiles to move. 0 without the flag.
    static let bookmarks = LaunchArguments.current.integer("WBTestBookmarks")

    /// `-WBTestWebApp <address>`: at launch, a favourite of the address marked Open as App is put
    /// first where missing (C32), as the tile's held menu would mark it: XCUIRemote's long press
    /// does not open a held menu. Nil without the flag.
    static let webApp = LaunchArguments.current.string("WBTestWebApp").flatMap(URL.init(string:))

    /// `-WBTestLaunchWebApp YES`: with `-WBTestWebApp`, On Launch is set to that app, so the next
    /// launch opens it in front of the session's tabs.
    static let launchWebApp = LaunchArguments.current.bool("WBTestLaunchWebApp")

    /// `-WBTestHistory YES`: at launch, a visit to `https://visit<i>.example/` now and 1, 3, 6, 30
    /// and 200 days ago, so History has a row in each of its groups (`HistoryPeriod`). Not older:
    /// Remove History Items drops a visit past one year by default.
    static let history = LaunchArguments.current.bool("WBTestHistory")

    /// `-WBLocalOnly YES`: pages, frames and userscript requests reach only this machine
    /// (loopback addresses and `localhost`). The monkey test passes it so random presses never
    /// open a real site (docs/testing.md#monkey-test).
    static let localOnly = LaunchArguments.current.bool("WBLocalOnly")

    /// Whether `url` may load under `-WBLocalOnly`: always without it; with it, only loopback
    /// hosts and the app's own schemes (`about:`, `data:`, `blob:` have no host).
    static func allows(_ url: URL?) -> Bool {
        guard localOnly, let url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return true
        }
        let host = (url.host() ?? "").lowercased()
        return host == "localhost" || host == "::1" || host == "[::1]" || host.hasPrefix("127.")
    }

    /// `-WBTestAdvancedRules '<rule>'`, once per rule: a filter rule in uBO or AdGuard syntax
    /// added to the block lists' advanced rules for this launch, through the same converter, for
    /// the test pages that need a scriptlet or cosmetic rule no list has for the test server
    /// (docs/test-pages.md). Read from the process arguments: through UserDefaults a value
    /// starting with `(` would be parsed as a property list.
    static let advancedRules: [String] = {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.indices.compactMap { index in
            arguments[index] == "-WBTestAdvancedRules" && index + 1 < arguments.count ? arguments[index + 1] : nil
        }
    }()

    /// `-WBOpenURL <address>`: opens the page at launch, for UI tests: XCUITest on tvOS has no way
    /// to open a URL in the app.
    static let openURL = LaunchArguments.current.string("WBOpenURL").flatMap { URL(string: $0) }

    /// `-WBTestAppOpener YES`: a fake stands in for opening another app (`AppOpener`).
    static let fakeAppOpener = LaunchArguments.current.bool("WBTestAppOpener")

    /// `-WBTestSponsorBlock <address>`: Skip Sponsored Segments asks this server (the test
    /// server's stub API) instead of SponsorBlock's, and a page on its host and port with
    /// `?v=<id>` counts as a YouTube video page (`SponsorBlockLookup`).
    static let sponsorBlockServer = LaunchArguments.current.string("WBTestSponsorBlock")

    /// `-WBScriptMediaPause YES`: media pauses with a script even on a WebKit that can suspend it
    /// (`BrowserTab.suspendMedia`, `BrowserWebView.pauseAllMedia`), for testing that path.
    static let scriptMediaPause = LaunchArguments.current.bool("WBScriptMediaPause")

    /// `-WBScaleZoom YES`: page zoom with CSS `zoom` instead of WebKit's view scale (`ZoomStyle`).
    static let scaleZoom = LaunchArguments.current.bool("WBScaleZoom")

    /// `-WBPageProbe '<expression>'`: logs the expression's value, evaluated in the page's world
    /// `-WBPageProbeDelay` seconds after a normal tab (or, with `-WBTestPrivate`, a private one)
    /// finishes loading a page (`BrowserTab`). Read from the arguments, not UserDefaults, which
    /// parses a value starting with "(" as a plist.
    static let pageProbe = LaunchArguments.current.values("WBPageProbe").first
    static let pageProbeDelay = LaunchArguments.current.double("WBPageProbeDelay")

    /// `-WBBlocklistExpiry <seconds>`: shortens every block list refresh interval for testing.
    static let blocklistExpiry: TimeInterval? = {
        let seconds = LaunchArguments.current.double("WBBlocklistExpiry")
        return seconds > 0 ? seconds : nil
    }()

    /// `-WBUpdateFeedURL <address>`: the update check's feed for this launch in place of the
    /// build's (`UpdateChecker.feed`); an empty one turns the check off.
    static let updateFeedURL = LaunchArguments.current.string("WBUpdateFeedURL")

    /// `-WBHistoryMergeAt <n>`: history merges hot into cold at n pages (`StoreSetup`); 0 without
    /// it.
    static let historyMergeAt = LaunchArguments.current.integer("WBHistoryMergeAt")

    /// The Now Playing trials (docs/bugs/2026-11-08-control-center-no-audio.md):
    /// `-WBAppNowPlaying YES` (`AppNowPlaying`), `-WBNowPlayingSession YES` with it,
    /// `-WBExclusiveAudio YES` (`PageMediaCenter`) and `-WBNativeSessionActive YES` (the native
    /// player).
    static let appNowPlaying = LaunchArguments.current.bool("WBAppNowPlaying")
    static let nowPlayingSession = LaunchArguments.current.bool("WBNowPlayingSession")
    static let exclusiveAudio = LaunchArguments.current.bool("WBExclusiveAudio")
    static let nativeSessionActive = LaunchArguments.current.bool("WBNativeSessionActive")

    /// The phone remote's test launch (`PhoneRemote`, docs/testing.md): `-WBPhoneRemoteSecret`,
    /// the test phone's credential as base64url, turns the remote on for the launch; with it,
    /// `-WBAgentAccess YES` (agent access), `-WBPhoneRemoteCode` (the first code's secret),
    /// `-WBPhoneRemoteTransferSeconds`, `-WBPhoneRemoteSessionUnlocked YES` and the auto-answers
    /// `-WBPhoneRemoteAutoApprove` and `-WBPhoneRemoteAutoShare`. Each is the first value given.
    static let phoneRemoteSecret = first("WBPhoneRemoteSecret")
    static let agentAccess = ["YES", "1", "true"].contains(first("WBAgentAccess") ?? "")
    static let phoneRemoteCode = first("WBPhoneRemoteCode")
    static let phoneRemoteTransferSeconds = first("WBPhoneRemoteTransferSeconds").flatMap(Double.init)
    static let phoneRemoteSessionUnlocked = first("WBPhoneRemoteSessionUnlocked") == "YES"
    static let phoneRemoteAutoApprove = first("WBPhoneRemoteAutoApprove") ?? ""
    static let phoneRemoteAutoShare = first("WBPhoneRemoteAutoShare") ?? ""

    /// `-WBOpenOnTVShortcutURL` and `-WBRemoteLoaderURL`: the Open on TV Shortcut's link and the
    /// public loader for this launch, in place of the build's (`PhoneRemote`).
    static let shortcutURL = first("WBOpenOnTVShortcutURL")
    static let remoteLoaderURL = first("WBRemoteLoaderURL")

    /// `-WBRemotePortBase <n>`, or the same key in a pool simulator's global defaults: the
    /// remote's ports start at n (`RemotePorts`). Nil on the TV.
    static var remotePortBase: Int? { RemotePorts.base(UserDefaults.standard.object(forKey: RemotePorts.key)) }

    /// The first value given for `name`, as the phone remote has always read its flags.
    private static func first(_ name: String) -> String? {
        LaunchArguments.current.values(name).first
    }

    /// `-WBTestEndPage <seconds>`: the process of the launch's first page ends that long after its web
    /// view was made, as one that ran out of memory does (`PagePixels`, `PagePixelsUITests`).
    static let endPageAfter = LaunchArguments.current.double("WBTestEndPage")

    /// `-WBFrameProbe YES`: every frame of a normal tab (and, with `-WBTestPrivate`, of a
    /// private one) reports what it does with media to the diagnostics log (`FrameProbe` in
    /// BrowserCore), for diagnosing a site whose player will not start.
    static let frameProbe = LaunchArguments.current.bool("WBFrameProbe")

    /// `-WBWebKitFullscreen YES`: the probe of WebKit's own video full screen
    /// (docs/research/2026-12-13-webkit-video-fullscreen.md). The video shim leaves a video's
    /// `webkitEnterFullscreen` and its full-screen getters to WebKit, and `WebKitFullscreenProbe`
    /// logs what WebKit builds. Off by default; never in a release.
    static let webKitFullscreen = LaunchArguments.current.bool("WBWebKitFullscreen")

    /// `-WBMediaAddressLog YES`: the native player's loader logs every address it handles and
    /// each playlist's first lines in full (`PlaybackRequestRules.logsAddresses`), for a stream
    /// that plays with Check Video Streams off and not with it on.
    static let mediaAddressLog = LaunchArguments.current.bool("WBMediaAddressLog")

    /// `-WBMuteMedia YES`: a silent launch, for checks on an Apple TV in someone's home: every web view
    /// is muted through WebKit's page mute before its first load (the page still sees its media
    /// unmuted), and the native player and Read Aloud make no sound. Nothing is stored. The log's
    /// `Mute flag:` lines say what was muted. Now Playing, Control Center and the audio session may
    /// differ while muted: check those without the flag.
    static let muteMedia = LaunchArguments.current.bool("WBMuteMedia")

    /// `-WBPlayerPause N`: the native player pauses itself 8 s after its first picture, for N
    /// seconds, then plays again, as a viewer's Play/Pause would. The simulator's remote does not
    /// pause a live stream in AVKit's player, and the live window test needs a pause
    /// (`PlaybackHardening.testALiveStreamResumesAtItsLiveEdge`). 0, the default, never pauses.
    static let playerPause = LaunchArguments.current.double("WBPlayerPause")

    /// Whether Safari's Develop menu on the Mac may inspect the pages: always in a Debug build,
    /// and with `-WBInspectable YES` in a Release one.
    static var inspectable: Bool {
        #if DEBUG
            true
        #else
            LaunchArguments.current.bool("WBInspectable")
        #endif
    }
}
