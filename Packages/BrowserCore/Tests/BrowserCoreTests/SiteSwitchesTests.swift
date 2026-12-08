import BrowserCore
import Testing

/// The page menu's Request Desktop Website and Pointer Mode: every press must change what the page
/// gets, and a choice Default already gives is stored as Default.
@Suite struct SiteSwitchesTests {
    @Test("Request Desktop Website switches between the desktop agent and Default, and back")
    func requestDesktop() {
        // Default is the TV's agent: on asks for the desktop page, off goes back to Default.
        #expect(SiteSwitches.toggled(requestDesktop: nil, fallback: .appleTV) == .desktop)
        #expect(SiteSwitches.toggled(requestDesktop: .desktop, fallback: .appleTV) == nil)
        // A site asked as an iPhone gets the desktop page, then Default, not the iPhone again.
        #expect(SiteSwitches.toggled(requestDesktop: .iPhone, fallback: .appleTV) == .desktop)
        // Default is the desktop agent already (Settings, and out of the box): off must bring the
        // mobile page, so it asks as an iPhone. The Apple TV agent, WebKit's own, is a Mac string
        // too, and sites kept serving their desktop page to it
        // (docs/bugs/2026-12-07-request-desktop-off-stays-desktop.md). On again is Default.
        #expect(SiteSwitches.toggled(requestDesktop: nil, fallback: .desktop) == .iPhone)
        #expect(SiteSwitches.toggled(requestDesktop: .iPhone, fallback: .desktop) == nil)
        // A site set to the Apple TV agent in Website Settings shows the switch off; on is Default.
        #expect(SiteSwitches.toggled(requestDesktop: .appleTV, fallback: .desktop) == nil)
        // Default iPad or iPhone: off is Default, whatever the site had.
        #expect(SiteSwitches.toggled(requestDesktop: .desktop, fallback: .iPad) == nil)
        #expect(SiteSwitches.toggled(requestDesktop: .desktop, fallback: .iPhone) == nil)
        // Every press changes whether the site gets the desktop agent.
        for fallback in UserAgentMode.allCases {
            for own in [nil] + UserAgentMode.allCases.map(Optional.some) {
                let before = (own ?? fallback) == .desktop
                let after = (SiteSwitches.toggled(requestDesktop: own, fallback: fallback) ?? fallback) == .desktop
                #expect(before != after, "\(String(describing: own)) over \(fallback)")
                // Off never leaves a Mac string the user did not choose as Default: Apple TV's
                // (WebKit's own, nil) says Macintosh as Desktop's does, so a site would keep its
                // desktop page with the switch off.
                if before {
                    let mode = SiteSwitches.toggled(requestDesktop: own, fallback: fallback) ?? fallback
                    let platform = SafariAgent.navigatorPlatform(for: mode.userAgent(safariVersion: "27.2"))
                    #expect(
                        mode == fallback || (platform != nil && platform != "MacIntel"),
                        "off gave \(mode) over \(fallback)")
                }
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
