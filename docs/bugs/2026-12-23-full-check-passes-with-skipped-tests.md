# The full check records a pass for tests that did not run

Status: fixed (44573682)

Found by the review of 2026-12-23 (its L8), by reading. Not in the app: the
record decides whether a release may go out
([`testing.md`](../testing.md#the-milestone-check)).

- **Skipped tests.** Three UI tests can skip themselves when the simulator
  does not give what they need. xcodebuild then ends with 0, the class
  counted as "ok", the commit was recorded, and no line of the summary said
  so. The check of 2026-12-23 that let 0.9.0 out had one such test,
  `testHoldPlayPauseRaisesTheToolbarWhileMediaPlays`. A class that ran fewer
  tests than it has, or none, passed the same way.
- **Unknown files.** The app and the UI tests build every source file in
  their folders. One that nobody had added to git was built and tested, and
  the commit recorded did not hold it. The record left such files out of its
  question; the merge gate asks with them.

## Fix

- `scripts/ui/results.py` reads each run's log again. Every declared test must
  have run, and no other. A skipped one must be in
  `scripts/ui/known-skips.txt` with the reason it gave. Anything else fails
  the class, in `ui:only` as in the full check, and the summary names each test
  left out with its reason. The package tests go by the same list.
- `scripts/gate/full-check-passed.sh record` takes the commit that was checked
  and refuses while the checkout has any file the commit does not, a source
  file hidden by an ignore rule included, and says which. The check says so
  as it starts too, before the hours it takes.
- `scripts/ui/classes.py` counted `ClosedPagesTests.testState()`, a helper
  that returns a value, as a test.

The list holds one UI test today. The two that press Play/Pause twice
(`FocusTransitions`, `doublePlayPause`) and the Now Playing one in
`ClosedPagesTests` fail the check when they skip.

## Tests

`scripts/gate/full-check.test.mts` runs the real check over a small repository
with stubs for the tools; eight of its nine tests fail on the scripts from
before. `scripts/ui/test_results.py` and `test_classes.py`.
