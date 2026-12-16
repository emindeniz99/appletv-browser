# Moving the clock forward ended the PIN's wait

Status: fixed (4bea16d2)

Found by reading, in the tracked-sources check of 2026-12-17
([`research/2026-12-17-tracked-sources.md`](../research/2026-12-17-tracked-sources.md#worth-taking-ranked),
item 3), after sofa-tv-browser moved its PIN wait to time since boot.
Confirmed by `ProfilePINsTests` before the fix: a minute's wait, a second
in, ended when the wall clock moved a day forward.

Cause: `PINBackoff.remaining` measured the wait from the last wrong PIN's
`Date` to `Date()`. `PINRecord.clampFuture` handled a clock set back (the
failure in the future moved to now); a clock set forward made the wait
look over. tvOS Settings offers no manual clock that we know of, so only
network time could move it; not checked on the TV.

Fix: the time of the last failure is an `UnlockStamp` (the wall clock,
`mach_continuous_time` and the uptime, as the last unlock already keeps),
and the wait runs on `mach_continuous_time`. That clock counts the time the
TV sleeps, so a TV that sleeps through a wait wakes with it over, and
nobody can set it. `systemUptime` was not used: it stops while the TV
sleeps.

- A relaunch on the same boot keeps the wait where it was: the record
  comes back from the Keychain and the clock ran on.
- A restart sets the continuous clock back to zero, so the wait cannot be
  timed across it. It starts again in full from the first look at the pad
  after the restart, and that moment is written back
  (`PINRecord.restartUntimedWait`). One boot is told from another as the
  last unlock does it (`UnlockStamp.isSameBoot`, which `ProfileRelaunch`
  now uses too): the continuous clock moved forward, and as far as the
  wall clock, give or take a minute.
- A wall clock set by more than a minute either way counts as a restart:
  the wait starts again in full. Moving the clock never shortens a wait.
- A record written before the fix keeps its count; its wall-clock time
  (`t`) is not read, so a wait it was in starts again in full.
