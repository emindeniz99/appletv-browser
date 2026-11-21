# After the agent-access relaunch, the quick tier gets no answers

Status: open

In a merge gate's quick tier on 2026-11-16, every check after the relaunch
with `-WBAgentAccess YES` failed: "with agent access, ui describes the
screen" after 15 s, then each key and press "(no answer)", then the
private-tab checks. The check just before, "the TV serves the panel again
after the relaunch", passed. The rerun passed 62/62, and the failing log
was overwritten.

Not the cause: the app dropping requests before it is ready. The server
starts only after the browser attaches (`PhoneRemote.attach`), and agent
requests need nothing more. A request in that state would be answered.

The likeliest cause, not confirmed: the relaunch race of
`docs/bugs/2026-11-08-e2e-failed-under-load.md`. When tvOS opens its Home
screen over the new copy after the launch, the app goes to the background
and its server stops. The hello and the panel came before that, and
everything after it waited for answers that could not come.
`scripts/sim/relaunch.mts` waits up to 10 s for that Home screen request
and launches anyway when none came. e2e.mts never said which case it
was.

Now e2e.mts prints `NOTE  relaunch: tvOS asked for no Home screen…` when
the launch went ahead without one. The first agent-access check's detail
now says whether the socket was still open. The next failure will tell
the two causes apart.

**Not reproduced** on 2026-11-16: ten runs of `mise run e2e:quick` in a
row on `WB-Pool-tv2`, each on a fresh install of a Release build of main
`a3d3b4b2`, as the merge gate runs it. `e2e.mts` passed 62 of 62 in all
ten, at one-minute load averages from 25 to 337, and every relaunch saw
tvOS's Home screen request before the launch (no `NOTE  relaunch:` line).
Two of the ten `e2e-secure` runs failed other checks at loads of 69 and
333, the load failures of
`docs/bugs/2026-11-15-e2e-fails-under-heavy-load.md`.

So the next failure must carry its own evidence. When "with agent
access, ui describes the screen" gets no answer, e2e.mts now prints:

- the relaunch: how it went (`home`, `not running`, `no home request`),
  when the terminate began and the launch returned, and when the request
  went, in UTC like the app's log;
- the app's diagnostics log since the relaunch (the last 40 lines of
  `wb.log`): "Server listening", "App in the background", "Server
  stopped" and what the server refused tell a stopped server from an app
  that never answered.

The gate also keeps a failed step's log now
(`merge-logs/failed/<time>-<branch>-e2e.log`, `scripts/gate/keep-log.sh`),
so a rerun no longer overwrites it.

**Not seen again** by 2026-11-21. The gate kept two failed logs since
then: a lint failure on 2026-11-16 and the e2e failure of
[`e2e-load-rises-during-run`](2026-11-21-e2e-load-rises-during-run.md),
where "with agent access, ui describes the screen" passed after 0.5 s,
the relaunch printed no `NOTE  relaunch:` line, and the failing check was
a profile Delete. The milestone check's e2e log of 2026-11-17 passed
104/104, agent access included. Still open: the next failure will carry
its evidence, and on a busy Mac the gate now runs the checks a second time
and keeps the first run's log (`scripts/gate/e2e-step.sh`).
