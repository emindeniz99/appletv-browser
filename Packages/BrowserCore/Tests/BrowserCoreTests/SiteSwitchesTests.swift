import BrowserCore
import Testing

/// THIS SITE's buttons in the menu step a site's choice with one press each; every press must
/// change what the page gets, and the steps must come back round to Default.
@Suite struct SiteSwitchesTests {
    @Test("Request As steps through the agents and skips the one Default already gives")
    func requestAs() {
        var value: UserAgentMode? = nil
        var seen: [UserAgentMode?] = []
        for _ in 0..<4 {
            value = SiteSwitches.next(requestAs: value, fallback: .appleTV)
            seen.append(value)
        }
        #expect(seen == [.iPhone, .iPad, .desktop, nil])
        #expect(SiteSwitches.next(requestAs: nil, fallback: .desktop) == .appleTV)
        #expect(SiteSwitches.next(requestAs: .iPad, fallback: .desktop) == nil)
    }

    @Test("Pop-ups go Default, Block, Allow and back; Autoplay and JavaScript switch")
    func others() {
        #expect(SiteSwitches.next(popups: nil) == .block)
        #expect(SiteSwitches.next(popups: .block) == .allow)
        #expect(SiteSwitches.next(popups: .allow) == nil)
        #expect(SiteSwitches.toggled(autoplay: nil) == false)
        #expect(SiteSwitches.toggled(autoplay: false) == nil)
        #expect(SiteSwitches.toggled(javaScript: nil) == false)
        #expect(SiteSwitches.toggled(javaScript: false) == nil)
    }
}
