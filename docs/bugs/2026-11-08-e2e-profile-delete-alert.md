# e2e's last profile check leaves the test profile undeleted

Status: open

`mise run e2e` failed its last check, "the test profile is deleted again,
from an alert whose Delete the phone sees as destructive", in three runs
out of three on 2026-11-08, on `fe9707b` (main then) with the Release
build for the simulator: 90 of 91 checks passed. The runs were the first
`mise run full-check`, a rerun on a fresh install in a pool simulator, and
a run in a newly created simulator at load average 7, so neither the pool,
the UI tests run before it, nor load explains it.

What the check saw: Edit Profile opened (`edit true`), the alert came up
and the phone listed its Delete as destructive (`alert x true`), and after
the remote's Right and Select presses (`axe` keys 79 and 40, up to four
Selects) the top screen was the profile picker with `e2e0e2e0` still
listed. So either the presses chose Cancel, or Delete ran and the profile
stayed. Not looked into further: the branch that found it changes no app
code. The docs record 91 passing checks on `fix/phone-pin-per-session`
earlier the same day, so something merged since then is the first
suspect.

The test profile stays in the simulator's app after a failing run; the
next run launches it with `-WBProfilePIN none`, which removes its PIN, so
the leftover does not lock that run out.
