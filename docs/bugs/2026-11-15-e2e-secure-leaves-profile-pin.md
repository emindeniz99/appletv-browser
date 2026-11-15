# e2e-secure leaves a PIN on the default profile when it stops early

Status: open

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

Next: e2e-secure removes the PIN and its profiles in a cleanup that runs
whether its checks pass or fail, and checks at its start that the default
profile has no PIN.
