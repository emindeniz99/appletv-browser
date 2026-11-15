import Testing

@testable import BrowserCore

/// Siri never gets past a profile's PIN (docs/bugs/2026-11-15-siri-past-profile-lock.md): its
/// commands closed the locked picker, and its favourite names came from a locked profile.
@Suite struct SiriAccessTests {
    @Test("A Siri command runs only in an open, unlocked profile; otherwise it waits and the picker stays")
    func commands() {
        #expect(SiriAccess.decide(hasBrowser: true, isLocked: false) == .run)
        #expect(SiriAccess.decide(hasBrowser: true, isLocked: true) == .wait, "it would close the locked picker")
        #expect(SiriAccess.decide(hasBrowser: false, isLocked: false) == .wait, "the picker at launch is up")
    }

    @Test("Siri learns no favourite of a locked profile, nor of one with a PIN that nobody opened")
    func favorites() {
        #expect(!SiriAccess.mayListFavorites(hasPIN: true, isOpen: true, isLocked: true))
        #expect(!SiriAccess.mayListFavorites(hasPIN: true, isOpen: false, isLocked: false))
        #expect(SiriAccess.mayListFavorites(hasPIN: true, isOpen: true, isLocked: false))
        // A profile without a PIN has nothing to keep from Siri, even before the app shows it.
        #expect(SiriAccess.mayListFavorites(hasPIN: false, isOpen: false, isLocked: false))
    }
}
