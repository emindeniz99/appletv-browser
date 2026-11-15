# A failed PIN test locks the app, and the UI classes after it all fail

Status: fixed (3d92328, 7e77abe, 55d72a4)

Found by the milestone check on main at `12c9ce0` (2026-11-15). After
`testPINLocksAndUnlocks` failed
(`docs/bugs/2026-11-15-ui-profile-tests-fail.md`), the next UI classes run
with `scripts/ui/only.sh` failed every test: LinkModeTests 19 of 19 and
PlaybackHardening 17 of 17, with "no page" and "profiles.card.aaaaaaa2
... Locked with a PIN". On a fresh install both classes passed in full.

Cause: the PIN test sets a PIN on a test profile and removes it at its
end, so a failure in between leaves the profile locked. `ui:only` does not
reinstall the app between classes, so the next class starts on the lock
screen. One real failure turned into 36 false ones.

The milestone check also runs only three UI classes (FocusTransitions,
PlayerAndSignIn, ProfileTests, in `scripts/full-check.sh`). Seven classes
(AllTabsTests, LinkModeTests, PlaybackHardening, SidebarTests,
StorageSurvivalTests, TabHistoryTests, TrustedClickTests) ran only
because the agent added them by hand, and one of them found
`docs/bugs/2026-11-15-ui-storage-survival-play-pause-address.md`.

Next: make the PIN test remove its PIN in teardown whatever happens; make
`ui:only` start each class on a fresh install (or document an opt-out);
make the milestone check run every UI class except Monkey and
RemotePresses, with a timeout that fits.

Fixed for the class, in three commits:

- `3d92328`: `testPINLocksAndUnlocks` registers a teardown block that
  relaunches the profile with `-WBProfilePIN none`. Teardown blocks run
  after a failure too, so the PIN goes whatever happens. The test also
  starts with that flag, so a PIN an earlier run left cannot turn Set PIN
  into Change PIN.
- `7e77abe`: `ui:only` starts each class on a fresh install. Before a
  class it uninstalls the app, resets the simulator's keychain and
  privacy grants as a pool claim does, installs the build again and runs
  that class alone. Every class runs after one failed; the exit status
  says whether any did. `--keep-install` keeps the old single run.
  `WB_UI_TIMEOUT` now bounds each class's run.
- `55d72a4`: `scripts/full-check.sh` reads the classes from
  `BrowserUITests/` and runs all of them but `Monkey` and
  `RemotePresses`, with `WB_UI_TIMEOUT=2700` per class
  (`FocusTransitions` took 1,908 s in this check). From this check's logs
  the ten classes take about 58 minutes of test time. Its header comment,
  `docs/testing.md` (The milestone check, Iterating on a change) and the
  roadmap's open question about the left-out classes say so.

Checked (Release, tvOS 27.2 simulator `WB-Pool-tv1`):

- With an `XCTFail` put in for the run right after the PIN is set (not
  committed), the PIN test failed there, the teardown relaunched the
  profile, and the stored profile list then had no PIN flag for
  `aaaaaaa2`.
- `ui:only` with two classes reinstalled before each, ran both, printed
  one line per class and exited non-zero when one failed. With nine
  classes (the hold test, ProfileTests, LinkModeTests, PlaybackHardening,
  SidebarTests, StorageSurvivalTests, TabHistoryTests, AllTabsTests,
  PlayerAndSignIn) every class passed, 73 tests, LinkModeTests and
  PlaybackHardening right after ProfileTests.
- The whole milestone check was not run with the new list; the owner
  runs it at the merge.
