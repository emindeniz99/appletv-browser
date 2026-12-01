import BrowserCore
import Testing

/// The order in which a browser leaves its profile (docs/design/profiles.md, Switching). The owner
/// heard the old profile's sound after a switch: the leave closed the picker and then waited for
/// the session storage and the cookie copy, the next frame lifted the picker's suspension, and the
/// old page played on (docs/bugs/2026-12-01-profile-switch-old-audio.md).
@Suite struct ProfileLeaveTests {

    @Test("Silence comes first, before anything that waits")
    func silenceFirst() {
        // Any wait lets the run loop turn: a screen that closed lifts its suspension, a page's own
        // script or a remote command plays again. Nothing may come before the silence.
        #expect(ProfileLeave.steps.first == .silence)
        #expect(ProfileLeave.steps.prefix { !$0.waits }.contains(.silence))
    }

    @Test("The tabs close last: the saves read the live pages first")
    func tabsCloseLast() {
        // Session storage and the cookie copy are read from WebKit through the old pages and their
        // store; closed first, they would save nothing.
        #expect(ProfileLeave.steps.last == .closeTabs)
        for step in [ProfileLeave.Step.readSessionStorage, .save, .backUpCookies] {
            #expect(ProfileLeave.steps.contains(step), "\(step)")
        }
    }

    @Test("Each step runs once")
    func eachStepOnce() {
        #expect(Set(ProfileLeave.steps).count == ProfileLeave.steps.count)
        #expect(Set(ProfileLeave.steps) == Set(ProfileLeave.Step.allCases))
    }

    @Test("The steps that wait are the ones that cross to WebKit, UIKit or the Keychain")
    func whatWaits() {
        // A step marked as not waiting that does wait would let a later edit put it before the
        // silence and pass the first test.
        #expect(!ProfileLeave.Step.silence.waits)
        #expect(ProfileLeave.Step.dismissScreens.waits)
        #expect(ProfileLeave.Step.readSessionStorage.waits)
        #expect(ProfileLeave.Step.backUpCookies.waits)
    }
}
