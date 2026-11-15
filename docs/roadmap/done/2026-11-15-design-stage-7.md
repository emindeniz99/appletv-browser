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

- **After main's stage 6d and native-player merges**, the old menu's
  exemption left the tokens lint, and the Design Options rows and keys are
  left out of the phone's settings catalog as TV only.
- **With Light on**, the window holds its appearance while the app is in
  the background: the system's other-appearance snapshot redraw had left
  the start page with nothing focused on the way back.

Checked: `mise run test` (1,472 tests in 258 suites, and 92, 261 and 33 in
the other packages), the scripts' lint tests, `mise run lint`, a Debug
simulator build, SidebarTests (9) and LinkModeTests (19), FocusTransitions
(62 of 63 in one run on the final head; `testErrorScreenHoldsFocus`
failed there and passed alone), the phone remote's quick tier (62/62 and
61/61 on a clean install), and before and after
screenshots of the chrome in Light and Dark, English and Turkish, at the
default size and Accessibility XXXL, with Increase Contrast and Reduce
Transparency, in the tvOS 27.2 simulator. Not checked: the TV, VoiceOver
(the simulator has none), the other UI test classes, the full e2e and
e2e-secure tiers.

Commits: `585672a`, `e8ed6c9`, `c2f16d4`, `249d63d`, `53c3ce0`, `98b1901`,
`9144e43`, `2e4736f`, the merges of main and the fixes after them, this
file's last docs commit, and the commit that turns Light on, the branch's
last.
