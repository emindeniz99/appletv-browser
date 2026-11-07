import Testing

@testable import BrowserCore

/// On Launch replaces the Restore Tabs on Launch switch and keeps its stored value, so a TV whose
/// owner had turned the switch off must still open on the home page, and a new install must keep
/// opening the last session's tabs.
@Suite struct OnLaunchTests {
    @Test("A new install opens the last session")
    func defaultIsLastSession() {
        #expect(OnLaunch.default == .lastSession)
        #expect(OnLaunch.default.restoresSession)
    }

    @Test("The old switch's value maps to the same behaviour, both ways")
    func oldSwitch() {
        #expect(OnLaunch(restoresSession: true) == .lastSession)
        #expect(OnLaunch(restoresSession: false) == .homePage)
        for choice in OnLaunch.allCases {
            #expect(OnLaunch(restoresSession: choice.restoresSession) == choice)
        }
    }
}
