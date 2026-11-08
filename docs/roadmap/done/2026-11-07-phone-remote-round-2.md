# Phone remote, round 2

Phone remote, round 2 (branch `feat/phone-remote-2`, owner's design of
2026-11-07; [`remote.md`](../../remote.md)):
- A Page tab: Zoom Out, the zoom level and Zoom In, Fit to Width, This
  Site's choices and switches, Clear Site Data and Reset This Site
  (asked on the phone first). It goes through `SiteSettingsModel`, now
  shared with the This Site panel, so private tabs are dimmed the same
  way. No pinch zoom.
- Back, Menu, Home and Select. The phone's Back stops at a tab's first
  page and does nothing on a new tab's start page, so it never leaves the
  app.
- The screen list (option A): on screens without the pointer the phone
  lists the controls in sections, marks the focused one and presses one
  on a tap; the TV pushes a new list when focus moves, a remote button
  goes down or the top screen changes. The accessibility runtime starts
  at launch while the phone remote is on: in the simulator 113 to 311 ms
  and about 4 MB, on the Apple TV under a millisecond. Private tabs'
  titles, addresses and sites are never listed, field values never.
- 66 BrowserRemote tests; `scripts/remote/e2e.mts` passed 53/53 in the
  simulator and on the Apple TV (2026-11-07). Not checked: the panel on
  an iPhone (only in a desktop browser at phone size), the list over
  the native player and on the search screen's result rows.
