# A refusal check in the phone e2e can pass on a busy Mac when it should fail

Status: open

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
delays of seconds are real.

Next: find every such check, and give each one a barrier where it can have
one. After the message that must do nothing, send one that must be
answered, and look once its answer has come. That proves the first message
was handled only if the TV handles one phone's messages in order, which the
fix has to confirm first. Where there is no such order (a second connection,
the certificate check), say in the check that it is a fixed wait. Until
then the gate prints "passed on a busy Mac" under a pass whose load reached
the limit (`scripts/gate/watch-load.mts`).
