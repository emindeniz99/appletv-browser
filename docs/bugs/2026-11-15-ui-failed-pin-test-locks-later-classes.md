# A failed PIN test locks the app, and the UI classes after it all fail

Status: open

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
