# Settings on the phone, and search engines with keywords

Asked for by the owner on 2026-11-10 (ROADMAP step 11, items 4 and 5);
branch `feat/phone-settings`. Described in
[`remote.md`](../../remote.md#settings-on-the-phone) and
[`engine.md`](../../engine.md#search-engines-and-keywords).

- Library > Settings on the phone: every setting of the TV's Settings
  screen a phone may change, drawn from one description the TV sends
  (sections; switch, choice, number and text items with their titles,
  lines, values and allowed values in the TV's language; hidden and
  dimmed), with search over titles and lines. Settings > Ad Blocking's
  list switches are in it too. A change is written through the property
  the Settings screen binds to, held to the values it offers, so the same
  side effects run. The state's `settings` number makes an open page ask
  again when anything changes on the TV.
- The description is built next to `BrowserSettings`
  (`SettingsDescription`) from BrowserCore's `SettingID`, and
  `SettingsCatalogTests` holds every key `BrowserSettings` stores and every
  row of the Settings screen to the list or to a written reason
  (`SettingsCatalog.leftOutKeys`, `leftOutRows`). The phone remote's own
  security, profiles and PINs, agent access and the clear and reset
  buttons stay on the TV.
- Search engines (`SearchEngines` in BrowserCore): engines of the user's
  next to the built-in ones, any of them the default, a keyword for each
  (`g`, `ddg`, `b`, `br`, `eco`, `y`, `sp` for the built-in ones), and
  YouTube, Wikipedia, IMDb and Vimeo with one press. `<keyword> <words>`
  in the address bar, or typed on the phone, searches that engine; the
  address bar's first row says so. Addresses are http(s) with one `%s`
  outside the host and no credentials. Settings > Search Engines on the TV
  and Library > Settings > Search Engines on the phone manage them. The
  list has a 3 KB share of the defaults budget, from the settings room
  (13 to 10 KB), recorded in [`storage.md`](../../storage.md#userdefaults-budget).
- A backup carries the engines and a custom default
  (`BackupSettings.rules`), read back as a launch reads them.

Checked: BrowserCore `SearchEnginesTests` (keyword parsing: `yt cats`, a
keyword alone, one that is also a site, case; template validation;
twenty engines and engines at their longest against the share; storage;
suggestions), `SettingsCatalogTests`, `DefaultsBudgetTests`,
`ProfileBackupTests` (a round trip and damaged records), and the existing
`URLResolver`, `SearchSuggestions` and `SpokenInput` suites; the whole
BrowserRemote suite with the new `SettingsCommandTests` and
`PanelStringsTests` (223 tests in 34 suites with the core ones above). In
the tvOS 27.2 simulator: `e2e` 93/93 and `e2e-secure` 115/115, with
`checkSettings`'s 15 checks (`e2e-settings.mts`: 148 items drawn, the
four kinds changed and read back, refusals, an engine added on the phone
and searched by its keyword on the TV, Make Default, Delete, Guest). An
earlier run had one failure before those checks, the panel's Menu press
not opening the menu, which passed on the rerun (open bug
[`2026-11-08-e2e-failed-under-load.md`](../../bugs/2026-11-08-e2e-failed-under-load.md)).
Settings > Search Engines was read through agent access with a preset
added and its dialog open. Not checked in the simulator: the TV's engine edit sheet and the
dialog's buttons (agent access cannot press a confirmation dialog's
buttons), and the address bar's keyword row; the device checklist has
them (47 to 49).

Questions for the owner: the description's titles repeat the Settings
screen's strings (the same catalogue keys, so the Turkish is shared)
rather than the screen being drawn from the description; a keyword alone
searches the default engine rather than opening the engine's site; a
keyword search of another engine sends no suggestions at all.

Commits: `4561362` (BrowserCore engines), `2797d46` (engines on the TV),
`fa1ae37` (the description, protocol and panel), `16a5bee` (backup),
`cc9e1b8` (e2e-secure).
