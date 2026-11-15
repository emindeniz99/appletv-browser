# Easier profile unlock: a relaunch, one phone PIN, and a direction pattern

The first three of the ways to unlock a profile weighed in
[`2026-11-15-pin-entry-and-clickpad-touch.md`](../../research/2026-11-15-pin-entry-and-clickpad-touch.md)
(A1, A2 and A4), built on 2026-11-15 on `fix/pin-quick-wins`. Described in
[`design/profiles.md`](../../design/profiles.md) (Coming back, From the phone,
The pattern), [`remote.md`](../../remote.md) (Profiles),
[`storage.md`](../../storage.md) (The PIN verifier) and
[`privacy.md`](../../privacy.md) (Profile PINs).

- **A recent unlock survives a relaunch.** A cold launch of a profile with
  a PIN asked for it every time, whatever Lock After said. Now the PIN's
  Keychain item keeps the last moment the profile was open and unlocked,
  and a launch within Lock After opens it without the PIN. It always asks
  after the Apple TV restarted or slept since; tvOS tells an app neither,
  so the continuous clock, the uptime and the wall clock tell them apart
  (`ProfileRelaunch`). Never keeps its meaning (any age, but not across a
  restart or a sleep). Ask at Launch, Guest and private tabs are unchanged.
- **One PIN typed on the phone unlocks the TV too.** Reproduced first: after
  Lock After the right PIN on a phone's lock screen unlocked only that
  phone session, and the TV asked again on its own pad
  ([`bugs/2026-11-15-phone-pin-asked-twice.md`](../../bugs/2026-11-15-phone-pin-asked-twice.md)).
  Now it also unlocks the TV when the TV waits for that profile, over its
  locked picker or with its pad up. Other phone sessions stay locked.
- **A direction pattern instead of the PIN** (owner, 2026-11-15). Edit
  Profile offers Set Pattern, Use a Pattern Instead and the way back to a
  PIN. 4, 5 or 6 steps, 4 first; the length choice says a shorter pattern
  is easier to guess. A ring click and a swipe are one step each, one swipe
  one step however long; a swipe within 0.3 s of a click adds nothing. The
  screen shows only dots. Back takes a step off and leaves only with none
  entered. Wrong patterns count and wait as wrong PINs do. Stored like the
  PIN, hashed in the Keychain item with its kind and length. The phone
  shows four arrows wherever a pattern is asked, and sends steps as `dir`
  keys or, on its own pad, the letters once. Setting a lock stays on the
  TV, and the phone still never learns which kind a profile has until it
  is asked.

Commits: `2a4a4aa` (relaunch), `f2cd4d0` and `2a33ea1` (phone PIN and its
bug record), `3b4df01` (the phone's lock screen hint), `a465bc42` (the
pattern).

Tests: `ProfileRelaunchTests` (9) and `ProfilePatternTests` (7) in
BrowserCore, with `ProfilePINsTests`, `ProfilesTests`, the remote protocol's
`ProfilesRemoteTests` and `ProfileCommandTests`; UI tests
`ProfileTests.testRecentUnlockSurvivesARelaunch` and
`ProfileTests.testPatternLocksAndUnlocks` (in their own files, extensions of
`ProfileTests`); e2e's locked-profile checks (both ways the phone's PIN
opens the TV); e2e-secure's pattern lock on the phone.

Not verified: anything on the Apple TV; items 66 to 68 of
[`device-checklist.md`](../../device-checklist.md). In short:

- A relaunch after tvOS ended the app within Lock After opens the profile;
  after the TV slept or restarted it asks.
- Swipes on the Siri Remote's touch surface as pattern steps, one per
  swipe, and a ring click never counted twice. XCUIRemote has no touch
  surface and the simulator gives the app no touches, so swipes are covered
  only by unit tests.
- Back on the pattern pad takes a step off with the real remote.
