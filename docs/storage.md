# Storage

What WB keeps on the Apple TV, where it lands, and what a system purge
takes. tvOS gives an app two stores it promises to keep: `UserDefaults` and
the Keychain. On tvOS, `UserDefaults` posts
`NSUserDefaultsSizeLimitExceededNotification` at 512 KB and the system ends
the app at 1 MB (`NSUserDefaults.h`). tvOS can empty `Library/Caches` and
`tmp` while the app is not running, generally at a reboot or under storage
pressure, and Apple staff say any other local file can go the same way.

Since 2026-11-10 almost everything the app keeps is SwiftData records in
compact stores, and each store's blobs sit in UserDefaults suites of its own
([The store](#the-store), [Preferences](#preferences)). The Keychain keeps
the secrets; Caches keeps what can be fetched or made again.

## Profiles

Everything below is kept per profile ([`design/profiles.md`](design/profiles.md)),
in one layout for every profile, the default one included (owner,
2026-11-08: the app is unreleased, so the data of earlier builds was not
kept in place): a store in four suites `<bundle id>.p.<id>.store0` to
`.store3` that holds its preferences, history and tabs ([The store](#the-store)),
ten suites for the copy of its add-on code `<bundle id>.p.<id>.addons0` to
`.addons9` ([Add-on code](#add-on-code)), one folder
`Library/Caches/Profiles/<id>/` for what may be lost, a cookie file
`Library/Cookies/<id>.binarycookies`, and Keychain items named after the
id. The default profile's id is `default`; others are 8 hex digits.
`ProfileStorage` in the app is the one place these are named, and the only
door feature code uses (so encryption can be added there later). Guest
writes nothing: its settings live in memory, its store is in memory and its
tabs are private.

Device-wide, in the device's store (`<bundle id>.device.store0` to
`.store3`): the profiles list (`profiles.list`, `profiles.last`,
`profiles.askAtLaunch`, `profiles.lockAfter`, `profiles.pendingDelete`),
the paired phones' details and the phone remote's switches, and the block
lists' fetch state (`blocking.listState`). The install marker stays in the
standard suite ([Preferences](#preferences)). The compiled block lists, catalogs and fetched lists in
Caches are shared by every profile ([`engine.md`](engine.md#block-lists-and-profiles)).

At launch, before any store is made, the app removes the places of builds
before profiles (`Caches/WebKit/WebsiteData`, `Caches/Store`,
`Caches/AddOns`, `Caches/ExtensionRuleLists`, the profiles probe's
`Caches/WebKit/Profiles` and `Library/Cookies/probe-libC.binarycookies`),
each profile's SQLite store of the builds before the compact store
(`Caches/Profiles/<id>/Store`, not read: owner, 2026-11-10) and the old
Keychain cookie copy. Their old keys in the standard suite stay,
unread. The probe's identifier store goes through WebKit, only once a
profile's store exists and only when WebKit lists it.

Deleting a profile closes its web views (it is never the active one: the
app switches to the default profile first, locked behind the picker when
it has a PIN), has WebKit remove its data from
its store, lets go of the store, and only then deletes its folder, cookie
file, suites and Keychain items. Deleting an open store's folders crashed
WebKit on the TV (research note). A store still referenced after that waits:
its id goes on `profiles.pendingDelete` and the next launch deletes its
files before any store is made.

## What lives where

In this table "`UserDefaults` key" means a `PreferenceRecord` of that key in
the profile's store (or the device's), behind `StoreDefaults`
([Preferences](#preferences)); the shares are `DefaultsBudget`'s, inside
the store's one budget.

| Survives | Where |
| --- | --- |
| Settings | the profile's store, one record per setting |
| Search engines of the user's and changed keywords, 20 engines | `UserDefaults` key `settings.searchEngines`, 3 KB share |
| Bookmarks and favourites, up to 10,000 | `UserDefaults` key `library.bookmarks`, compressed columns (`BookmarkColumns`), 328 KB share as stored |
| Full history, the oldest pages going first when the store passes its budget | the store: `UserDefaults` suites `<bundle id>.p.<id>.store0` to `.store3`, keys `visits.<n>` ([The store](#the-store)) |
| The full tab session, every normal tab, with its Back and Forward list, session storage and Tab History tree while the session's blob stays under 192 KB | the store, key `tabs` |
| Where the native player stopped in each video, the newest 500, with the page, title and length for Continue Watching | the store, key `positions` |
| The subtitle delay chosen for each video, the newest 500, other than 0 | the store, key `delays` |
| The subtitle files sent from the phone: in memory the newest 20 and at most 8 MB; written, the newest that fit 192 KB compressed | the store, key `subtitles` |
| What userscripts (`GM_setValue`) and extensions (`storage.local`, `storage.sync`) store, at most 256 KB, 64 KB per value and 500 keys each | the store, key `scripts` |
| A copy of the code of installed userscripts (with their `@require` and `@resource` files) and extensions (the downloaded file), within 3 MB per profile | `UserDefaults` suites `<bundle id>.p.<id>.addons0` to `.addons9` ([Add-on code](#add-on-code)); the working copy is in `Library/Caches/Profiles/<id>/AddOns/` |
| Per-site zoom, 200 sites (This Site's zoom buttons and Fit to Width write here too) | `UserDefaults` key `settings.siteZoomList`, compressed JSON (`CompactJSON`), 8 KB share as JSON |
| This Site's other choices (Request As, Dark Pages, Pointer Mode, Autoplay, Pop-ups, JavaScript, Strict Security, Referrer), 200 sites | `UserDefaults` key `settings.sitePreferences`, compressed JSON, 8 KB share as JSON |
| Fallback tabs: the selected tab and the 20 opened most recently, address and title only | `UserDefaults` key `tabs.fallback`, 8 KB share |
| Installed userscripts and extensions: name, version, where from, digests, the two switches | `UserDefaults` keys `userscripts.installed` and `extensions.installed`, one 5 KB share for both |
| Per-site CSS and the elements hidden with the element picker | `UserDefaults` key `addOns.siteRules`, 3 KB share |
| Sites with ad blocking off, 200 sites | `UserDefaults` key `blocking.offSites`, compressed JSON, 8 KB share as JSON |
| Sites with Answer Cookie Banners off, 100 sites | `UserDefaults` key `cookieBanners.offSites`, compressed JSON, 4 KB share as JSON |
| Sites that keep their tracking parameters, 100 sites | `UserDefaults` key `trackingParameters.keptSites`, compressed JSON, 4 KB share as JSON |
| Which block lists are on, per profile | `UserDefaults` key `blocking.lists` in the profile's suite (the standard suite for the default profile), 3.5 KB share |
| My Filters, per profile: the rules as written, their switch, the digest of the text in use | `UserDefaults` key `blocking.myFilters` in the profile's suite, 32 KB share (30 KB of text) |
| Lists added by address, per profile: address, name, switch, 10 at most | `UserDefaults` key `blocking.customLists` in the profile's suite, 4 KB share |
| What My Filters convert to (JSON, advanced rules, the exceptions for the other groups), shared by content | `Library/Caches/Blocklists/groups`, beside the converted groups |
| Each fetched list's ETag, version and last fetch, each group's compile time, the lists waiting for a conversion: the device's, shared by every profile | `UserDefaults` key `blocking.listState` in the standard suite, 4.5 KB share |
| A copy of the persistent cookies, per profile | the Keychain, at most 256 KB for the default profile and 128 KB for each other one; deleted at the first launch after a reinstall |
| Each profile's PIN verifier and its count of wrong PINs | the Keychain, this device only (see [The PIN verifier](#the-pin-verifier)) |
| The phone remote's paired phones, 8 at most: the name, system and browser, Home Screen or not, the last home-network address, when it was paired and last seen, the transport it last used, and until when its shared links open without asking | `UserDefaults` key `remote.pairedPhones`, 3 KB share |
| Each paired phone's credential for the phone remote, and the TV's certificate | the Keychain, this device only ([`remote.md`](remote.md#pairing)); the one-time code's secret is kept in memory only |

| Fine to lose | Where |
| --- | --- |
| WebKit's HTTP cache, site icons, favourites' large icons, the diagnostics log | `Library/Caches` |
| Local storage and IndexedDB of normal tabs | `Library/Caches/Profiles/<id>/WebKit/WebsiteData` (the only place they survive a relaunch on the TV; see [Site storage on the Apple TV](#site-storage-on-the-apple-tv)) |
| Compiled block lists (77 MB for the first three groups; the `hosts` group was not measured), the refreshed catalogs and lists, groups converted on the TV, and the advanced-rule engine, for every profile together: profiles with the same lists on share one set ([engine.md](engine.md#block-lists-and-profiles)) | `Library/Caches/ContentRuleLists`, `Library/Caches/Blocklists`; the app compiles again from its bundled lists |

Private tabs are written nowhere. What a private tab changes in This Site
lives in memory only (`PrivateSession`, `PrivateSiteChoices` in
BrowserCore, which has no encoded form) and goes with the last private
tab. Recently Closed
lives in memory only, as before, and so does each tab's scroll position (`ScrollRestore`). With
Settings > Privacy > Clear History On Exit on, the history, the video
positions, the subtitle delays and the subtitle files from the phone are deleted from the store, and their blobs from its suites, whenever the app goes to the
background ([`privacy.md`](privacy.md)). The Small items step's settings
(Touch Surface, On Launch, which keeps the old `settings.restoreTabs` key,
Clear History On Exit and Fit Narrow Pages to Width) are a few bytes each
in the settings' 16 KB. WebKit's cookie file sits outside Caches (next section).

## Where things land

Measured in the tvOS 27.2 simulator (`WebBrowser-Testbed`) on 2026-11-07,
after signing in to a local test site that sets a 30-day cookie and writes
`localStorage`. Paths are relative to the app's data container.

| What | Where | Purgeable |
| --- | --- | --- |
| Cookies of normal tabs | `Library/Cookies/<profile id>.binarycookies`, the profile store's own file (`_setCookieStorageFile:`; WebKit's network process writes it) | no |
| Local storage, IndexedDB (this build) | `Library/Caches/Profiles/<id>/WebKit/WebsiteData/Default/<salt>/<origin hash>/<origin hash>/LocalStorage` and `.../IndexedDB` | yes |
| Local storage, IndexedDB (WebKit's default store, before this build) | simulator: `Library/WebKit/<bundle id>/WebsiteData/Default/<origin hash>/`; Apple TV: memory only | simulator: no |
| Compiled block lists | `Library/Caches/ContentRuleLists/ContentRuleList-wb-blocklist-<group>-<digest>` | yes |
| Block list catalogs fetched on the TV | `Library/Caches/Blocklists/` | yes |
| Lists fetched on the TV, raw (`!#include` files are fetched again at each conversion) | `Library/Caches/Blocklists/lists/<list id>.txt` | yes |
| Groups converted on the TV, for any profile: JSON, advanced rules and their index | `Library/Caches/Blocklists/groups/<identifier>.json`, `<identifier>.advanced.txt`, `groups-<converter format>.json` | yes |
| The advanced-rule engine, one for each set of groups a profile uses: its rules, its index and their SHA-256; `<key>` is a digest of the groups' advanced rules' digests | `Library/Caches/Blocklists/advanced/rules-<key>.bin`, `index-<key>.bin`, `engine-<key>.json` (a few MB each) | yes |
| WebKit's HTTP cache, Cache API, HTTP/3 hints | `Library/Caches/<bundle id>/WebKit/` (`NetworkCache`, `CacheStorage`, `AlternativeServices`) | yes |
| WebKit's shader cache | `Library/Caches/com.apple.WebKit.GPU/` | yes |
| Site icons | `Library/Caches/Favicons/` | yes |
| Favourites' large icons (from the site's manifest or touch icon), one PNG per distinct icon, at most 256 pixels | `Library/Caches/FavoriteIcons/<16 hex digits of its SHA-256>.png` | yes |
| Diagnostics log | `Library/Caches/Diagnostics/wb.log` and `wb.1.log`, at most 128 KB each | yes |
| Media and network scratch files | `tmp/` | yes |
| Settings, bookmarks, per-site lists, add-on records, history, the full tab session, video positions, subtitle delays and files from the phone, what add-ons store | `Library/Preferences/<bundle id>.p.<profile id>.store0.plist` to `.store3.plist` (the profile's store) | no |
| The copy of the add-on code | `Library/Preferences/<bundle id>.p.<profile id>.addons0.plist` to `.addons9.plist` | no |
| The add-on code the app reads | `Library/Caches/Profiles/<id>/AddOns/Userscripts/<script id>/`, `.../AddOns/Extensions/<extension id>.bin` | yes; put back from the copy at the next launch |
| The profiles list, the paired phones' details, the phone remote's switches, block list fetch state | `Library/Preferences/<bundle id>.device.store0.plist` to `.store3.plist` (the device's store) | no |
| The install marker | `Library/Preferences/<bundle id>.plist` (the standard suite) | no |
| Tab snapshots | memory only | n/a |
| Private tabs | memory only (non-persistent data store) | n/a |

## Site storage on the Apple TV

Test page `/storage` writes a time stamp to localStorage and IndexedDB on
its first visit (or with `?reset=1`) and reports what it finds on each
visit to the server log as `/beacon?storage=1&ls=...&idb=...`. On the Apple
TV (tvOS 27.2) on 2026-11-07, killing the app with `devicectl
--terminate-existing` between visits:

| Store | Second visit, same run | After a kill and relaunch |
| --- | --- | --- |
| WebKit's default store | both values | both empty, also a minute after writing; no `Library/WebKit` folder on the TV |
| Configured store, folders under `Library/WebKit/WebsiteData` | not run | both empty; WebKit created no folder |
| Configured store, folders under `Caches/WebKit/WebsiteData` (shipped) | both values | both values, also when killed 2 s after writing |

Cookies survived in every case: the test site's session cookie came back
after each relaunch. WebKit's processes on the TV cannot write under
`Library` (the content rule list store fails there too), so `Caches` is the
only place site storage persists, and tvOS may empty it. The owner asked
for `Library`; whether to keep `Caches` or go back to memory-only storage is
the owner's call.

## What a purge takes

To stand in for a purge, we stopped the app, deleted `Library/Caches` and
`tmp`, and launched it again. The restored tab came back signed in: the
test server logged `cookie='wbsession=user42'` on the first request, and
the page read its `localStorage` value back. Settings, bookmarks, history
and the saved tabs came back too. (History and the session then spent
2026-11-07 to 2026-11-10 in a SQLite store in Caches, which a purge took;
they are back in UserDefaults now, [The store](#the-store).) The purge took the site icons (the app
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
in BrowserCore) copies the persistent, unexpired cookies of the active
profile's store to the Keychain:

- Generic password items, one item per 16 KB chunk (account `0`, `1`,
  ...), accessible after first unlock, this device only, so they never
  reach iCloud or a backup. Each profile has its own service:
  `<bundle id>.cookie-backup.<id>` for every profile, the default one
  included (`<bundle id>.cookie-backup` alone was the copy before profiles,
  deleted once at launch)
  (`ProfilePaths.cookieBackupService`). Guest has none: nothing is backed
  up, restored or deleted while it is active.
- At most 256 KB for the default profile and 128 KB for each other one
  (`CookieBackup.cap`), so five profiles take at most 768 KB. Past the cap
  the cookies that expire soonest are left out; a cookie over 8 KB is
  never copied. Session cookies are never copied.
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
- A profile switch backs up the profile being left, then restores the new
  one's copy as a launch does. The vault's state (what was last written,
  whether the restore has run) starts again whenever the active profile
  changes, so one profile's copy is never compared with another's or
  written under another's service.
- Private tabs use another store, which the copy never reads.
- Clear Cookies & Website Data and Reset Everything delete the active
  profile's copy; deleting a profile deletes its own (`ProfileSecrets`).
  Clear Cache leaves it, and WebKit's cookies, alone.
- Deleting the app deletes every profile's copy and every PIN too, at the
  next install's first launch. Keychain items can outlive the app: in the
  simulator a reinstall found the item of the deleted copy and logged
  `First launch after install; deleted 1 Keychain cookie items` (the line
  now reads `deleted <n> Keychain items of profiles`). With no
  `install.marker` in `UserDefaults`, which a delete wipes, the launch
  lists every generic password of the app and deletes those whose service
  is `<bundle id>.cookie-backup`, starts with `<bundle id>.cookie-backup.`,
  or is `<bundle id>.profile-pin`
  (`CookieBackup.servicesFromEarlierInstall`, tested never to match the
  phone remote's `local.appletvbrowser.phone-remote`). It sets the marker
  only after that, and the restore runs after it, so a reinstall never
  signs back in and never inherits a PIN (`CookieBackup.launchBackup` in
  BrowserCore). Bookmarks and settings stay in `UserDefaults` only. The
  first launch of the build that added the marker deleted the copy once
  on upgraded installs too; WebKit's cookies stayed.

Checked in the simulator: after signing in to the local test site, we
stopped the app, deleted `Library/Cookies` and `Library/WebKit`, and
launched it again. The first request of the restored tab carried
`wbsession=cookietest` and the page said "Signed in". Clear Cookies &
Website Data then left no item of the app in the simulator's Keychain
database, and the reloaded page arrived without a cookie. The per-profile
services and the reinstall sweep over every profile are not yet checked
in the simulator or on the TV.

## The PIN verifier

A profile's PIN is a lock, not encryption (owner, 2026-11-08; see
[`privacy.md`](privacy.md#profile-pins)). `ProfilePIN`
(`Browser/Profiles/ProfilePIN.swift`, rules in `PINVerifier`, `PINBackoff`
and `PINRecord` in BrowserCore) keeps one generic password per profile:

- Service `<bundle id>.profile-pin`, account the profile's id (`default`
  for the default profile), after first unlock, this device only. Guest
  never has one.
- The item is JSON with one-letter keys: a random 16-byte salt (`s`),
  PBKDF2-HMAC-SHA256 with 100,000 rounds over the four digits (`h`, 32
  bytes), the count of wrong PINs in a row (`f`) and the time of the last
  one (`t`). The PIN itself is never stored. A test pins the rounds and
  the salt length, and checks the hash against published PBKDF2-SHA256
  vectors.
- The count is written at every wrong PIN, so killing the app does not
  reset the wait. Four wrong PINs cost nothing; the fifth starts a 30
  second wait, each further one doubles it, up to 15 minutes. During a
  wait no PIN is checked or counted. A right PIN resets the count.
- A clock set back puts the last failure in the future. The check then
  moves it to now and writes it back, so the wait runs its normal length
  from that moment instead of until the clock catches up.
- The item is updated in place (`SecItemUpdate`), never deleted and added
  again, so a kill cannot leave a profile without its PIN.
- A profile marked as locked whose item cannot be read stays locked:
  every check is wrong. Deleting the profile is the way past it, as for a
  forgotten PIN.

## UserDefaults and Keychain limits

`StorageProbe` in the app (`-WBStorageProbe YES` and `-WBStorageKillProbe
YES|one`, [`testing.md`](testing.md#launch-flags-in-release-builds))
measures both stores with throwaway suites and a throwaway Keychain service,
and deletes what it wrote. In the tvOS 27.2 simulator on 2026-11-10:

- **The 512 KB warning counts per suite.** Two suites grown to 400 KB each
  (800 KB in all) gave no warning; one suite gave the first at 512 KB
  written. The Apple TV gave the same verdict on 2026-11-08 (2 x 300 KB,
  then 600 KB; [`design/profiles.md`](design/profiles.md#as-built-2026-11-08)).
- **The 1 MB kill counts per suite, and the simulator enforces it.** Two
  suites of 600 KB lived 60 s. One suite ended the app while it was being
  written, at a 1,049,351-byte plist: CoreFoundation aborts in
  `__CFPREFERENCES_HAS_DETECTED_THIS_APP_TRYING_TO_STORE_TOO_MUCH_DATA__`
  (SIGABRT). The next launch logged `kill: found the kill probe's suites at
  launch` and deleted them. Ten suites of 448 KB, 4.5 MB in all, lived
  60 s with no warning, so nothing caps the whole app while each suite
  stays under the limits. The TV is not yet measured.
- **The Keychain took 4 MB of each item size** the probe tried (64 items of
  64 KB, 16 of 256 KB, 4 of 1 MB), with no failure. An add took 1.6, 2.6 and
  8.4 ms on average; reading one back 0.6 to 1.8 ms.
- **Speed, median of 5** (the simulator on a Mac, so only the order of
  things): a UserDefaults `set` and `synchronize` took 0.3 to 0.6 ms and a
  read 0.3 ms at every size from 16 to 400 KB, since cfprefsd writes the
  file afterwards; a Keychain add 0.6 ms at 16 KB and 2.6 ms at 400 KB, an
  update a little more, a read 0.3 to 0.9 ms.

## UserDefaults budget

`DefaultsBudget` in BrowserCore keeps each profile's own suite at 436 KB
at most, far below the 512 KB warning, measured as the app encodes them;
the store's suites have their own budget ([The store](#the-store)):

| Share | Items | Bytes | Largest item |
| --- | --- | --- | --- |
| Bookmarks, as stored (compressed columns) | 10,000 | 328 KB | 2 KB as JSON |
| Fallback tabs | 21 | 8 KB | 4 KB |
| Per-site zoom | 200 | 8 KB | 320 bytes |
| This Site's choices | 200 | 8 KB | 320 bytes |
| Sites with ad blocking off | 200 | 6 KB | 256 bytes |
| Advanced rules the guard stopped on a site | 40 | 2 KB | 320 bytes |
| Which block lists are on (each profile's suite) | 200 | 3.5 KB | 64 bytes |
| Block list validators, compile times, lists waiting (standard suite) | 120 | 4.5 KB | 512 bytes |
| Sites with Answer Cookie Banners off | 100 | 4 KB | 256 bytes |
| Sites that keep their tracking parameters | 100 | 4 KB | 256 bytes |
| Installed userscripts and extensions | 12 | 5 KB | 1 KB |
| Per-site CSS and hidden elements | 60 | 3 KB | 512 bytes |
| The phone remote's paired phones | 8 | 3 KB | 384 bytes |
| Search engines and changed keywords (each profile's suite) | 27 | 3 KB | 640 bytes |
| My Filters (each profile's suite) | 1 | 32 KB | 32 KB |
| Lists added by address (each profile's suite) | 10 | 4 KB | 640 bytes |
| Left for the settings | | 10 KB | |

Bookmarks are stored as compressed columns (`BookmarkColumns`, LZMA), and
their share counts them as stored: each check compresses the whole list
(`CompactJSON.measuredSize`). 1,500 real bookmarks took 289 KB as the JSON
of earlier builds and 40.7 KB as columns (the coordinator's measurement,
2026-11-10), so the 10,000 the count allows take about 270 KB; ten thousand
made-up ones with an 80-character address of their own each took 204 KB
(`DefaultsBudgetTests`). Addresses and titles that do not compress fill
the bytes before the count. The ids are small numbers (`BookmarkID`)
rather than UUIDs; a bookmark made in a run gets its number at the next
save, so its id changes once, at the next launch. Past the share a new
favourite is refused with a toast, and nothing the user saved is dropped, not even from a list an older
build let grow past it. A bookmark file imported from the phone adds its
new bookmarks after the others while they fit, by the same rule
(`BookmarkImport`, through `DefaultsBudget.appending`, which finds the most
that fit by halving and is checked against `DefaultsBudget.fits` in a
test); the phone hears how many were left out for lack of room
([`remote.md`](remote.md#bookmarks-on-the-phone)). A rename from the phone
that makes a title longer is refused the same way, and so are the
Library's edits that make a bookmark larger and its typed addresses
(`BookmarkBatch`, [`remote.md`](remote.md#the-library-on-the-phone)). Per-site zoom is kept most recently set first, so a
new site pushes out the one zoomed longest ago. The settings themselves take
about 1 KB. A test checks that the shares and the settings' room add up to
400 KB at most.

A favourite with its site's large icon keeps three more fields in its
record (`FavoriteIcon` in BrowserCore, one-letter keys): the icon's file
name (16 hex digits), the site's colour (`#rrggbb`) and its short name (30
characters at most), about 60 bytes; a bookmark without one writes
nothing more. The icon itself is in Caches and may be lost, and the tile
then shows the favicon until the site is visited again. An icon is added
only while every bookmark still fits the share (`DefaultsBudget.fits`);
past it the favourite keeps its favicon and the diagnostics log says so.
No bookmark is dropped for an icon.

The block list shares make room the same way: a new site with blocking
off pushes out the one turned off longest ago, and past 4.5 KB the device's
block list state drops the validators of lists no profile has on first,
then the oldest (each costs one full download). A profile's on and off
choices are never trimmed: a change past 3.5 KB is refused and logged.
Every list of the two catalogs switched away from its default takes 3,005
bytes; the default lists' and catalogs' validators about 3.8 KB. The two
shares were one 8 KB share (`blocking.lists`) until the choices became a
profile's (2026-11-08); the first launch of that build moved the default
profile's validators to `blocking.listState` and left its choices where
they were. The
settings room went from 32 to 16 KB to make room for both shares, and to
14 KB for the paired phones and 13 KB when they gained their details
(2026-11-08), and 10 KB for the search engines (2026-11-10); the settings
take about 1 KB.

My Filters and the lists added by address took 36 KB on 2026-11-10, and
the total went from 400 to 436 KB: every share was sized for what it
holds, and the bookmarks' 328 KB was then what 1,500 typical bookmarks
took as JSON, so nothing could give room. 436 KB still leaves 76 KB under the warning.
My Filters is one record (`MyFilters`, one-letter keys): the text, its
switch and the digest of the text in use. uBlock Origin's and AdGuard's
own rules are usually a few KB, tens to a few hundred rules of about 40
bytes; 30 KB of text (`MyFilters.maxTextBytes`) is about 750 such rules,
and the share's last 2 KB is for the JSON escapes of quotes and
backslashes. A save past either is refused, nothing trimmed, and a test
fills the text with ordinary rules and with quotes to check both limits. A
longer set of rules belongs in a list added by address. A list added by
address (`CustomBlocklist`: `u` its address, at most 512 characters, `n`
a name of at most 60, `on`) takes about 120 bytes; ten at their longest
would not fit 4 KB, so an add past the share is refused (a test adds them
until one is).

A profile's search engines (`SearchEngines` in BrowserCore) store only
what differs from the built-in list: each engine of the user's (`i` its
id, `n` a name of at most 40 characters, `u` an address of at most 300,
`k` its keyword) and a built-in engine's changed keyword (`{"i":"google",
"k":"gg"}`, about 25 bytes), as JSON text under `settings.searchEngines`.
The default engine's id stays under `settings.searchEngine`: a built-in
one's `SearchEngine` raw value, as before, or `custom-` and 8 hex digits.
A typical engine (YouTube's results address and `yt`) takes about 110
bytes, so the 20 allowed take about 2.2 KB. An add or edit that would
leave the share is refused (`engine-full` on the phone), and a test adds
engines at their longest, names in four-byte characters, until one is
refused, and checks the records still fit. A load leaves out a record it
cannot check (an address another build allowed, a repeated keyword), and a
default whose engine is gone becomes Google.

A paired phone's record (`PairedPhone` in BrowserCore: one-letter keys,
whole seconds, a field left out when unknown) takes about 130 bytes with
a name like "iPhone · Safari", "iOS 27.2", "Safari" and an address; names
are at most 40 characters, the system and browser at most 24 plain ASCII
characters each, and a test checks that eight records with the longest
name in four-byte characters and every other field at its longest fit
the share. A rename that would not fit is refused. The credentials are not in it. The list follows the Keychain: a
record without a credential is dropped at launch, and a credential without
a record is listed with no name, so every phone that can connect can be
removed.

The two per-site lists from the Polish step (This Site in the menu) behave
like the sites with blocking off, and are the same type (`SiteList` in
BrowserCore). Their 8 KB came from the bookmarks, whose share went from 336
to 328 KB, when 1,500 typical bookmarks took about 326 KB as JSON. The
per-site lists are stored as compressed JSON (`CompactJSON`, LZMA) since
2026-11-10, but their shares still count plain JSON: their items are tiny,
and what is stored only takes less.

This Site's choices (`SitePreferenceList`) are one record per site with
one-letter keys, and a field left at Default is not written:
`{"s":"example.com","d":true}` takes about 30 bytes, a record with every
field about 135 (the reading choices added `f`, `t`, `b` and `h`, about
30 bytes together, and Strict Security `x` and Referrer `r` about 15
more; a test checks a full record with a 45-character site stays under
the 320-byte item limit), so 200 sites with a choice or two fit 8 KB.
The four Settings > Reading values are plain keys among the settings,
about 120 bytes. Like per-site
zoom, a change makes the site the newest, and past the share the site
changed longest ago goes. The 8 KB came from per-site zoom, whose 16 KB
was sized for 200 hosts at the largest item: a typical entry
(`{"host":"example.com","zoom":1.25}`) takes about 35 bytes, so 200 take
about 7 KB. The settings' room stays at 16 KB (a test holds it there).
Website Settings reads every per-site list; no list moved.

The fallback tabs are the selected tab plus the 20 tabs opened most
recently, in tab order (`FallbackSession`, which uses
`DefaultsBudget.trimmedSession`). Each saved tab carries its place in the
opening order (`opened`), since tab order cannot tell: a page's window and a
reopened tab go next to the current tab. A tab whose URL alone runs past
4 KB is left out, even the selected one; it is still in the store.

If tvOS posts the size warning anyway, the app writes the total and the five
largest keys to the diagnostics log and cuts the fallback to the selected
tab for the rest of the run (`DefaultsSize`, `TabManager.shrinkFallback`).
Since the app's own shares stay under 400 KB, the log line is what tells
which key grew.

## Userscripts and extensions

Since 2026-11-10 the code also has a copy in UserDefaults that a launch
puts back after a purge ([Add-on code](#add-on-code)); what follows
describes the working copy in Caches.

Their records must survive, so they sit in `UserDefaults`; their code is too
large for it and lives in the profile's `AddOns` folder under Caches. The first build kept it in
`Library/Application Support`: that worked in the simulator, but on the
Apple TV (tvOS 27.2, 2026-11-07) every install ended in "The script couldn't
be saved", so the code moved to Caches, where tvOS may empty it. A record
keeps the SHA-256 of what was installed; at the first use in a launch the
app hashes the files again, and a missing or changed file is not run:
Settings marks the script or extension "Needs Reinstalling", offers Install
Again from Its Address, and the diagnostics log names it. The code was
fetched once, when the user confirmed the install sheet; nothing fetches it
again except Check for Updates (userscripts) or installing again, which
show the sheet first.

The two records share one 5 KB share (12 items, 1 KB each; a userscript with
two `@require` files takes about 600 bytes, and each `@resource` adds about
200). An add-on installed from a file picked on the phone keeps the file's
name (at most 80 characters) instead of an address, and a script edited on
the phone carries `edited: true`; its edited code replaces
`script.user.js` with a new SHA-256 in the record, as an install does, so
it is checked and backed up the same way. The `@resource` files sit beside the script as `resource-<n>`, pinned
like `@require` files. Past it, the install sheet says
there is no room. The share came out of the fallback tabs', which held 21
typical tabs in 3 KB of its 16. Site rules have their own 3 KB, which holds
about 40 hidden elements; past it, Hide an Element says so and nothing
already there is dropped.

What scripts and extensions store goes to the store as JSON text, owner
by owner (`userscript:<id>`, `extension:<id>`, with `local:` and `sync:`
keys for an extension), in its `scripts` blob. Each owner has
`ScriptStorageBudget`: 256 KB, 64 KB a value, 500 keys; a write past it is
refused in the page and again in the app. `storage.session` stays in memory.
What a script or extension stores from a private tab stays in memory for the
run and is never written. Deleting a script or an extension deletes its
values.

The same store keeps, under their own owners: the hosts the user allowed or
refused for a userscript's requests (`userscript-connect:<id>`, one key per
host; from a private tab only in memory), the daily update check's time
and the newer versions it found (`userscripts:updates`), and an extension's
network rules (`extension-rules:<id>`: `dynamic`, the rules
`updateDynamicRules` added, and `rulesets`, the rulesets
`updateEnabledRulesets` turned on and off; within `ScriptStorageBudget`, so
about 64 KB of dynamic rules), and what the extension host keeps for it
(`extension-host:<id>`: `registeredContentScripts`, the persistent scripts
`scripting.registerContentScripts` added, and `menus`, its `contextMenus`
items). Session rules stay in memory. Deleting the script or extension
deletes its answers, rules and host state; installing an extension again
deletes its host state, as Chrome drops both on an update.

An extension's compiled network rules live in the profile's `ExtensionRuleLists` folder under Caches,
a WebKit content rule list store apart from the block lists' (one list per
extension, named after it and a digest of its JSON; old ones are removed
once a new one is in). Emptied by tvOS, they compile again at the next
launch from the extension's file and the stored rules. `GM_saveTab` objects and the page's menu commands live
in memory only.

Built-in userscripts (AdGuard Popup Blocker) live in the app bundle; only
their switches are stored.

## Add-on code

`FileVault` (BrowserStore) keeps a copy of each profile's add-on code, the
folders `AddOns/Userscripts` and `AddOns/Extensions` under its Caches, in
ten suites of its own, `<bundle id>.p.<id>.addons0` to `.addons9`, each
held under 450 KB (`StoreShelf`). Not the Keychain: its items outlive the
app (there is no setting to delete them with it), so a deleted app would
leave megabytes there for good; UserDefaults suites go with the app
(owner, 2026-11-10). The Keychain keeps only secrets: PIN verifiers,
phone credentials and the cookie copy.

- **Blobs.** Each file is one LZMA `CompactBlob`, cut into chunks of
  400 KB (`<name>#0`, `#1`, ...), so a file larger than a suite fits too.
  An index blob keeps each file's size, modification time and chunk
  count, so a copy compresses only what changed.
- **Share.** 3 MB per profile, apart from the store's, so a large
  extension never pushes history out (`AddOnCopy.share`; 128 KB under the
  app-wide rule). Add-ons go in from the smallest while they fit; one that
  does not stays in Caches only, as before: the log says `Add-on <name>
  (<KB>) is larger than the add-ons' share in UserDefaults; it stays in
  Caches only`, and Settings > Userscripts and Settings > Extensions mark
  it Only in Cache. Lost to a purge, it reads Needs Reinstalling.
- **Putting back.** The first time a profile's userscripts or extensions
  are read in a launch, every file of the copy missing from Caches is
  written back with its old modification time (`Restored <n> add-on files
  from UserDefaults`). The app then checks each file against its record's
  SHA-256 at first use, as before.
- **Following changes.** A change to the add-ons (`addOnsDidChange`: an
  install, an edit, a removal) copies what changed a second later, off
  the main actor, and going to the background copies at once. A restore
  from a backup or a copy into a profile writes the files into Caches; the
  profile's next opening copies them.
- **Guest** has no folders and no copy. Backups read and write the files
  in Caches, as before.
- **Sizes.** The test userscript and extension (785 and 2,386 bytes, the
  extension a zip) took a 2,971-byte plist. A file that does not compress
  (900 KB of random bytes in `FileVaultTests`) takes about what it
  weighs; extensions are zips, so they take about their size. The
  coordinator's 8x profile held 2.5 MB of real add-on code, 370 KB with
  LZMA.
- **Checked** in the tvOS 27.2 simulator (`StorageSurvivalTests`): a
  userscript and an extension installed from the test server, Caches
  emptied (`-WBTestPurgeCaches YES`), and after the relaunch both ran on
  their pages, the log saying `Restored 2 add-on files from UserDefaults`.

## Backup

Back Up and Restore from the phone ([`remote.md`](remote.md#backup-and-restore))
write the active profile to one file the phone saves, and read one back.
On tvOS some of what a profile builds up is fragile: add-on code lives in
Caches, which tvOS empties, the store trims its oldest history past its
budget, and a reinstall takes the rest. The TV cannot save a
file where the owner can reach it; the phone can.

What goes in is an allowlist in BrowserCore (`ProfileBackup`,
`BackupKeys`, `BackupSettings.rules`): named keys of the profile's suite,
the add-on files their records name, and the store's tabs, history and
video positions. Nothing reads a suite or a folder whole, so a setting
added later stays out of every backup until someone adds it to
`BackupSettings.rules`. A test backs up a profile whose places also hold
cookies, a PIN record, paired phones, the device's block-list state and
an unlisted setting, and finds none of them in the file's bytes.

| Section | On by default | What it holds | Where it comes from |
| --- | --- | --- | --- |
| Settings | yes | the profile's own settings that differ from the defaults: 36 keys, each with the values Settings offers, the search engines among them | the suite's own domain (`persistentDomain`), never a registered default or a launch argument |
| Bookmarks & Favorites | yes | every bookmark, with its favourite flag, date and icon record | `library.bookmarks` |
| Website Settings | yes | per-site zoom, This Site's choices, the sites with ad blocking off, cookie banners off, tracking parameters kept | `settings.siteZoomList`, `settings.sitePreferences`, `blocking.offSites`, `cookieBanners.offSites`, `trackingParameters.keptSites` |
| Block Lists | yes | which lists the profile turned on or off, My Filters' text and switch, the lists added by address | `blocking.lists` (the profile's choices only), `blocking.myFilters` (not which text last converted, the device's business), `blocking.customLists` |
| Add-ons | yes | userscripts with `script.user.js` (edited code as it is now, with its edited mark), their `@require` files, `resources.json` and `@resource` files, what they store (`GM_setValue`) and the hosts they were allowed or refused; extensions with their downloaded file, their `local:` and `sync:` values, their network rules (`dynamic` and `rulesets`), and their registered content scripts and menu items (a restored extension hears no `onInstalled`, so it would not make them again); per-site CSS and hidden elements | `userscripts.installed`, `extensions.installed`, `addOns.siteRules`, the profile's `AddOns` folder, the store (`userscript:`, `userscript-connect:`, `extension:`, `extension-rules:` and `extension-host:` owners) |
| Open Tabs | no | each normal tab's address and title, and which one is selected | the store's session |
| History | no | every page, with its title, last visit and visit count | the store |
| Video Positions & Subtitle Delays | no | the 500 positions and 500 delays, with the page and title Continue Watching shows | the store |

Never in a file, whatever is chosen: cookies and site data, PINs and their
verifiers, paired phones and their credentials, the TV's certificate,
agent access, the device's block-list fetch state, private tabs, Recently
Closed, Back and Forward lists and session storage, tab snapshots,
favourites' icon images, the advanced rules the guard stopped on a site,
an extension's session network rules, what userscripts and extensions
store from private tabs (in memory only), and the subtitle files sent from
the phone. The subtitle files stay out by decision (2026-11-10): the Video
section carries a few numbers per video, where it stopped and how its
subtitles were moved, and a subtitle file is the content itself, up to
2 MB each and 8 MB for the 20 kept, which would take a third of the file's
24 MB; the phone that sent a file has it still. Guest has no backup.

What add-ons store, a userscript's allowed hosts and an extension's
dynamic network rules joined the Add-ons section on 2026-11-10
(`feat/phone-addons`): left out, a restored script started over (its
counters at 0, every host asked about again) and an extension lost its
own blocking rules though its code came back. A restore checks each as
the app checks a write: values are JSON within `ScriptStorageBudget`, a
host is a site with the answer `true` or `false`, `dynamic` reads as a
list of rules and `rulesets` as the choices object; anything else is
skipped and counted (`ProfileBackupTests.addOnValuesChecked`).

**The file.** One JSON document, keys sorted: `format`
(`web-browser-profile-backup`), `version` (1), `build` (the build stamp),
`created` (ISO 8601, UTC), `profile` (name, symbol and colour, shown in the
preview and never applied), and `sections`, one object per chosen
section in the shapes the profile's stores use. Add-on files are base64.
JSON rather than a ZIP: the panel needs no library to hand it over, a
person can read what a backup holds, and add-on files are the only binary
part. The phone saves it as `WebBrowser-<profile>-<yyyy-MM-dd>.json`
(`ProfileBackup.fileName`; letters and digits of the name, the rest as
hyphens). `.json` rather than a name of our own: Files and Safari know the
type, so the picker offers the file and nothing adds an extension to it.
The file is not encrypted ([`privacy.md`](privacy.md#backups)).

**Size.** At most 24 MB (`ProfileBackup.maxFileBytes`, which the server's
upload limit equals, `BackupTransfer.maxBytes`). Measured on 2026-11-10:
the phone sends about 0.6 MB a second (parts of at most 12 KB of JSON,
paced to the remote's 120 messages a second after its first 240), so
`e2e-secure.mts` uploaded 8 MB in 13.4 s to the tvOS 27.2 simulator and
24 MB takes about 40 s; on the Mac a file of 24.5 MB (a 16 MB extension and
20,000 pages of history) is made, read and planned in about 0.1 s each
(`ProfileBackupTests.nearTheCap`). The cap holds a restore to under a
minute. Past it the add-ons with the largest files are left out first,
then the oldest pages of history, and the phone names what was left out.
A userscript file can be 5 MB and an extension's 32 MB, so one large
extension can fill a file; a profile's settings, bookmarks and website
settings take under 400 KB together, and the backup in `e2e-secure.mts`
(those, block lists, add-ons and tabs of the simulator's default profile)
takes 2 to 3 KB.

**Restore.** The phone uploads the file in parts (`BookmarkUploads`, the
bookmark import's, with the backup's own limit). The TV reads it
(`ProfileBackup.decode`): not JSON or no version is "damaged or not a
backup", another `format` is "not a Web Browser backup", a newer
`version` is "made by a newer version of Web Browser". Unknown keys and
sections are ignored, and each list is read item by item, so one item a
newer build wrote differently is skipped and counted, not its section.
The preview then says, per section, what the file holds, what the profile
holds, and what Merge and Replace would do; nothing is written yet.

- **Merge** adds what is missing and keeps what is here: a bookmark,
  history page or tab by its address (`URL.normalizedForComparison`), a
  per-site entry by its site, an add-on by its id, a block list by its id,
  a video by its key. Settings take the file's value for each setting the
  file has.
- **Replace** clears each chosen section first. For add-ons that removes
  every installed userscript (not the built-in ones, whose switches it
  takes from the file) and extension with its files and stored values.
- Every value passes the checks a normal load makes, or is skipped:
  settings against `BackupSettings.rules` (an unknown choice, a speed
  Settings does not offer, text with control characters; the search
  engines' records as `SearchEngines` reads them at launch, so a record a
  load would drop never comes in, and a default engine id must be one),
  web addresses
  (http or https with a host, 2,048 characters), sites, zooms within
  25–1,000%, the reading sizes Settings offers, subtitle delays on the
  half-second steps, positions that are numbers.
- Each store keeps its budget: bookmarks, the per-site lists, the block
  list choices and the add-on records their `DefaultsBudget` shares,
  extension values `ScriptStorageBudget`, videos the store's 500 each,
  tabs 500. Merge keeps everything here and adds the file's items while
  they fit; the rest are skipped as no room.
- Add-on code is checked against its record's SHA-256 (the script, each
  `@require`, the `@resource` manifest and each `@resource`, the
  extension's file) before anything is written; one file that does not
  match skips that add-on. An add-on whose code was not in the file comes
  back as its record alone, which Settings marks Needs Reinstalling. Ids
  and file names are checked before they become paths, so a record cannot
  point a write outside the add-on folders.
- The report counts per section what was added, changed, removed and kept,
  and what was skipped and why (not valid here, no room, code that does
  not match, a block list this build does not have).

Writing happens with nothing of the profile open (`ProfileSwitch.reopen`):
the browser leaves the profile as for a switch (its tabs saved, its
private tabs closed), the plan is written into the suite, the store and
the add-on folders, and the profile opens again, so every library and
list is made from what was written and none writes its old values back.
Block lists compile again when their choice changed; My Filters convert
again when the profile opens (a restore never marks a text converted), and
lists added by address are fetched at the refresh that follows. My
Filters' text goes through a save's checks (line breaks, the share), and
each list added by address through an add's (`CustomBlocklists.valid`).
Merge keeps the profile's rules and switch and adds each line of the
file's it lacks while they fit, and the lists it lacks; Replace takes the
file's. A file made before these had no such fields, and a restore of it
leaves them alone. Add-ons apply from the next page load. The saved tabs come back even with On Launch set to
Home Page. The TV shows "Restored from a backup".

### Copying a profile

Copy Into Another… on the phone ([`remote.md`](remote.md#profiles-on-the-phone))
is a backup and its restore with no file between them (`ProfileCopy` in
BrowserCore): the source is read through the same allowlist a backup reads
(`ProfileBackup.contents`), and the target gets the plan a restore of that
file would make, in Merge or Replace, with every check and budget of a
restore. So a copy takes exactly the sections a backup can hold and leaves
out what a backup never holds: cookies and site data, the PIN and its
verifier, paired phones, private tabs, Recently Closed, Back and Forward
lists, page snapshots, favourites' icon images and the subtitle files
(`ProfileCopyTests.noSecrets` plants them in the source and finds none in
the target). Nothing is cut to the file's 24 MB cap, since nothing leaves
the TV, and the source is only read.

- The open profile, as a source, saves its tabs and library first, so the
  copy reads what the TV shows.
- The open profile, as a target, is left, written and opened again
  (`ProfileSwitch.reopen`), as for a restore.
- Any other target is written while it stays closed, through its suite,
  its add-on folders and a store opened for the copy alone
  (`ProfileContext.detached`), released when the copy ends. Its libraries
  read what was written the next time it opens; block lists whose choice
  changed compile then.

## Preferences

What the app kept in UserDefaults until 2026-11-10 (the owner: everything
goes into SwiftData) is `PreferenceRecord`s, one per key, in the
profile's store or the device's: each setting, each per-site list, the
search engines, My Filters and the lists added by address, the block list
choices, the add-on records, the bookmarks (as their compressed columns),
the fallback tabs; on the device's, the profiles list, the phone remote's
switches and paired phones' details, and the block lists' fetch state. The
value is the old UserDefaults value as a binary property list, so a
feature, a backup and a profile copy read what they read before.

- **`StoreDefaults`** (BrowserStore) is a UserDefaults subclass over them:
  `ProfileStorage.defaults` and `ProfileStorage.device` hand it out, and
  every feature keeps its code. Launch arguments come first, then the
  stored value, then a registered default, as in UserDefaults. A change
  posts `UserDefaults.didChangeNotification` and tells the key's KVO
  observers (UserDefaults keeps its own observer list, so the facade does
  too; `StoreDefaultsTests.observation`). Nothing in the app observes
  defaults today: `BrowserSettings` is `@Observable` and writes in its
  `didSet`s, so SwiftUI and the phone's Settings page (the
  `SettingsDescription` hash) update as before.
- **Blobs.** The small values share one blob, `prefs`; the keys that grow
  (`library.bookmarks`, `blocking.myFilters`, `userscripts.installed`,
  `extensions.installed`, `settings.sitePreferences`,
  `settings.siteZoomList`, `tabs.fallback`) have one each,
  `prefs.<key>`, so a setting does not rewrite the bookmarks. A change is
  written at once rather than after the store's 1.5 s, off the main actor:
  a setting must survive the app ending a moment later, as it did in
  UserDefaults (the add-on UI test caught that).
- **Launch order.** A store decodes everything but history before `open`
  returns, the preferences included, and `StoreDefaults` is made from the
  open store, so no read can come before the values: the device's store
  opens at the first device read (the profile picker, the phone remote's
  switches), a profile's at its first settings read, both before the first
  frame (`StoreDefaultsTests.readableAtOpen`).
- **Another profile's** preferences (the block lists every profile uses)
  are read from its suites' blobs without opening its store
  (`BrowserStore.preferences(in:)`).
- **One budget.** The store's budget (`StoreBudget`) covers the
  preferences with everything else; it never trims them.
  `DefaultsBudget`'s shares still bound each list, counted as before.
- **Left in plain UserDefaults**, each because it must not depend on a
  store:
  - `install.marker` (standard suite): it decides at launch whether every
    Keychain item of the app is an earlier install's and must go. A
    damaged device blob must never look like a new install.
  - Launch arguments (the argument domain): the test flags and
    `-settings.*` overrides; nothing stores them.
  - The pool simulator's remote port base (`RemotePorts.key`), which
    `simctl` writes into the global domain from outside the app.
  - The probes' throwaway suites (`StorageProbe`).
- **Not carried over.** The first launch of this build starts empty, as
  agreed: each profile's old suite `<bundle id>.p.<id>` is deleted at
  launch, and the old keys of the standard suite are left unread. Earlier
  profiles' Caches folders, cookie files and Keychain items stay until
  the app is deleted and installed again.

## The store

`BrowserStore` (a library next to BrowserCore in `Packages/BrowserCore`, so
the Top Shelf extension does not link SwiftData) keeps history, the full
tab session, video positions, subtitle delays, subtitle files from the
phone and what add-ons store. Its SwiftData models sit on a custom data
store, `CompactDataStore` (WWDC24, "Create a custom data store with
SwiftData"), which keeps them as compressed columns in the profile's four
store suites, `<bundle id>.p.<id>.store0` to `.store3`. tvOS keeps
UserDefaults; the SQLite file in `Caches` that held them until 2026-11-10
went with every purge. Guest's store lives in memory. The code keeps its
`ModelContext`, `FetchDescriptor` and `#Predicate` queries, all on the main
context.

- **Blobs.** One per model: `tabs`, `positions`, `delays`, `subtitles`,
  `scripts`, and history in segments of 4,096 pages by page number
  (`visits.0`, `visits.1`, ...), so a new page rewrites only the last
  segment and a visit to an old page only that page's. Each blob is a
  `CompactBlob`: 16 bytes of header (`WBSB`, format version 1, the codec,
  two reserved bytes, the payload's length and its CRC32), then the
  payload compressed. Apple's LZMA writes a standard .xz stream, so a blob
  pulled from a plist reads with `tail -c +17 blob | xz -d` (checked with
  Python's `lzma`). A payload that compression would grow (a few hundred
  bytes) is stored as it is.
- **Columns.** The payload is a `Codable` struct of arrays as JSON, keys
  sorted (`ColumnPayload`), then any binary values it points at: a tab's
  WebKit state, session storage and tree, a subtitle file's cues, which as
  base64 would take a third more. No key names per record; addresses as a
  table of their beginnings (`https://example.com`) and the rest; page
  numbers and dates (whole seconds, rounded up, so a delete "since" a
  moment never misses a page) as differences from the one before; the
  selected tab and the favourites as positions; the WebKit build once.
  A visit keeps its address and not its `key`, which the load makes again
  (`URL.normalizedForComparison`). JSON columns rather than a binary
  layout: the coordinator's 20 MB benchmark (2026-11-10) found binary
  columns smaller by under 1%, and the decompressed bytes stay readable.
  The codec and the layout are per blob (`BlobPlan`), so history alone
  could move to binary columns if the TV's launch times ask for it.
- **Codec.** LZMA for every blob. For the tab session, the one written
  most often, LZFSE compresses and decompresses faster but stores a
  quarter more ([Measured](#measured)); at these sizes both take a few
  milliseconds, off the main actor, so LZMA's size wins.
- **Suites.** `StoreShelf` keeps a blob in its suite while that suite
  holds under 450 KB, and otherwise moves it to the first suite with room;
  a blob over 450 KB goes alone into an empty suite, up to 800 KB, and one
  past that is not written. Four suites hold 1.8 MB per profile, each under
  the 512 KB warning ([UserDefaults and Keychain limits](#userdefaults-and-keychain-limits)).
- **Loading.** At open, every blob is read from the suites and decoded off
  the main actor, all at once in parallel. History goes on in the
  background: the first frame does not wait for it, the start page fills
  Frequently Visited when it arrives (`whenHistoryLoaded`), and a history
  query made before then waits for it. Each launch logs `Store opened in
  <n> ms, history in <n> ms; <KB> in <n> blobs:` and per kind of blob its
  rows, KB and decode time, so the TV gives its own figures.
- **Damage.** A blob whose header, length or checksum does not match, or
  whose columns do not line up, is skipped and named in the log (`Store
  skipped <n> damaged blobs`); the rest open, and the next change of its
  model writes it again from memory. Nothing in the store stops the app.
- **Queries.** Everything is in memory. `CompactDataStore` evaluates each
  `#Predicate` against the rows themselves (`RowPredicate`: `==`, `!=`,
  comparisons, `&&`, `||`, `!`, `localizedStandardContains`, a set's
  `contains`, `nil`), sorts with an order it caches until the next change,
  applies the offset and limit, and makes snapshots only for the records it
  returns. A predicate of another kind is refused, never answered wrong.
  SwiftData's own in-memory fallback (`DataStoreError.preferInMemoryFilter`)
  was measured on the Mac first: it ignored `fetchLimit` (a limit of 8
  returned 1,111 visits), threw on `fetchCount`, and took 290 ms a query
  over 20,000 visits, making a model for every one.
- **Writing.** A change marks its blobs dirty; they are written 1.5 s after
  the last change, and at once when the app goes to the background, when a
  profile is left and when the app quits. Encoding and compressing run on
  one serial queue, so writes land in order. Opening a store on suites
  another open store uses (a profile left and opened again) writes that
  one's changes first.
- **Budget.** `StoreBudget` decides what a profile's store may keep. Per
  suite, the default: the four suites, 1.8 MB, as the simulator counts both
  limits. The app-wide rule (`-WBStoreBudgetAppWide YES`, for a TV that
  counts the 1 MB for the whole app) holds every suite of the app, every
  profile's included, under 900 KB, and shares what the plain suites leave
  between the profiles' stores in proportion to what each holds. After a
  write past it, the store removes the oldest history first, then the
  oldest video positions, then writes the tab session within less room.
  The tab session writes at most 192 KB: past it, the Back and Forward
  lists, session storage and trees of the tabs opened longest ago are left
  out of what is written (the tabs keep them for the run). Subtitle files
  write the newest that fit 192 KB. Bookmarks are not in the store and are
  never trimmed.
- **Ids.** A visit's `HistoryEntry.id` is made from its page number
  (`VisitID`), so the phone's Library can delete by id after a relaunch.
- **The old store.** The SQLite file of earlier builds
  (`Caches/Profiles/<id>/Store`) is deleted at launch, not read (owner,
  2026-11-10).
- **Tabs at launch.** From the store; when it has no session, from the
  fallback in the profile's own suite, with a log line. Both are written
  right after.
- **Saving.** History is saved as each visit is recorded. The session is
  saved on the schedule below; a save updates the rows of tabs that changed,
  removes those of closed tabs, and writes the fallback only when it
  changed. Each normal tab's Back and Forward list goes with it
  ([Tab history](#tab-history)); the fallback keeps addresses and titles
  only. Every normal tab is saved.
- **History.** One record per page (`URL.normalizedForComparison`), no count
  limit. The address bar asks the store for the newest 8 matches of title
  or address (case- and diacritic-insensitive); the data store filters in
  its newest-first order and stops at 8. It asks once per change of the
  typed text. Frequently Visited reads
  the most visited records 200 at a time, one per host, and stops after
  2,000. The History panel shows the newest 300 and adds 300 more with Show
  Older Pages. With 20,000 visits on the Mac (a Debug build of the tests), a
  match took 8 ms, a query that matches nothing (every record) 68 ms,
  Frequently Visited 44 ms on a fresh launch, before its order is cached.
  The phone's Library pages through it 50 at a time, searched by the store
  (`historyPage`), and deletes chosen entries, a site's, or the pages last
  visited since a moment, each with the video positions and subtitle
  delays of those pages or that time; nothing about what is stored
  changed for it.
- **Video positions.** When the native player closes before the end of a
  video, and every 10 seconds while it plays (so a crash or a kill keeps
  it), the store keeps where it stopped, keyed by the page address (as
  history compares it, without a fragment) and the video source's site and
  path (`PlaybackResume` in BrowserCore). The source's query, port and host
  within its site are left out: signed tokens and rotating CDN hosts
  (googlevideo.com's `rr3---sn-…` hosts) change on every visit. The page
  address keeps its query, so YouTube watch pages (`?v=`) stay apart
  although all their files are `/videoplayback`. Two videos on one page
  whose sources differ only in the query share a position. A video past 95% of its duration,
  one closed in its first 5 seconds and a live stream (no duration) lose
  their position instead. The store keeps the 500 positions updated most
  recently and deletes the oldest past that. Each also keeps the page's
  address as it was opened, its title and the video's length, which the
  start page's Continue Watching row shows (`continueWatching`: the newest
  ten with a page and a known length, one per page; positions saved before
  this have neither and do not show). Private tabs neither read nor
  write them. Clear History, and so Reset Everything, deletes them with the
  visits, since they show what was watched.
- **Subtitle files from the phone.** A file sent from the phone remote for
  the video in the native player ([`engine.md`](engine.md#video)) is kept
  under the same key as the video's position (`SubtitleFileRecord`: the
  key, the file's name, its cues as JSON and their size). The store keeps
  the 20 written most recently and at most 8 MB of cues in all
  (`SubtitleFile.maxEntries`, `maxStoredBytes`), deleting the oldest past
  either; the file just written stays whatever its size. A two-hour film's
  file is 50 to 150 KB, so 8 MB is about 50 films and the 20 fit easily;
  the byte cap is for a few files near the 2 MB the phone may send. Like
  a position, a file says which film was watched: Clear History, Clear
  History On Exit and each of the Library's history deletes take it (the
  pages or the time they take). Private tabs keep theirs in memory
  (`PrivateSession.subtitleFiles`), with the same caps. Not in a backup
  ([Backup](#backup)). Only the newest files that fit 192 KB compressed
  are written; the others last the run.
- **CloudKit later.** SwiftData mirrors only its own SQLite store to
  CloudKit, so iCloud sync would need another way. The models still have a
  default for every property and no relationships.

### Measured

`StoreBenchmark` (`-WBStoreBenchmark 1,8` in the app, `StoreBenchmarkTests`
with `STORE_BENCHMARK_SCALES=1,8`) fills a made-up profile: at 1x 10,000
pages of history, 50 tabs with Back and Forward lists, 300 video positions
and 300 subtitle delays; 8x is eight times that. Its words, hosts and
numbered paths compress worse than real history: 1,500 real bookmarks and
10,000 real visits took about 123 KB as columns (the coordinator, 2026-11-10),
where 10,000 made-up pages take 193 KB. Measured on 2026-11-10, on the Mac
in a Release build of the tests and in the tvOS 27.2 simulator in a Debug
build of the app:

| | 1x, Mac | 1x, simulator | 8x, Mac | 8x, simulator |
| --- | --- | --- | --- | --- |
| Stored in all | 219 KB | 219 KB | 1,546 KB | 1,545 KB |
| History | 193 KB, 3 segments | same | 1,367 KB, 18 of 20 segments | same |
| Tab session | 12 KB | 12 KB | 85 KB | 84 KB |
| Positions, delays | 10 KB, 6 KB | same | 62 KB, 33 KB | same |
| The SQLite file it replaced | 2,562 KB | 2,538 KB | 19,360 KB | 19,392 KB |
| Encode and write everything | 212 ms | 266 ms | 1,773 ms | 2,202 ms |
| Record one visit and write it | 36 ms | 47 ms | 70 ms | 107 ms |
| Open, decode all but history | 1.8 ms | 8.3 ms | 12 ms | 42 ms |
| History's decode after that (all segments in parallel) | 20 ms | 90 ms | 86 ms | 2,245 ms |
| First queries (session, Frequently Visited, Continue Watching, a search that matches nothing) | 18 ms | 34 ms | 97 ms | 201 ms |
| SQLite: open, first queries | 1.4 ms, 5.2 ms | 1.9 ms, 8.8 ms | 1.6 ms, 17.9 ms | 2.3 ms, 15.9 ms |

- At 8x the four suites ran out of room for the two oldest history
  segments: whole segments of about 75 KB do not pack into the last space
  of each suite. The store writes everything else first, then history from
  the newest segment, and trims the oldest pages until the rest fits
  (`StoreCodecTests.trimsOldestHistory`); the benchmark reopens before that
  trim. 8x is about what one profile can keep.
- The tab session with LZMA took 11 KB at 1x and 84 KB at 8x, with LZFSE
  14 KB and 114 KB: LZMA compressed in 6.4 and 72 ms on the Mac, LZFSE in
  0.7 and 4.6 ms. The write runs off the main actor, so the store uses
  LZMA.
- The simulator runs the app's Debug build, whose JSON decoding and
  column loops are unoptimised: its 8x history took 19.8 s of processor
  time, 2.2 s on the clock, against 0.5 s and 86 ms in Release on the Mac.
  The TV runs Release; its figures are device checklist 10e.
- The launch's own line in the simulator, a profile of 2 pages and 5 tabs
  after the survival test: `Store opened in 14 ms, history in 98 ms`.
- A search that matches nothing reads every page: over 20,000 it took 20 ms
  in Release on the Mac, once titles and addresses are folded (case and
  diacritics, made while history decodes) and searched as bytes;
  `localizedStandardContains` on each page took 67 ms.

### Tab history

Each normal tab's row also keeps its Back and Forward list and its session
storage (`TabHistory` in BrowserCore), so a tab that comes back after a
relaunch, a dropped engine (past the four live tabs) or a content-process
crash goes back as it did before; before, it came back with its page alone.

- The list is WebKit's `WKWebView.interactionState`, an `NSData` in WebKit's
  own format on tvOS 27.2. It is archived with `NSKeyedArchiver` and secure
  coding and read back allowing only property-list classes, so a damaged or
  planted file cannot make the app decode another class. It carries the
  WebKit build that wrote it (WebKit's bundle version and the OS build);
  another build's list is dropped and the tab loads its page as before.
- Session storage comes from `-[WKWebView fetchDataOfTypes:completionHandler:]`
  (tvOS 26 API), read from the live tabs before each scheduled session save
  and when a tab's engine is dropped, and put back with `restoreData:`
  before the list, so the page reads it on its first load.
- Each blob is kept only up to 64 KB; past it the list is not saved (the
  tab comes back with its page) or the session storage is dropped. A tab
  with about fifty pages behind it takes some 25 KB, so 500 tabs at the
  limit would take 32 MB of Caches.
- When a tab's web view is made, the saved list goes to it instead of a
  load; when the list's current page is not the tab's page, the page loads
  on top of it. A load the user starts first wins.
- Private tabs never write either. Clear History, Reset Everything and
  Clear History On Exit drop every saved list; a tab whose engine is live
  then keeps its list in memory, as before, but it is not saved again until
  its engine is replaced. Clear Cookies & Website Data and Clear Site Data
  in a normal tab drop every tab's session storage, store and memory.

Tab History's tree (`NavigationTree`, [`engine.md`](engine.md#tab-history))
is kept in the same row (`historyTree`), JSON, at most 200 nodes and
64 KB per tab; past either, the leaves off WebKit's list visited longest
ago go. It is read back allowing only links to nodes that are there, so a
damaged record cannot point anywhere. A private tab's tree lives in memory
only and goes with the tab (`NavigationTree.stored(isPrivate:)` gives the
store nothing for it, and private tabs have no row anyway); it is never
logged. Clear History, Reset Everything and Clear History On Exit drop
every tree with the lists; a live tab then starts its tree again from
what WebKit's list still holds in memory.

Tab History's page snapshots (`PageSnapshots`, [`engine.md`](engine.md#tab-history))
are JPEGs of 320 × 180, some 15 KB each, one per tab and node. A normal
tab's go to the profile's Caches (`Profiles/<id>/TabSnapshots`, named
`<tab>-<node>.jpg`), which tvOS may empty, held to 50 MB per profile: past
it the ones written longest ago go first. A private tab's stay in memory
(12 MB at most, oldest first), are never written, and go with the tab;
Guest has no folder, so every Guest snapshot stays in memory. A tab's
snapshots go when it closes (a reopened tab starts a new history), when
its tree lets a page go, and with Clear History; at launch, once the
session is back, files of tabs that are gone are removed. Deleting a
profile removes the folder with the rest of its Caches.

In the simulator (tvOS 27.2, 2026-11-07), `/session-storage` (visit 1,
then it moves on to `/find`), then a kill and relaunch: the restored list
was 1,274 bytes and the session storage 100; the tab showed `/find` with
Back enabled, and Back loaded `/session-storage`, which reported visit 2
(`/beacon?ss=2`): its session storage had come back too.

### The old keys

Builds before this one kept history (`library.history`) and the session
(`tabs.session`) in `UserDefaults`. The app is unreleased, so they are not
moved (owner, 2026-11-07): every launch deletes the two keys, and history
and the session start empty in the store. Bookmarks and settings stay where
they were.

### Checked

In the simulator (`WebBrowser-Testbed`, tvOS 27.2) on 2026-11-07:

- Over the previous main build (`622a333`) with 4 pages visited: the two
  keys went, the plist went from 2,471 to 1,633 bytes, and the store started
  with no history and one start-page tab.
- A fresh install: the store was created (`Store missing` in the log), the
  visits and tabs reached it, and `tabs.fallback` held the tabs.
- With `Library/Caches/Store` deleted: the next launch logged `Store
  missing` and `No tabs in the store; restored 3 from the UserDefaults
  fallback`, the three tabs came back with the same one selected, and
  bookmarks and two changed settings were unchanged in the plist.
- Clear History in the History panel left 0 history rows and every tab row.

On the Apple TV (tvOS 27.2) on 2026-11-07, installing the Release build over
the previous one: the plist went from 15,346 to 1,835 bytes. `library.history`
(63 entries, 10 KB) and `tabs.session` (27 tabs, 3.5 KB) went, as decided;
bookmarks and the six settings were unchanged; `install.marker` and
`tabs.fallback` were new. The store held no history and one start-page tab.
Since that build was the first to write the install marker, the launch also
deleted the 1 Keychain cookie item of the earlier build (next section);
WebKit's own cookies stayed, and the next backup writes the copy again.

### Saving the session

The tab session is saved two seconds after the last page change of any
tab, and at least every 10 seconds while changes keep coming
(`SaveSchedule` in BrowserCore), as well as when tabs change and when the
app goes to the background. A kill loses at most the last two seconds
after a pause, and at most 10 seconds on a page that never stops changing. In the simulator a tab that
went from one test page to another by itself, killed with `kill -9` four
seconds later, came back on the second page.

### Plist sizes before the store

Measured while history and the session were still in `UserDefaults`:

| Data | Before the budget | With it |
| --- | --- | --- |
| Fresh install, a few visits | 1.9 KB | same |
| 400 history entries with typical URLs, 40 bookmarks, 24 tabs | 172 KB | same (all kept) |
| 400 history entries with long search URLs, 40 bookmarks, 24 tabs, one with a 10 KB URL | 395 KB | 209 KB (322 entries, 23 tabs) |

## Diagnostics log

`Diagnostics` (`Browser/Store/Diagnostics.swift`, rules in `DiagnosticsLog`
in BrowserCore) appends one line per event: a marker at every launch
(version, tvOS version, the WebKit path that loaded), a web view that could
not be made, a web content process that ended, a page load that failed, a
block list that did not compile, a native player or subtitle failure, a
video with no playable source, a memory warning and Keychain backup
problems, and what the store and the size warning report. A page is written as scheme, host and path only; a private tab's
page is written as "(private tab)". Past 128 KB the file becomes `wb.1.log`
and a new one starts, so the log never takes more than 256 KB. Settings >
About shows its size and has Clear Log, and so does the phone's Library >
Diagnostics ([`remote.md`](remote.md#diagnostics-on-the-phone)).

A line that names an address (a URL, a host or an IPv4 address) carries
the active profile's place after its category, as the log names profiles
everywhere: `2026-11-10T09:12:45Z navigation [profile 2] Load failed on
https://a.example/x: …`. The phone's copy of the log hides the addresses
of other profiles' lines, all of them in Guest, and those of older lines
without a tag while any profile has a PIN (`DiagnosticsReader`).
Deleting a profile writes `Deleted profile N (now)`, since the places
after it move up; the reader follows them through that line.

A crash leaves no line of its own, so the app keeps a crash marker,
`running.json` in the same folder, while it is in front: written at launch
and whenever the app comes to the front, removed when it goes to the
background. A launch that finds one writes `Previous run ended unexpectedly
while in front (in front since <time>, <build>)` before its own launch line.
That covers a crash, a watchdog or memory kill in front, and also a stop by
devicectl, the debugger or `simctl terminate` while the app is in front;
the crash report (`scripts/device/crashes.sh`) tells them apart. A run that
crashes in the background (page audio playing there) leaves no marker.
tvOS gives apps no crash reports of their own: MetricKit's diagnostics are
unavailable there ([`crash-audit.md`](crash-audit.md#metrickit)).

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

Items 6 to 10e of [`device-checklist.md`](device-checklist.md) cover these.

- Whether tvOS 27 ever deletes `Library/Cookies` under
  storage pressure, and whether the Keychain copy then signs the user back
  in. A probe: sign in to a test site, fill the disk until tvOS purges,
  relaunch, and check the cookie.
- Whether WebKit on the device uses the same paths as the simulator.
- Whether a cookie set seconds before the app is killed reaches the disk.
- Whether the TV counts the 1 MB kill per suite as the simulator does,
  which decides the store's budget rule, and what the store's load, encode
  and write take there (items 10b to 10e).
- Whether tvOS 27 empties `Library/Caches/WebKit/WebsiteData` the same way,
  taking sites' local storage and IndexedDB with it.
- Whether Keychain items outlive deleting the app on the Apple TV, as they
  did in the simulator.
