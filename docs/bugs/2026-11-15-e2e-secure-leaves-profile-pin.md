# e2e-secure leaves a PIN on the default profile when it stops early

Status: fixed (6f37706)

Found while building the sidebar (2026-11-15, tvOS 27.2 simulator). After
e2e-secure runs that failed part of the way through, the pool simulator's
default profile kept the PIN a check had set. The next phone and agent
sessions on that simulator stopped at the PIN prompt until the app was
relaunched with `-WBProfilePIN none`. The runs also left an "E2E" profile
under Recently Deleted, and a UI test left a second profile ("Me").

Releasing a pool simulator resets its keychain and uninstalls the app
(`scripts/sim/pool.mts`), so the next claim starts clean. The problem is
inside one claim: an agent that reruns e2e-secure after a failure starts
from the state the failed run left.

Fixed: e2e-secure's exit handler runs `scripts/remote/e2e-secure-cleanup.mts`
(checks passed or failed, an exception, a terminate), which relaunches the
app in the default profile with `-WBProfilePIN none` and deletes the test
profiles; and its first check finds a PIN left by a run that was killed
before it could clean up, says so and clears it the same way. Seen in the
tvOS 27.2 simulator: a PIN set by hand and another left by a run stopped in
check 7b were both cleared, with a `NOTE` line, and the run passed.

Not covered: Ctrl-C under `devlock run` also stops the cleanup (devlock kills
the command's process group); the next run's start check is the backstop. A
deleted test profile stays under Recently Deleted: the phone has no Delete
Now.
