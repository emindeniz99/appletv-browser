# Design stage 5: the page menu, Website Settings, tvOS-style Settings

The fifth stage of the redesign ([`DESIGN.md`](../../../DESIGN.md), the plan
in [`2026-11-12-safari-for-tvos.md`](../../design/2026-11-12-safari-for-tvos.md)),
built on 2026-11-14 on `feat/design-stage5`. Described in
[`engine.md`](../../engine.md).

- **The page menu:** eleven rows with Zoom first, as the app's own panel on
  the system's glass. A probe of the system `Menu` failed: Zoom became a
  submenu, it cannot open on a chosen row, and the phone cannot press it.
  It opens on Zoom's larger button, or on the row last adjusted on the same
  page within five minutes. The Zoom row shows the page's real level
  ("155%, Fitted"); at Default the level reads at full contrast.
- **Pointer Mode per site:** Smart Focus, Pointer or Clicks Only, beside
  the menu; a site's choice replaces Touch Surface on its pages. A stored
  value the app no longer knows reads as Default for that one field, so
  one old record cannot empty the site list.
- **No Translate:** the 27.2 SDK marks the Translation framework
  unavailable on tvOS.
- **Website Settings** as a panel, split from This Site, with system rows.
- **Settings follows tvOS's own Settings layout** (owner, 2026-11-14): a
  centred bold title, a picture on the left with the focused row's
  explanation under it, the list on the right half at 38 point labels.
  Website Settings shows the site's tile; the profile editor shows the live
  avatar. Grid panels keep the leading layout. The rows' inset stays the
  system's 20 points: a `Form` sets it per row.
- **The phone's sheet** is titled Website Settings, as the TV is.

Not checked: the TV, Light, Larger Text at the accessibility sizes, Reduce
Motion and Increase Contrast.

Commits: `678c299`, `9731ac8`, `b62e3be`, `c377b51`, `b93fae5`, `93ee024`,
`160d99d`, `cd3b613`, `29736ba` and `8f095bd`, merged in `6b9beb2`, and the
docs commit that adds this file.
