# Phone and Siri trust fixes before the public release

Four problems found by reading the code before the repository goes public
(2026-11-15), each confirmed with a test and fixed on
`fix/phone-and-siri-trust`, and one small Keychain fix beside them. In
each, a paired phone or Siri could act for the TV's owner.

- **A phone never approves code**
  ([bug](../../bugs/2026-11-15-phone-approves-own-addons.md)). The install
  sheets and "Install Restored Add-ons?" are the TV's alone: `tvOnly.`
  buttons, and every phone's commands answer `busy` while one is up. Every
  edit of a script from the phone opens the sheet, not only one that widens
  its permissions. `trusted-` rules the phone adds to My Filters, saved or
  in a restored backup, wait for "Allow Trusted Rules?" on the TV; Don't
  Allow removes them. The panel no longer offers the sheet's buttons.
- **A PIN typed at the TV unlocks no phone**
  ([bug](../../bugs/2026-11-15-tv-pin-unlocks-asking-phone.md)). After a
  switch from the phone, that phone stays unlocked only when it typed every
  digit of the right PIN itself (`PinEntryTypists`). One right PIN on a
  phone's own lock screen still unlocks the TV too.
- **The session lock holds when a command runs**
  ([bug](../../bugs/2026-11-15-command-runs-after-session-locked.md)): the
  server checks it again just before the main thread runs the command.
- **Siri waits for the PIN**
  ([bug](../../bugs/2026-11-15-siri-past-profile-lock.md)): a command waits
  behind the locked picker and runs after the PIN; Siri hears no favourite
  of a locked profile.
- **The phone says pattern for a pattern** on its lock screen and its copy
  of the TV's pad ([bug](../../bugs/2026-11-15-phone-pattern-says-pin.md)),
  which the owner saw on the phone.
- **The phones' Keychain item is updated in place**
  ([bug](../../bugs/2026-11-15-keychain-write-loses-pairings.md)): a kill
  between the old delete and add lost every pairing.

Docs: [`privacy.md`](../../privacy.md#userscripts-and-extensions),
[`remote.md`](../../remote.md#add-ons-on-the-phone) (Profiles, My Filters
on the phone, Add-ons on the phone),
[`design/profiles.md`](../../design/profiles.md#from-the-phone).

Tests: every BrowserCore package test passes (2,123 on the merged branch,
among them the new
`RemoteServerTests.commandLockedBeforeItRuns`, `PinEntryTypistsTests`,
`SiriAccessTests`, `MyFiltersModelTests.phoneTrustedRulesWait` and
`phoneKeepsApproved`, `ProfileBackupTests.myFiltersTrustedFromPhone`, and
`AddOnEditingTests` as rewritten); UI tests
`ProfileTests.testSiriWaitsForThePIN` (new), `testPINLocksAndUnlocks`,
`StorageSurvivalTests.testAddOnsSurviveEmptiedCaches` and both
`InstallSheetTests`; `mise run e2e` 104 of 104 and `mise run e2e-secure`
199 of 199, with the new checks for each fix. Getting e2e-secure green took
four test-only commits: wait for the TV's sheet to close before a reload,
reach Don't Allow with Left, answer a question a failed check left open,
and turn a script on only once the panel shows it off.

Commits: `aa739091` (session lock), `d549b633` (PIN typists), `5b468d96`,
`8ff3b249` and `35d75020` (the TV approves code), `6e0c3431` (Siri),
`5edab192` (Keychain), `ddf28c84` (pattern wording), and `84651af1`, main
merged in after the injected-code trust fixes, whose install sheet now
focuses Cancel and whose `ScriptletTrust` moved to BrowserBlocking.
