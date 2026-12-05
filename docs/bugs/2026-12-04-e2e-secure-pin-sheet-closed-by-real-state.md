# The e2e-secure PIN sheet check failed at random with no dots

Status: fixed (1551e49a, 4257c273)

"a pin in the state opens the PIN sheet with four dots, and a key sends
that one digit" (`checkProfiles` in `scripts/remote/e2e-secure.mts`, both
tiers) failed with `0 filled, sent []` after its 5 s wait: in the merge
gate on 2026-12-01 (21:24 UTC), and in two agents' runs on 2026-12-03
(19:49 and 20:46 UTC, 209 of 210 the second time). Each time the check
before it, "the default profile comes back from the panel the same way",
had passed 0.5 to 0.8 s earlier, and the check after it, "a state without
pin closes the PIN sheet", passed.

## Cause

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

## Ten runs on a loaded Mac, 2026-12-05

The owner's plan: run the check ten times on a loaded Mac, alone
(`mise run e2e-secure -- --sim <sim-udid> --only "profiles on the phone"`,
docs/testing.md, One group alone, added for this in 9419d899), with the
app as on main. Two other
agents were building and testing at the same time, and Spotlight was
indexing; the one-minute load average stayed above 8 in every run, so no
synthetic load was added.

| Run | Load at start | Highest | TV states during the check | Result |
| ---: | ---: | ---: | ---: | --- |
| 1 | 103 | 103 | 0 | pass, 20 of 20 |
| 2 | 103 | 108 | 1 | pass, 20 of 20 |
| 3 | 102 | 103 | 1 | pass, 20 of 20 |
| 4 | 97 | 93 | 1 | pass, 20 of 20 |
| 5 | 90 | 85 | 1 | pass, 20 of 20 |
| 6 | 86 | 82 | 0 | pass, 20 of 20 |
| 7 | 83 | 104 | 1 | pass, 20 of 20 |
| 8 | 104 | 117 | 1 | pass, 20 of 20 |
| 9 | 118 | 118 | 1 | pass, 20 of 20 |
| 10 | 113 | 104 | 0 | pass, 20 of 20 |

Each line read "2 filled, sent [{"t":"pin","digit":7}]; Profiles was
closing when the pin came". In 7 of the 10 runs a state of the TV's came
while the check ran, the case the fix is for: before it, that state had
no `pin` and closed the sheet. In 6 quiet runs on 2026-12-04 none came.
The window the cause needs, a TV state after the handed one and before
the dots are counted, is open on a loaded Mac most of the time, and with
the fix the check passed every time it was. That is why the status is
fixed, not a proof by catching a failure: six more runs with the wrapper
taken out (`panel(m)` instead of `panel({ ...m, pin })`, not committed),
at loads of 41 to 67, saw no TV state during the check and all passed, so
the failure itself was not reproduced. The load figures are the
one-minute load average, which counts tasks waiting on the disk too; much
of it was Spotlight's indexing, not CPU.

If the check fails again, the line names the states counted and where
the Profiles sheet was: with 0 states the cause above is refuted, and the
Profiles sheet is the next suspect.
