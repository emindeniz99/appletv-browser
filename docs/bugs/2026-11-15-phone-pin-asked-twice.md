# The phone needed the PIN twice after Lock After

Status: fixed (f2cd4d0)

Found by reading the code for
[`research/2026-11-15-pin-entry-and-clickpad-touch.md`](../research/2026-11-15-pin-entry-and-clickpad-touch.md).
After Lock After the TV shows its locked picker and every phone session
locks too. The right PIN on a phone's lock screen (`typeSessionPIN`)
called `unlockSession` and nothing else, so the TV stayed locked. To see
the page the phone then had to press the profile's card and type the same
PIN again on the TV's pad.

**Reproduced** with `mise run e2e` in the tvOS 27.2 simulator on the build
before the fix: 101 of 101 checks passed, among them "the session's PIN
shows the TV's own lock: the picker, and still none of its pages", which
encoded the second PIN as expected.

**Fix.** `PhoneRemote.unlockTV`: the right PIN on a phone's lock screen
also unlocks the TV when the TV waits for that profile. Over the locked
picker it calls `ProfileActions.unlock`; with the TV's pad up for that
profile, the pad finishes as if typed there
(`PinPadModel.unlockedElsewhere`). A pad for another profile stays, and so
does the lock. Other phone sessions stay locked. e2e now checks both ways
and reads which one ran from the diagnostics log; 102 of 102 passed.
