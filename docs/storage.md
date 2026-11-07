# Storage

What WB keeps on the Apple TV, where it lands, and what a system purge
takes. tvOS gives an app two stores it promises to keep: `UserDefaults`
(Apple staff once put its budget near 500 KB) and the Keychain. It can
empty `Library/Caches` and `tmp` while the app is not running.

## Where things land

Measured in the tvOS 27.2 simulator (`WebBrowser-Testbed`) on 2026-11-07,
after signing in to a local test site that sets a 30-day cookie and writes
`localStorage`. Paths are relative to the app's data container.

| What | Where | Purgeable |
| --- | --- | --- |
| Cookies of normal tabs | `Library/Cookies/Cookies.binarycookies` (WebKit's network process writes it) | no |
| Local storage, IndexedDB | `Library/WebKit/<bundle id>/WebsiteData/Default/<origin hash>/` | no |
| Compiled ad block list | `Library/WebKit/<bundle id>/ContentRuleLists/` | no |
| WebKit's HTTP cache, Cache API, HTTP/3 hints | `Library/Caches/<bundle id>/WebKit/` (`NetworkCache`, `CacheStorage`, `AlternativeServices`) | yes |
| WebKit's shader cache | `Library/Caches/com.apple.WebKit.GPU/` | yes |
| Site icons | `Library/Caches/Favicons/` | yes |
| Diagnostics log | `Library/Caches/Diagnostics/wb.log` and `wb.1.log`, at most 128 KB each | yes |
| Media and network scratch files | `tmp/` | yes |
| Settings, bookmarks, history, per-site zoom, saved tabs | `Library/Preferences/<bundle id>.plist` (`UserDefaults`) | no |
| Tab snapshots | memory only | n/a |
| Private tabs | memory only (non-persistent data store) | n/a |

## What a purge takes

To stand in for a purge, we stopped the app, deleted `Library/Caches` and
`tmp`, and launched it again. The restored tab came back signed in: the
test server logged `cookie='wbsession=user42'` on the first request, and
the page read its `localStorage` value back. Settings, bookmarks, history
and the saved tabs came back too. The purge took the site icons (the app
fetches each one again when a tile or page needs it), WebKit's HTTP cache
and the shader cache. A site's Cache API data goes with them, which the Cache
API allows.

WebKit keeps cookies in `Library/Cookies`, outside the folders a purge
empties. Apple's tvOS guide still promises only `UserDefaults` and the
Keychain, and the simulator cannot show what a real purge takes, so the
owner decided on 2026-11-07 to keep a Keychain copy of the cookies anyway
(next section). The cookie copy that `TARGET.md` once listed in
`UserDefaults` never existed in this app.

## Keychain copy of the cookies

`CookieVault` (`Browser/Store/CookieVault.swift`, rules in `CookieBackup`
in BrowserCore) copies the persistent, unexpired cookies of WebKit's
default store to the Keychain:

- Generic password items, service `<bundle id>.cookie-backup`, one item per
  16 KB chunk (account `0`, `1`, ...), accessible after first unlock, this
  device only, so they never reach iCloud or a backup.
- At most 256 KB. Past that the cookies that expire soonest are left out;
  a cookie over 8 KB is never copied. Session cookies are never copied.
- Written 5 seconds after the last page load of a normal tab and when the
  app goes to the background, and only when the cookies changed. Nothing
  is written until the launch restore has finished (`CookieBackupGate`):
  a restore cut short would otherwise have its partial set overwrite the
  whole copy. A backup asked for meanwhile runs once the restore is done.
- At launch, before the first page loads, the backed-up cookies that
  WebKit's store lacks go back in, but only when the store looks purged:
  fewer than a quarter of the unexpired backed-up cookies are still in it
  (`CookieBackup.looksPurged`). A purge takes WebKit's whole cookie file;
  a sign-out removes only one site's cookies, and a backup taken before it
  (say the app was killed within the 5 s before the next backup) must not
  sign the user back in. With a single site backed up, a sign-out of that
  site looks like a purge and is undone; the next backup then forgets it.
  The first page waits at most 3
  seconds for it; a restore that takes longer goes on in the background
  (`Deadline` in BrowserCore races it against a timer, since cancelling
  cannot interrupt a WebKit callback). A cookie WebKit
  still has keeps WebKit's value. A backup with a missing chunk restores
  nothing.
- Private tabs use another store, which the copy never reads.
- Clear Cookies & Website Data and Reset Everything delete the copy.

Checked in the simulator: after signing in to the local test site, we
stopped the app, deleted `Library/Cookies` and `Library/WebKit`, and
launched it again. The first request of the restored tab carried
`wbsession=cookietest` and the page said "Signed in". Clear Cookies &
Website Data then left no item of the app in the simulator's Keychain
database, and the reloaded page arrived without a cookie.

## UserDefaults budget

`DefaultsBudget` in BrowserCore gives history 160 KB (400 entries, none
over 2 KB) and the saved tabs 112 KB (500 tabs, none over 4 KB), measured
as the app encodes them. Open tabs have no limit; the session keeps the
newest 500, as many as Safari on iPhone keeps open, and a typical tab takes
about 200 bytes, so 500 fit. The app trims history to its share on every save,
dropping the oldest visits first. When the tabs outgrow theirs,
`DefaultsBudget.trimmedSession` keeps the selected tab, then the tabs
opened most recently, and writes them in tab order. Each saved tab carries
its place in the opening order (`opened`), since tab order cannot tell: a
page's window and a reopened tab go next to the current tab. A tab whose
URL alone runs past 4 KB is not restored, even the selected one. Bookmarks get 112 KB (500
of them, none over 2 KB): past that a new favourite is refused with a
toast, and nothing the user saved is dropped, not even from a list an
older build let grow past the share. Per-site zoom gets 16 KB
(200 sites), kept most recently set first, so a new site pushes out the
one zoomed longest ago. That leaves 100 KB for the settings
themselves.

The tab session is saved two seconds after the last page change of any
tab, and at least every 10 seconds while changes keep coming
(`SaveSchedule` in BrowserCore), as well as when tabs change and when the
app goes to the background. A kill loses at most the last two seconds
after a pause, and at most 10 seconds on a page that never stops changing. In the simulator a tab that
went from one test page to another by itself, killed with `kill -9` four
seconds later, came back on the second page.

Measured plist sizes:

| Data | Before the budget | With it |
| --- | --- | --- |
| Fresh install, a few visits | 1.9 KB | same |
| 400 history entries with typical URLs, 40 bookmarks, 24 tabs | 172 KB | same (all kept) |
| 400 history entries with long search URLs, 40 bookmarks, 24 tabs, one with a 10 KB URL | 395 KB | 209 KB (322 entries, 23 tabs) |

These rows date from the 24-tab limit. On the Apple TV on 2026-11-07, 27
open tabs of a test page took 3.5 KB of the session share (about 130 bytes
each).

## Diagnostics log

`Diagnostics` (`Browser/Store/Diagnostics.swift`, rules in `DiagnosticsLog`
in BrowserCore) appends one line per event: a marker at every launch
(version, tvOS version, the WebKit path that loaded), a web view that could
not be made, a web content process that ended, a page load that failed, a
block list that did not compile, a native player or subtitle failure, a
video with no playable source, a memory warning and Keychain backup
problems. A page is written as scheme, host and path only; a private tab's
page is written as "(private tab)". Past 128 KB the file becomes `wb.1.log`
and a new one starts, so the log never takes more than 256 KB. Settings >
About shows its size and has Clear Log.

Read it from the Apple TV with the TV paired to the Mac:

```bash
xcrun devicectl device copy from --device <apple-tv-udid> \
  --domain-type appDataContainer --domain-identifier local.appletvbrowser \
  --source Library/Caches/Diagnostics --destination ./wb-diagnostics
```

In the simulator the same folder is under
`$(xcrun simctl get_app_container <sim-udid> local.appletvbrowser data)`.

## iCloud and Top Shelf

The app signs with a wildcard development profile, which has no iCloud
entitlement and no App Group, so the iCloud bookmark sync never ran. It is
gone (`960adbc`). iCloud sync and the Top Shelf come back only after we
register an explicit App ID.

## What still needs the Apple TV

Items 6 to 10 of [`device-checklist.md`](device-checklist.md) cover these.

- Whether tvOS 27 ever deletes `Library/Cookies` or `Library/WebKit` under
  storage pressure, and whether the Keychain copy then signs the user back
  in. A probe: sign in to a test site, fill the disk until tvOS purges,
  relaunch, and check the cookie.
- Whether WebKit on the device uses the same paths as the simulator.
- Whether a cookie set seconds before the app is killed reaches the disk.
