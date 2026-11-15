# A paired phone could approve its own add-ons and trusted rules

Status: fixed (5b468d96, 8ff3b249, 35d75020)

Found by reading the code before the repository goes public
(2026-11-15). A paired phone is not the TV's owner, and
[`privacy.md`](../privacy.md#userscripts-and-extensions) said the owner
confirms every install on the TV. Four ways round it:

- The install sheets' buttons were `installSheet.*`, not `tvOnly.`, so the
  phone's screen list showed Install and a `ctl` pressed it. The panel
  even offered them: `addons install` (or a file sent with `begin`), then a
  tap on the TV's Install from the phone, installed a script with nothing
  done on the TV. Nothing refused the phone's commands while a sheet was up
  (`PhoneRemote.isAsking` did not cover it).
- "Install Restored Add-ons?" was presented with `tvOnly: false` and its
  buttons were `restoredAddOns.*`: the phone could press Install there too.
- An edit from the phone that left a script's permissions as they were was
  saved with no sheet (`UserscriptLibrary.saveEdit`), so the phone could
  run new code with the grants the owner had approved for the old code.
- My Filters saved from the phone counted as the owner's own rules, which
  are trusted, so their `trusted-` scriptlets (click, set cookies, change
  page code) ran with no question on the TV. A backup restored from the
  phone did the same.

**Reproduced.** The e2e check "Install, pressed from the phone's list of
the TV's buttons, installs it on the TV" passed on main: it encoded the
hole as the expected behaviour. `AddOnEditingTests.plainSave` and
`sameGrants`, rewritten to expect the TV's sheet for a code-only edit,
failed on main (`UserscriptEdit.review` answered `save`).

**Fix.** Every button of the install sheets and of "Install Restored
Add-ons?" is `tvOnly.` (`tvOnly.installSheet.*`,
`tvOnly.restoredAddOns.*`), so the screen list leaves them out and agent
access refuses them. While a sheet is up the phones' commands answer
`busy` (`tvOnlyQuestion`, a marker view `TVQuestions.isAskingTVOnly`
reads), as for "Allow Trusted Rules?"; the restored add-ons' question is
`tvOnly` too. Every edit from the phone opens the sheet ("Save Changes");
`UserscriptEdit.review` now only says what the edit widens. My Filters from
the phone keep their rules, but a `trusted-` rule the TV does not run yet
waits (`MyFilters.received`, `waiting`), is left out of the conversion
(`textInUse`) and makes the TV ask "Allow Trusted Rules?" about My Filters;
Allow converts it, Don't Allow removes it. A phone's restore holds them the
same way (`RestoreContext.trustedRule`), and a backup or iCloud never
carries a rule that waits. The panel no longer lists the sheet's buttons.

Tests: `AddOnEditingTests`, `MyFiltersModelTests.phoneTrustedRulesWait`
and `phoneKeepsApproved`, `ProfileBackupTests.myFiltersTrustedFromPhone`;
e2e-secure's add-ons checks (the phone neither lists nor presses the
sheet's buttons, Select answers `busy`, agent access is refused; the TV's
remote presses them through `axe`) and its My Filters checks (the TV asks,
the phone cannot answer, Allow keeps, Don't Allow removes).

**Two follow-ups found by e2e-secure.** Refusing every command while a sheet
was up also refused the phone's read of the add-ons' list, which it sends as
soon as the TV's answer changes it, while the sheet is still closing; the
list stayed old. Reads of the list and of My Filters go through now
(8ff3b249). And the TV's answer about My Filters applied to every rule that
waited when it came, so a rule the phone saved between the question and the
answer was allowed unasked; the answer now covers the rules the question
named (35d75020).
