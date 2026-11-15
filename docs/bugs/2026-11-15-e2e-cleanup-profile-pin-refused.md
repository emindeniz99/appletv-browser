# e2e's cleanup cannot delete a test profile whose PIN the TV refuses

Status: fixed (b89c668a)

Seen on 2026-11-15 on the branch that removed the old input modes (tvOS
27.2 simulator, `WB-Pool-tv2`). In the second of two `mise run e2e:quick`
runs in a row, the cleanup at the end could not delete the run's test
profile (`Test e2e5ec00`). A probe showed the TV answering `wrong` to that
profile's PIN, 1234, which the run itself had set. The cleanup failed the
same way on two retries; the first run's cleanup had worked. Releasing the
simulator removed the leftover (the release resets the keychain and
uninstalls the app), so no later claim saw it.

What we know: the branch did not touch profiles or PINs. The e2e-secure
cleanup of `docs/bugs/2026-11-15-e2e-secure-leaves-profile-pin.md` relaunches
with `-WBProfilePIN none` for the default profile; the test profile's own
PIN is a separate item. Whether the PIN item was rewritten, the profile
locked after wrong tries, or the cleanup sent the PIN to the wrong profile
is not known.

Next: reproduce with two quick runs in a row on one claim, log the PIN
store's state for the test profile before the cleanup, and make the
cleanup delete the profile even when its PIN no longer matches (it owns the
profile), saying so in its output.

Not reproduced on 2026-11-15 (branch `fix/full-check-1115`, which does not
touch the remote or profiles; Release, tvOS 27.2 simulator `WB-Pool-tv1`,
fresh install and keychain reset first): two `mise run e2e:quick` runs in
a row on one claim passed 62/62 and 61/61 each, and both cleanups said
"1 test profile deleted; the default profile has no PIN". The PIN store
was not logged, since nothing failed.

Seen again on 2026-11-15 on `feat/remote-input-round2` (Debug, tvOS 27.2
simulator `WB-Pool-tv2`), in the first `mise run e2e:quick` of the claim,
after a `ui:only` run of FocusTransitions that ended on a fresh install:
both tiers passed (62/62 and 66/66), and the cleanup could not delete
`Test e2e5ec00`. `bun scripts/remote/e2e-secure-cleanup.mts --sim <udid>`
run by hand failed the same way. So it does not need two quick runs in a
row.

Cause, found on 2026-11-15: the cleanup unlocked `Test e2e5ec00` with the
PIN 1234 from its table of the PINs a run gives. e2e-secure gives that
profile 1234 and later, in the same run's PIN lock section, the pattern
U L D R U (`-WBProfilePIN ULDRU`), which replaces the PIN. Any run that
got that far left a pattern, so the TV answered `wrong` to 1234 and the
profile stayed. That is why it did not need two runs in a row, and why a
run that stopped before the pattern (or a branch that did not have it
yet) cleaned up fine.

Fix (b89c668a): the cleanup types no secret any more. For each test
profile a run locks, it launches the app into that profile with
`-WBProfilePIN none`, which takes off a PIN and a pattern alike, then
launches the default profile with `-WBProfilePIN none` again and deletes
the test profiles from there. It prints `CLEANUP  took the lock off 1
test profile`. The launches are `unlockLaunches` in
`scripts/remote/e2e-secure-cleanup.mts`, tested in
`e2e-secure-cleanup.test.mts`; a run that gives a profile another secret
next time needs no change in the cleanup.

Checked on 2026-11-15 (Debug, tvOS 27.2 simulator `WB-Pool-tv2`): a
launch with `-WBProfile e2e5ec00 -WBProfilePIN ULDRU` left the state a full
run leaves. The cleanup before the fix said `CLEANUP  a test profile
(Test e2e5ec00) could not be deleted`; the fixed one said `took the lock
off 1 test profile` and `1 test profile deleted; the default profile has
no PIN`. Two `mise run e2e:quick` runs in a row on one claim, at load
averages of 45 to 140, each failed checks of their own under that load
(stopped early before the pattern), and both cleanups deleted the test
profile and left the default profile without a PIN. Two more in a row at a load average of 45: the
first stopped early again; the second ran its whole PIN lock section, the
pattern included (65 of 66 checks), and both cleanups again said `took the
lock off 1 test profile` and `1 test profile deleted; the default profile
has no PIN`. The checks that failed (`the panel opens on its lock screen,
with the pad` in three of the four runs, `a pin in the state opens the PIN
sheet` in one) are not the cleanup's and were not looked into here.
