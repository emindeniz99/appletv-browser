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

    @Test("Request Desktop Website switches between the desktop agent and Default, and back")
    func requestDesktop() {
        // Default is the TV's agent: on asks for the desktop page, off goes back to Default.
        #expect(SiteSwitches.toggled(requestDesktop: nil, fallback: .appleTV) == .desktop)
        #expect(SiteSwitches.toggled(requestDesktop: .desktop, fallback: .appleTV) == nil)
        // A site asked as an iPhone gets the desktop page, then Default, not the iPhone again.
        #expect(SiteSwitches.toggled(requestDesktop: .iPhone, fallback: .appleTV) == .desktop)
        // Default is the desktop agent already (Settings): off must change the page, so it asks
        // as an Apple TV; on again is Default.
        #expect(SiteSwitches.toggled(requestDesktop: nil, fallback: .desktop) == .appleTV)
        #expect(SiteSwitches.toggled(requestDesktop: .appleTV, fallback: .desktop) == nil)
        // Every press changes whether the site gets the desktop agent.
        for fallback in UserAgentMode.allCases {
            for own in [nil] + UserAgentMode.allCases.map(Optional.some) {
                let before = (own ?? fallback) == .desktop
                let after = (SiteSwitches.toggled(requestDesktop: own, fallback: fallback) ?? fallback) == .desktop
                #expect(before != after, "\(String(describing: own)) over \(fallback)")
            }
        }
    }

    @Test("Pointer Mode keeps a choice for the site, unless Default already gives it")
    func pointerMode() {
        #expect(SiteSwitches.chosen(pointer: .smartFocus, fallback: .pointer) == .smartFocus)
        #expect(SiteSwitches.chosen(pointer: .clicksOnly, fallback: .pointer) == .clicksOnly)
        #expect(SiteSwitches.chosen(pointer: .pointer, fallback: .pointer) == nil)
    }
}
