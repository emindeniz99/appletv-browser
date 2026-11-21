# The gate's e2e fails when the load rises after it starts

Status: open

Seen on 2026-11-21 at the merge gate of `fix/rule-guard-page-steered`
(`--e2e`). The gate waited 150 s for the one-minute load average to fall
under 20, as [`e2e-fails-under-heavy-load`](2026-11-15-e2e-fails-under-heavy-load.md)
made it do, and started the checks at 19.99. Two other agents were
building and running UI tests on the Mac, and the load had climbed to 247
when the checks ended. `e2e:quick` passed 62/62; `e2e-secure` failed
"the phone deletes the open profile, and the default one with a PIN locks
the phone": after the phone's Delete, the TV still had the test profile
open 15 s later. A later check then stopped the suite with
`SecurityError: The operation is insecure`. The log is in the gate's
`merge-logs/failed/2026-11-21T165607Z-fix-rule-guard-page-steered-e2e.log`.

The branch changes no profile code. The same gate, run again at once,
started at 19.7 and ended at 10.4, and passed all 74 checks. So the wait
covers the start of the checks, not their run: another agent's build can
begin a minute later.

Next: the 2026-11-15 bug file's runner-up, holding every `native-tests`
slot (and the build lock other agents take) while the e2e step runs, so
no new build or UI run starts beside it. Its costs are written there: it
waits on UI runs that last up to an hour and blocks other agents for each
gate. Until then, a failed e2e check at a load the log shows rising gets
one rerun before anyone looks at the branch.
