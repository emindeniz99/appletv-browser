# A profile can be opened while it is deleted for good

Status: fixed (3da1b214)

Found by the review of 2026-12-23 (L3). In 0.9.0 and before.

Another Apple TV deleted a profile, or somebody pressed Delete Now. WebKit
removes the website data first, which takes a second or more. The profile
stayed on the list until that was done, so its card could still be chosen.

## What went wrong

The profile opened, and its files were deleted under it. What was done in it
from then on went into new files. The profile was in no list and waited for no
deletion, so nothing removed them.

A PIN pad that is up already had the same gap: the profile it is for could go to
Recently Deleted meanwhile, with its PIN, and the right PIN opened it.

Both seen in the simulator on `e4f5dc3a` (Release). With the deletion held for
12 s, a phone's switch opened the profile, and its folder was there again after
the deletion had ended. With the TV's pad up, a phone deleted the profile; the
right PIN then opened it.

## Fix

- `ProfileRemoval` takes the profile off the list and out of Recently Deleted
  before anything waits. The picker loses its card at once, and Restore cannot
  bring back a profile whose files are going.
- From then on the profile is also marked for the next launch. An app that
  ended in the middle used to keep the rest. (The mark went with the last file
  at first; it stays now:
  [bug](2026-12-24-deleted-profiles-folder-comes-back.md).)
- `ProfileSwitch.start` and the picker at launch open only what is on the list
  (`ProfileOpening.mayOpen`). The picker stays, and a phone hears "profile-gone".
- A choice that is refused leaves a locked picker locked. The lock was taken off
  before the switch began; now it ends as the next profile opens.

Tests: `ProfilesTests` and `ProfileOpeningTests` in BrowserCore;
`SwitchCommandTests/testAProfileBeingDeletedForGoodDoesNotOpen` (the deletion
held by `-WBTestSlowDeletion`) and
`SwitchCommandTests/testARightPINOpensNoProfileDeletedUnderItsPad`.
