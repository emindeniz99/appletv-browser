# The phone e2e fails at random when the Mac is under heavy load

Status: open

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
