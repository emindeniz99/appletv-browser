# A PIN or a pattern on Add Profile

Candidate C62
([`c62-pin-in-add-profile.md`](../candidates/c62-pin-in-add-profile.md)),
from the new-user walkthrough of 2026-12-17 (finding 10). Add Profile now
shows Edit Profile's lock rows, Set PIN and Set Pattern with the lock's
footer, between the picture and the Add Profile button, in Settings and
in the picker alike. The lock is optional; without one the form works as
before.

- The rows open the same pads as Edit Profile. The pad turns the two
  entries into the lock's salted hash (`PINRecord`) and hands it to the
  page (`PinPadModel.keep`) instead of writing it, since the profile has
  no id yet.
- `NewProfileLock` (BrowserCore) keeps that record until Add Profile,
  then writes it for the new id right after the add, in the same turn: the
  profile is never listed without its lock, so iCloud never copies it, and
  a refused add writes nothing. Its tests are `NewProfileLockTests`.
- Before the add, Change PIN and Use a Pattern Instead set a new lock
  without asking for the old one, and Remove PIN forgets it with no pad.
- A lock the Keychain refuses after the add brings an alert naming the
  profile ("added without its lock"); the profile stays.
- The page no longer resets a new profile's picture when it appears again
  after the pad.

`ProfileTests.testAddProfileWithPIN` sets a PIN on Add Profile, removes
it, sets another, adds the profile and checks in Edit Profile that only
the second PIN was stored.

Commits: `1c44e8a1`.
