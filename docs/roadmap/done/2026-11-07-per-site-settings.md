# Per-site settings

Per-site settings (2026-11-07; details in
[`engine.md`](../../engine.md#this-site)): This Site holds Page Zoom, Request
As, Dark Pages, Pointer Mode, Block Ads and Trackers, Autoplay, Pop-ups,
JavaScript, Clear Site Data and Reset This Site beside the old switches,
in Page, Content and Data sections; the menu's Dark button is remembered
per site; Settings > Website Settings lists every site with a choice of
its own (`f8f4a1b`). The choices take an 8 KB share from per-site zoom
([`storage.md`](../../storage.md#userdefaults-budget)). Checked in the
simulator: request as, JavaScript off, autoplay block, pop-ups block and
allow, Dark and Clear Site Data on the test pages, and a focus UI test
for the panel's rows and Reset's alert. On the Apple TV (tvOS 27.2,
2026-11-07): the panel showed every row with JavaScript and Clear Site
Data enabled (both passed the bridge check), Request As iPhone and
JavaScript off reached the test server, Clear Site Data took the test
site's cookie, and Autoplay > Block paused `/audio?autoplay=1`.
