# This Site in private tabs

This Site in private tabs (2026-11-08, branch
`feat/private-blocking-toggle`): the owner could not turn ad blocking
off for a site in a private tab. Every This Site choice now works
there, in This Site, the menu and the phone's Page tab: private tabs
start from the saved choices, and a change lives in memory for private
tabs only (`PrivateSiteChoices` in BrowserCore), never reaches
`UserDefaults`, the store or the log, and goes with the last private
tab or the app ([`engine.md`](../../engine.md#this-site)). Hide an Element and
the cookie banner and tracking parameter switches no longer write a
private tab's site to `UserDefaults`, as they did before. The menu's
PAGE row got Pause Blocking (Resume Blocking), the header's blocking
switch in one press, in normal and private tabs (owner, 2026-11-08).
