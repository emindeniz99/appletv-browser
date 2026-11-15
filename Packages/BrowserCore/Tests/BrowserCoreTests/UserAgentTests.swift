import BrowserCore
import Foundation
import Testing

/// Desktop YouTube needs Media Source, which this WebKit lacks, and tells the user the browser cannot play
/// its videos; the mobile site plays. These tests pin down that YouTube gets the mobile agent by default,
/// that nothing else does, and that an explicit choice of a mobile agent is left alone.
@Suite struct SiteUserAgentTests {
    @Test(
        "YouTube pages get the iPhone agent when the user chose Desktop or Apple TV",
        arguments: [
            "https://www.youtube.com/watch?v=aqz-KE-bpKQ", "https://youtube.com/", "https://m.youtube.com/watch?v=x",
            "https://music.youtube.com/", "https://WWW.YouTube.com./",
        ])
    func youTubeGoesMobile(address: String) throws {
        let url = try #require(URL(string: address))
        #expect(UserAgentMode.desktop.effective(for: url) == .iPhone)
        #expect(UserAgentMode.appleTV.effective(for: url) == .iPhone)
    }

    @Test(
        "Other sites, and hosts that only look like YouTube, keep the user's choice",
        arguments: [
            "https://www.google.com/", "https://notyoutube.com/", "https://youtube.com.evil.example/",
            "https://www.youtube-nocookie.com/embed/x", "about:blank",
        ])
    func otherSitesKeepTheChoice(address: String) throws {
        let url = try #require(URL(string: address))
        #expect(UserAgentMode.desktop.effective(for: url) == .desktop)
        #expect(UserAgentMode.appleTV.effective(for: url) == .appleTV)
    }

    @Test("A user who chose iPad or iPhone keeps it on YouTube too")
    func mobileChoiceStands() throws {
        let url = try #require(URL(string: "https://www.youtube.com/"))
        #expect(UserAgentMode.iPad.effective(for: url) == .iPad)
        #expect(UserAgentMode.iPhone.effective(for: url) == .iPhone)
    }

    @Test("No page at all (the start page) keeps the user's choice")
    func noPage() {
        #expect(UserAgentMode.desktop.effective(for: nil) == .desktop)
    }

    @Test("The mobile agent YouTube gets is an iPhone Safari string")
    func mobileAgentIsIPhone() throws {
        let agent = try #require(UserAgentMode.iPhone.userAgent)
        #expect(agent.contains("iPhone") && agent.contains("Mobile") && agent.contains("Safari"))
    }

    @Test("Modes saved in settings before the move into BrowserCore still load")
    func storedModesLoad() {
        for stored in ["desktop", "iPad", "iPhone", "appleTV"] {
            #expect(UserAgentMode(rawValue: stored) != nil)
        }
    }
}

/// Switching agents mid-navigation must reach the server on the first request, without breaking history
/// or dropping a form's body, and must not loop.
@Suite struct UserAgentSwitchTests {
    private let desktop = UserAgentMode.desktop.userAgent
    private let mobile = UserAgentMode.iPhone.userAgent

    @Test("A link into YouTube is restarted with the new agent, so YouTube serves its mobile page")
    func linkRestarts() {
        #expect(
            SiteUserAgent.decide(current: desktop, wanted: mobile, kind: .linkActivated, httpMethod: "GET")
                == .changeAndRestart)
        #expect(
            SiteUserAgent.decide(current: desktop, wanted: mobile, kind: .other, httpMethod: nil) == .changeAndRestart)
    }

    @Test("Once the agent is right the restarted request goes through, so it cannot loop")
    func restartedRequestPasses() {
        #expect(SiteUserAgent.decide(current: mobile, wanted: mobile, kind: .other, httpMethod: "GET") == .keep)
        #expect(SiteUserAgent.decide(current: nil, wanted: nil, kind: .linkActivated, httpMethod: "GET") == .keep)
    }

    @Test(
        "Back, forward, reload and resubmission change the agent without a restart, which would add history",
        arguments: [NavigationKind.backForward, .reload, .formResubmitted])
    func historyIsNotRestarted(kind: NavigationKind) {
        #expect(SiteUserAgent.decide(current: desktop, wanted: mobile, kind: kind, httpMethod: "GET") == .change)
    }

    /// Measured 2026-11-15: `-[WKWebView customUserAgent]` answers "" when the view sends WebKit's
    /// own agent. Read as a different agent from the Apple TV setting's nil, every page load in
    /// Apple TV mode was cancelled and sent again, forever, and no page ever loaded.
    @Test("WebKit's empty answer is the same agent as nil, so Apple TV mode does not restart every load")
    func emptyIsWebKitsOwn() {
        #expect(SiteUserAgent.decide(current: "", wanted: nil, kind: .other, httpMethod: "GET") == .keep)
        #expect(SiteUserAgent.decide(current: nil, wanted: "", kind: .linkActivated, httpMethod: "GET") == .keep)
        #expect(
            SiteUserAgent.decide(current: "", wanted: mobile, kind: .linkActivated, httpMethod: "GET")
                == .changeAndRestart)
        #expect(
            SiteUserAgent.decide(current: mobile, wanted: nil, kind: .other, httpMethod: "GET") == .changeAndRestart)
    }

    @Test("A POST is never sent twice: the agent changes and the form goes on")
    func postIsNotRestarted() {
        #expect(
            SiteUserAgent.decide(current: mobile, wanted: desktop, kind: .formSubmitted, httpMethod: "POST") == .change)
    }
}

/// The strings must be the ones Safari of the same WebKit sends, or sites treat the browser as another one:
/// until 2026-11-15 they said Safari 18.0 while the engine was Safari 27.2's, an old browser to any site that
/// reads the version. The version follows the system; the parts Safari freezes stay frozen.
@Suite struct SafariAgentTests {
    private func system(_ major: Int, _ minor: Int, _ patch: Int = 0) -> OperatingSystemVersion {
        OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: patch)
    }

    @Test(
        "Safari's version is the system's release, as Safari 26 and later number it",
        arguments: [((27, 2, 0), "27.2"), ((26, 0, 0), "26.0"), ((26, 0, 1), "26.0.1"), ((28, 1, 3), "28.1.3")])
    func versionFollowsTheSystem(release: (Int, Int, Int), expected: String) {
        #expect(SafariAgent.version(of: system(release.0, release.1, release.2)) == expected)
    }

    @Test("The running version is this system's, not a constant")
    func runningIsThisSystem() {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        #expect(SafariAgent.running.hasPrefix("\(os.majorVersion).\(os.minorVersion)"))
        for mode in UserAgentMode.allCases {
            guard let agent = mode.userAgent else { continue }
            #expect(agent.contains("Version/\(SafariAgent.running) "), "\(mode): \(agent)")
            #expect(!agent.contains("Version/18.0"), "\(mode) still claims Safari 18.0")
        }
    }

    /// Mac Safari 27.2's string, character for character: macOS frozen at 10_15_7, WebKit and Safari tokens at
    /// 605.1.15. iPad Safari sends the same by default.
    @Test("Desktop is Mac Safari's string for the running version")
    func desktop() {
        #expect(
            UserAgentMode.desktop.userAgent(safariVersion: "27.2")
                == "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.2 Safari/605.1.15"
        )
    }

    /// iOS 27.2 Safari's strings: the iOS version frozen at 18_7 (measured in the iOS 27.2 simulator), the
    /// real Safari version, the frozen Mobile/15E148 and Safari/604.1.
    @Test("iPhone and iPad are iOS Safari's strings for the running version")
    func mobile() {
        #expect(
            UserAgentMode.iPhone.userAgent(safariVersion: "27.2")
                == "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.2 Mobile/15E148 Safari/604.1"
        )
        #expect(
            UserAgentMode.iPad.userAgent(safariVersion: "27.2")
                == "Mozilla/5.0 (iPad; CPU OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.2 Mobile/15E148 Safari/604.1"
        )
    }

    @Test("Apple TV sends WebKit's own agent")
    func appleTV() {
        #expect(UserAgentMode.appleTV.userAgent(safariVersion: "27.2") == nil)
    }

    /// A page that reads an iPhone in the string and "MacIntel" in navigator.platform sees a browser that lies;
    /// WebKit on tvOS says MacIntel whatever the string (measured 2026-11-15).
    @Test("navigator.platform says what that Safari says for each mode's string")
    func platform() {
        #expect(SafariAgent.navigatorPlatform(for: UserAgentMode.iPhone.userAgent) == "iPhone")
        #expect(SafariAgent.navigatorPlatform(for: UserAgentMode.iPad.userAgent) == "iPad")
        #expect(SafariAgent.navigatorPlatform(for: UserAgentMode.desktop.userAgent) == "MacIntel")
        #expect(SafariAgent.navigatorPlatform(for: UserAgentMode.appleTV.userAgent) == nil)
        #expect(SafariAgent.navigatorPlatform(for: "") == nil)
    }
}

/// The app's own requests say what they are: the app, its version and the system, never Safari, so a server
/// such as GitHub's API can tell them from the pages a person browses.
@Suite struct AppAgentTests {
    private let tvOS272 = OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 0)

    @Test("The app's name, its version from Version.xcconfig and the system")
    func honest() {
        let agent = AppAgent.string(name: "Web Browser", version: "0.1.0", systemName: "tvOS", system: tvOS272)
        #expect(agent == "WebBrowser/0.1.0 (tvOS 27.2)")
        #expect(!agent.contains("Safari") && !agent.contains("Mozilla"))
    }

    /// Every app-side fetch goes through this configuration (`CappedFetch`); without the header
    /// URLSession sends CFNetwork's default, which names the target and build number instead.
    @Test("The app's shared session configuration sends the app's agent")
    func sharedSessionSendsIt() {
        let headers = URLSessionConfiguration.browserEphemeral(resourceTimeout: 10).httpAdditionalHeaders
        #expect(headers?["User-Agent"] as? String == AppAgent.running)
        let os = ProcessInfo.processInfo.operatingSystemVersion
        #expect(AppAgent.running.hasSuffix(" \(SafariAgent.version(of: os)))"), "\(AppAgent.running)")
        #expect(!AppAgent.running.contains("Safari") && !AppAgent.running.contains("CFNetwork"))
    }

    @Test("A name with characters a header token cannot carry keeps only the ones it can")
    func token() {
        let agent = AppAgent.string(name: "Tarayıcı (TV)/2", version: "1.2.3", systemName: "tvOS", system: tvOS272)
        #expect(agent == "TaraycTV2/1.2.3 (tvOS 27.2)")
        #expect(AppAgent.string(name: "", version: "", systemName: "tvOS", system: tvOS272) == "Browser/0 (tvOS 27.2)")
    }
}
