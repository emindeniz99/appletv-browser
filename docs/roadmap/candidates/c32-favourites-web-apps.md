# C32: favourites as web apps

Area: Library. Row C32 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

Done on 2026-12-18 with the first option of each choice below
([`2026-12-18-favourites-as-web-apps.md`](../done/2026-12-18-favourites-as-web-apps.md)).

**The problem.** A site with a TV layout (a dashboard, a media site's TV
page) works best full screen, as Orbrisa's web apps open: no browser
around it, and at launch if you want it. Here a favourite opened as a
page under the toolbar and the reading pill.

**Where the switch lives.**

1. A flag on the favourite (Open as App). Taken: a site may have several
   favourites and you may want only one as an app; the Top Shelf and On
   Launch point at a favourite, not at a site; the flag goes with the
   bookmark into backups, iCloud and the phone's editor.
2. A setting per site in Website Settings. A visit from a search result
   would lose the toolbar too, and On Launch would still need a page to
   open.

**How the toolbar comes back.**

1. Back as on any page: back a page while there is one, the toolbar on
   the app's first page, and a second Back leaves the app (DESIGN.md's
   rule for first pages). Play/Pause raises it as anywhere. Taken: Back
   still goes back through the app's own pages.
2. Menu once always raises the toolbar. Back would stop going back
   through the app's pages, and you press Back more than any other button.
3. A held press. tvOS keeps held Back for the Home Screen, and the app
   uses held Play/Pause and held Select (the native player, the pointer).

Up at the top and Left at the leading edge stay the page's in an app:
web apps keep their own menus at the edges, and Orbrisa lets swipes
scroll them.

**Which tab.**

1. A tab of its own, found again. Taken: open the app again and it shows
   where you left it. The empty start page on screen becomes the app's
   tab; else the app gets a new tab. A private request never takes a
   normal app's tab, or the other way round.
2. The current tab. You lose the page that was there, and the app loads
   from its start each time.

**Which pages count.** Only the favourite's site (its registrable
domain). A sign-in on another site in the app's tab brings the pill and
the toolbar back, so no other site can pass for the app.
