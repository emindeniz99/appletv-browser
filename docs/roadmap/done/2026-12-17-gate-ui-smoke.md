# The merge gate's opt-in UI smoke

The merge gate compiled the UI tests but ran none. On 2026-12-16 a change
that made two `PageIsolationTests` fail reached main through the gate and
stayed there for a day
([`2026-12-17-fetched-subtitle-hooks-on-every-page.md`](../../bugs/2026-12-17-fetched-subtitle-hooks-on-every-page.md)).
`PageWorldScriptsTests` now guards that invariant in the package tests.
The owner also wanted a UI check a branch can ask for when it touches
page-world scripts, windows or the video shim.

`mise run gate -- <branch> --ui-smoke` runs the UI test cases listed in
`scripts/gate/ui-smoke.txt` on the gate's own UI test build, in a pool
simulator, before it pushes. The list starts with three cases:

- `PageIsolationTests/testThePageFindsNoNameOfTheBrowsersStartScript`
- `PageIsolationTests/testThePageFindsNoNameOfTheBrowsersStartScriptWithBlockingOn`
- `PageIsolationTests/testTheNativePlayerLeavesNoTraceOnThePagesVideo`

## Two ways to run the cases

Both reuse the gate's build; neither builds again.

1. **The merged tree's `ui:only`** (`scripts/ui/only.sh`), given the gate's
   DerivedData with a new `--derived-data <dir>` option. It already starts
   the tree's own test server on a port it has checked is its own, hands
   the tests the simulator's phone-remote ports, gives each class a fresh
   install with the keychain and privacy grants reset, and runs under the
   `native-tests` lock with a timeout. The gate reads the results from
   xcodebuild's `Test Case … passed` lines.
2. **A dedicated `xcodebuild test-without-building`** in the step, with a
   result bundle read by `xcresulttool`, and possibly
   `-retry-tests-on-failure` for the retry. Exact results, but the step
   would copy `only.sh`'s test server start, port check, reinstall and lock
   (about 50 lines). Those copies drift: the port check was fixed in
   `only.sh` on 2026-12-17, after two runs shared a server. And
   `-retry-tests-on-failure` retries every failure at once, on the same
   install, without asking whether the Mac was busy.

Chosen: the first. Runner-up: the second, if the gate ever needs per-case
detail that xcodebuild's output does not print.

## How it judges

- A case passes only on its own `passed` line. A case that did not run (a
  rename, a runner that never started) fails the gate. A script test also
  checks that every listed case exists in `BrowserUITests` and has a reason.
- Judged by the load, as the e2e step is (`watch-load.mts`). A failure on a
  quiet Mac stops the gate at once. A failure on a busy Mac keeps its log,
  waits for a quiet Mac, and runs the failed cases once more. A pass then
  merges, and the gate prints `UI smoke passed on the second run` with the
  cases that failed first. A second failure stops the gate.
- The simulator comes from the pool with the caller's token plus
  `-ui-smoke`, so the gate never takes or releases a simulator its caller
  holds. It is released after each run, before any wait.
- With `--e2e` it runs on the Release simulator build, before the e2e
  checks. With `--continue` nothing changes. A docs-only merge skips it.
  Without devlock the gate stops before merging, since the pool needs it.

## Checked

- `scripts/gate/ui-smoke-step.test.mts` (11): a pass on the gate's build
  with nothing built and the simulator given back; `--release` with
  `--e2e`'s build; a quiet failure stops at once; a busy failure reruns
  only the failed case and says so; two busy failures stop; a case that
  did not run fails; no simulator fails before any test; every listed
  case exists and has a reason. Three of them fail when the step stops
  reading the `passed` lines.
- `scripts/gate/merge-gate.test.mts` (6): the option, its usage line, the
  stop without devlock before any git call, and `--ui-smoke` with `--e2e`
  and `--continue`.
- A real gate run in a throwaway clone whose `origin` is a local bare
  repository, with its own `WB_WORK_ROOT` (so its own merge worktree) and
  the shared compile cache. It merged this branch, passed lint, the
  Release build, the package tests and the UI test build, ran the three
  cases (3 of 3 passed) and pushed only to the local repository. The step
  took 229 s at a load of 350 to 511, 90 s of it booting a shut-down pool
  simulator. Alone on the same build with the simulator booted, it took
  103 s (load 155 falling to 48). No quiet Mac was seen that day.
- Not run for real: `--ui-smoke --e2e` (the Release simulator build), and
  a failing case in a real gate. The script tests cover both paths.
- `mise run lint`.
