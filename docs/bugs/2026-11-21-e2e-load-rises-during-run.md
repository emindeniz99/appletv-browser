# The gate's e2e fails when the load rises after it starts

Status: fixed (b4e0aecc)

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

The gate also said nothing about it: the load was under the limit at the
start, so it printed a plain `E2E FAILED`, and the kept log held no load
at all.

## The fix, 2026-11-21

The gate watches the load while the checks run, not only before them, and
judges a failure by it (`scripts/gate/e2e-step.sh`, which the gate now
calls for its e2e step, and `scripts/gate/watch-load.mts`). The wait for a
quiet Mac before the checks stays.

- `watch-load.mts` runs `e2e:quick` and looks at the one-minute load
  average before it, every 5 s during it and once after it, and ends the
  log with a `[load]` line: the load at the start, the highest and when,
  and at the end.
- A failure with the load under the limit (20) at every look is the
  branch's: the gate stops with `E2E FAILED with the load under the limit
  throughout`.
- A failure while the load reached the limit keeps its log and runs the
  checks once more, on a new simulator, after another wait for a quiet
  Mac. A second such failure stops the gate with `E2E FAILED twice, each
  time while the Mac was busy: not yet a verdict on the branch`.
- A pass counts on any Mac, as before.

On the run above the gate would have printed `the load reached 247.00`
and run the checks again; run again by hand, they passed 74/74.

Tests: `scripts/gate/watch-load.test.mts` (fake load and clock, then the
script around real commands) and `scripts/gate/e2e-step.test.mts` (the
step with stubs for `xcrun` and `mise`: a quiet failure stops at once, a
busy one runs once more on a new simulator, two busy ones stop, a pass is
never run again).

### The options

Measured from devlock's own logs, 2026-11-06 to 2026-11-21: 3,490
`native-tests` holds, 2,008 `xcode-build` holds and 86 `--e2e` gates that
reached their e2e step, which took a median of 116 s (p90 2.3 min). The
script is
[`lock-costs.mts`](../research/2026-11-21-gate-e2e-load-probe/lock-costs.mts).

| | Can load still make the result wrong? | Who waits, how long |
| --- | --- | --- |
| **Watch the load, run a busy failure once more (chosen)** | Not as a failure of the branch: a busy failure is run again, and two say they are not a verdict. A pass on a busy Mac can be wrong for checks that wait a fixed time for nothing to happen ([`refusal-checks`](2026-11-21-e2e-refusal-checks-pass-under-load.md)); the gate says when a pass ran busy. | Only the gate, only after a busy failure: a new simulator (11 to 26 s), the wait (up to 15 min) and the checks (about 2 min). No one else. |
| Hold every `native-tests` slot and `xcode-build` during the step | Yes: other projects' simulators and builds take no lock (load of 150 to 300 on 2026-11-21 with nothing of ours running). So it still needs the watch. | The gate, before its checks: median 18 s, p90 11.5 min, max 24.6 min if it won every race for a freed slot (devlock is not first come, first served; until both locks were idle: p90 16.8 min, max 77 min). Every project's test runs on the Mac, for the step's 2 min and while the gate collects slots. |
| A lock this repo's builds and UI runs check before they start | Yes: runs already going, and every other project. Still needs the watch. | This repo's agents, about 2 min per gate. Eight call sites to change. |
| Stop the checks when the load rises, start again | No wrong failure, but it throws away runs that would pass: on 2026-11-16, 18 of 20 suite runs passed at loads of 25 to 337. | The gate, without bound on a day like 2026-11-21. Killing a run also skips its cleanup. |
| Scale timeouts with the load (not chosen on 2026-11-15) | Hides the slowness the checks exist to see. | |

**Runner-up: holding every slot**, on top of the watch. In 44 of the 86
gates a `native-tests` run or a build started during the e2e step, so it
would have kept some of the load off. It is second because it cannot reach
the load from other projects' simulators, which nothing in this repo can
stop; because each `--e2e` gate would stop every project's tests on the Mac
(`native-tests` is the Mac-wide lock) and wait up to 25 minutes to do it;
and because failures are rare, which keeps the watch's cost low: the bug
files record four e2e failures at gates since 2026-11-15, two of them at a
known high load (93 and 247). devlock as it is can do it: each
`devlock run` takes a fresh token, so nesting `scripts/lock.sh run
native-tests` as many times as `devlock limit native-tests` says holds
every slot, and a crash frees them. The 2026-11-15 file's "needs three
tokens" holds only for `devlock acquire`. Revisit it if busy reruns come
in more than one gate in five, or two busy failures in a row more than
once a week.

Other projects' load is the part no option can prevent. The watch sees it
like any other: their simulators push the load over the limit, a failure
then gets its second run, and two such failures end as "not yet a verdict"
instead of a failed branch. On a day as busy as 2026-11-21, the worst case
for one gate's e2e step is two 15-minute waits and two runs, 35 to 45
minutes. `--e2e` gates took up to 58.7 min before this change, so with a
second run one can take about 84; the `merge-gate` lock's ttl went from
3,600 to 7,200 s, since a gate that waits for a holder past its ttl stops
at once with devlock's exit 3 instead of waiting. Each run's simulator now
runs slim with the pool's profile (`scripts/sim/slim-tv.json`), so the
gate's own simulator loads the Mac less.

Not verified: a real `--e2e` gate run with the new step. The step's tests
stub `xcrun`, `simslim` and `mise`, and the watch's tests run real commands, but the
gate itself pushes to main, so its first run is the next real merge.
