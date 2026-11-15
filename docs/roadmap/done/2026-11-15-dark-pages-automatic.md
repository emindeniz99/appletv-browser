# Dark Pages: Automatic, and Safari 27's page menu glyph

The owner asked on 2026-11-15 for a site, a news site in their example, to
be dark at night and normal by day. The app follows the Apple TV's
Appearance since design stage 7 part B, and the Appearance's own Automatic
is Light by day and Dark at night, so Dark Pages gained Automatic: the page
is dark while the app is drawn Dark. Branch `feat/dark-pages-automatic`.
The rule is in [`engine.md`](../../engine.md#dark-pages), the page menu's
rows and the toolbar's glyph in [`DESIGN.md`](../../../DESIGN.md) (The
page menu, The toolbar), the glyph's sources in
[`research/2026-11-15-page-menu-glyph.md`](../../research/2026-11-15-page-menu-glyph.md).

- **Settings > General > Dark Pages** is Off, On or Automatic, Off by
  default (inversion changes how every site looks, so it is asked for).
  The row's explanation names Settings > General > Appearance. Guest has
  the same row.
- **Per site**: Website Settings, the page menu and the phone's Page tab
  offer Default, Off, On and Automatic. The page menu's Dark became a row
  that opens its choices beside the menu, as Pointer Mode's does; it was a
  switch that kept the menu open.
- **Live**: when the appearance changes, every open tab whose Dark Pages is
  Automatic, private tabs included, switches at once without a reload
  (`BrowserViewController.appearanceChanged`). A private tab's choice stays
  in `PrivateSession`, in memory.
- **Storage**: Settings stores the choice's name; a site's record stores
  it under `d`. A switch stored before (defaults, site records, backup
  files, iCloud) reads as On or Off. The phone's Settings list and Library >
  Websites show and set Automatic.
- **The page menu button** draws `text.menu`, three lines with the last
  one shorter, as Safari 27 does on iOS, iPadOS and visionOS; `text.alignleft`
  on tvOS 26, which has no `text.menu`. It was "AA" (`textformat.size`),
  Safari's on iOS 15 to 17.

Code: `DarkPages` (`DarkPages.swift`), `SitePreferences.dark` and
`darkPages(settings:)`, `BackupSettings.Rule.darkPages`,
`BrowserAction.siteDarkPages`, `PageMenu.darkChoices` in BrowserCore;
`BrowserSettings.darkPages` and `appearance`, `PageMenuView`'s submenus,
`ToolbarView.pageMenuSymbol` in the app; `CHOICES.dark` and the
`automatic` string in the phone panel.

Tests: package `DarkPagesTests` (each choice in each appearance, settings
and site records stored by older builds, backups, the page menu's
choices) and the updated `SitePreferencesTests`, `MenuActionsTests`,
`ProfileBackupTests` and `ProfileCopyTests`; UI tests
`FocusTransitions/testDarkPagesAutomaticFollowsTheAppearance` (flips the
simulator's appearance and reads the page's state from `/dark-state`'s
title), `testThisSiteChoicesAndReset`, `testPrivateDarkPagesStayPrivate`,
`testPageMenuPointerModeChoices`, `testPageMenuChoicesStayPrivate`;
`e2e:quick` (62 and 61 checks) and the full `e2e-secure` (188 of 189: the
one failure is the open bug
[`2026-11-15-e2e-subtitles-remove-replay.md`](../../bugs/2026-11-15-e2e-subtitles-remove-replay.md)).
The phone's `e2e-settings` now uses Bolder Text as its switch and sets
Dark Pages to Automatic; `e2e` sets a site's Dark to Automatic. The full
`e2e` was not run.

Not tried on the Apple TV, and not with the Appearance's own Automatic at
dusk: the simulator flips Light and Dark directly.

Commits: `adb9a2a` (Dark Pages' Automatic and its tests), `f7f7f8f` (the
page menu glyph), and the docs commit after them.
