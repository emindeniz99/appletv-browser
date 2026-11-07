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

So the simulator gives no reason for a Keychain copy of the cookies:
WebKit keeps them in `Library/Cookies`, outside the folders a purge
empties, and we did not build one. Apple's old tvOS guide says everything
outside `UserDefaults` must be purgeable, so the device may still treat
`Library/Cookies` and `Library/WebKit` differently. Only the Apple TV can
answer that (see below). The cookie copy that `TARGET.md` once listed in
`UserDefaults` never existed in this app.

## UserDefaults budget

`DefaultsBudget` in BrowserCore gives history 160 KB (400 entries, none
over 2 KB) and the saved tabs 48 KB (24 tabs, none over 4 KB), measured
as the app encodes them. The app trims history to its share on every save,
dropping the oldest visits first, and saves only the tabs that fit. A tab
whose URL alone runs past 4 KB is not restored. Bookmarks, settings and
per-site zoom stay whole and get the other half of the budget.

Measured plist sizes:

| Data | Before the budget | With it |
| --- | --- | --- |
| Fresh install, a few visits | 1.9 KB | same |
| 400 history entries with typical URLs, 40 bookmarks, 24 tabs | 172 KB | same (all kept) |
| 400 history entries with long search URLs, 40 bookmarks, 24 tabs, one with a 10 KB URL | 395 KB | 209 KB (322 entries, 23 tabs) |

## iCloud and Top Shelf

The app signs with a wildcard development profile, which has no iCloud
entitlement and no App Group, so the iCloud bookmark sync never ran. It is
gone (`960adbc`). iCloud sync and the Top Shelf come back only after we
register an explicit App ID.

## What still needs the Apple TV

- Whether tvOS 27 ever deletes `Library/Cookies` or `Library/WebKit` under
  storage pressure. A probe: sign in to a test site, fill the disk until
  tvOS purges, relaunch, and check the cookie. If it goes, back the
  cookies up to the Keychain.
- Whether WebKit on the device uses the same paths as the simulator.
- Whether a cookie set seconds before the app is killed reaches the disk.
