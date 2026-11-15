# Design stage 7: Light, accessibility and the chrome

The last stage of the redesign ([`DESIGN.md`](../../../DESIGN.md), the plan
in [`2026-11-12-safari-for-tvos.md`](../../design/2026-11-12-safari-for-tvos.md)).
Part A, on `feat/design-stage7a`, gave every screen outside the chrome its
Light colours and the accessibility settings (merged in `dd7f578`, its
review fixes in `c6f2c1c`). Part B, built on 2026-11-15 on
`feat/design-stage7b`, did the chrome and turned Light on. The findings and
their status: [`audits/2026-11-14-stage7-light-accessibility.md`](../../audits/2026-11-14-stage7-light-accessibility.md).
Described in [`engine.md`](../../engine.md), The toolbar, The page menu and
The sidebar.

- **One chrome surface.** The toolbar, its name chip, the page menu,
  Share, the sidebar, the reading pill, toasts and hints draw one glass
  with one tint (`chromeSurface`), where three greys showed over one page.
  The pill and the toast still read lighter than the toolbar over a white
  page in Dark, for a reason not found (DESIGN.md, Colors). Every surface
  has a `hairline` edge, 2 pt `hairline-contrast` under Increase Contrast,
  and is `chrome-opaque` under Reduce Transparency.
- **Focus and selected.** A focused control of the chrome is the new
  `platter-focus` with a shadow and, in Light, an edge (`FocusPlatter`);
  the page menu's white-on-white row (1.02:1) and the segment switch's
  black-on-black focus are gone. A selected segment has a `primary` label
  on the wash, which gains a 2 pt accent outline under Increase Contrast.
- **The pill** writes white or black by the colour it shows (`PillInk`);
  its progress line, and the toolbar's loading line, stay the accent (the
  owner's choice) on a `progress-track`, 4.46:1 to 5.61:1 measured in the
  four cases where the line alone fell to 1.28:1. The name chip's text is
  resolved for the app's appearance, the chrome has a shadow in Light, and
  History's and the search screen's rows focus to the light platter.
- **Larger Text.** The page menu and Share are 860 points wide at the
  accessibility sizes, with two-line rows that scroll in the safe area;
  the sidebar's rows grow and its switch stacks.
- **Reduce Motion.** Focused controls of the chrome do not grow, toasts
  and hints fade, the sidebar's rows go to their places at once. The
  pointer keeps its glide (owner, 2026-11-15).
- **From the design checks.** Share hangs from its own button, as the
  page menu does. Over the start page the toolbar's glass takes
  `surface-raised-2`: its body went from 1.17:1 to 1.43:1 on the Dark
  backdrop, with the edge round it. The focused current-tab row has the focus look alone.
  VoiceOver starts on the current tab in the sidebar and All Tabs.
  History lists its visits on the search screen's cards. Bookmarks shows
  Favorites and Bookmarks as sections, and its hint line once.
- **The UIKit chrome** (the pointer, the link ring, the pill, the toast)
  sets its layers' colours again when the appearance or contrast changes.
- **The tokens lint** checks every file, the chrome too; its part B
  exemption went with the old menu, which stage 6d deleted.
- **Design Options (TEMPORARY)** in Settings > Advanced: the toolbar as
  three groups or one capsule, the sidebar wide or narrow, the glass
  darker or lighter, defaulting to the owner's lean (three groups, wide,
  darker). The toolbar on main drew one capsule, so three groups is a new
  default look. They leave in one commit once the owner picks on the TV.
- **Light is on.** The app follows the system's appearance;
  `-WBAppearance` still picks one for a launch, and the Top Shelf's
  pictures stay Dark.

Checked: the package tests of the branch (ChromeContrastTests,
PillInkTests, ToolbarDrawingTests, PageMenuSizeTests, DesignOptionsTests,
TeachingHintsTests, DesignTokensTests and the toolbar and sidebar suites),
the scripts' lint tests, `mise run lint`, a Debug simulator build, and
before and after screenshots of the chrome in Light and Dark, English and
Turkish, at the default size and Accessibility XXXL, with Increase
Contrast and Reduce Transparency, in the tvOS 27.2 simulator. Not checked:
the TV, VoiceOver (the simulator has none), the UI test classes, the
phone remote's e2e tiers, and Light on every screen outside the chrome
beyond part A's check.

Commits: `585672a`, `e8ed6c9`, `c2f16d4`, `249d63d`, the docs commit that
adds this file (`53c3ce0`), `98b1901` and its docs commit, and the commit
that turns Light on, the branch's last.
