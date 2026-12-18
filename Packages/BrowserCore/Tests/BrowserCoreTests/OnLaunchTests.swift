import Foundation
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
        for choice in OnLaunch.fixed {
            #expect(OnLaunch(restoresSession: choice.restoresSession) == choice)
        }
    }

    /// An app keeps the session's tabs (the switch stays on) and names its bookmark, so launch
    /// can put it in front; a stored id whose favourite stopped being an app must not leave
    /// launch pointing at nothing.
    @Test("An app reads back while it is an app, and falls back to Last Session once it is not")
    func app() {
        let id = UUID()
        let choice = OnLaunch.app(id)
        #expect(choice.restoresSession)
        #expect(choice.app == id)
        #expect(OnLaunch(restoresSession: true, app: id, apps: [id]) == choice)
        #expect(OnLaunch(restoresSession: true, app: id, apps: []) == .lastSession)
        // Home Page wins over a stored app: the switch says no session.
        #expect(OnLaunch(restoresSession: false, app: id, apps: [id]) == .homePage)
        #expect(OnLaunch.lastSession.app == nil)
    }

    @Test("Settings lists the fixed two, then one choice per app in the favourites' order")
    func choices() {
        let a = UUID()
        let b = UUID()
        #expect(OnLaunch.choices(apps: [b, a]) == [.lastSession, .homePage, .app(b), .app(a)])
        #expect(OnLaunch.choices(apps: []) == OnLaunch.fixed)
    }

    /// The phone sends a choice back as its wire value; one it cannot read must be refused, not
    /// read as an app with a made-up id.
    @Test("Every choice survives the phone's wire, and anything else is refused")
    func wire() {
        for choice in OnLaunch.choices(apps: [UUID(), UUID()]) {
            #expect(OnLaunch(rawValue: choice.rawValue) == choice)
        }
        #expect(OnLaunch(rawValue: "app:") == nil)
        #expect(OnLaunch(rawValue: "app:not-an-id") == nil)
        #expect(OnLaunch(rawValue: "LastSession") == nil)
    }
}
