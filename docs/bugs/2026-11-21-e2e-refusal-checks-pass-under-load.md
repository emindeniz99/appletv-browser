# A refusal check in the phone e2e can pass on a busy Mac when it should fail

Status: fixed (ae9efd10, 6f2024f0, 88817814)

Found on 2026-11-21 while fixing
[`e2e-load-rises-during-run`](2026-11-21-e2e-load-rises-during-run.md); no
run is known to have passed this way. The gate's docs said a busy Mac
never makes a check pass by mistake. That holds for a check that waits for
something to happen, and not for one that waits a fixed time for something
not to happen. Under load the thing can happen late, after the check has
looked.

Examples, all in the quick tier the gate runs:

- "a replayed message is refused" (`scripts/remote/e2e.mts`): the replayed
  click is sent, then after `sleep(1000)` the page title must still be
  `A 1`. If the TV wrongly accepted the replay but took longer than a second
  to act on it, the title would change after the check passed.
- "a wrong certificate hash gets no session"
  (`scripts/remote/e2e-secure.mts`): it waits 8 s for a session that must
  not open (the comment there says why there is no failure to wait for).

On 2026-11-21 one profile Delete took more than 15 s at a load of 247, so
delays of seconds are real. On 2026-12-03 they were minutes: an
`e2e-secure` run in another worktree started at 22:49:10, was still
running at 23:04:20, past its lock's 900 s, and sat at 0% CPU while the
one-minute load average was 290 to 490 (about 350 when it was seen). On
the same Mac a page under the native player sent a report that reached
the test server 8.8 s later
([`2026-11-22-player-watchdog-page-stops-reporting.md`](2026-11-22-player-watchdog-page-stops-reporting.md)).

## Cause

The checks, not the app. Thirteen checks in `e2e.mts`, `e2e-secure.mts`,
`e2e-profiles.mts` and `e2e-subtitles.mts` decided "nothing happened" from
a fixed wait: a bare `sleep` before the check, or an answer that did not
come within one (`(await early) === null`). Six of them are in the quick
tier. None asked the TV whether it refused.

## The ways to prove a refusal, compared

1. **A longer wait.** Still passes whenever the effect comes later than the
   wait, and makes every run slower. Rejected.
2. **The TV's answer over the channel**: a notice (`dimmed`, `locked`,
   `busy`, `screen-changed`, `share-invalid`), a close code (4401, 4410,
   1008), an HTTP status. Proves the refusal itself. It exists only where
   the protocol answers: a replay, an agent request without agent access and
   a message before enrolment get no answer on purpose, and adding one is a
   protocol change in the app.
3. **The TV's log line** `Refused: <reason>`, which `RemoteServer` writes
   where it turns a message away, at the point an accepted one goes on to
   the app. Proves the refusal. Simulator only: the script reads the app's
   container.
4. **A barrier**: a later message on the same connection whose effect the
   check waits for, and only then a look. Sound only if the TV keeps one
   connection's order, which the code does: the server reads a socket's
   frames in order on its serial queue; the inbox hands commands to the main
   thread in order (only adjacent pointer strokes merge); `perform` handles
   each at once; every message to a phone goes out through the same serial
   queue in the order the main thread made it, agent answers one main-thread
   turn later. Works on the Apple TV too. Needs an effect the refused message
   would have changed, so the test page now counts its clicks (`A 1 #3`).
5. **A positive control**: the same command, allowed, acts. Proves the check
   can see the effect, not the refusal.

The choice: 2 wherever the TV answers. Elsewhere 3 and 4 together: the log
for the proof in a simulator, where the gate and the milestone check run,
and the barrier as a second proof and the only one on an Apple TV. Plus 5
where the run had not already shown the command working. Runner-up: 4
alone, which works on the TV too but needs an effect of its own for each
check.

A fixed wait stays only where there is no answer and no order to lean on:
a second connection, or a handshake WebKit leaves pending. It goes through
`fixedWait` (`scripts/remote/channel.mts`), so the check's line ends with
`a fixed wait of N s: <why>`, and the gate's `passed on a busy Mac` now
points at those lines.

## The checks audited

Answered by the TV, unchanged: the seven HTTP refusals, a wrong token
(4401), a used code (4410), a wrong key (1008), an expired transfer secret
(4401), a shared link that is not an address, a press on a stale list, a
press on something not on screen, the locked session's commands, Back and
Home (`locked`), a profile the TV does not have, a wrong PIN or pattern,
the secure transport's refusals (origin, secret, used code, the token
alone, a foreign hash, each with its log line), the typed code's Allow and
Deny, the add-on sheet and trusted-rule questions (`busy`, agent press
refused), and the Settings, Library and subtitle refusals. "Digits do
nothing on a pattern's pad" already had a barrier (the arrow after them).

Changed (the old way, then the new one):

| Check | Tier | Before | Now |
| --- | --- | --- | --- |
| before it enrols, the code's socket gets neither the panel nor the state | quick | 1.5 s with no answer | the log's refusal; a state published meanwhile to the test phone; the code's own `enrolled` as the barrier |
| without agent access, ui and press are refused | quick | 1 s with no answer | the log's two refusals; no answer before the state of the page opened after them |
| a replayed message is refused | quick | the title after 1 s | the log's refusal; the page's click count after a fresh click sent after the replay |
| a size the TV does not offer (60%) is refused | quick | barrier only | the barrier and the `dimmed` answer |
| a value This Site does not offer is refused | quick | barrier only | the barrier and the log's refusal |
| the phone's Back on a tab's first page leaves the tab and the app alone | full | 1.5 s | an address opened after the Backs, in the same tab; no "App in the background" in the log |
| Back on a new tab's start page does nothing | full | 1.5 s | the same barrier |
| cancel closes the pad; a key with no pad up does nothing | full | 0.8 s | the next switch's pad as the barrier, opening empty |
| the other session is still locked meanwhile | full | its last state, read at once | its own `locked` answer to a command |
| a locked session gets no bookmarks | full | the answer and 2 s with no file | the answer alone: `locked` is given where a file would be made |
| opened in a tab, the transfer address pairs nothing | full | 1 s, then the log | the one-time secret then pairs the Home Screen copy, and the log holds that one pairing |

Declared fixed waits (`fixedWait`, or the words in the check's line):

- a wrong certificate hash gets no session (quick, 8 s): WebKit leaves the
  handshake pending and the TV never sees a request.
- an edit of a profile with a PIN changes nothing yet, and a wrong PIN
  leaves the profile as it was (quick, 1 s each): the pad and its message
  are the TV's answers; the name is read on the watcher, a second
  connection.
- the five Open on TV refusals (full, 1.5 s): the panel's status is the
  refusal, set where it decides not to send; the TV side is the watcher.
- moved away from the edge, the page stops (quick, 0.8 s): the scroll also
  ends 0.3 s after the last push, so this check cannot fail;
  `EdgePushTests` hold the rule.
- Remove takes the subtitle file out (full, 1.5 s): no answer says the
  player has no file.

## What would have caught it

`lint:refusals` (`scripts/lint/refusal-checks.py`, in `mise run lint`): in
`scripts/remote/e2e*.mts` it fails on a bare `sleep` (or a `setTimeout`
promise) right before a `check(`, and on `(await x) === null` inside one.
On the scripts before this fix it reported the thirteen checks above. Its
tests (`scripts/lint/test_refusal_checks.py`) hold the old replay and
enrolment checks as findings.

## Checked, 2026-12-04

On `fix/test-flakes` with main `d8b9f696` merged, a Debug build,
WB-Pool-tv3:

- **The replay check fails when a replay is accepted.** With a fresh
  double click sent in place of the replayed bytes (a local change, not
  committed), "a replayed message is refused" failed on its count: `B 1 #6
  after #4`, two clicks where one was allowed.
- **That run found a bug in the new log reading.** Three other checks
  failed too, with "no refusal in the TV's log", although the TV had
  logged each refusal. The mark counted the empty string after the log's
  last newline, so it was one line too high, and the first line written
  after it was never read. Fixed in `6f2024f0` (`app-log.mts`, with tests
  that hold the old reading as wrong).
- **Then `mise run e2e:quick` passed 6 of 6 times**, each on a fresh
  install, at one-minute loads of 5 to 40: 63 of 63 and 79 of 79 checks.
  Each changed check passed on its own proof: "the TV logged the refusal",
  "answered dimmed", `B 1 #5 after #4`, "nothing before enrolled; the test
  phone got a state meanwhile".
- **Then the full suites passed with main `3473edb5` merged**: `e2e` 105 of
  105 and `e2e-secure` 214 of 214. The first full `e2e` had failed the
  stray-PIN-key check, because the next switch's pad never came. It now
  asks again when the TV answers "busy" (`88817814`); the run after
  counted no busy answers.
- With main `ceb61b05` merged (its new `checkSiteCSSRefusal` already
  proves each refusal by the TV's answer, and passes `lint:refusals`), on
  WB-Pool-tv4 at loads of 4 to 8: `e2e` 105 of 105, `e2e-secure` 219 of
  219.
