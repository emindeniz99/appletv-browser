# Favourites open as apps (C32)

A site with a TV layout works best full screen, as Orbrisa's web apps
open, and some people want one at launch. The options are in
[`c32-favourites-web-apps.md`](../candidates/c32-favourites-web-apps.md).

- **Open as App** in a favourite's held menu on the start page, checked
  while on. Only a favourite can be an app; the flag is stored with the
  bookmark (`"a": true` in its row), so backups, iCloud and the phone
  carry it. Each profile has its own, as with bookmarks.
- Choose the tile, on the start page or the search screen: the app opens
  in a tab of its own (`WebApp.placement`). Its tab comes back as it was
  the next time; the empty start page on screen becomes its tab; else
  you get a new one. A private request never takes a normal app's tab.
  The tab keeps the bookmark's id in the saved session.
- Over the app's own site the browser shows nothing: no pill while it
  loads, and Up at the top and Left at the edge stay the page's
  (`ToolbarMachine`, `.webApp`). Back works as on any page and raises
  the toolbar on the app's first page; Play/Pause raises it as anywhere.
  A page of another site in that tab brings the pill back.
- Settings > Tabs > On Launch lists each app by its tile's name, after
  Last Session and Home Page. The app opens in front of the last
  session's tabs (`settings.launchApp`). An app that stopped being one
  falls back to Last Session.
- The Top Shelf's tile of an app favourite opens it as the app
  (`appletvbrowser://open?…&app=1`), while the favourite still is one.
- The phone's bookmark editor has the Open as App switch for a
  favourite (`bm` `edit` with `app`), and the bookmark list sends it.
- A bookmark made in a run now takes its stored id when the list is
  saved (`BookmarkRows.storedIDs`), so On Launch's app and the app's tab
  find it after a relaunch.

## Checked

- BrowserCore: `WebAppTests` (which pages count, which tab opens),
  `OnLaunchTests`, `ToolbarStateTests` (no pill, Up and Left stay the
  page's, Play/Pause and Back still raise), `BookmarkRowsTests` (the
  `a` key, stored ids), `ShelfLinkTests` (`app=1` links),
  `LibraryEditsTests`, `LibraryCommandTests`, `SessionStoreTests` (the
  app's tab comes back); the full `mise run test`, `mise run
  test:scripts`.
- `WebAppTests` in the tvOS 27.2 simulator: the app's tile opens
  `/hang?s=4` with no pill over the whole load and focus on the page,
  and Back raises the toolbar on the address; On Launch set to the app
  opens it at the next launch.
- `mise run e2e:quick` (84 and 87 checks), and the Library group of
  `e2e-secure` (`--only "the library"`, 37 checks): the phone's Edit
  turns Open as App on and off on the TV, name and address kept.
- `mise run lint`, a Debug `build:sim`.

Not checked: the TV itself (device checklist 106): a real site's TV
layout, its own edge menus, the Top Shelf tile.

Commits:

- `dc96d3db` feat(library): open a favourite as an app, full screen in its own tab
