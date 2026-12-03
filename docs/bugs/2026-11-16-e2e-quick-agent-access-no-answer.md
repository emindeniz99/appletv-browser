# After the agent-access relaunch, the quick tier gets no answers

Status: fixed (2eedd213)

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

**Seen twice on 2026-12-01**, in the merge gate's first quick-tier run for
two branches, `fix/profile-leave-silence` and `feat/l10n-languages`
(`merge-logs/failed/2026-12-01T212508Z-fix-profile-leave-silence-e2e.log`
and `…/2026-12-01T215818Z-feat-l10n-languages-e2e.log`). Both logs fail
the same ten checks, 52 of 62 passed. Four say "no answer": "key
playpause raises the toolbar…" (after 45 s), "key playpause again opens
the sidebar…", "press by identifier opens All Tabs" and "press on
something not on screen says so". Then "key menu closes the panel", the
held menu's tab card and More rows, New Private Tab and the two
private-tab checks fail, with no screen list and no states. The gate's
rerun on a new simulator passed 62 of 62 and 74 of 74 both times.

One thing differs from 2026-11-16: "with agent access, ui describes the
screen" **passed**, in 1.1 s and 0.7 s. So the app answered once after the
relaunch and then went silent: the 45 s are the 15 s wait for the opened
page, a `ui` with no answer and the key with no answer. Neither log has a
`NOTE  relaunch:` line, so tvOS's Home screen request came before the
launch, and the extra evidence did not print, because `e2e.mts` calls
`explainRelaunch` only when that first `ui` fails. The next failure needs
it on the first "no answer" of any agent-access check.

Load is not the whole story. The first run started at a load of 237
(36 at the end), and its `e2e-secure` also failed one PIN-sheet check
(73 of 74). The second ran at a load of 18 to 28 and failed the same ten
checks, with `e2e-secure` at 74 of 74.

## 2026-12-03: the evidence on the first silence

`e2e.mts` now prints, once, on the first agent-access request of the run
that gets no answer in 15 s, whichever check it belongs to:

- the request and when it went, and whether the agent's socket is still
  open or closed (with the close code);
- the last 15 messages the socket heard, with their times;
- the relaunch and the app's log since it, as before;
- whether the app has a process (`launchctl list` in the simulator);
- tvOS's PineBoard lines about the app and the Home screen since the
  relaunch.

That tells the causes apart. A server stopped by the app going to the
background closes the socket, logs "App in the background" and "Server
stopped", and PineBoard shows the Home screen opening after the launch. An
app that died has no process. An app in front that does not answer keeps
the socket open, has a process and logs nothing.

One lead from today's simulator logs, not yet checked against a failure:
`relaunch.mts` launches as soon as PineBoard logs its Home screen request,
but PineBoard finishes that transition later ("Did complete open app
transition", 0.06 to 0.35 s later on WB-Pool-tv3, at loads from 17 to 530).
At the end of a UI test it logged two requests 0.14 to 0.18 s apart, one
per app that died. If a second request can follow the launch, the Home
screen opens over the new copy after its first answer, which is the shape
of the 2026-12-01 failures.

**Not reproduced.** Three `e2e.mts --quick` runs on 2026-12-03 at 23:04 never
started: devlock answered exit 3, because another worktree's `e2e-secure`
held the `remote-e2e` lock past its ttl. Heavy runs were then held while
the Mac was at a load of about 350 with 19 GB free. On 2026-12-04,
`mise run e2e:quick` ran 6 times on WB-Pool-tv3 (main `d8b9f696` merged
into `fix/test-flakes`, a Debug build, a fresh install each time) at
one-minute loads of 5 to 40. All 6 passed: 63 of 63 and 79 of 79 checks.
"with agent access, ui describes the screen" answered in 0.2 to 0.7 s, and
no `NOTE` line printed. The gate's failures were on a new simulator with a
Release build, both of which differ from these runs.

PineBoard's log of those runs has every relaunch in the order
`relaunch.mts` expects: "App died", the Home screen opened in about
25 ms, then the launch. Once, when the app died 13 ms after its own open
transition ended (two relaunches 1 s apart, in `e2e-secure`), PineBoard
asked for the Home screen twice, "Reached top of deep link stack" and then
"App died", 7 ms apart, both before the launch. A second request that came
after a launch would cover the new copy. `e2e.mts` relaunches a minute
after its launch, where every request was single. The lead stays
unconfirmed, and the printed PineBoard lines include both kinds of
request.

## Cause, found on 2026-12-04: the relaunch never waited

A full `e2e-secure` on the same branch failed its backup check after 43 s
with no answer from the TV, right after a relaunch. The app's log:
`App in front` at 22:53:09, `Server listening` and then `App in the
background` and `Server stopped` at 22:53:10. PineBoard's log: the launch
(`Received request to open`) at 01:53:06.872 local time, and its Home
screen request for the old copy ("App died") at 06.920, 48 ms later. The
Home screen opened over the new copy as soon as the copy's own transition
ended (09.632, then HeadBoard at 09.726). That is the race of
[`2026-11-08-e2e-failed-under-load.md`](2026-11-08-e2e-failed-under-load.md),
which `relaunch.mts` was meant to prevent since 2026-11-14.

It never did. `relaunch.mts` waited until `log stream`'s output contained
"Request to launch kiosk app", but the filter line the stream prints first
quotes the predicate, which contains that text:

```text
Filtering the log data using "process == "PineBoard" AND composedMessage CONTAINS "Request to launch kiosk app""
```

So the wait ended before the terminate, every relaunch launched at once,
and the outcome was always `home`, which is why no `NOTE  relaunch:` line
ever printed. Most of the time the launch still reached PineBoard after
the Home request, because the terminate takes a while; sometimes it got
there first. Then the new copy answered for a second, the agent's first
`ui` among it, and went silent: the 2026-12-01 failures. The tests of
`relaunch.mts` faked the log watcher, so the stream's real output was never
read in a test.

Fixed in `2eedd213`: only log entries count (lines that start with a date),
and only those after the terminate. `relaunch.test.mts` now reads the
stream's real filter line and holds it as no request. The same helper
relaunches `wb.mts` and `e2e-secure.mts`, so their relaunches were
exposed too.

Checked the same night on WB-Pool-tv3, with main `3473edb5` merged. Before
the fix, PineBoard's log of that evening's runs held 108 launches of the
app. 96 came after their Home request, by 0.14 to 1.3 s, which was luck:
the terminate took that long. One came 48 ms before it, the backup check's
failure. With the fix, a full `e2e` passed 105 of 105 and a full
`e2e-secure` 214 of 214. Their 18 launches all came after their Home
request (0.16 to 1.08 s), none before. The quick tier's silence itself
was not seen again in 6 `e2e:quick` runs, but its cause is now seen and
closed, and the first silence still prints what the TV did. With
main `ceb61b05` merged, on WB-Pool-tv4, the full runs passed again (105 of
105, 219 of 219), and their 18 launches again all came after their Home
request.
