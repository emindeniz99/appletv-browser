# The design review's findings, fixed before the repository goes public

The design review of the finished app (2026-11-16) listed two things that
must be fixed, five that should and seven cheap ones. Built the same day
on branch `fix/design-review`. The rules they changed are in
[`DESIGN.md`](../../../DESIGN.md).

Must fix:

- **A focused text cell on the start page is the light platter**, as the
  same page's row in the Save for Later list. Save for Later's and
  Recently Closed's cells used the system's card style, a grey lift at
  1.72:1. `lint:tokens` now fails on `.buttonStyle(.card)`.
- **The install sheet shows what Run Among the Page's Scripts hands the
  page when the switch is turned on.** The switch is the last control of
  Permissions, the warning stands directly under it, and turning it on
  scrolls the warning into view; it started under the screen's bottom
  edge. A system alert was not an option: the sheet's controls are
  `tvOnly.` and a phone can press an alert (`lint:alerts`). The warning is
  a row drawn as a footer, because asking the list to scroll to a section
  footer ended the app (`UITableView` raised, tvOS 27.2 simulator).
  `InstallSheetTests/testTurningTheSwitchOnShowsItsWarning` holds it.
- **Every focus stop on the install sheets shows.** A row that only says
  something has no fill at rest and the light platter when focused. It
  used to look like a button and show nothing when focused. The rows stay
  focus stops, as in tvOS Settings > General > About: a list scrolls only
  to what takes focus.

Should fix:

- **Shelves scrolled up fade out under the toolbar** over 40 pt, and
  nothing shows through its glass. SwiftUI's scroll edge effect
  (`safeAreaBar`, `scrollEdgeEffectStyle`) drew nothing under a toolbar
  that lives in another host, so this is a mask.
- **The PDF reader's page label** sits on the safe area's bottom edge
  (60 pt, was 40) and is as tall as a toast.
- **Site tiles start on their cell's leading edge** (x 80, was 144) on the
  start page, in Bookmarks and on the search screen.
- **Copy:** Pointer Speed (was Cursor Speed); the Reader theme Gray (was
  Grey); Remove from Save for Later in the list too (was Delete); "Tells
  websites which device this is, so they send the page made for it."; and
  Desktop (Mac) (was Desktop (Mac Safari), a word the app never shows).
  Bookmarks' empty screen named the old menu ("Press Play/Pause … choose
  Favorite") and now names Share's Add Bookmark.
- **The sidebar's focused row keeps its shadow** at the pinned block: it
  fades out over the 12 pt above the divider, where the list cut it off
  in a hard band.

Cheap ones:

- Empty screens (Bookmarks, Save for Later, History) have a title and a
  description in Subtitle 1.
- The error screen has one sentence under its title that says what
  happened or what to try.
- A Settings row that opens a list shows its value and the chevron; the
  ‹ › went. Left and Right still step the value.
- The page menu's rows that Reader dims stay dimmed behind the open Theme
  choices.
- Reader's themes show a swatch of their page colour.
- The install sheets' rows are Headline.
- DESIGN.md says what the app draws over the native player's video (the
  subtitle line) and why, and has an Open items section with the motion
  tokens.

Not touched here: the native player's Skip buttons and the link menu's
length, which the owner decided on `fix/owner-picks-1116`, and the app
icon.

Checked in the tvOS 27.2 simulator, Dark and Light, and in Turkish. Not
checked on the Apple TV: how the fade under the toolbar and the sidebar's
shadow look on the real glass.

Commits:

- `de78f38e` fix(start): give a focused text cell the light platter
- `b5aa324c` fix(userscripts): show the page-world warning under its switch
- `9a68ded5` fix(start): fade shelves under the toolbar and align tiles to titles
- `2d9f406e` fix(pdf): put the page label on the safe area's bottom edge
- `f5a56a61` fix(sidebar): fade the focused row's shadow at the pinned block
- `5a85daa8` fix(copy): use one word for the pointer, Save for Later and the Mac
- `2ab954a6` fix(design): fix the design review's small findings
- This file and DESIGN.md came in the commit after them, `docs(design): write the design
  review's fixes into DESIGN.md`.
