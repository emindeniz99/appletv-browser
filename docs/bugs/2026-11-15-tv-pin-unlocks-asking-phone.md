# The PIN typed at the TV unlocked the phone that asked for the switch

Status: fixed (d549b633)

Found by reading the code before the repository goes public
(2026-11-15). A phone that asked to switch to a profile with a PIN
(`{"t":"profile"}`) got the TV's pad, and the switch kept that phone's
session unlocked when it had sent at least as many digits as the PIN has
since its request (`switchRequest.digits`). The digits were only counted,
not tied to the entry that was right: four wrong digits from the phone,
then the right PIN typed by someone at the TV, unlocked the phone's
session in the new profile, which the session lock exists to prevent
([`remote.md`](../remote.md#profiles)).

**Reproduced** by reading `PhoneRemote.askPIN`, which compared the count
with the PIN's length and nothing else. The new e2e check sends four wrong
digits from the phone, then presses the right PIN's keys on the TV's pad
through agent access (the TV's own input), and expects the phone's
session locked after the switch.

**Fix.** The pad keeps who typed each symbol of its entry
(`PinEntryTypists` in BrowserCore, kept by `PinPadModel`, which the phone's
`pin` keys now reach with their session). When the profile's PIN is right
it records the one phone session that typed every symbol, if one did
(`rightEntryPhone`), and only that session stays unlocked after the
switch. One right PIN on a phone's own lock screen still unlocks the TV
too (`unlockTV`, 2026-11-15); it unlocks no other session.

Tests: `PinEntryTypistsTests` (4); e2e.mts "after four wrong digits from
the phone, the right PIN typed at the TV switches, and that phone stays
locked".

**Changed on 2026-12-17.** The owner wants the PIN typed once: while the
TV has the profile open with its PIN typed in this run, every paired
phone's session is open, the one that asked for the switch too, and they
lock again with the TV ([`remote.md`](../remote.md#profiles)). The digit
count this bug was about stays fixed: `rightEntryPhone` still decides
whether a phone's own unlock outlives the TV's. The e2e check now expects
the phone open after the switch, and a new session of a paired phone
open too.
