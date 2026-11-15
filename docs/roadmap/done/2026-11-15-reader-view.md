# Reader view and Read Aloud

Reader and Read Aloud, asked for on 2026-11-15 (the roadmap's Reading
item; comparison candidate C49), branch `feat/reader-view`. The rules are
in [`engine.md`](../../engine.md) (Reader, Read Aloud), the rows in
[`DESIGN.md`](../../../DESIGN.md) (The page menu), the test page in
[`test-pages.md`](../../test-pages.md) (13h).

- **The article comes from Mozilla's Readability** 0.6.0, vendored
  unchanged in `Browser/Resources/Readability` (Apache-2.0), run in
  WebKit's client world. `isProbablyReaderable` decides after each load
  whether the page menu offers Show Reader; the row stays in its place,
  dimmed, on a page without an article. It replaces the app's own
  densest-container guess.
- **Reader is drawn over the page, in the same web view**, in a shadow
  root, with the page hidden under it. Back and Hide Reader show the page
  again where it was, with no reload and nothing in the tab's history.
  Before, Hide Reader loaded the page again at its top. Smart focus reaches
  the article's links; the remote scrolls it as any page.
- **Its look**: Automatic (Dark with Dark Pages or the Apple TV in Dark,
  else Light), Light, Sepia, Grey and Dark, in the page menu's Theme row,
  which takes Dark's place in Reader; a text size from 70% to 200% on the
  Zoom row. The app's text styles in points, measured on the page so a
  site's zoom or viewport does not change them, a 32 em column, each
  look's text at 7:1. Kept for the profile; private tabs keep theirs in
  memory.
- **Read Aloud** reads the article with the system's voices, a block at a
  time, the block being read washed in the accent. It reads in the page's
  language (or the one the detector is sure of) when the Apple TV has a
  voice for it, and says so when it has none.
- **Play/Pause pauses and resumes Read Aloud**, as it pauses a video in the
  page and as every audio app on the TV does; two presses within half a
  second raise the toolbar with the reading as it was, as over page media.
  With Read Aloud off, Play/Pause is the toolbar's cycle.
- **Use Reader Automatically**, Website Settings > Reading, Default Off as
  in Safari; the phone's Websites list names it.

Code: `Reader.swift` and `ReadAloud.swift` in BrowserCore (`ReaderOffer`,
`ReaderTheme`, `ReaderStyle`, `ReaderScript`, `ReadAloudVoice`,
`ReadAloudPress`), `BrowserTab` (Reader section), `ReadAloudPlayer`,
`PageMenuView`, `BrowserViewController` (Reader section,
`handleReadAloudPlayPause`).

Tests: package `ReaderTests` (15), and the Reader rows and the new field in
`PageMenuTests`, `MenuActionsTests`, `WebsiteKindTests` and
`PanelStringsTests`; UI `ReaderTests` (5).

Not done: a second typeface and RSS (C49's other two ideas); Now Playing
for Read Aloud; the phone's Page tab has no Use Reader Automatically row
(it has none of the Page section's newer rows either).

Commits: `eeae24ab` (Readability), `4c134b22` (Reader and Read Aloud),
`2b582dc8` (the phone's name for the setting), `0307c56a` and `d7b324b1`
(the test page and the UI tests), `46e1661e` (sizes measured on the
page), and the docs.
