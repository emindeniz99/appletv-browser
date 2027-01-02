# The Apple TV check can sync its test profile and end up in the owner's

Status: fixed (22721be1)

Found on 2027-01-02 in the [review of what was merged](../audits/2027-01-02-review-since-1223.md)
(L4), by reading. It has not happened: the logs the check has kept say "no
iCloud account".

With Sync with iCloud on, `mise run tv-check` would copy its profile, "Test
7ec4ec00", to every other Apple TV of the account, along with the settings its
launch arguments name. Deleting the profile leaves a marker under its id, which
is always the same, so the next run's profile would be deleted as "deleted on
another TV" while the check uses it, and the app would go to the default profile.
The check asked which profile is open only once, right after the launch.

**Fix.** Every test launch, by a script or a UI test, turns the sync off with
`-icloud.sync NO`; the app reads the setting from there and writes nothing.
`mise run lint:test-launches` asks for it. And `tv-check` ends the run
(`WrongProfile`) as soon as the app says that another profile is open.

Two more things it should not have done are fixed with it. It started on a TV
that said Idle, which pyatv lists as not verified; now only Asleep and Screensaver
count as free (L5). And its first launch ended private tabs that were open in the
browser, which are in memory only; the app now says in its log that there are
some, without the page, and the check does not start
([testing.md](../testing.md#the-apple-tv-check)).

Tests: `scripts/device/tv-check.test.mts` and `scripts/lint/test_test_launches.py`.
The sync with a real iCloud account was not run.
