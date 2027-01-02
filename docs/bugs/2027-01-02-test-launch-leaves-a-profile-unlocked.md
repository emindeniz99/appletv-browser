# A profile with a PIN opens without it after a test launch

Status: fixed (22721be1)

Found on 2027-01-02 in the [review of what was merged](../audits/2027-01-02-review-since-1223.md)
(M1), and seen in the simulator. `-WBProfile <id>` opens a profile without its
PIN. After such a launch had ended, a launch by hand opened the same profile
without asking too, for as long as Lock After says. `mise run tv-check` ends
with such a launch of the profile the owner has in use.

**Cause.** The app notes in the Keychain when a profile was last open and
unlocked, so that a cold launch within Lock After need not ask. It wrote that
note for a profile that only the launch argument had opened, once as it opened
and again as the app left the front. The argument ends with the launch; the note
does not.

**Fix.** `ProfilePIN.markUnlocked`, the one place that writes the note, writes
none for a profile the argument opened (`ProfilePIN.openedByArgument`) until its
PIN is typed right in that launch. A note from before such a launch stays as it is.

**The class: what else outlives a launch made with a testing flag.**

- Settings given as launch arguments, and the test's profile, went to iCloud:
  [its own file](2027-01-02-tv-check-syncs-its-profile.md).
- Which profile was open last (`profiles.last`) is written for a profile the
  flag names. That is meant: tests rely on it, and `tv-check` puts it back.
- The update check's state from a test feed, the key of the compiled extra
  rules, App Language and a pairing made from a test secret were read in the
  code and are either kept apart or not written.

`ProfileTests/testAProfileOnlyTheTestFlagOpenedAsksAtTheNextLaunch` ends such a
launch in front and from the background and looks for the picker each time;
`testRecentUnlockSurvivesARelaunch` now types the PIN first.
