//
//  SiriAccess.swift
//  BrowserCore
//
//  What Siri may do and learn while a profile waits for its PIN (docs/privacy.md, Profiles;
//  docs/bugs/2026-11-15-siri-past-profile-lock.md). An intent that ran at once closed whatever was
//  on screen, the locked picker included, so "Go to the start page" opened a locked profile's
//  pages; and the names Siri listens for came from the active profile's favourites, a locked
//  profile's too. The URL scheme and the phone already waited for the PIN; Siri now does the same.
//

public enum SiriAccess {
    /// What a Siri command does now.
    public enum Decision: Equatable, Sendable {
        /// The browser runs it.
        case run
        /// It waits until a profile is open and unlocked: no browser yet (the picker at launch),
        /// the picker over a profile's pages, locked or not, which stays, or a profile being left for
        /// another.
        case wait
    }

    public static func decide(hasBrowser: Bool, isLocked: Bool, isSwitching: Bool, isChoosing: Bool) -> Decision {
        hasBrowser && !isLocked && !isSwitching && !isChoosing ? .run : .wait
    }

    /// Whether Siri may learn the active profile's favourites: never while it is locked, and for a
    /// profile with a PIN only while it is open (the app may run for Siri with no profile on
    /// screen, and then nobody typed the PIN).
    public static func mayListFavorites(hasPIN: Bool, isOpen: Bool, isLocked: Bool) -> Bool {
        !isLocked && (isOpen || !hasPIN)
    }
}
