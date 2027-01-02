# Storage

What WB keeps on the Apple TV, where it lands, and what a system purge
takes. tvOS gives an app two stores it promises to keep: `UserDefaults` and
the Keychain. On tvOS, `UserDefaults` posts
`NSUserDefaultsSizeLimitExceededNotification` at 512 KB and the system ends
the app at 1 MB (`NSUserDefaults.h`). tvOS can empty `Library/Caches` and
`tmp` while the app is not running, generally at a reboot or under storage
pressure, and Apple staff say any other local file can go the same way.

Since 2026-11-12 what the app keeps is plain Swift structs in arrays,
written as compressed JSON into a few UserDefaults suites split by how
often they change ([Files](#files)). There is no database: a TV browser
holds hundreds to a few thousand bookmarks and at most 5,000 pages of
history, so a query is a `filter` and a `sorted` over an array in memory.
The Keychain keeps the secrets; Caches keeps what can be fetched or made
again.

## Profiles

Everything below is kept per profile ([`design/profiles.md`](design/profiles.md)),
in one layout for every profile, the default one included (owner,
2026-11-08: the app is unreleased, so the data of earlier builds was not
kept in place): four suites, `<bundle id>.p.<id>.keep`, `.churn`, `.hot`
and `.addondata` ([Files](#files)), ten suites for the copy of its add-on code
`<bundle id>.p.<id>.addons0` to `.addons9` ([Add-on code](#add-on-code)),
one folder `Library/Caches/Profiles/<id>/` for what may be lost (the keep
suite's last good copy among it), a cookie file
`Library/Cookies/<id>.binarycookies`, and Keychain items named after the
id. The default profile's id is `default`; others are 8 hex digits.
`ProfileStorage` in the app is the one place these are named, and the only
door feature code uses (so encryption can be added there later). Guest
writes nothing of its own: its settings and lists live in memory, its store
is in memory and its tabs are private. While it is open, a PDF on its way
sits in `tmp/PDFs/` and WebKit's GPU process caches what its pages compile;
leaving Guest removes both ([`privacy.md`](privacy.md#profiles-and-guest)).

Each Apple TV user has their own copy of all of it (owner, 2026-11-12):
the app and the Top Shelf extension carry
`com.apple.developer.user-management: runs-as-current-user`, so tvOS gives
each person on the TV their own container, suites, Keychain items and App
Group, and restarts the app when the TV switches user. The app's profiles
live inside each TV user's copy. A wildcard profile cannot carry the
entitlement, so it needs an explicit App ID (README, Names), and
`mise run lint:bundle-id` fails when either target lacks it. Turning it on
or off moves the app to another container, so the data seems gone.

Device-wide, in the device's suite (`<bundle id>.device`): the profiles
list (`profiles.list`, `profiles.last`, `profiles.askAtLaunch`,
`profiles.lockAfter`, `profiles.pendingDelete`, `profiles.deleted`), the paired phones' details
and the phone remote's switches, the block lists' fetch state
(`blocking.listState`), and whether the first launch's guide to the
remote has shown (`remoteGuide.shown`). The install marker and the store format numbers stay
in the standard suite ([Files](#files)). The compiled block lists, catalogs
and fetched lists in Caches are shared by every profile
([`engine.md`](engine.md#block-lists-and-profiles)).

Once per layout version, at launch before any store is made, the app
removes what earlier layouts left (`LayoutSweep` in BrowserCore): the
places of builds before profiles (`Caches/WebKit`, which also held the
profiles probe's folders, `Caches/Store`, `Caches/AddOns`,
`Caches/ExtensionRuleLists` and `Library/Cookies/probe-libC.binarycookies`),
WebKit's default store's folders that every profile's store made and
partly shared before 2026-11-12 (`Caches/WebKit` on the TV,
`Caches/<bundle id>/WebKit` in the simulator, `Library/WebKit/WebsiteData`
and `Library/WebKit/<bundle id>`;
[`bugs/2026-11-12-profiles-share-webkit-folders.md`](bugs/2026-11-12-profiles-share-webkit-folders.md)),
each profile's SQLite store of the builds before the compact store
(`Caches/Profiles/<id>/Store`, not read: owner, 2026-11-10), each
profile's suites of earlier layouts, the suites of the SwiftData store
([Migrations](#migrations)) and the old Keychain cookie copy. Their
old keys in the standard suite stay, unread. The layout version is
`storage.layout` in the standard suite, now 1; a build that adds a place
to the sweep raises it, so the sweep runs once more. The log line names
what went (`Removed what earlier layouts left: Caches/WebKit,
Caches/Profiles/0000000a/Store, suite .p.0000000a, the Keychain cookie
copy`; the bundle id written as `<bundle id>`, never a site). A later launch that finds one of those places again
does not delete it but logs `Back after the clean-up: <places>`, since
only something in the running build can have made it. The probe's
identifier store goes through WebKit, only once a profile's store exists
and only when WebKit lists it.

Deleting a profile in Settings or from the phone keeps its data for 30
days ([Recently Deleted](#recently-deleted)). Deleting it for good (its
30 days are up, its room is needed, Delete Now, or another Apple TV
deleted it) closes its web views (it is never the active one: the
app switches to the default profile first, locked behind the picker when
it has a PIN), has WebKit remove its data from its store, lets go of the
store, cancels the store's pending writes ([Writing](#writing)), and only
then deletes its folder, cookie file, suites and Keychain items. Deleting
an open store's folders crashed WebKit on the TV (research note). The
profile's id is on `profiles.pendingDelete` from the start and stays there: the
next launch, before any store is made, deletes the files of a store that was
still referenced, and anything WebKit wrote after the files went
([bug](bugs/2026-12-24-deleted-profiles-folder-comes-back.md)).

### Recently Deleted

Since design stage 2 (owner, 2026-11-14) a profile deleted on this Apple
TV leaves the list and waits under Settings > Profiles > Recently
Deleted for 30 days with everything it had: its suites, its folder in
Caches, its cookie file, its cookie copy and its PIN verifier. The list
is the device's `profiles.deleted` (`RecentlyDeleted` in BrowserCore):
each entry is the profile record and when it was deleted, about 100
bytes, at most four, inside the device suite's room for settings.

- **Restore** puts it back at the end of the list with its id, so its
  data is found again, its picture and its PIN. A profile with a PIN
  asks for it first, on the pad, against the verifier that stayed in the
  Keychain (with its count of wrong PINs and its waits). A name another
  profile has taken gets a number, "Kids 2", then "Kids 3"
  (`ProfileList.freeName`, which iCloud's arrivals use too).
- **Delete Now** deletes its data at once, after a question.
- **30 days.** A launch deletes, before any store is made, the data of
  every profile kept 30 days or more.
- **Room.** The store is sized for the default profile and four others
  (their suites, add-on copies and cookie copies), so profiles in the
  list and profiles kept here together never pass four. Adding a profile
  (on the TV, from the phone, or from iCloud) that would pass it deletes
  the oldest kept ones first. As a deletion moves a profile from one to
  the other, a Restore always finds room in the list.
- A new profile never gets the id of one whose data is still here.
- The diagnostics log names neither: `Deleted profile 3 (kept 30 days in
  Recently Deleted)`, which moves the places after it up as any deletion
  does, and `Restored profile 4 from Recently Deleted`.

Only the Apple TV where the profile was deleted keeps anything. Other
Apple TVs that sync delete it for good ([Profiles on another
TV](#profiles-on-another-tv)).

## What lives where

In this table "keep", "churn", "add-on data" and "device" are the suites of
[Files](#files); the shares are fixed parts of each suite's cap.

| Survives | Where |
| --- | --- |
| Settings | keep, one plain key per setting |
| Search engines of the user's and changed keywords, 20 engines | keep, `settings.searchEngines`, 3 KB share |
| Bookmarks and favourites, up to 10,000 | keep, `library.bookmarks`, rows (`BookmarkRows`), 304 KB share as stored |
| Save for Later, up to 500 pages: address, title, when saved and when read ([Save for Later](#save-for-later)) | keep, `library.savedPages`, rows (`SavedPageRows`), 24 KB share as stored |
| History, at most 5,000 pages, the page visited longest ago going first | churn, `history` (cold), and hot, `hot` and `top` ([History: hot and cold](#history-hot-and-cold)) |
| Recent Searches, the newest 5 searched from a normal tab's search screen | churn, `searches` ([The churn suite](#the-churn-suite)) |
| From Your Phone, the newest 6 pages a phone sent: address, title and when it opened | churn, `sent` ([The churn suite](#the-churn-suite)) |
| The full tab session, every normal tab, with its Back and Forward list, session storage and Tab History tree while the session's blob stays in its share | churn, `tabs` |
| Where the native player stopped in each video, the newest 500, with the page, title and length for Continue Watching | churn, `positions` |
| The subtitle delay chosen for each video, the newest 500, other than 0 | churn, `delays` |
| The subtitle files sent from the phone: in memory the newest 20 and at most 8 MB; written, the newest that fit the share | churn, `subtitles` |
| What userscripts (`GM_setValue`) and extensions (`storage.local`, `storage.sync`) store, at most 256 KB, 64 KB per value and 500 keys each, 400 KB together | add-on data, one blob per add-on ([The add-on data suite](#the-add-on-data-suite)) |
| A copy of the code of installed userscripts (with their `@require` and `@resource` files) and extensions (the downloaded file), within 3 MB per profile | `UserDefaults` suites `<bundle id>.p.<id>.addons0` to `.addons9` ([Add-on code](#add-on-code)); the working copy is in `Library/Caches/Profiles/<id>/AddOns/` |
| Per-site zoom, 200 sites (This Site's zoom buttons and Fit to Width write here too) | keep, `settings.siteZoomList`, 8 KB share as JSON |
| This Site's other choices (Request As, Dark Pages, Pointer Mode, Autoplay, Pop-ups, JavaScript, Strict Security, Referrer), 200 sites | keep, `settings.sitePreferences`, 8 KB share as JSON |
| Fallback tabs: the selected tab and the 20 opened most recently, address and title only | keep, `tabs.fallback`, 8 KB share |
| Installed userscripts and extensions: name, version, where from, digests, the two switches | keep, `userscripts.installed` and `extensions.installed`, one 5 KB share for both |
| Per-site CSS and the elements hidden with the element picker | keep, `addOns.siteRules`, 3 KB share |
| Sites with ad blocking off, 200 sites | keep, `blocking.offSites`, 6 KB share as JSON |
| The block lists' advanced rules turned off on a site when the TV asked (the site and a digest of the rule), 40 | keep, `blocking.advancedRulesOff`, 2 KB share as JSON |
| Sites with Answer Cookie Banners off, 100 sites | keep, `cookieBanners.offSites`, 4 KB share as JSON |
| Sites that keep their tracking parameters, 100 sites | keep, `trackingParameters.keptSites`, 4 KB share as JSON |
| Which block lists are on, per profile | keep, `blocking.lists`, 3.5 KB share |
| My Filters, per profile: the rules as written, their switch, the digest of the text in use | keep, `blocking.myFilters`, 32 KB share (30 KB of text) |
| Lists added by address, per profile: address, name, switch, 10 at most | keep, `blocking.customLists`, 4 KB share |
| What My Filters convert to (JSON, advanced rules, the exceptions for the other groups), shared by content | `Library/Caches/Blocklists/groups`, beside the converted groups |
| Each fetched list's ETag, version and last fetch, each group's compile time, the lists waiting for a conversion: the device's, shared by every profile | device, `blocking.listState`, 4.5 KB share |
| A copy of the persistent cookies, per profile | the Keychain, at most 256 KB for the default profile and 128 KB for each other one; deleted at the first launch after a reinstall |
| Each profile's PIN verifier and its count of wrong PINs | the Keychain, this device only (see [The PIN verifier](#the-pin-verifier)) |
| The phone remote's paired phones, 8 at most: the name, system and browser, Home Screen or not, the last home-network address, when it was paired and last seen, the transport it last used, until when its shared links open without asking, and a digest of the browser's mark ([`remote.md`](remote.md#pairing), step 8) | device, `remote.pairedPhones`, 3 KB share |
| Each paired phone's credential for the phone remote, and the TV's certificate | the Keychain, this device only ([`remote.md`](remote.md#pairing)), with the hashes of the last eight certificates (`certificate-history`, [`remote.md`](remote.md#the-tvs-certificate)); the one-time code's secret is kept in memory only |
| Website Language and App Language, the TV's and not a profile's, read at launch ([`engine.md`](engine.md#languages)) | device, `settings.websiteLanguage` and `settings.appLanguage`, a language tag each, no key for Automatic; App Language also as `AppleLanguages` in the standard suite, where the system reads it |
| The update check: Check for Updates, and one JSON value of a few hundred bytes with when it last asked and GitHub last answered, the ETag, the latest release, the retry time, the notice shown and the version skipped; the device's, not per profile and not in iCloud ([`engine.md`](engine.md#updates)) | device, `updates.check` and `updates.state`, in the settings' room |
| A copy of each profile's keep data (settings, bookmarks, website settings, block lists, add-on records), profiles with a PIN left out | the TV user's iCloud key-value store, under `webbrowser.` ([iCloud](#icloud)); what the copy last agreed on and Sync with iCloud in the device's suite (`icloud.state`, `icloud.sync`) |

| Fine to lose | Where |
| --- | --- |
| WebKit's HTTP cache, site icons, favourites' large icons, the diagnostics log | `Library/Caches` |
| Each normal tab's latest picture and Tab History's page snapshots | `Library/Caches/Profiles/<id>/TabSnapshots` ([Tab history](#tab-history)) |
| Local storage and IndexedDB of normal tabs | `Library/Caches/Profiles/<id>/WebKit/WebsiteData` (the only place they survive a relaunch on the TV; see [Site storage on the Apple TV](#site-storage-on-the-apple-tv)) |
| Compiled block lists (77 MB for the first three groups; the `hosts` group was not measured), the refreshed catalogs and lists, groups converted on the TV, and the advanced-rule engine, for every profile together: profiles with the same lists on share one set ([engine.md](engine.md#block-lists-and-profiles)) | `Library/Caches/ContentRuleLists`, `Library/Caches/Blocklists`; the app compiles again from its bundled lists |

Private tabs are written nowhere. What a private tab changes in This Site
lives in memory only (`PrivateSession`, `PrivateSiteChoices` in
BrowserCore, which has no encoded form) and goes with the last private
tab. Recently Closed
lives in memory only, as before, and so does each tab's scroll position (`ScrollRestore`). With
Settings > Privacy > Clear History On Exit on, the history, the video
positions, the subtitle delays and the subtitle files from the phone are deleted from the store, and their blobs from its suites, whenever the app goes to the
background ([`privacy.md`](privacy.md)), and so are Recent Searches and the site
icons of sites no favourite or bookmark of any profile names. The Small items step's settings
(Pointer Mode, On Launch, which keeps the old `settings.restoreTabs` key
and, for an app favourite, its bookmark id in `settings.launchApp`,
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
| WebKit's HTTP cache, Cache API | `Library/Caches/Profiles/<id>/WebKit/NetworkCache`, `.../CacheStorage` | yes |
| WebKit's HSTS hosts, HTTP/3 hints, tracking prevention's database, media keys and the other folders WebKit keeps for a store | `Library/Caches/Profiles/<id>/WebKit/HSTS`, `AlternativeServices`, `ResourceLoadStatistics`, `MediaKeys`, `DeviceIdHashSalts`, … (`initWithDirectory:`; before 2026-11-12 WebKit's default folders, shared by every profile) | yes |
| WebKit's shader cache: Metal's compiled programs of WebKit's GPU process, one for every profile, with the source of each page's WebGL program | `Library/Caches/com.apple.WebKit.GPU/com.apple.metal/`, `.../com.apple.metalfe/` | yes; removed at every launch and at every profile switch, once the GPU process has ended (`WebKitProcesses`, [`privacy.md`](privacy.md#profiles-and-guest)) |
| WebKit's per-process folders: no files, only empty `BlobRegistryFiles-…` folders of the network process (measured 2026-12-03 after Guest and normal sessions) | `tmp/com.apple.WebKit.WebContent`, `.Networking`, `.GPU` | yes |
| Site icons, one folder for every profile; Clear History keeps only those of the sites the favourites and bookmarks of any profile name ([`privacy.md`](privacy.md#what-stays-on-the-tv)) | `Library/Caches/Favicons/<SHA-256 of the site>.png` | yes |
| Favourites' large icons (from the site's manifest or touch icon), one PNG per distinct icon, at most 256 pixels | `Library/Caches/FavoriteIcons/<16 hex digits of its SHA-256>.png` | yes |
| Diagnostics log | `Library/Caches/Diagnostics/wb.log` and `wb.1.log`, at most 128 KB each | yes |
| Media and network scratch files | `tmp/` | yes |
| Settings, bookmarks, per-site lists, add-on records, the fallback tabs | `Library/Preferences/<bundle id>.p.<profile id>.keep.plist` (the keep suite) | no |
| The keep suite's last good copy | `Library/Caches/Profiles/<id>/keep-copy.plist` | yes |
| History (cold), Recent Searches, the pages a phone sent, the full tab session, video positions, subtitle delays and files from the phone | `Library/Preferences/<bundle id>.p.<profile id>.churn.plist` (the churn suite) | no |
| History (hot: the pages visited since the last merge and the newest 50), Frequently Visited as of the last merge | `Library/Preferences/<bundle id>.p.<profile id>.hot.plist` (the hot suite) | no |
| What add-ons store | `Library/Preferences/<bundle id>.p.<profile id>.addondata.plist` (the add-on data suite) | no |
| The copy of the add-on code | `Library/Preferences/<bundle id>.p.<profile id>.addons0.plist` to `.addons9.plist` | no |
| The add-on code the app reads | `Library/Caches/Profiles/<id>/AddOns/Userscripts/<script id>/`, `.../AddOns/Extensions/<extension id>.bin` | yes; put back from the copy at the next launch |
| The profiles list, the paired phones' details, the phone remote's switches, block list fetch state | `Library/Preferences/<bundle id>.device.plist` (the device's suite), its last good copy in `Library/Caches/Device/keep-copy.plist` | no; the copy yes |
| The install marker, the store format numbers | `Library/Preferences/<bundle id>.plist` (the standard suite) | no |
| Each normal tab's latest picture (All Tabs, the sidebar) and Tab History's page snapshots | `Library/Caches/Profiles/<id>/TabSnapshots/<tab>.jpg` and `<tab>-<node>.jpg`, 50 MB per profile together ([Tab history](#tab-history)) | yes; a tab's picture comes back when the tab is shown again |
| The pictures and page snapshots of private tabs and of Guest | memory only | n/a |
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
they are back in UserDefaults now, [The churn suite](#the-churn-suite).) The purge took the site icons (the app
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
- Clear Cookies & Website Data and Clear History & Website Data delete the active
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
  phone remote's `<bundle id>.phone-remote`). It sets the marker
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
  one (`c`, on the three clocks of the last unlock below). The PIN itself
  is never stored. A test pins the rounds and
  the salt length, and checks the hash against published PBKDF2-SHA256
  vectors.
- The count is written at every wrong PIN, so killing the app does not
  reset the wait. Four wrong PINs cost nothing; the fifth starts a 30
  second wait, each further one doubles it, up to 15 minutes. During a
  wait no PIN is checked or counted. A right PIN resets the count.
- The wait runs on `mach_continuous_time`, which counts the time the TV
  sleeps and which nobody can set (`PINBackoff.remaining`). Until
  2026-12-17 it ran on the wall clock, and a clock moved forward ended it
  ([`bugs/2026-12-17-pin-wait-follows-the-wall-clock.md`](bugs/2026-12-17-pin-wait-follows-the-wall-clock.md)).
  A relaunch keeps the wait where it was. The continuous clock starts
  again from zero at a restart, so a wait the last failure's clocks cannot
  time (a restart since, the wall clock set by more than a minute either
  way, as for the last unlock) starts again in full from the first look at
  the pad after it, and that moment is written back
  (`PINRecord.restartUntimedWait`). Moving the clock therefore never
  shortens a wait, and at most adds one wait's length.
- The time of the last failure was the wall clock alone (`t`) until
  2026-12-17. A record that has `t` keeps its count; `t` is not read, so a
  wait it was in starts again in full. No version step: the new key is
  optional, and a build from before reads such a record with no wait
  running.
- A pattern (`k` is `pattern`, 2026-11-15) keeps its steps as the
  letters U, D, L and R, hashed the same way, and its length in `n` (4 to
  6). A PIN's item has neither key. The count and the waits are the same.
- The last unlock (`u`, 2026-11-15): the last moment the profile was open
  and unlocked on this TV, on three clocks (wall, `mach_continuous_time`
  and the uptime). It is written when the right PIN opens or unlocks the
  profile and when the app leaves the front with it unlocked, and removed
  when the profile locks or is left for another one. A launch within Lock
  After opens the profile without its PIN (`ProfileRelaunch`,
  [`design/profiles.md`](design/profiles.md#coming-back)). It is in the PIN's
  own item, so it goes with the PIN, a new PIN starts without one, and no
  backup, iCloud copy or other profile can read or write it. A damaged
  stamp is read as none.
- The item is updated in place (`SecItemUpdate`), never deleted and added
  again, so a kill cannot leave a profile without its PIN.
- Its format is version 1, which writes no `v`. A record with a higher `v`
  was written by a newer build: it does not read, so the profile stays
  locked and nothing writes over it ([Migrations](#files-and-records)).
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

## The keep suite's shares

`DefaultsBudget` in BrowserCore gives each list of the keep suite (and of
the device's) a fixed share; with the settings' room they add up to 436 KB,
under the suite's 450 KB cap ([Files](#files)), measured as the app encodes
them. The churn suite's shares are in [The churn suite](#the-churn-suite):

| Share | Items | Bytes | Largest item |
| --- | --- | --- | --- |
| Bookmarks, as stored (rows, sealed) | 10,000 | 304 KB | 2 KB as JSON |
| Save for Later, as stored (rows, sealed) | 500 | 24 KB | 2 KB as JSON |
| Fallback tabs | 21 | 8 KB | 4 KB |
| Per-site zoom | 200 | 8 KB | 320 bytes |
| This Site's choices | 200 | 8 KB | 320 bytes |
| Sites with ad blocking off | 200 | 6 KB | 256 bytes |
| Advanced rules turned off on a site when the TV asked | 40 | 2 KB | 320 bytes |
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

Bookmarks are stored as rows (`BookmarkRows`: one-letter keys, whole
seconds, a field left out when it is empty), sealed with LZMA as every keep
list is, and their share counts them as stored: each check compresses the
whole list (`ListJSON.measuredSize`). 1,500 real bookmarks took 289 KB as
the JSON of earlier builds and 40.7 KB as compressed columns (the
coordinator's measurement, 2026-11-10); rows take 12 to 24% more than
columns after LZMA, so about 50 KB, and the bytes, not the count of 10,000,
are what limits a long list ([Measured](#measured)). Addresses and titles that do not compress fill
the bytes before the count. The ids are small numbers (`BookmarkID`)
rather than UUIDs; a bookmark made in a run gets its number when the list
is saved, and the app takes that id at once (`BookmarkRows.storedIDs`), so
an id kept elsewhere names the same bookmark after a relaunch: On Launch's
app (`settings.launchApp`) and an app's tab (C32). Before 2026-12-18 the id
changed once, at the next launch. A favourite marked Always Open as App
has `"a": true`; the key is left out otherwise. Past the share a new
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

The bookmarks' order is the stored list's order. Favourites are the
bookmarks marked so, in that order, so a move permutes the favourites among
their own places and every other bookmark keeps its place; Bookmarks' own
section moves the others the same way and leaves the favourites where they
are (`FavoriteOrder`, `LibraryStore.moveFavorite` and `moveBookmark`). The
phone's reorder writes its one move at once, as every bookmark edit is
written ([Writing](#writing)). The TV's Move writes when the tile is
dropped ([engine.md](engine.md#move-on-a-grid-of-tiles)), or a second after
its last step if no drop comes, and when the app leaves the front: each
step would compress the whole list again, 50 ms for 1,500 bookmarks and
480 ms for 10,000 on a Mac (2026-11-16). The profile's iCloud copy takes
the list as saved ([iCloud](#icloud)). A move changes no size, so it is
never refused for lack of room.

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
took as JSON, so nothing could give room. Save for Later's 24 KB came out
of the bookmarks' share on 2026-11-15, when 10,000 typical bookmarks took
227 KB of its 328 as rows; 304 KB still holds them. 436 KB still leaves 76 KB under the warning.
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
per-site lists are sealed with LZMA as every keep list is, but their
shares still count plain JSON: their items are tiny, and what is stored
only takes less.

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
4 KB is left out, even the selected one; it is still in the churn suite.

If tvOS posts the size warning anyway, the app writes the total and the five
largest keys to the diagnostics log and cuts the fallback to the selected
tab for the rest of the run (`DefaultsSize`, `TabManager.shrinkFallback`).
Since the app's own shares stay under 400 KB, the log line is what tells
which key grew.

## Save for Later

Each profile keeps its own Save for Later in its keep suite beside the
bookmarks (`library.savedPages`, `SavedPages` and `SavedPageRows` in
BrowserCore, `storedSavedPages` in BrowserStore), newest saved first, as
rows with one-letter keys: `n` the id (a `BookmarkID` number), `u` the
address, `t` the title, `d` when it was saved and `r` when it was read,
left out while unread. A page is one row per address
(`URL.normalizedForComparison`, as the bookmarks compare): saving it
again puts it first, unread, with the new title. Only http and https
addresses with a host are kept (`BookmarkFile.webURL`).

- **The share.** 24 KB as stored and 500 pages, counted compressed as the
  bookmarks' share is (`ListJSON.measuredSize`). 500 typical pages fit
  (`SavedPagesTests.typicalPagesFit`); articles' addresses compress worse
  than a bookmark's, so a long list stops at the bytes first. Past the
  share a new page is refused with a toast ("Save for Later is full") and
  nothing saved is dropped, as for a bookmark.
- **Read.** Opening a page from the list or the start page's shelf marks
  it read, as Safari marks a Reading List item; Mark as Read and Mark as
  Unread set it by hand. The shelf shows the unread pages only.
- **Guest** keeps none (its defaults are in memory, and Share's row is
  dimmed). A page saved from a private tab is kept like a bookmark made
  there ([`privacy.md`](privacy.md#private-tabs)).
- **No offline copy.** Only the address and title are kept; the page is
  fetched again when it is opened. Safari's Reading List can keep a copy
  for offline reading; a TV is always on the network, and a copy would
  have to live in Caches, which tvOS empties.
- **Backups and iCloud.** A backup carries the pages in the Bookmarks &
  Favorites section (`savedPages` beside `bookmarks`, [Backup](#backup)),
  as Safari keeps its Reading List with its bookmarks. A file made before
  Save for Later has no `savedPages`, and a restore of it, Replace
  included, leaves the pages alone. iCloud carries them in a key of their
  own, `webbrowser.p.<id>.savedPages` ([iCloud](#icloud)), so that a
  build from before it, which does not know the key, leaves it alone. A
  field added to the bookmarks' unit would have been dropped by such a
  build each time it wrote its own bookmark change.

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
fetched once, when the user confirmed the install sheet. Nothing fetches it
again except Check for Updates (userscripts), installing again (both show
the sheet first), and the fetch after a purge of an add-on the copy could
not hold, which installs nothing that differs from its record without the
sheet ([Add-on code](#add-on-code)).

The two records share one 5 KB share (12 items, 1 KB each; a userscript with
two `@require` files takes about 600 bytes, and each `@resource` adds about
200). An add-on installed from a file picked on the phone keeps the file's
name (at most 80 characters) instead of an address, and a script edited on
the phone carries `edited: true`; its edited code replaces
`script.user.js` with a new SHA-256 in the record, as an install does, so
it is checked and backed up the same way. The `@resource` files sit beside the script as `resource-<n>`, pinned
like `@require` files. Past it, the install sheet says
there is no room. A script the user put among the page's scripts carries
`runsAmongPageScripts: true` (off is not written; a new optional field, no
migration). It lives in the record, never in the code, and only the TV sets
it ([`privacy.md`](privacy.md#userscripts-and-extensions)): an update or an
edit keeps it only when the patterns, grants and `@connect` hosts stay the
same, and a look-alike from another source drops it. A restore from a
backup, a copy from another profile and a record from iCloud always arrive
with it off (`RestoredAddOns.arriving`), whatever the file or the other TV
had; the user turns it on again on this TV. The share came out of the fallback tabs', which held 21
typical tabs in 3 KB of its 16. Site rules have their own 3 KB, which holds
about 40 hidden elements; past it, Hide an Element says so and nothing
already there is dropped.

What scripts and extensions store goes to the add-on data suite as JSON
text, one blob per owner (`userscript:<id>`, `extension:<id>`, with `local:`
and `sync:` keys for an extension; [The add-on data suite](#the-add-on-data-suite)).
Each owner has `ScriptStorageBudget`: 256 KB, 64 KB a value, 500 keys, and
all of them together 400 KB; a write past either is refused in the page and
again in the app. `storage.session` stays in memory (`ExtensionMemory`) until
the app ends or another profile opens. What a script or extension stores from
a private tab stays in memory until the last private tab closes and is never
written. Deleting a script or an extension deletes its
values.

The same suite keeps, under their own owners: the hosts the user allowed or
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
held under 450 KB by the size guard (`StoreShelf`, [The size guard](#the-size-guard)). Not the Keychain: its items outlive the
app (there is no setting to delete them with it), so a deleted app would
leave megabytes there for good; UserDefaults suites go with the app
(owner, 2026-11-10). The Keychain keeps only secrets: PIN verifiers,
phone credentials and the cookie copy.

- **Blobs.** Each file is one LZMA `CompactBlob`, cut into chunks of
  400 KB (`<name>#0`, `#1`, ...), so a file larger than a suite fits too.
  An index blob keeps each file's size, modification time and chunk
  count, so a copy compresses only what changed.
- **Share.** 3 MB per profile (`AddOnCopy.share`), apart from the other
  suites, so a large extension never pushes history out. The add-ons with
  no address go in first, then the others from the smallest while they
  fit.
- **No address, no Caches only.** An add-on written or edited on the phone,
  or installed from a file picked on the phone, has nowhere to be fetched
  from again, so the copy is all there is after a purge. A save or install
  of one that would not fit the share with the other such add-ons is
  refused with a message (`AddOnCopy.fits`), and nothing is written.
- **Caches only, fetched again.** An add-on downloaded from an install
  address may stay in Caches only when it does not fit: the log says
  `Add-on <name> (<KB>) is larger than the add-ons' share in UserDefaults;
  it stays in Caches only`, and Settings > General > Userscripts and Settings >
  Extensions mark it Only in Cache. When a purge takes it, the profile's
  first opening fetches it again from its address (`AddOnRefetch`), the
  script with its `@require` and `@resource` files. It is installed
  without asking only when every file's SHA-256 matches its record; when
  one differs, the install sheet shows the new code as for any install,
  and the record keeps the old until the user confirms; when the address
  does not answer, it reads Needs Reinstalling, as before.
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
Caches, which tvOS empties, the churn suite trims its oldest history past
its share, and a reinstall takes the rest. The TV cannot save a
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
| Bookmarks & Favorites | yes | every bookmark, with its favourite flag, date and icon record, and Save for Later's pages with when each was saved and read | `library.bookmarks`, `library.savedPages` |
| Website Settings | yes | per-site zoom, This Site's choices, the sites with ad blocking off, cookie banners off, tracking parameters kept | `settings.siteZoomList`, `settings.sitePreferences`, `blocking.offSites`, `cookieBanners.offSites`, `trackingParameters.keptSites` |
| Block Lists | yes | which lists the profile turned on or off, My Filters' text and switch, the lists added by address | `blocking.lists` (the profile's choices only), `blocking.myFilters` (not which text last converted, the device's business), `blocking.customLists` |
| Add-ons | yes | userscripts with `script.user.js` (edited code as it is now, with its edited mark), their `@require` files, `resources.json` and `@resource` files, what they store (`GM_setValue`) and the hosts they were allowed or refused; extensions with their downloaded file, their `local:` and `sync:` values, their network rules (`dynamic` and `rulesets`), and their registered content scripts and menu items (a restored extension hears no `onInstalled`, so it would not make them again); per-site CSS and hidden elements | `userscripts.installed`, `extensions.installed`, `addOns.siteRules`, the profile's `AddOns` folder, the store (`userscript:`, `userscript-connect:`, `extension:`, `extension-rules:` and `extension-host:` owners) |
| Open Tabs | no | each normal tab's address and title, and which one is selected | the store's session |
| History | no | every page, with its title, last visit and visit count, and Recent Searches with when each was searched (a file made before 2026-12-05 has none, and a restore of it leaves them alone) | the store |
| Video Positions & Subtitle Delays | no | the 500 positions and 500 delays, with the page and title Continue Watching shows | the store |

Never in a file, whatever is chosen: cookies and site data, PINs and their
verifiers, paired phones and their credentials, the TV's certificate,
agent access, the device's block-list fetch state, private tabs, Recently
Closed, Back and Forward lists and session storage, tab snapshots,
favourites' icon images, the advanced rules turned off on a site,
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
`version` is "made by a newer version of Web Browser", and an older one is
read through the steps of [Migrations](#files-and-records) first. Unknown keys and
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
- Restored code waits for the TV (owner, 2026-11-12;
  [`privacy.md`](privacy.md#userscripts-and-extensions)). Each userscript
  and extension the restore writes with its code gets its record written
  switched off, with the file's switch kept beside it (`held`), and runs
  nowhere until the TV's Restored Add-ons question is answered Install
  (`RestoredAddOns`). Don't Install removes them as Delete does. While one
  is held its switch refuses to turn on. Built-in scripts (the app's own
  code) take their switches from the file as before. An add-on written
  without its code is held too, and Needs Reinstalling: a later launch
  fetches its code from the record's address as after a purge
  (`AddOnRefetch`), and the address and the digests it is checked against
  both came from the file, so a match proves nothing. Once the code is in,
  the Restored Add-ons question lists it, as for one from iCloud. Every
  way a record arrives holds it: a backup from the phone, a copy between
  profiles, and iCloud
  ([bug](bugs/2026-11-16-restored-code-less-add-on-installs-silently.md)).
- A userscript never comes back with Run Among the Page's Scripts on, in
  Merge or Replace, whatever the file says (`RestoredAddOns.arriving`): the
  switch hands the page the script's grants, and a file can be written by
  anyone with the phone. The user turns it on again on the TV, after its
  warning.
- A list added by address never brings the TV's answer about its trusted
  rules ([`engine.md`](engine.md#trusted-rules-from-a-list-added-by-address)):
  a list keeps the answer it has in the profile, and one new to the
  profile is asked about again.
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
leaves them alone. Add-ons apply from the next page load, restored code
once the TV said Install. The saved tabs come back even with On Launch set to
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

## Files

Each profile keeps four suites, split by how often they are written, and
the device keeps one. Every suite has a cap, and nothing is written that
would take a suite past it ([The size guard](#the-size-guard)).

| Suite | Holds | Written | Cap | Trimmed |
| --- | --- | --- | --- | --- |
| `<bundle id>.p.<id>.keep` | settings, bookmarks and favourites, Save for Later, per-site settings and lists, search engines, My Filters, lists added by address, per-site CSS and hidden elements, the add-on records (name, version, install address, SHA-256 digests, switches), which block lists are on, the fallback tabs | rarely, when the user changes something | 450 KB | never |
| `<bundle id>.p.<id>.churn` | history (cold), open tabs with their Back and Forward lists, video positions, subtitle delays, subtitle files from the phone | often; history at each merge | 450 KB | each list inside its own share, oldest first |
| `<bundle id>.p.<id>.hot` | history (hot) and Frequently Visited as of the last merge | a second after each visit | 64 KB | hot's oldest rows past its share are left out of what is written; merged into cold before that |
| `<bundle id>.p.<id>.addondata` | what userscripts and extensions store | when an add-on writes | 400 KB | never; a write past it is refused |
| `<bundle id>.device` | the profiles list and its switches, the phone remote's switches and paired phones, the block lists' fetch state | rarely | 450 KB | never |

The standard suite keeps only what must not depend on any of these: the
install marker (it decides at launch whether every Keychain item of the app
is an earlier install's, so a damaged suite must never look like a new
install), the store format numbers ([Migrations](#migrations)), the
pool simulator's remote port base (`RemotePorts.key`, which `simctl` writes
from outside), the probes' throwaway suites (`StorageProbe`) and
`AppleLanguages` when App Language is not Automatic (the system picks the
app's localization from it at launch; `LanguageSettings` writes it with the
device's `settings.appLanguage`). Launch
arguments (the test flags and `-settings.*` overrides) come from the
argument domain and are never stored. Guest has none of the profile
suites: its settings are `VolatileDefaults` in memory and its store keeps
its lists in memory only. The Keychain keeps secrets only: PIN verifiers,
phone credentials and the cookie copy.

### The keep suite

Feature code reads and writes it as a `UserDefaults`: `ProfileStorage.defaults`
hands out a `KeepDefaults` (BrowserStore), a `UserDefaults(suiteName:)`
subclass, and `ProfileStorage.device` one for the device's suite. Reads go
through UserDefaults itself, so launch arguments, registered defaults, KVO
and `didChangeNotification` work as they always did. A setting is a plain
key (`settings.blockAds`, a Bool). A list is `Data`: feature code hands it
JSON, and `KeepDefaults` seals it before it reaches the suite (a
`CompactBlob` with the key in its checksum, [Blobs](#blobs)) and opens it
again when it is read. Each list has a fixed share of the 450 KB
([The keep suite's shares](#the-keep-suites-shares)); the shares and the
settings' room add up to 436 KB, so the suite fills only if a share's own
check is wrong.

Keep writes are synchronous: they are rare, a refusal must reach the
caller before it goes on, and what the user changes is kept from the
moment the TV says it is done ([Writing](#writing)). `KeepDefaults.save(_:forKey:)` returns whether
the value was written; `set(_:forKey:)` calls it and, when it was refused,
posts `KeepDefaults.writeRefused` with the key. A refused write leaves the
stored value as it was, and the change in memory is undone:

- Bookmarks (`LibraryStore.saveNow`) go back to the list that is stored,
  and the TV shows "Couldn't save the bookmarks".
- A setting goes back to its stored value (`BrowserSettings` reloads that
  key), and the TV shows "Couldn't save the setting".
- Every refusal is logged with its key and the suite's size.

Another profile's keep suite (the block list choices every profile uses)
is read with `KeepDefaults.storedValues(inSuite:)`, which opens its blobs
without making a `KeepDefaults` for it.

### The churn suite

`BrowserStore` keeps the churn lists as arrays of structs and answers every
query from them: the newest 8 matches of a typed address are a `filter`
over the history rows, newest first, that stops at 8; Frequently Visited is
a `sorted` by visit count. Each list is one blob under its own key and has
a fixed share of the suite's 450 KB:

| List | Key | Share | Rows | Past the share |
| --- | --- | --- | --- | --- |
| History (cold) | `history` | 220 KB | at most 5,000 pages | the pages with the lowest `lastVisitSequence` go |
| Open tabs | `tabs` | 120 KB | every normal tab | the Back and Forward lists, session storage and trees of the tabs opened longest ago are left out of what is written (the tabs keep them for the run), then those tabs |
| Video positions | `positions` | 32 KB | the newest 500 | the oldest go |
| Subtitle delays | `delays` | 12 KB | the newest 500 | the oldest go |
| Subtitle files | `subtitles` | 48 KB | in memory the newest 20, at most 8 MB | only the newest that fit are written; the others last the run |
| Recent Searches | `searches` | 2 KB | the newest 5, each at most 200 characters, with when it was searched | the oldest go |
| Pages a phone sent | `sent` | 4 KB | the newest 6, with the address, the title and when it opened | the oldest go |

Together 438 KB, with 12 KB left for the plist's own bytes. The shares come
from [Measured](#measured); Recent Searches' 2 KB came out of the 18 KB
that was left (2026-12-05), as five rows of at most 200 characters, and the
sent pages' 4 KB out of the 16 KB left after that (2027-01-02).

- **Recent Searches.** A new list (2026-12-05), so no migration: a build
  without it never wrote the key, and an older build ignores the key. They
  are the profile's, never a private tab's or Guest's. Remove History Items
  ages them out by when they were made; Clear History, Clear History On
  Exit, Clear History & Website Data and deleting the pages visited since a moment take
  them with history; Clear Recent Searches on the search screen
  takes only them. They go in a backup's History section, never into
  iCloud ([`engine.md`](engine.md#the-search-screen)).
- **Pages a phone sent** (the start page's From Your Phone). A new list
  (2027-01-02), so no migration. Each was a page of history when it was
  kept, and whatever takes the page out of history takes it here: deleting
  the page, its site or everything since a moment, Remove History Items (by
  when it was sent), Clear History, Clear History On Exit, Clear History &
  Website Data, and a restore that replaces history. Remove from Start Page
  and Remove All take only these rows. Not in a backup, whose History
  section has the pages themselves, and never in iCloud
  ([`engine.md`](engine.md#the-start-page-launch-and-the-error-screen)).

- **History.** One row per page (`URL.normalizedForComparison`): its
  address, title, last visit (shown, and used to delete what was visited
  since a moment), visit count and `lastVisitSequence`. That sequence is a
  number for the whole profile that goes up by one at every visit, to any
  page; at load the next one continues from the largest stored. "Newest"
  means the largest sequence and trimming takes the smallest, so a clock
  set back can never delete the pages just visited. A page's
  `HistoryEntry.id` is made from its key (the first bytes of its SHA-256,
  `VisitID`), so the phone's Library can delete by id after a relaunch with
  nothing more stored. The rows are kept in two blobs, cold in this suite
  and hot in the hot suite ([History: hot and cold](#history-hot-and-cold)).
- **Queries.** The address bar asks for the newest 8 matches of title or
  address (case- and diacritic-insensitive), once per change of the typed
  text; titles and addresses are folded once when they are loaded or
  changed, and searched as folded strings. Frequently Visited takes the
  most visited pages, one per host. The History panel shows the newest 300
  and adds 300 more with Show Older Pages; the phone's Library pages
  through it 50 at a time, searched the same way, and deletes chosen
  entries, a site's, or the pages last visited since a moment, each with
  the video positions, subtitle delays and subtitle files of those pages or
  that time.
- **Loading.** At open every churn blob is read and decoded except
  history's cold blob, whose bytes are read with the suite and decoded only
  when needed ([History: hot and cold](#history-hot-and-cold)). Each launch
  logs `Store opened in <n> ms, history in <n> ms` with each list's rows
  and KB, and the run logs `Store: cold history <n> rows, <n> KB, <n> ms
  (<why>)` when it reads cold.
- **Tabs at launch.** From the store; when it has no session, from the
  fallback in the keep suite, with a log line. Both are written right after.

### History: hot and cold

History is kept in two blobs (owner, 2026-11-12), so that a visit rewrites
a small file and a launch decodes little. cfprefsd writes a whole suite
again when any of its keys changes, and the one LZMA blob of every page
took 192 ms to encode at 5,000 pages in the simulator, two seconds after
each visit ([Measured](#measured)).

- **Cold** is every page, one LZMA blob under `history` in the churn
  suite, as all of history was before: at most 5,000 pages in its 220 KB.
- **Hot** is the pages visited since the last merge and copies of the 50
  newest pages of that merge: one LZFSE blob under `hot` in the hot suite,
  `<bundle id>.p.<id>.hot`, whose cap is 64 KB (`hot` has 56 KB of it,
  `top` 4 KB). A visit rewrites this suite only. LZFSE rather than LZMA:
  250 pages take 1.1 ms to encode with their JSON, where LZMA alone takes
  6 ms, and 28% of their JSON ([Measured](#measured)).
- **`top`** in the hot suite is Frequently Visited as of the last merge: the
  12 most visited pages, one per host, absolute counts, LZFSE.

Hot always holds the newest pages of the whole history: every page visited
since the last merge is newer than every page only in cold, and the copies
are the newest of the merge. So the newest pages are read from hot alone,
in order and without gaps.

- **Rows.** A hot row is a history row whose count says what it is: `c`
  is the page's whole count, `p` the visits since the last merge of a page
  that may also be in cold, whose count this run does not know. A row has
  one of the two; a row with both does not read. A visit to a page in
  memory counts on its row, so a `c` row stays a `c` row. A visit to a page
  not in memory (cold not read, the page not in hot) starts a row with
  `p` 1, and later visits add to it.
- **Reading cold.** Cold's rows and the rows in memory are joined by page.
  Of two rows of one page, the one with the higher `lastVisitSequence`
  wins, and a winning `p` row adds its visits to cold's count and becomes a
  `c` row; it keeps cold's title when it has none. A hot row whose sequence
  is not above cold's row of the same page is in cold already (a copy, or a
  merge cut short) and is dropped. A `p` row of a page cold lacks counts
  its own visits. Cold is read once per run, off the main actor, and then
  stays in memory with every count a `c`.
- **Merge.** When hot holds 250 pages (copies included), or its blob passes
  half its share, the next hot write starts a merge in the background:
  cold is read if it has not been, then the store's writer writes hot
  again as it is now, every count a `c`; then cold, every page, trimmed to
  5,000 by lowest `lastVisitSequence` and then to its share; then, once
  cold is written, hot again with the pages visited since the merge began
  and copies of the 50 newest, and `top`. The writer writes cold only once
  the first of these hot writes has landed, so a hot blob on disk never has
  a `p` row whose visits cold already counts.
- **Cut short.** A kill after the cold write and before the last hot write
  leaves hot with `c` rows that cold also holds, at the same sequence. The
  next reading of cold drops them, and the counts are what the merge wrote;
  read twice, they are the same. Hot then still holds 250 pages: the next
  hot write merges again, or, once cold has been read, writes only the
  pages above cold's and the 50 copies. A kill before the cold write
  leaves cold as it was and hot with `c` rows that win over it.
- **Launch.** Only hot and `top` are decoded at open, on the main actor
  (1.9 ms for 250 pages, 0.5 ms for 50 in the simulator). Cold's bytes come with the churn
  suite but are not decoded. When the hot suite holds no history and cold
  is there (data written before hot existed), cold is decoded at open in
  the background as all of history was before, and a history query made
  before it arrives waits for it.
- **What reads cold.** A search of history (typing in the address bar,
  a search from the phone), the History panel scrolled to its 40th page,
  the phone's History page, a backup or copy of the profile, a restore,
  deleting an entry, a site's pages or the pages since a moment, and a
  merge. Clear History does not read it: it removes both blobs. The History
  panel and the address bar show at once what hot holds and fill in when
  cold arrives; the phone's History page answers once cold is in. Deleting,
  a backup and a restore wait for it on the main actor, as every history
  query did before.
- **Frequently Visited** until cold is read comes from `top` and the rows
  in memory: a `c` row counts as it is, a `p` row adds its visits to its
  page's count in `top`, or counts them alone. That ranks a page that was
  just outside `top` too low until the next merge. Once cold is read it
  comes from every page, as before.
- **Deleting** is rare and asked for by the user, so it reads cold and
  merges at once, and hot needs no record of what was deleted. A kill in
  the moment between the hot and cold writes can bring back a deleted page
  that was in cold. Clear History removes `history`, `hot` and `top`.
- **Damaged or newer.** A damaged or newer cold is kept as it is: it reads
  as empty, no merge writes over it, `p` rows stay `p` rows, and hot keeps
  growing within its share; past the share its oldest rows are left out of
  what is written, kept in memory for the run. A damaged or newer hot is
  kept as it is and logged: cold is decoded at open, and for the run
  history is written to cold alone after each change, as it was before hot
  existed. `top` is made again at each merge, so a damaged one is logged
  and replaced.
- **Trying a merge.** `-WBHistoryMergeAt <n>` merges at n pages instead of
  250, keeping a fifth of n as copies, for that launch ([`testing.md`](testing.md#launch-flags-in-release-builds)).

### Remove History Items

Settings > Privacy > Remove History Items (owner, 2026-12-05;
`HistoryLimit` in BrowserCore, `BrowserStore+HistoryLimit.swift`): After
One Day, One Week, Two Weeks, One Month, One Year, or Manually. It is a
profile setting like Clear History On Exit: `settings.historyLimit` in the
keep suite, the choice's name, One Year when the key is missing (new and
existing profiles alike), carried by a backup and by the profile's iCloud
copy (`BackupSettings.rules`). The phone's Settings page shows it with its
neighbours (`SettingID.historyLimit`).

- **What goes.** History rows, hot and cold, whose last visit (`d`) is
  older than the limit; `top` is made again from the rows left. Video
  positions, subtitle delays and subtitle files from the phone whose `u`
  (when the row was last saved) is older, so Continue Watching and the Top
  Shelf (`onPositionsChange`) follow; their key names the page, so an old
  one tells what was watched (owner, 2026-12-05). Recent Searches made
  before the limit (their `u`) go too, since a search says what the
  profile looked for. Every one of these rows already carries `u`, so
  none needed a new field. The tab session and Tab
  History are not touched.
  Manually removes nothing by age; the 5,000-page cap holds under every
  choice.
- **The dates.** Every history row has `d`, its last visit in whole
  seconds, since the store began, so no row lacks a date and nothing is
  migrated. Rows are compared by `d`, not by `lastVisitSequence`: a clock
  set back can make a page look newer and keep it longer, never delete one
  just visited. The days are Safari's (`HistoryAgeInDaysLimit`: 1, 7, 14,
  31, 365). The cutoff is the start of the current hour less that many
  days, so it moves once an hour: a page goes within the hour after it
  passes the limit, and a long run rewrites cold for aging pages at most
  once an hour instead of after every visit.
- **When.** When the profile opens (`ProfileContext` hands the store the
  choice), at once when the choice changes, and before every hot or churn
  write: a visit's save, a merge, a restore's save. So a restored backup's
  older pages go with the restore's own write.
- **Cold.** Removing a page from cold needs cold in memory. Hot carries
  `o`, the oldest last visit in cold as cold was last read or written (an
  optional field of hot's list; older builds ignore it and drop it when
  they write hot). When nothing in memory is past the limit and `o` is not
  either, nothing reads cold, so a launch still decodes hot alone. When `o`
  is past the limit, or missing (a hot written before this field), cold is
  read off the main actor as any cold read is, the old pages go, and hot
  and cold are written at once, as a delete writes them. A missing `o` is
  written with the next hot write, so it costs one cold read.
- **Damaged or newer cold** is kept as it is: the old pages in memory go
  from hot, and cold keeps its own.

Compared before choosing (AGENTS.md):

- **Where it runs.** In the store, on the rows it already holds, rather
  than in the app or a timer: every path that brings rows in (a visit, a
  restore, a copy from another profile, iCloud never carries history) ends
  in a store write, so one check before each write covers them all. A
  launch-only prune would miss a TV that keeps the app suspended for days;
  a prune at every visit with a moving cutoff would rewrite cold (192 ms of
  LZMA at 5,000 pages, [Measured](#measured)) after each visit once
  history spans the limit, the cost hot and cold exists to avoid. The hour
  step bounds that to once an hour.
- **How dates are compared.** By the stored last visit against a cutoff
  in whole seconds. Calendar months and years (Calendar arithmetic) were
  the alternative; Safari counts days, so this does too, and a day count
  needs no time zone.
- **Other browsers.** Safari on the Mac offers these six choices and
  stores days; Manually keeps 36,500 days there. Safari on iOS and Chrome
  have no choice: Chrome keeps about 90 days. Firefox expires history by
  the size of its database, not by age.

### The add-on data suite

What a userscript or extension stores is one blob per owner, the owner as
its key (`userscript:<id>`, `extension:<id>` with `local:` and `sync:`
keys, `userscript-connect:<id>`, `extension-rules:<id>`,
`extension-host:<id>`, `userscripts:updates`). Each owner has
`ScriptStorageBudget` (256 KB, 64 KB per value, 500 keys), and all of them
together the suite's 400 KB. A write that would pass either is refused when
it arrives, and nothing is kept: a userscript's `GM_setValue` is dropped and
the log says `Userscript <name>: a stored value over its budget was not
kept`; an extension's `storage.local.set` fails with Chrome's error
(`QUOTA_BYTES quota exceeded`) and the log names the extension. Nothing of
ours, and nothing of another add-on, is trimmed to make room.

The check needs no compression: the owner being written is counted as its
values' JSON plus a blob's overhead (LZMA never makes them larger than
that), and every other owner as it is stored, or as its JSON while its blob
waits to be written. So a write the check lets through always fits when the
writer compresses it.

### Blobs

Each list is an array of `Codable` rows, encoded by `JSONEncoder` as
`{"v":1,"r":[…]}`, then compressed with Apple's LZMA into a `CompactBlob`:
16 bytes of header (`WBSB`, the format version 1, the codec, two reserved
bytes, the length before compression and a CRC32), then the payload. A
payload that compression would grow is stored as it is. Rows rather than
columns: the coordinator measured rows at 12 to 24% more than columns after
LZMA, and rows need no code to line columns up again. A blob pulled from a
plist reads with `tail -c +17 blob | xz -d`.

- **Keys.** Each row type has short `CodingKeys` (`u`, `t`, `d`) that are
  never renamed. A new field is optional, or has a default read by a
  hand-written `init(from:)`; an enum value this build does not know reads
  as a fallback case.
- **Checksum.** The CRC32 (zlib's, IEEE) is over the blob's key, a zero byte
  and the payload before compression, so a blob written under another key
  fails its check.
- **Length.** The stored length is checked against 32 MB before anything is
  allocated, and the payload is decompressed into a buffer of exactly that
  length; a stream that gives more or less is damaged.
- **Rows one by one.** `r` is read row by row: a row that does not decode is
  dropped and logged, not the list. Hot's list may also carry `o`, cold's
  oldest last visit ([Remove History Items](#remove-history-items)); one that
  does not read is ignored. Two rows with one id (two history rows
  of one page, two tabs with one id) are merged at load.

### Missing, damaged, newer

A blob can be missing, damaged (its header, length, checksum or JSON does
not read) or newer (a format version or codec this build does not know, or
a list's `v` above its own). The three are kept apart:

- **Missing**: the list starts empty and is written at its first change.
- **Damaged or newer**: the stored blob stays. Nothing written
  automatically replaces it with an empty or partial list: an older build
  that met a newer history blob, skipped it and then saved the visits of
  one run would have written over all the rest. A keep list is replaced by
  its last good copy when the copy passes the same checks
  ([Last good copy](#last-good-copy)). Otherwise the list is read-only for
  the run: it reads as empty, a change to it is refused (keep) or kept in
  memory only (churn, add-on data), and the log names it. Clear History is
  the one exception: asked for by the user, it removes a damaged history
  blob with everything else it clears.

### Last good copy

Two seconds after the last successful write to a keep suite, its blobs are
written to a file, off the main actor: `Library/Caches/Profiles/<id>/keep-copy.plist`
for a profile, `Library/Caches/Device/keep-copy.plist` for the device. At
open, a keep blob that fails its check is replaced by the copy's when that
one passes, and the log says `Keep <key> was damaged; put back from the
last good copy`. Caches may be emptied, so there may be no copy. The churn
and add-on data suites have none.

### The size guard

Every write to the keep, churn, hot, add-on data and device suites goes
through one check (`SuiteSize`): the suite's projected size is the sum, over its
keys, of the key's UTF-8 bytes, the value's bytes and 32, plus 64 for the
file. A value's bytes are its length for `Data`, the UTF-8 length for an
ASCII string and twice the UTF-16 length for any other (as a binary plist
stores them), 9 for a number or a date, and for anything else the size of
its own binary plist. A write that would take the suite past its cap is
refused, and the stored value stays. `SuiteSizeTests` fills suites with
every kind of value and checks that the projection is never below what
`PropertyListSerialization` gives for the same domain.

The cap is a guardrail, not a guarantee. Apple documents neither the 1 MB
kill nor how it is counted; what was measured is the tvOS 27.2 simulator,
where one suite ended the app at a 1,049,351-byte plist and ten suites of
448 KB lived ([UserDefaults and Keychain limits](#userdefaults-and-keychain-limits)).
The caps leave about twice that margin; a later tvOS may count differently.

### Writing

**What the user changes is written before the TV says it is done.** tvOS
ends a suspended app without a word, a crash ends a running one, and a UI
test's relaunch kills it; none of them runs `sceneDidEnterBackground`. So a
change the user makes never waits in memory: Safari writes a bookmark at
once, and so does WB.

| Store | Written |
| --- | --- |
| Bookmarks and favourites (`LibraryStore`) | at once, every add, remove, rename, icon and edit from the phone; the TV's Move when the tile is dropped ([The keep suite's shares](#the-keep-suites-shares)) |
| Save for Later | at once |
| Settings, per-site lists, search engines, block list choices, add-on records | at once, each `set` on the keep suite |
| The profiles list, paired phones | at once, the device's keep suite |
| PINs and patterns | at once, `SecItemUpdate` in the Keychain |
| Deleting history (entries, a site, a time range, Clear History) | before the delete returns (`BrowserStore.flush`) |
| History visits, the tab session, video positions, subtitle delays | a second (hot) or two (churn) after the last change, at most every 10 s for the session, and at once when the app goes to the background |
| What add-ons store | two seconds after the last change, and at once in the background |

A value set on a UserDefaults suite is out of the app's process when the
call returns: `cfprefsd` holds it and writes the file, so the app's death
does not take it (`DurableChangesTests` reads it back with `defaults`
from another process). The last rows are not the user's own changes: a kill
loses at most the last second or two of visits and where a video stopped,
as it would for Safari's history.

Until 2026-11-16 bookmarks were written a second after the last change, on
the main queue, so a kill in that second, or longer while the first
launch's block-list conversion held the main thread, lost them
([`bugs/2026-11-16-favourites-lost-on-a-kill.md`](bugs/2026-11-16-favourites-lost-on-a-kill.md)).
What only follows the bookmarks (the icon files of removed favourites, the
names Siri listens for) still waits a quiet second.

The churn and hot suites are written by one serial queue per store, and the
add-on data suite by another (`StoreWriter`). A change bumps its list's
generation and marks it dirty. Two seconds after the last change (one
second for hot), and at once when the app goes to the background, when a
profile is left and when the app quits, each dirty list's rows are copied,
and the queue encodes, compresses, checks and writes them off the main
actor. A write can name another that must have landed first, and is
dropped until it has: the merge's cold write names its first hot write. Each write carries its generation, and the
queue drops one older than what it already wrote for that list, so an older
encode can never land over a newer edit. A list past its share comes back
to the main actor, which trims its oldest rows and writes again. Deleting a
profile cancels its store's pending writes, hot's included, and waits for
the one in flight before its suites go, so no write can bring the profile
back.

### Format change

Each scope's suites carry a format number, and a change of format runs as
steps at launch ([Migrations](#migrations)). The one step so far, from 1 to
2, deleted the suites of the SwiftData store,
`<bundle id>.p.<id>.store0` to `.store3` and `<bundle id>.device.store0` to
`.store3`, unread (owner, 2026-11-12: no migration; the app was unreleased,
and its data might be lost). Steps are the only path that deletes stored
data the user did not ask to delete, and they never run for damaged data,
which is handled as in [Missing, damaged, newer](#missing-damaged-newer).

### Measured

`StoreBenchmark` (`-WBStoreBenchmark YES` in the app, `StoreBenchmarkTests`
with `STORE_BENCHMARK=1`) encodes and decodes history at its cap of 5,000
pages and hot at its merge point of 250, then writes two made-up profiles,
reads back each suite's size, opens them again and merges 200 new pages.
Its words, hosts and numbered paths compress worse than real history (real
pages compressed somewhat better in the coordinator's measurement of
2026-11-10). Measured on 2026-11-12 in the tvOS 27.2 simulator (a Debug
build of the app) and on the Mac (a Debug build of the tests); the median
of five runs:

| History, 5,000 pages | Simulator | Mac |
| --- | ---: | ---: |
| JSON | 705 KB | 705 KB |
| Stored, LZMA | 130 KB | 130 KB |
| Encode: JSON, then LZMA | 192 ms | 163 ms |
| of that, the JSON alone | 10 ms | 10 ms |
| Decode | 43 ms | 47 ms |

Hot at its merge point, 250 pages, 36 KB of JSON (0.5 ms to encode), on
2026-11-12, simulator and Mac alike within 0.1 ms except where shown:

| Codec | Stored | Compress |
| --- | ---: | ---: |
| none | 36.0 KB | 0 |
| LZ4 | 15.9 KB | 0.05 ms |
| LZFSE (chosen) | 10.0 KB | 0.3 ms |
| LZMA | 8.2 KB | 6.3 ms (Mac 5.2) |

LZFSE takes 1.1 ms with the JSON, and decoding hot as an open does (rows
made ready for search) 1.9 ms (Mac 2.2). LZ4 is 0.25 ms faster and half as
large again; LZFSE keeps more room under hot's 56 KB for long addresses,
and was already a `CompactBlob` codec.

| Profile | realistic | heavy |
| --- | --- | --- |
| Made of | 2,000 pages, 12 tabs with up to 8 pages behind each, 60 videos, 2 subtitle files, 300 bookmarks, 20 KB of add-on values | 5,000 pages, 60 tabs with up to 30 pages behind each, 500 videos, 20 subtitle files, 3,000 bookmarks, 300 KB of add-on values |
| Churn suite as a plist | 98 KB: history 54, subtitles 32, tabs 5, positions 3, delays 2 | 224 KB: history 127, subtitles 47 (3 of the 20 files), tabs 26, positions 18, delays 9 |
| Hot suite after a merge (50 pages) | 4 KB: hot 3, top 1 | 4 KB: hot 3, top 1 |
| Add-on data suite | 5 KB | 54 KB |
| Keep suite, the bookmarks alone | 9 KB | 74 KB |
| Written (simulator) | 130 ms | 1,106 ms |
| Reopened, then history (simulator, before hot) | 13 ms, 19 ms more | 13 ms, 47 ms more |
| Reopened with hot alone, then all history (simulator) | 5.6 ms, 20.7 ms more | 12.8 ms, 46.6 ms more |
| A merge of 200 new pages, cold read (simulator) | 76 ms | 176 ms |
| Tabs, positions: one encode (simulator) | 2.4 ms, 2.7 ms | 18.2 ms, 21.0 ms |

- LZMA is almost all of an encode. Before hot and cold, every history
  write encoded the whole list two seconds after a visit: on the simulator
  that was 192 ms at the cap, and the TV may be about three times slower.
  Now a visit encodes hot, about 1 ms, and the whole list is encoded at a
  merge, once per about 200 new pages, off the main actor
  ([History: hot and cold](#history-hot-and-cold)). A launch no longer
  decodes cold: the heavy profile opened in 12.8 ms, and reading every page
  later took 46.6 ms more, in the background.
- The tabs and the video positions are encoded whole two seconds after
  each change, as history was: 18 and 21 ms at the heavy profile (60 tabs
  with their Back and Forward lists, 500 positions), 2 to 3 ms at the
  realistic one. They stay as they are (owner's call).
- The shares hold the heavy profile: its history took 127 of 220 KB and
  its tabs 26 of 120 KB. Real Back and Forward lists are larger than the
  benchmark's (a tab with about fifty pages behind it took some 25 KB,
  [Tab history](#tab-history)), which is what the tabs' share is for.
  Subtitle files from the phone fill their 48 KB with two or three films.
- 10,000 typical bookmarks took 227 KB as rows sealed with LZMA, of the
  share's 304 KB (`DefaultsBudgetTests`); as columns they took 204 KB.
- Over 5,000 pages, a search that matches nothing took 11 ms and
  Frequently Visited 32 ms in the Debug build of the tests on the Mac.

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
- Private tabs never write either. Clear History, Clear History & Website Data and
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
logged. Clear History, Clear History & Website Data and Clear History On Exit drop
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

Each normal tab's latest picture, the one All Tabs and the sidebar show
(`BrowserTab.snapshot`), is kept in the same folder as `<tab>.jpg` since 2026-11-15 (owner: the pictures were gone after
every restart). It is the picture as WebKit drew it, 640 points wide
(640 × 360 pixels on a 1080p screen, 1,280 × 720 on a 4K one), as JPEG
at Tab History's quality 0.6, encoded off the main thread, at most 512 KB.
A new picture of the tab replaces it, so there is one file per tab; it
counts against the folder's 50 MB with the page snapshots and goes with
them, written longest ago first. It goes when the tab closes, with Clear
History, Clear History & Website Data and Clear History On Exit, at launch when its
tab is no longer in the session, and with the profile's folder. At
launch, once the session is back, each restored tab gets its file as
its picture (`TabManager.showSavedPreviews`), decoded only when a card
or the sidebar draws it; the log says `Tab pictures: <n> read from
Caches in <ms> ms, <KB> KB`. A profile opened behind its locked picker
reads none until the PIN or pattern is typed (`ProfileActions.unlock`),
so nothing of its pages is in memory before that; the files are not
encrypted (owner, 2026-11-15), like the page snapshots beside them. A
private tab's picture and every Guest tab's stay the tab's own image in
memory and are never written. When tvOS empties Caches a tab shows its
site's colour and icon until it is shown again. With the system asking
for reduced resource use no picture is taken, so the files keep the last
ones ([`engine.md`](engine.md#doing-less-when-the-system-asks)).

Measured in the tvOS 27.2 simulator on 2026-11-15, Debug, a 4K screen
(pictures 1,280 × 720): one launch per page, each opening a well-known
site (Wikipedia, BBC, YouTube, Apple, GitHub, news sites) in a new tab,
then relaunches with On Launch restoring the tabs. Each launch was killed
12 s after its page opened, so pages still loading then had no picture
yet: 6 of 10 tabs and 23 of 40 had one.

| Tabs | Pictures | On disk | Read at launch |
| ---: | ---: | ---: | ---: |
| 10 | 6 | 431 KB | 6.6–11.3 ms |
| 40 | 23 | 2,020 KB (median 110 KB, largest 142 KB) | 9.9–17.7 ms |

So a picture of a real page takes about 90 KB on a 4K screen, and a
session of 10 to 40 tabs where every tab has one about 0.9 to 3.6 MB of
the 50 MB, beside 22 page snapshots of 281 KB in all here. A 1080p screen
has a quarter of the pixels. Until a card draws it, a picture is held as
its JPEG; drawn, it is a bitmap of 3.7 MB at 1,280 × 720, as before. A
launch that did not restore the tabs (On Launch set to Home Page) removed
every file of the 40 tabs, pictures and page snapshots, 5 s in. The Apple
TV was not measured.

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

## Migrations

What the app keeps changes shape between builds. Before 1.0 a change may
break what an earlier build stored (owner, 2026-11-15), but each change
decides on purpose whether that data is migrated or dropped, and says so in
a step. Four places carry a format:

| Place | Number | Older data | Newer data |
| --- | --- | --- | --- |
| The suites of each scope | `storage.format` (the device) and `storage.format.p.<id>` (each profile) in the standard suite, now 4 | the steps run at launch | left as it is; the blobs' own versions keep it read-only |
| A backup file | `version`, now 1 | the steps run on the file before it is read | refused: "made by a newer version of Web Browser" |
| An iCloud value | `v`, now 1 | the steps run on the value before it is read | kept in iCloud, never applied or written over |
| A PIN record | `v`, not written in version 1 | the steps run on the record as it is read | does not read: the profile stays locked, and nothing writes over it |

### The suites

A scope is the device's suites or one profile's (`StoreScope`,
`StoreMigrations` and `StoreFormat` in BrowserStore). Its number lives in
the standard suite, outside every suite a step rewrites. The first storage
work of a launch, before the device's suite opens and before anything of a
profile is read, lists `Library/Preferences` and runs, for the device and
every profile with a suite there (Recently Deleted's too), each step from
the scope's number to `StoreFormat.app.current`, in order
(`ProfileStorage.migrateStoredData`).

A step goes from N to N + 1. It has a reason, the suites it names, and one
of two changes: `.migrate` rewrites those suites, `.drop` deletes them
unread so the scope starts empty there. Nothing outside the named suites is
touched. One step runs in this order:

1. The named suites are read whole.
2. The change runs on them in memory. A result that writes a suite the step
   does not name, or puts more than 450 KB in one suite
   (`StoreMigrations.maxSuiteBytes`, far under the 1 MB kill), is refused.
3. What changed is written, then read back. When a suite does not read back
   as written, the old domains are written again and the step stops.
4. The suites the step retired (left out of its result) are removed.
5. The scope's number becomes N + 1.

A step that throws, is refused or does not read back leaves the old data
and the number as they were, logs `Storage of profile default: format 2 to 3
did not finish (<why>); its data and number stay`, and runs again at the
next launch. That run goes on with the data as it is: the stores meet
values they cannot read as in [Missing, damaged, newer](#missing-damaged-newer),
so a step leaves a value it cannot read as it is instead of throwing. The
scope is not held read-only for that run: a key the new build expects and
the old data lacks reads as missing, and what the run writes there the step
must keep when it runs again (the template keeps a new key that is already
there). A kill
between steps 3 and 5 runs the step again on what it left, so every step
must give the same result run once, twice or after a halfway run; the
template's tests check that.

- **No number.** Before 2026-11-15 one number, `storage.format`, covered
  every scope. A scope with data and no number of its own is at what that
  number said: a profile at the device's number as the launch found it, the
  device (and a profile when the device had none) at 1, the SwiftData
  builds, which wrote none. That number is written before any step runs, so
  a step that does not finish leaves the scope at its own number whatever
  the device's becomes. A scope with no data gets this build's number. A
  profile made during a run gets its number when its keep suite or store is
  first opened (`StoreMigrations.stampIfNew`); deleting a profile for good
  removes its number, after its suites.
- **Newer.** A number above this build's is never lowered and no step runs:
  `Storage of the device is format 3, newer than this build's 2; left as it
  is`. The blobs' own versions keep what that build wrote from this one
  ([Missing, damaged, newer](#missing-damaged-newer)). Going back to an
  older build is supported no further: when a newer build moved a key, the
  older one reads the old key as missing and starts it empty, and what it
  writes there the newer build does not read again.
- **The log** names each step that wrote or removed something: `Storage of
  profile default: format 1 to 2, dropped, starting empty (the SwiftData
  store gave way to plain structs); wrote 0 suites, removed 2`. The bundle
  id is written as `<bundle id>`; a profile is named by its id, never its
  name.

**One number per scope, not a version per key.** A prefix such as `v0::`
on every key was considered (owner, 2026-11-15) and not taken:

- A key is a name many places share: the feature that reads it,
  `BackupSettings.rules` and `BackupKeys` (what a backup carries),
  `ICloudUnit.keepKeys` (what iCloud carries), the `-settings.*` launch
  arguments the UI tests set, and observers of the suite. A prefix that
  changes with the format renames all of them at each change.
- Every blob's key is in its checksum ([Blobs](#blobs)), so a renamed key
  means every blob sealed again, also the ones whose content did not change.
- What a key holds already carries its version where content changes: the
  blob's header (format version and codec), a list's `v`, a backup's
  `version`, an iCloud value's `v`. A newer one is kept and never written
  over. A plain setting has no room for a version, and a change of its
  meaning is a new key that a step fills.
- What no per-key version can say is which suites and keys a scope is made
  of. That is what the scope's number says, once.

### Files and records

A backup file, an iCloud value and a PIN record are JSON with a version,
each with a `JSONFormat` in BrowserCore (`BackupFile.format`,
`ICloudRecords.format`, `PINRecord.format`): the version this build writes,
and a `JSONStep` per change from N to N + 1. An older document runs every
step from its own version, in order, with the version written after each,
before it is decoded; a document at the current version is read as it is.
A newer one is refused, and one older than every step reads as damaged. A
JSON step only migrates: to drop a part, it removes that part, and the rest
is read.

- **Backup.** A newer file is refused before anything is read, as before;
  an older one is restored through the steps, then checked as any file is
  ([Backup](#backup)).
- **iCloud.** A value of an older build is read through the steps; a step
  keeps `t` and `d` as the other TV wrote them. The pass never writes over
  a value it cannot read, so a TV with an older build stops syncing that
  unit instead of overwriting a newer TV's, and Settings > iCloud lists it
  ([The format](#the-format)). Within one `v`, though, an older build drops
  the fields it does not know when it writes back its own change: a change
  that an older TV must not undo raises `v`.
- **PIN record.** A record without `v` is version 1. The pattern's `k` and
  `n` and the last unlock `u` (2026-11-15) are optional keys of version 1:
  without them a record is a PIN with no stamp, so they need no step. A
  build from before them that rewrites a pattern's count of wrong tries
  drops `k` and `n`, and the profile then stays locked. From version 2
  `PINRecord` writes `v`, which every build since 2026-11-15 reads as newer
  and leaves alone.

### Adding a change

1. Decide: migrate or drop, and write why in the step and the commit.
2. The suites: copy `StoreStepTemplate` (in `BrowserStoreTests`) into
   `StoreFormat.app`'s steps with `from` the old `current`, and raise
   `current`. A JSON document: add a `JSONStep` and raise
   `BackupFile.currentVersion`, `ICloudRecords.version` or
   `PINRecord.format`'s `current`.
3. Test it as the template's tests do: a fixture written by today's code in
   the test itself (no committed blob), migrated and compared with what the
   new code reads; run twice; run on a halfway state; and, for a drop, that
   what it does not name stays.
4. A suite a step makes under a new name is named in
   `ProfilePaths.isCurrentSuite`, or the layout sweep that runs after the
   steps deletes it ([Profiles](#profiles)).
5. Update the table above and [What lives where](#what-lives-where).

A new optional field, a new key, or a new enum value that reads as a
fallback ([Blobs](#blobs)) is not a change of format and needs no step.

**Pointer Mode (2026-11-16): step 2 to 3, migrated.** The profile's
Pointer Mode was stored as Touch Surface, `settings.touchSurface` with
`links`, `movePointer` and `clicksOnly`, and a site's Pointer as `"cursor"`
in `settings.sitePreferences`. They are `settings.pointerMode` with
`smartFocus`, `pointer` and `clicksOnly`, and `"pointer"`, the names of
`PointerMode`. `StoreStep.pointerModeRenamed` rewrites each profile's keep
suite: the old key goes and its value moves under the new one (a value
Touch Surface never had goes with it, as it read as the default), and the
site list is opened, its `"cursor"` values renamed and sealed again; a
list that does not open stays as it is. It is migrated because it is a
rename: dropping would put the owner's choices back to the defaults.
Backup files and iCloud values are not stepped, and `BackupFile` and
`ICloudRecords` stay at version 1: a JSON step would make every older
build refuse every newer backup and stop syncing with this TV, for one
setting. From an older backup or iCloud value, `settings.touchSurface` is
ignored as any key this build does not have, and a site's `"cursor"` reads
as Default (`ProfileBackupTests.touchSurfaceIsDropped`).

**The guard's stops (2026-11-21): step 3 to 4, migrated by removing
one key.** The rules the advanced-rule guard stopped on a site were a list
in each profile's keep suite, `blocking.disabledAdvancedRules`. A page can
arrange the guard's verdict
(docs/bugs/2026-11-16-rule-guard-steered-by-page.md), so the stops are
kept in memory only now, and `StoreStep.guardStopsDropped` removes the key
from each profile's keep suite, unread. It is a `.migrate` step because a
`.drop` would take the whole keep suite. Nothing the user chose is lost: a
rule the list held off applies again, and on a page it still breaks the
guard stops it again for the run. Backups and iCloud values never carried
the list, so no JSON step.

**The guard's question (2026-11-21): no step.** The same day the owner had
the TV ask instead (`blocking.advancedRulesOff`, a new key in the keep
suite, and the 2 KB share again, from the sites with ad blocking off). It
holds only the user's answers, so it is a new key, not the old one read
again: a build from before it never reads it, and step 3 to 4 cannot
remove an answer.

**Site CSS that loads an address (2026-12-04): no step.** Hand-written
site CSS may no longer load an address (`url(`, `image-set(`, `image(`,
`src(`, `@import`; docs/bugs/2026-12-03-site-css-loads-addresses.md). The
format of `addOns.siteRules` does not change, so no step runs: a stored
sheet with an address stays as it was typed, Settings and the phone still
show it, and `SiteStyleRules.styleSheets` leaves it out of every page. The
same check covers a backup and an iCloud value, which a store step would
not reach, so `BackupFile` and `ICloudRecords` stay at version 1. Dropping
the sheet would delete what the user typed although it no longer reaches
a page.

**Case in the page key (2026-12-08): no step, the old rows are left.**
`URL.normalizedForComparison` lowered the whole address, so pages whose
paths differ only in case counted as one
(docs/bugs/2026-12-07-address-case-merges-pages.md). It now lowers only the
scheme and the host. Bookmarks, History, Save for Later and the Top Shelf
store the address and make the key when they read it, so they follow at
once; a History row that had already merged two such pages stays one row,
under the address visited last. Video positions, subtitle delays and
subtitle files from the phone store `PlaybackResume.key`, whose first line
is that key. For a page with capitals after its host, the rows stored
before this build no longer match: its video starts from the beginning and
its delay is 0. Continue Watching still lists such a row (it reads the
page address `a`), and the rows go as the oldest of 500, with the History
limit, Clear History, Delete All from This Site or a time-range delete; a
delete of that one page from History misses them. A step could rebuild a
position's key from `a`, but delays and subtitle files keep no page
address, and the app is unreleased (owner, 2026-12-07: old test data may
go).

**Save for Later (2026-11-15): no step.** It is a new key in the keep
suite (`library.savedPages`), a new optional section field in a backup
(`savedPages`, read as absent from older files) and a new iCloud key, so
no stored format changed: `storage.format` stays 2, `BackupFile` stays
version 1 and `ICloudRecords` stays `v` 1. A build from before it reads
none of the three and writes none over them: a keep suite keeps a key no
code reads, an older restore ignores the unknown field, and an older
build skips the unknown iCloud key (`ICloudKeys.parse`). Its rows carry
their own version (`SavedPageRows.version`, 1), so a later change to
them is read as newer and kept, never written over
([Missing, damaged, newer](#missing-damaged-newer)). The bookmarks' share
gave Save for Later 24 KB of its bytes; no stored bookmark is touched by
that, and a list already past 304 KB keeps every bookmark and refuses
only a new one. The
two keys of [The old keys](#the-old-keys), which every launch deletes, came
before steps existed.

## Diagnostics log

`Diagnostics` (`Browser/Store/Diagnostics.swift`, rules in `DiagnosticsLog`
in BrowserCore) appends one line per event: a marker at every launch
(version, tvOS version, the WebKit path that loaded), a web view that could
not be made, a web content process that ended, a page load that failed, a
block list that did not compile, a native player or subtitle failure, a
video with no playable source, a memory warning and Keychain backup
problems, and what the store and the size warning report. A page is written as scheme, host and path only; a private tab's
page is written as "(private tab)". A line that names a site without an
address is left out or written without the name for a private tab: what
SponsorBlock skipped, an app a page opened, a script's name, a system error's
text, a PDF's length (`lint:private-log`;
[bug](bugs/2026-12-23-log-names-a-private-tabs-video.md)). Each time the native player is asked
for, a line gives the app's memory footprint in MB and the tab's newest
three captured streams (C48, `DiagnosticsLog.streams`): their kind and
scheme, host and path, with every path segment that could be a token
(a name over 16 characters, or `=`, `;`, `%` and the like in it) written
as "…" and its extension kept; a private tab's are "(private tab)". A
memory warning names the footprint too. Past 128 KB the file becomes `wb.1.log`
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
  --domain-type appDataContainer --domain-identifier "$(scripts/bundle-id.sh)" \
  --source Library/Caches/Diagnostics --destination ./wb-diagnostics
```

In the simulator the same folder is under
`$(xcrun simctl get_app_container <sim-udid> "$(scripts/bundle-id.sh)" data)`.

## Top Shelf

The Top Shelf's favourites, its Continue Watching, the layout chosen and
their pictures live in the App Group `group.<bundle id>` (`ShelfStore` in
BrowserCore): the keys `shelf.favorites`, `shelf.watching` and `shelf.layout`
in the group's suite and the pictures in its `Shelf` folder. Continue
Watching is the start page's row, at most 10 videos, newest first, each
with the page's title and address, its length and how much was watched, in
whole percent (`ShelfWatching`), so the player's 10 s saves rewrite it
about once per percent, not on every save.

Settings > Appearance > Top Shelf (owner, 2026-11-12) picks the layout; one function,
`ShelfContent.make`, decides what shows, and the app and the extension
both call it:

| Setting | Something to continue | Nothing to continue |
| --- | --- | --- |
| Automatic (default) | the carousel of the videos | the rows (favourites only) |
| Rows | Continue Watching in 16:9 tiles with a progress bar, then the favourites in square tiles | the favourites' row |
| Carousel | the carousel of the videos | the carousel of the favourites |

Guest and a profile with a PIN show tvOS's default picture in every layout.

The app draws only the pictures the layout shows and deletes the rest: a
16:9 tile per video and a 400 × 400 tile per favourite (the site's colour,
its icon small in the middle) for the rows; a 1920 × 1080 JPEG per item for
the carousel, with the title, the site and, for a video, a progress bar and
the minutes left drawn in, since the carousel's actions style draws only its
Play and More Info buttons. A video's picture is its page's snapshot when an
open normal tab has the page in its history (`ShelfSnapshot`, the visit seen
last; never a private tab's), else the site's tile. tvOS keeps a shelf
picture by its file name and did not read a file drawn again under the same
name, so the names carry what the picture shows and a drawing version
(`ShelfPictureName`). A site's tile is named with the icon it shows: the
large icon's file, the site icon's hash, or the monogram. Each publish
looks up the icon again, so a tile drawn before its icon arrived is drawn
again with it, and a large icon added to a favourite publishes the shelf.
Until 2026-12-08 the name held the host alone and such a tile kept its
monogram ([bug](bugs/2026-12-07-top-shelf-tile-keeps-monogram.md)). Seen
in the simulator: 11 pictures for 10 favourites and one video took 1.2 MB.

Only the active profile's are written, and only when it is not Guest and
has no PIN; switching to Guest or a PIN profile, or setting a PIN on the
open profile, clears all of it (`ShelfFavorites.mayShow`). The group needs
an explicit App ID, so on a device the Top Shelf works only with your own
`APP_BUNDLE_ID` ([README](../README.md#names)). A build for a free Apple
account (`WB_FREE_ACCOUNT = YES`) has no App Group: both Info.plists name
none, `ShelfStore.group` is nil, nothing is written, the extension shows
tvOS's default picture, and Settings > Appearance hides the Top Shelf row
and says why.

## iCloud

Since 2026-11-12 the app keeps a copy of each profile's keep data in the
TV user's iCloud key-value store (`NSUbiquitousKeyValueStore`), so a second
Apple TV, or this one after a reinstall, gets the profile back (owner,
2026-11-12). It is a copy for convenience, never the only copy: the keep
suite stays the one the app reads and writes, and the app works the same
with iCloud off, signed out or full. The key-value store, not CloudKit: it
needs no container and no schema, and a profile's keep data is small. The
rules are `ICloudSync` in BrowserCore; `ICloudService` in the app is the
store, the profiles and the timing. The bookmark sync of Webby's builds
never ran under the old wildcard profile and was removed (`960adbc`).

### What goes

Each profile has seven keys. Every key starts with `webbrowser.`, the app's
one top-level name, so another app given the same App ID later cannot
clash with it (ROADMAP); the app never reads or writes a key outside it.

| Unit | Key | Holds |
| --- | --- | --- |
| Profile | `webbrowser.p.<id>` | its name and picture |
| Settings | `webbrowser.p.<id>.settings` | the settings a backup carries (`BackupSettings.rules`) that differ from the defaults, the search engines among them |
| Block lists | `….blockLists` | which lists are on or off, My Filters, the lists added by address |
| Website settings | `….website` | per-site zoom, This Site's choices, the sites with ad blocking off, cookie banners off and tracking parameters kept |
| Add-ons | `….addOns` | the userscript and extension records (name, version, address or file name, SHA-256 digests, switches) and the per-site CSS and hidden elements |
| Bookmarks | `….bookmarks` | bookmarks and favourites as the keep suite's rows (`BookmarkRows`), icon records included; the icon images stay in Caches |
| Save for Later | `….savedPages` | the saved pages as the keep suite's rows (`SavedPageRows`), read marks included |

Never in iCloud: history, tabs (the fallback tabs too), video positions,
subtitle delays and files, add-on code, what add-ons store, cookies and
site data, PINs, paired phones and everything else of the device's suite
(the profiles' order, Ask at Launch, Lock After), Guest and private tabs.
Guest has no id the keys accept, and what a private tab chose lives in
`PrivateSession`, which has no encoded form. Each unit is read through the
backup's allowlist (`ProfileBackup.contents`), never a suite whole, and a
test plants other keys in a profile and finds none of them in iCloud. A
profile with a PIN sends nothing (see PINs below), and a deleted profile
leaves only its marker ([Profiles on another TV](#profiles-on-another-tv)).

### Limits and the budget

Apple's limits, from `NSUbiquitousKeyValueStore.h` in the tvOS 27.2 SDK:
1,024 keys, values 1 MB in all and 1 MB each, a key 128 UTF-16 characters
(the archived design guide's "64 bytes" is older), and keys do not count
toward the 1 MB. A write past the quota is not stored, and the store says
so later with `NSUbiquitousKeyValueStoreQuotaViolationChange`. The header
also says values are kept unencrypted on disk. Not verified: whether the
values count against the user's iCloud storage (the archived guide says
keys do) and what happens when that storage is full; Apple's documents say
nothing about either.

The app holds itself to 900 KB and 1,000 keys under its name
(`ICloudBudget`), counting every value there, other TVs' profiles
included, so a count on Apple's side a little different from ours never
reaches the quota. A profile's units are a few KB except the bookmarks:
1,500 real bookmarks take about 50 KB as stored, 10,000 up to the keep
share's 304 KB. Five profiles at the keep suite's 436 KB could not fit, so
units go in a fixed order: the default profile first, then the others in
the list's order; within a profile, the profile record, settings, block
lists, website settings, add-ons, bookmarks, then Save for Later. A unit that would pass
the budget is not written, and its copy in iCloud, if there is one, stays
as it was, out of date. Settings > iCloud names each unit left out ("No
room in iCloud for Bookmarks of profile 2"), and the log says it once per
change (`iCloud: no room for profile 2 bookmarks (230 KB, 880 of 900 KB
in use)`).

### The format

A value is a `CompactBlob` (LZMA), with its key in the CRC32 as every keep
blob has ([Blobs](#blobs)). Inside is JSON: `v` (1), `t` (when it was
written, seconds since 1970), `d` (the SHA-256 of `c`) and `c`, the unit in
the shapes the keep suite and a backup use. A value is checked as a keep
blob is ([Missing, damaged, newer](#missing-damaged-newer)): one whose
header, length, checksum or JSON does not read is damaged, and one with a
blob version, codec or `v` this build does not know is newer. Either is
left in iCloud as it is, never written over and never applied; the log
says it once and Settings > iCloud lists it. A value with an older `v` is
read through the steps of [Migrations](#files-and-records). Rows are read one by one, so
a row another build wrote differently is dropped and counted, not its
unit.

### Changes in both directions

For each key the app remembers, in the device's suite (`icloud.state`),
the digest of this TV's unit and of iCloud's when the two were last the
same, and when this TV's last changed. A pass compares the three:

- **Only this TV changed it:** it is written to iCloud. A pass runs 3
  seconds after the last keep write.
- **Only iCloud changed it:** it is applied as a restore's Replace of that
  section, with every check and budget of a restore
  ([Backup](#backup)).
- **Both changed:** the later change wins, by iCloud's `t` against when
  this TV changed it, and the other is lost. The store itself keeps the
  last value written to a key; this carries the same rule to a change that
  waits to be applied.
- **First contact** (nothing remembered: a new TV, a reinstall, a profile
  new here, sync turned on again, another iCloud account): a restore's
  Merge, then the merged unit is written back. Joining loses nothing on
  either side: bookmarks are kept by address, per-site entries by site,
  add-ons by id; for settings and the profile's name iCloud's value wins.

The unit is the last-writer-wins unit, so a change on two TVs to the same
unit at about the same time keeps only one TV's whole unit: two TVs that
each add a bookmark in the same minute keep one of the two. A per-site
zoom on one TV and a bookmark on the other are both kept.

**When an incoming change lands.** In a profile that is not open: at once,
written while it stays closed, as a copy into a closed profile is
([Copying a profile](#copying-a-profile)). In the open profile: at its next
opening (a launch, a switch, the app opened again after tvOS ended it),
before anything of it is read. Settings > iCloud says what is waiting and
has Apply Now, which leaves the profile and opens it again as a restore
does (tabs saved and back, private tabs closed). The open profile's first
contact does that at once, since nothing of it was synced yet: on a new
TV, the profile fills in when iCloud's first download arrives
(`NSUbiquitousKeyValueStoreInitialSyncChange`).

### Profiles on another TV

The default profile's id is `default` everywhere, so the default profiles
of two TVs are one profile. A profile record in iCloud whose id this TV
lacks becomes a profile here, with its id, name and picture, while the list
has room (four besides the default); without room it waits, and Settings
says how many wait. A name already used here gets " 2". Two TVs that each
made a "Kids" profile get both, since their ids differ. The profiles'
order, Ask at Launch and Lock After stay on each TV.

**Deleting a profile deletes it on every Apple TV that syncs** (owner,
2026-11-13), and the question on the TV says so: "This deletes the
profile on all your Apple TVs". The deleting TV removes the profile's
units from iCloud and writes a marker at its record's key
(`webbrowser.p.<id>` holding `{"deleted":true}`, without the name). A TV
that has the profile and finds the marker deletes it for good, keeping
nothing, and logs `profile N was deleted on another TV; it goes here
too`; the open profile is left for the default one first. A marker is
never made into a profile. A profile deleted while Sync with iCloud was
off goes from the others once sync is on again, unless iCloud's record
was written after the deletion (another TV changed it since); that TV
keeps it, and this TV does not make a second copy while it keeps its own
under Recently Deleted.

Restore takes the marker away (`ICloudSync.profileRestored`): the next
pass copies the profile again as a first contact, and the other TVs make
it again from iCloud. The restore is remembered (`icloud.state`'s
`restored`) through sync off and an account change, so the marker can
never delete a profile the person just brought back. The markers stay in
iCloud, about 100 bytes each, until Remove from iCloud.

Remove from iCloud and setting a PIN remove a profile's keys without a
marker. Another TV that has it then keeps it with its data, marks it Only
on This TV and stops copying it, so it does not come back to the first
TV; the log says so. Turning Sync with iCloud off and on copies it again.

**PINs.** A profile with a PIN sends and takes nothing, and setting a PIN
on a profile removes its keys from iCloud. Its verifier stays in this TV's
Keychain, this device only ([The PIN verifier](#the-pin-verifier)), so on
another TV the profile would arrive with no lock: anyone there could open
it, or set a PIN of their own and keep it. Arriving locked with no
verifier would leave it locked for good, since a profile marked locked
whose verifier does not read refuses every PIN. So the safer rule, and the
one `privacy.md` asks for (a PIN keeps one person's profile from another),
is that it never leaves the TV. A profile record that says it has a PIN is
never made into a profile. Removing the PIN starts the copy again, as a
first contact.

### Add-ons from iCloud

Only the records travel. An arriving record is a code install, so it is
held as a restored add-on is: switched off, with the other TV's switch
kept beside it, until the TV's Restored Add-ons question is answered
Install ([Backup](#backup), `RestoredAddOns`); nothing runs before. Its
code is not here, so Settings marks it Needs Reinstalling at first. When
the profile opens, an add-on with an install address is fetched again
(`AddOnRefetch`, as after a purge): the files go in only when every
SHA-256 matches the record, and an answer that differs shows the install
sheet. Once its code is in, the Restored Add-ons question lists it. An
add-on with no address (a file picked on the phone, or code written or
edited there) cannot be fetched: it stays held and Needs Reinstalling, and
the person sends the file from the phone again or deletes it.

- A record already here with the same digests keeps its code, its stored
  values and its state; only its switches follow iCloud (one held here
  stays held), except Run Among the Page's Scripts, which stays as this TV
  set it.
- An arriving record never brings Run Among the Page's Scripts: it lands
  off, whatever the other TV had (`RestoredAddOns.arriving`).
- A record whose digests changed (updated on the other TV) loses its old
  code here, is held, and is fetched and asked about as a new one. What it
  stored stays.
- A record gone from iCloud's list is removed here with its code and what
  it stored, as Delete does. At first contact nothing is removed.
- Built-in scripts take their switches, as a restore's Replace does.

### Each TV user, off, and unavailable

The store belongs to the iCloud account of the TV user the app runs as.
With `runs-as-current-user` each user gets "a separate set of data" for
iCloud (Apple's entitlement page); that page does not name the key-value
store, so this is an inference until two users are tried on the TV
(device checklist 64). An account change
(`NSUbiquitousKeyValueStoreAccountChange`) forgets what was remembered, so
the next pass is a first contact with the new account's values.

**Sync with iCloud** in Settings > iCloud is on by default and is the
device's (`icloud.sync` in the device's suite). The owner asked for sync,
and what goes is the user's own data into the user's own account. Off
reads and writes nothing, leaves the values in iCloud, and forgets what was
remembered, so turning it on again is a first contact. **Remove from
iCloud** (it asks first) deletes every key under `webbrowser.`, other TVs'
profiles included, and turns sync off here; other TVs mark their profiles
Only on This TV and keep their data. The app deletes a value in iCloud
only for that, a profile deleted (which leaves its marker), a profile
restored (which takes the marker away) and a PIN set.

No iCloud account for the TV user (`ubiquityIdentityToken` is nil), or a
build without the entitlement (`synchronize()` says false, or a free-account
build, `WB_FREE_ACCOUNT = YES`, where the app does not ask): nothing is read
or written, the log says it once per run, and Settings says iCloud is not
available: the iCloud row's value reads Not Signed In or Unavailable, not On
(`ICloudRowValue`; it read On until 2026-12-17). Nothing else changes. A free-account build also lacks
`runs-as-current-user`, so every tvOS user of that Apple TV shares one set
of data and one set of profiles.

**Signing.** The app's entitlements carry
`com.apple.developer.ubiquity-kvstore-identifier` =
`$(TeamIdentifierPrefix)$(APP_BUNDLE_ID)`, the form Xcode writes for
Key-value storage; the Top Shelf extension does not use iCloud and has
none. `mise run lint:bundle-id` fails when the app lacks it or names an id
other than the build setting. The App ID needs the iCloud capability,
which a Release device build with automatic signing and
`-allowProvisioningUpdates` adds ([README](../README.md#names)).

## What still needs the Apple TV

Items 6 to 10e of [`device-checklist.md`](device-checklist.md) cover these.

- Whether tvOS 27 ever deletes `Library/Cookies` under
  storage pressure, and whether the Keychain copy then signs the user back
  in. A probe: sign in to a test site, fill the disk until tvOS purges,
  relaunch, and check the cookie.
- Whether WebKit on the device uses the same paths as the simulator.
- Whether a cookie set seconds before the app is killed reaches the disk.
- Whether the TV counts the 1 MB kill per suite as the simulator does,
  which the suites' caps rely on, and what the store's load, encode and
  write take there (items 10b to 10e).
- Whether tvOS 27 empties `Library/Caches/Profiles/<id>/WebKit` the same way,
  taking sites' local storage and IndexedDB with it.
- Whether Keychain items outlive deleting the app on the Apple TV, as they
  did in the simulator.
