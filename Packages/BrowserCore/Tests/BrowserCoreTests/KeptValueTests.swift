import Observation
import Testing

@testable import BrowserCore

/// The phone remote asks twice a second for a number over every setting, which took an Apple TV
/// 170 ms each time (docs/bugs/2027-01-02-phone-tick-rebuilds-settings.md).
@MainActor
struct KeptValueTests {
    @Observable final class Settings {
        var usesHome = false
        var home = "a"
        var other = 0
    }

    private let settings = Settings()

    @Test func anUnchangedValueIsNotMadeAgain() {
        var made = 0
        let kept = KeptValue { [settings] in
            made += 1
            return settings.home
        }
        for _ in 0..<5 { #expect(kept.value == "a") }
        // Nothing the value was made from.
        settings.other = 1
        #expect(kept.value == "a")
        #expect(made == 1)
    }

    /// The first time it is asked for after a change it is the new one, as if it were always made anew.
    @Test func aChangeShowsAtTheNextValue() {
        var made = 0
        let kept = KeptValue { [settings] in
            made += 1
            return settings.home
        }
        _ = kept.value
        settings.home = "b"
        settings.home = "c"
        #expect(kept.value == "c")
        #expect(made == 2, "two changes before it is asked for cost one making")
        settings.home = "d"
        #expect(kept.value == "d", "a later change is seen too")
    }

    /// What a setting brings in is followed from then on.
    @Test func whatIsReadOnlyAfterAChangeIsFollowed() {
        let kept = KeptValue { [settings] in settings.usesHome ? settings.home : "-" }
        #expect(kept.value == "-")
        settings.usesHome = true
        #expect(kept.value == "a")
        settings.home = "b"
        #expect(kept.value == "b")
    }

    @Test func aForgottenValueIsMadeAnew() {
        var source = 1
        let kept = KeptValue { source }
        #expect(kept.value == 1)
        source = 2
        #expect(kept.value == 1, "a plain variable is not observable")
        kept.forget()
        #expect(kept.value == 2)
    }
}
