# Add-ons on the phone

Asked for by the owner on 2026-11-10 (ROADMAP step 11, item 1); branch
`feat/phone-addons`. Described in
[`remote.md`](../../remote.md#add-ons-on-the-phone), with the engine's side
in [`engine.md`](../../engine.md#userscripts) and what is stored and backed
up in [`storage.md`](../../storage.md#userscripts-and-extensions).

- Library > Add-ons on the phone lists the userscripts (built-in ones
  marked) and extensions with their version, where they came from, On and
  In Private Tabs; Check for Update; Delete after a question (a built-in
  script can only be turned off); Open Options and Open Popup on the TV for
  an extension that has them. The state's `library.addOns` number makes an
  open page follow changes made on the TV.
- Installing from the phone, by a pasted address or a file from Files
  (`.user.js`, `.crx`, `.xpi`, `.zip`, sent in parts as a restore is),
  opens the TV's own install sheet with its permission list; nothing
  installs without it. The page says the TV is waiting and shows the
  sheet's buttons from the screen list, so the owner confirms there or on
  the TV. The upload limit is the TV's own for a downloaded extension,
  32 MB (`ExtensionArchive.maxFileBytes`, 44.7 MB as base64); the archive
  reader's limits (64 MB unpacked, 4,000 files) and the userscript limit
  (5 MB) apply once it is read.
- A userscript editor: New Userscript (a header with `@match` for the
  TV's site and `@grant none`) and Edit Code, in a plain monospace
  textarea with autocorrect, capitals, spellcheck and wrapping off and a
  line count. A save reads the header again (`UserscriptEdit.review`): a
  new script, or a change to where it runs, its grants, `@connect` hosts,
  `@require` or `@resource` files or its world, opens the sheet; any other
  edit saves at once and marks the script edited, and Check for Update
  then asks before replacing the edits.
- Each site's CSS in a textarea and its hidden elements with Unhide and
  Unhide All. A change reaches open pages of that site at once
  (`SiteStyleRules.liveScript`), and others from their next load.
- Backup: the Add-ons section now carries what userscripts store
  (`GM_setValue`), the hosts they were let reach, and extensions' dynamic
  network rules and ruleset choices, each checked on restore as the app
  checks a write. An edited script's code was already covered as code; a
  test holds it to its edited mark and file name.

Checked: BrowserCore `AddOnEditingTests` (12 tests, one with 8 cases: what needs the sheet,
narrowing, `@grant none`, the template, the edited mark against an
update, CSS and Unhide edits, the live script run in JavaScriptCore) and
`ProfileBackupTests` (three new tests and the round trip with values,
hosts and rules; the secrets test now plants a session rule), with the
existing `SiteStyleRulesTests` and `UserscriptTests`; BrowserRemote
`AddOnCommandTests` (parsing, refusals, the locked session, the upload
limit) and `PanelStringsTests`. `mise run test`: every package suite
passed (1,346 tests; BrowserRemote 228 in 35 suites). In the tvOS 27.2
simulator: `e2e-secure` 128/128 with `checkAddOns`'s 13 checks
(`e2e-addons.mts`: install from a test-server address confirmed from the
panel's list of the sheet's buttons, Off and On, an edit saved without the
sheet and run after a reload, a new `@connect` host that opens the sheet
and is cancelled, site CSS on the open page 217 ms after Save, an element
hidden on the TV and unhidden from the panel in 107 ms, Delete), and
`e2e` 93/93. An earlier `e2e-secure` run failed the Websites check because
a manual session had left CSS on `localhost`; the check's own clean-up
now removes what an interrupted run leaves. In the iPhone 17 Pro
simulator's Safari (iOS 27.2), paired with the TV simulator: Library >
Add-ons, a script's page, Edit Code and a site's page drawn as intended
(screenshots); typing there with the simulator's keyboard was not tried.

Found on the way: the phone's screen list lists a UIKit alert's buttons
(Hide This Element?, Delete Profile) but a tap does nothing, since
`accessibilityActivate` does not run a UIKit alert action (as
`docs/testing.md` says for agent access). The install sheet is SwiftUI, so
its buttons work from the phone; the e2e presses the alert with `axe`.

Not checked in the simulator: picking a file from Files and typing in the
editor with the iPhone keyboard, and how long a large file takes from a
real phone (device checklist 51 to 53).

Decisions to look at:

- A change that only narrows what a script may do (an `@match` removed)
  also opens the sheet: telling widening from narrowing would mean knowing
  what each pattern covers, and removing an `@exclude` widens.
  `@exclude`, `@exclude-match`, `@noframes`, `@resource`, `@inject-into`
  and `@unwrap` count as well as the five named.
- Extensions have no version check: Check for Update opens the sheet for
  the extension's address again, which shows the version it finds against
  the installed one. One installed from a file has none.
- One site's CSS holds about 400 bytes: site rules keep their 3 KB share of
  the defaults budget (512 bytes a rule). The phone says so and the TV
  refuses more with `site-css-full`. A larger allowance would mean moving
  site CSS out of UserDefaults.
- An extension from a file takes its id from its manifest's name, so a
  newer file of the same extension replaces it; one with the same name
  installed from an address is a different extension.
- The file picker has no type filter: iOS does not know `.crx` or `.xpi`
  and would grey them out; the name decides, on the phone and on the TV.

Commits: `a31755d` (BrowserCore: edits, site rules), `f4bb866` (backup),
`05e364a` (protocol), `c3fada4` (the TV side), `c00db31` (the panel),
`934743b` (merge of main), `46eb4b3` (format, log lines), `140fd8c`
(panel badges), `d71c9f0` (e2e-secure).
