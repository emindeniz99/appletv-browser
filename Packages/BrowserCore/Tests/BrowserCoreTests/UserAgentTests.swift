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
