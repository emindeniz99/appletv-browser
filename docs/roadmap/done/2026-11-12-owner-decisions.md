# Owner decisions of 2026-11-12: trusted rules, restored code, the guide

Three small decisions by the owner, on branch `feat/owner-decisions-1112`.

- **Trusted rules from a list added by address.** Before: a list added by
  address never ran its `trusted-` scriptlets; they were dropped at every
  conversion, with no way to allow them. Now they run once the TV asked
  "Allow Trusted Rules?" and the answer was Allow. The question is the
  TV's alone (`tvOnly.` buttons, phone commands `busy` while it is open),
  also for a list added from the phone. The answer stays with the list in
  the profile's keep suite, through every update of the list; removing
  and adding the list asks again. A restore never brings an answer in.
  Described in [`engine.md`](../../engine.md#trusted-rules-from-a-list-added-by-address).
- **Restored code waits for the TV.** Before: a restore from the phone or
  a profile copy wrote userscripts and extensions with their code, and
  they ran from the next page load with no question on the TV. Now each
  one written with its code is held, switched off with the backup's
  switch kept, until "Install Restored Add-ons?" on the TV is answered
  Install; Don't Install removes them. Built-in scripts and add-ons
  restored without their code are as before. Described in
  [`privacy.md`](../../privacy.md#userscripts-and-extensions) and
  [`storage.md`](../../storage.md#backup).
- **Play/Pause on the Remote Controls Guide.** Before: over the guide a
  fresh profile opens on, Play/Pause did nothing, from the Siri Remote or
  the phone's Menu. Now it closes the guide and opens the menu.
  [`remote-controls.md`](../../remote-controls.md) has the new cells.

Checked: `TrustedListRulesTests` and the new `ProfileBackupTests` cases,
then every package test (1,166 and 33, none skipped);
`FocusTransitions.testPlayPauseOnTheControlsGuideOpensTheMenu` and
`testMenuHome`; `e2e:quick` (59 of 59). By hand in a tvOS 27.2 pool
simulator: a fresh install's guide closed into the menu on Play/Pause and
on the phone's Menu; `/filters/trusted.txt` added from the phone channel
raised the question, the phone's Select and Menu answered `busy`, Don't
Allow left `/trusted-rules` at `plain=ran trusted=no` across a relaunch,
and after removing and adding the list again, Allow gave `trusted=ran`,
still there after a relaunch with no question. An unanswered question
closed by a deep link came back at the next launch.

After merging main at `d205538` (explicit App ID, per-TV-user data,
hot and cold history), in a pool simulator: the full `e2e` (93 of 93) and
`e2e-secure` (187 of 187). Then the restore question by hand: one
userscript installed through the install sheet ran on its page; a backup
of the add-ons from the phone channel, restored with Replace, raised
"Install Restored Add-ons?". Until it was answered the script did not run
on its page, and the phone's switch could not turn it on. Not Now closed
it until the next launch, Install made the script run again, and Don't
Install on a second restore removed it. That check found a bug: Not Now
showed the question again at once, since every answer asks for the next
question; Not Now now holds until the profile opens again.

Not checked: the Apple TV.

Commits: `8dc6d8f`, `b772db8` (docs), `583128b` (the guide), `545a09a`
(the two questions), the merge of main, and the Not Now fix.
