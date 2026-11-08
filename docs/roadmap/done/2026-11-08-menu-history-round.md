# Menu and history round

Menu and history round (owner, 2026-11-08, branch `feat/menu-history`):
- Screen awake: WebKit's "playing" keeps the screen awake and the audio
  session active whatever the page reports; only WebKit's "none" or
  "suspended", or its "paused" with 5 s of quiet reports, let the TV
  sleep (`PageMediaSession.verdict`;
  [`2026-11-08-screen-saver-during-video.md`](../../bugs/2026-11-08-screen-saver-during-video.md)).
- Now Playing in the TV's Control Center: traced (WebKit hides its player
  while the page is visible and active) and three switchable trials of
  the app's own Now Playing, none of which showed a card on the TV;
  parked in [`2026-11-08-control-center-no-audio.md`](../../bugs/2026-11-08-control-center-no-audio.md).
- When You Switch Tabs (Settings, and per site in This Site): Pause the
  Media or Keep Playing, so a radio goes on behind another tab
  (`BackgroundMedia`; [`engine.md`](../../engine.md#page-media)).
- A held Play/Pause opens the menu while page media plays, the media
  playing on under it ([`remote-controls.md`](../../remote-controls.md)).
- Menu buttons with a behaviour each: adjustments keep the menu open on
  themselves and the menu reopens there (`MenuBehavior`,
  `MenuFocusMemory`).
- Sections that wrap onto rows of at most eight, a menu that scrolls,
  and a THIS SITE section with the site's switches used most
  ([`engine.md`](../../engine.md#the-menu)).
- Tab History: each tab's history as a tree with times, from LIBRARY or
  a held Select on the menu's Back or Forward
  ([`engine.md`](../../engine.md#tab-history)).
