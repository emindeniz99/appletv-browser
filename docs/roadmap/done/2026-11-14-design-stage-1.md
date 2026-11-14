# Design stage 1: tokens and the 175% zoom

The first stage of the redesign ([`DESIGN.md`](../../../DESIGN.md), the plan
in [`2026-11-12-safari-for-tvos.md`](../../design/2026-11-12-safari-for-tvos.md)),
built on 2026-11-14 as two branches side by side: `feat/design-tokens` and
`feat/zoom-175-fit`. No screen changed its structure.

- **Tokens.** `DesignTokens.swift` in BrowserCore transcribes `DESIGN.md`'s
  front matter, with a Light and a Dark value for every colour, and
  `DesignTokensTests` compares the two files in both directions. The app
  stays Dark only: `Theme.appearance` is the one place stage 7 changes.
  `AccentTheme` has its Light values.
- **Text styles, radii and colours.** 105 fixed font sizes became tvOS text
  styles; radii and colour literals come from the tokens. The backdrop is
  one solid `neutral`; the HUD, the toast and the private pill are
  capsules; section headers are sentence case in Callout.
- **Lints.** `mise run lint:tokens` fails on a colour, font size or radius
  typed into a view (`scripts/lint/design-tokens.py`, its allow list for icon
  art). `mise run lint:design` runs Google's `@google/design.md` 0.4.0 on
  `DESIGN.md` and fails on its errors; its warnings are explained in
  `DESIGN.md`.
- **Zoom.** Default Page Zoom is 175% (`ZoomSteps.defaultPageZoom`). A page
  too wide for it is fitted to the width each time it loads, never below
  100%; the site does not keep it (owner, 2026-11-14, after one wide
  article lowered every page of its site). A zoom the owner sets is kept for
  the site at any level, and Default forgets it.

Found on the way: Sunset's Light value measured 4.496:1 and became
`#B75000`; tvOS has no text style for Subtitle 1; the menu's labels
truncate more at the larger sizes (the menu goes in stage 6).

Not checked: the TV, Light, the other UI test classes (the milestone
check), and the CSS zoom fallback on a tvOS without WebKit's view scale.

Commits: `eb95f22`, `bb79f8a`, `a4b3ec1`, `7e5cebd` and `fbea03c`, merged
in `869fad2`; `7bcd7a5` and `3b770fa`, merged in `142d042`; and the docs
commit that adds this file.
