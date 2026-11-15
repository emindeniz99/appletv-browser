# The phone e2e fails at random when the Mac is under heavy load

Status: fixed (78f3939)

The merge gate's `--e2e` step failed four times on 2026-11-14 and
2026-11-15 on checks that pass when the Mac is quiet, each time while other
branches were building and running UI tests:

| When | Check that failed | Load average |
| --- | --- | ---: |
| 2026-11-14, stage 6c gate | a Guest switch timed out | 106 |
| 2026-11-15, native player gate | key playpause raises the toolbar; again opens the sidebar | not recorded (two other UI runs overlapped) |
| 2026-11-15, native player gate, rerun | Profiles lists Guest, and a tap on it switches the TV (TV on Guest after 15.3 s) | 93 |

The same branch then passed `mise run e2e:quick` seven times in a row on a
quieter Mac, and the Play/Pause checks passed in the rerun. A different
check fails each time, which points at timing, not at one branch's code.

The owner raised the native-test limit from two to three on 2026-11-15, so
overlap is more likely from now on. The e2e step takes only the
`remote-e2e` lock, not a `native-tests` slot, so builds and UI test runs of
other branches go on beside it.

Next: measure, then decide. Candidates: the gate waits before its e2e step
until the one-minute load average is under a threshold (and says how long
it waited), or the e2e step holds every `native-tests` slot while it runs,
or the checks' timeouts scale with the load they measure at their start. A
gate that cannot trust its e2e step under load is not a gate.

## The fix, 2026-11-15

The gate waits for a quiet Mac before the e2e step
(`scripts/gate/wait-for-quiet.mts`, [`testing.md`](../testing.md#merging-a-branch)).
It polls the one-minute load average every 15 s until it is under 20 (2 x
the 10 logical cores), for at most 15 minutes. After that it runs the checks
anyway with a WARNING, and a failure then says to run the gate again. It
also prints the load where the checks start and end.

Evidence for the choice: failures at load averages of 93 and 106 here, and
at 41 to 145 and 15 to 85 in the 2026-11-14 runs of the earlier bug, while
passes came at 13 to 31 and, less often, far higher. So load predicts
failure only loosely, and 20 is a judgement from the gate's own quiet range
(15 to 25). Load on this Mac fell from 30 to 12 within ten minutes of a
loaded reading on 2026-11-15, so the limit is reachable between runs.

Not chosen: holding all `native-tests` slots during the checks. devlock
takes one slot per owner token, so it needs three tokens, waits on UI runs
that last up to an hour, and blocks other agents for every gate. Also not
chosen: scaling the checks' timeouts with load, which hides slowness the
checks exist to see. Not verified: a gate run end to end under load (the
Mac was busy, so only the wait script and its tests ran). If the wait runs
out often, the next step is the slot hold.

## Row 2 was most likely the starting tab, not load

"key playpause raises the toolbar" and "again opens the sidebar" (row 2)
fail whenever the simulator's own tab is only a start page, at any load. Over
the start page the toolbar is already up, so the first Play/Pause opens the
sidebar and the second goes back to the page: both checks fail. Found on
2026-11-15 on `fix/all-tabs-far-current` (tvOS 27.2 simulator, Debug): four
`e2e:quick` runs failed exactly these two checks, two after the simulator
held 20 test tabs with a start page current, two on a freshly claimed
simulator (one start page); the load average was about 5. With a page in that
tab the next two runs passed 62/62. Run by hand, `wb key playpause` right after
a launch on the start page put focus on a sidebar row. The row 2 gate run's
load was not recorded and the tab it started from is not known, so this is
the likeliest cause, not a proof.

Fixed in `scripts/remote/e2e.mts`: the agent-access section opens its test
page in a tab of its own before the Play/Pause checks, and the held-menu
check closes it with its other tabs, so the checks no longer depend on what
an earlier run left.
