# The e2e-secure PIN sheet check failed at random with no dots

Status: open

"a pin in the state opens the PIN sheet with four dots, and a key sends
that one digit" (`checkProfiles` in `scripts/remote/e2e-secure.mts`, both
tiers) failed with `0 filled, sent []` after its 5 s wait: in the merge
gate on 2026-12-01 (21:24 UTC), and in two agents' runs on 2026-12-03
(19:49 and 20:46 UTC, 209 of 210 the second time). Each time the check
before it, "the default profile comes back from the panel the same way",
had passed 0.5 to 0.8 s earlier, and the check after it, "a state without
pin closes the PIN sheet", passed.

## Cause (likely, not proven)

The script's, not the panel's. The check hands the panel a made-up state
with a `pin` (`tvRemote.onmessage({ t: 'state', …, pin })`) and then waits
for the sheet's four dots. But the panel takes every state whole
(`PhonePanel/src/store.ts`: `update({ state: message })`), and the TV
sends a new state whenever its own changes (`PhoneRemote.publish`). Right
after the switch back to the default profile, its tabs and page come back
over a second or more, and each change is a state. One that comes after
the handed state has no `pin`, so it closes the sheet before the dots are
counted, or before it ever draws: the next check proves that a state
without `pin` closes it. Whether a state comes in that window depends on
the timing of the switch, hence at random.

## Fix

While the check runs, the TV's states go through a wrapper of the panel's
handler that keeps the handed `pin` in them, as the TV's own states would
carry it while its pad is up, and counts them; the handler is put back
before "a state without pin closes the PIN sheet". e2e-address.mts hands
the panel a private tab's state the same way. The check's line says how
many of the TV's states came meanwhile, and whether the Profiles sheet
was still up, closing or gone when the pin came.

## What the runs showed, 2026-12-04

The mechanism is real: the panel replaces its state with each one, a
state without `pin` takes the pad's dots away (`{pin && <PinPadBody>}` in
`Profiles.tsx`), and the next check proves that it closes the sheet. The
failure's line, no dots at any look in 5 s and no key sent, fits a TV
state that came before the first look. In 6 quiet runs of
`mise run e2e:quick` with the fix (one-minute load 5 to 40), no TV state
came during the check. In one more, where the watcher opened a tab right
before the pin was handed, one did, and the check passed with the pin
kept. The same forced run without the fix passed too: its TV state did
not come before the dots were counted, so the window is short. The
failures were on a busy Mac, where the switch's states come later. So this cause fits every failure but was not caught
in the act. If the check fails again with 0 states counted, it is
refuted, and the Profiles sheet, which the check does not wait to close,
is the next suspect: the line now says where it was.
