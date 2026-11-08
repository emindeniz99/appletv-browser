# Profiles: one website data store per person

Research, 2026-11-08, for ROADMAP Next item 10 (Profiles). The question:
can tvOS 27's WebKit, loaded through the app's runtime bridge, keep several
persistent website data stores apart, each with its own cookies, local
storage, IndexedDB and caches, across a kill and relaunch, and can one be
deleted? The design that builds on this is
[`design/profiles.md`](../design/profiles.md).

## Verdict

Feasible in the simulator, with one thing left for the Apple TV.

- One `_WKWebsiteDataStoreConfiguration` per profile, folders under
  `Caches/WebKit/Profiles/<id>` and its own cookie file
  (`_setCookieStorageFile:`), keeps cookies, localStorage and IndexedDB
  apart from every other store and brings them back after a kill and
  relaunch. Measured, simulator.
- **Without its own cookie file, a configured store shares cookies with
  the app's default store.** Measured: a profile store made like today's
  persistent store, minus the cookie file, put its cookies into the main
  store and `HTTPCookieStorage.shared`. The cookie file is what makes a
  profile a profile.
- Deleting a profile works: remove every data type through WebKit, drop
  the store, delete its folder; a store made again on the same folders
  reads nothing. Measured, simulator.
- Content rule lists attach per web view whatever its store. Measured.
- **Not yet known: whether WebKit on the Apple TV writes and keeps a cookie
  file the app names**, in `Caches` or in `Library/Cookies`. The simulator
  cannot answer it: there every location works, while on the TV WebKit
  could not write site storage under `Library` ([`storage.md`](../storage.md#site-storage-on-the-apple-tv)).
  The TV run was prepared but not done (see [The Apple TV](#the-apple-tv)).

## How it was checked

A throwaway probe, `Browser/Engine/ProfileProbe.swift`, on branch
`docs/profiles-design` and never committed: the app with a launch argument
`-WBProfileProbe <phase>` makes off-screen web views through the bridge
(`WebKitRuntime`, as `BrowserWebView` does), one per store, and writes each
result to the diagnostics log as a `storage` line starting `PROBE`. The
pages came from the test server (`scripts/test-server.py --port 8613`):
`/login?user=<store>` sets the persistent cookie `wbsession=<store>`, then
the probe sets `js_<store>=1` with `document.cookie`, `localStorage.who`
and an IndexedDB record, all with the store's name as the value, on the
same origin for every store.

Simulator `WebBrowser-Testbed-Profiles`, Apple TV 4K (2nd generation),
tvOS 27.2, Debug build of main at `c41b14d`. The stores:

| Store | How it was made | Cookie file |
| --- | --- | --- |
| cfgA, cfgB | `_WKWebsiteDataStoreConfiguration` `init`, the six folders under `Caches/WebKit/Profiles/<name>/`, then `-[WKWebsiteDataStore _initWithConfiguration:]` (as `WebsiteData.makePersistentStore` today) | `_setCookieStorageFile:` `Caches/WebKit/Profiles/<name>/Cookies/Cookies.binarycookies` |
| libC | the same | `Library/Cookies/probe-libC.binarycookies` |
| shared | the same | none set |
| idD | `+[WKWebsiteDataStore dataStoreForIdentifier:]` (public, iOS 17) | WebKit's choice |
| main | the app's own `WebsiteData.persistentStore`, read only | WebKit's default |

## What the runtime has

Listed with `class_copyMethodList` (the log cut the lines at about 400
characters, so the lists are partial):

- `_WKWebsiteDataStoreConfiguration`: `_setCookieStorageFile:` and
  `_cookieStorageFile`, the directory setters the app already uses,
  `_setResourceLoadStatisticsDirectory:`. Setting a cookie file read back
  the same path.
- `WKWebsiteDataStore`: `+dataStoreForIdentifier:`,
  `+fetchAllDataStoreIdentifiers:`,
  `+removeDataStoreForIdentifier:completionHandler:` (and private
  `_fetchAllIdentifiers:`, `_removeDataStoreWithIdentifier:…`), `-_identifier`,
  `-_closeDatabases:`, `-_networkProcessIdentifier`.
- `WKWebView`: `_webProcessIdentifier`, `_networkProcessIdentifier`.

## Results

### Write, then read in the same run

Every store read back its own values and none of another's:

| Store | `document.cookie` | localStorage | IndexedDB | the store's cookies (`getAllCookies:`) |
| --- | --- | --- | --- | --- |
| cfgA | `js_cfgA=1` | cfgA | written | `js_cfgA=1, wbsession=cfgA` |
| cfgB | `js_cfgB=1` | cfgB | written | `js_cfgB=1, wbsession=cfgB` |
| libC | `js_libC=1` | libC | written | `js_libC=1, wbsession=libC` |
| shared | `js_shared=1` | shared | written | `js_shared=1, wbsession=shared` |
| idD | `js_idD=1` | idD | written | `js_idD=1, wbsession=idD` |

`wbsession` is `HttpOnly`, so `document.cookie` does not show it; the
store's cookie list does.

The main store, which no probe page used, then held
`js_shared=1, wbsession=shared` for the test host, and so did
`HTTPCookieStorage.shared`: the store made without a cookie file writes to
the app's default cookie storage. The other four stores' cookies did not
reach it.

### After a kill and relaunch

`simctl terminate`, then a launch with `-WBProfileProbe read`, which made
the same stores again and loaded the origin's `/` without signing in:

| Store | `document.cookie` | localStorage | IndexedDB | the store's cookies |
| --- | --- | --- | --- | --- |
| cfgA | `js_cfgA=1` | cfgA | cfgA | `js_cfgA=1, wbsession=cfgA` |
| cfgB | `js_cfgB=1` | cfgB | cfgB | `js_cfgB=1, wbsession=cfgB` |
| libC | `js_libC=1` | libC | libC | `js_libC=1, wbsession=libC` |
| shared | `js_shared=1` | shared | shared | `js_shared=1, wbsession=shared` |
| idD | `js_idD=1` | idD | idD | `js_idD=1, wbsession=idD` |

### Where the files went

Paths relative to the app's data container, origin hashes shortened:

```text
Library/Caches/WebKit/Profiles/cfgA/Cookies/Cookies.binarycookies
Library/Caches/WebKit/Profiles/cfgA/WebsiteData/Default/salt
Library/Caches/WebKit/Profiles/cfgA/WebsiteData/Default/<h>/<h>/LocalStorage/localstorage.sqlite3
Library/Caches/WebKit/Profiles/cfgA/WebsiteData/Default/<h>/<h>/IndexedDB/<h>/IndexedDB.sqlite3
Library/Caches/WebKit/Profiles/cfgA/CacheStorage/salt
Library/Caches/WebKit/Profiles/cfgA/NetworkCache/Version 17/salt
Library/Cookies/probe-libC.binarycookies                  (libC's cookies; its storage under Profiles/libC)
Library/Cookies/local.appletvbrowser.binarycookies        (WebKit's default: the main store and "shared")
Library/WebKit/local.appletvbrowser/WebsiteDataStore/6f1d2c3b-…/…   (idD, everything)
```

Each profile folder was 236 to 240 KB after one origin. On this fresh
install WebKit's default cookie file was named
`local.appletvbrowser.binarycookies`; [`storage.md`](../storage.md)
records `Cookies.binarycookies` from an earlier install. Either way it is
the default storage every store without a cookie file shares.

### Deleting a store

A launch with `-WBProfileProbe delete`:

- cfgB: `removeDataOfTypes:` with every type and `distantPast`, the store
  dropped, `Caches/WebKit/Profiles/cfgB` deleted at once (no error), then
  a store made again on the same folders: `document.cookie` empty,
  localStorage `null`, IndexedDB empty, no cookies. WebKit made the empty
  folders again.
- idD: `fetchAllDataStoreIdentifiers:` listed its UUID,
  `removeDataStoreForIdentifier:` answered with no error, the list was
  then empty and `Library/WebKit` held no files.

### Content rule lists

A one-rule list (`"url-filter": "probe-blocked"`, block), compiled into its
own `WKContentRuleListStore` and added to each web view's user content
controller, blocked `fetch('/probe-blocked')` in all five stores. A rule
list belongs to the configuration's user content controller, not to the
data store, so the compiled block lists can stay shared by every profile.

### Memory

Each store's web view ran in a web content process of its own (five
different pids for five stores), 74 to 79 MB resident each in the
simulator with a near-empty page. WebKit does not put pages of two data
stores in one web content process (its process model; the five pids agree),
so tabs of two profiles open at once would
cost a process each; with only the active profile's tabs holding web views
(`LiveEngines` keeps four), profiles add nothing. Whether two web views of
one store share a process was not measured. The simulator's numbers are
larger than the TV's would be and say nothing about the TV's memory
limit.

### The UserDefaults limit: per suite or per app

tvOS warns at 512 KB of defaults and ends the app at 1 MB
(`NSUserDefaults.h`), without saying whether that is per suite. With
`-WBProfileProbe defaults`, watching `NSUserDefaultsSizeLimitExceededNotification`:

| What was written | Notifications |
| --- | --- |
| 300 KB in suite `probe.suite1` and 300 KB in `probe.suite2` (600 KB in all) | 0 |
| 600 KB in one suite | 1 |
| 600 KB in the standard suite | 2 (the app's `DefaultsSize` logged it too) |

In the simulator the limit counts each suite on its own. Whether the TV's
`cfprefsd` does the same is not known; the design assumes the worst until
it is measured. The 1 MB termination was not tried.

## The Apple TV

**Done on the TV, 2026-11-08 17:30 (owner's approval in chat; Apple TV 4K
2nd generation, tvOS 27.2, the probe build `dc98c0d`-dirty, test server on
the Mac at port 8613).** Write, then a kill and relaunch, then read:

| Store | After the relaunch |
| --- | --- |
| cfgA, cfgB (`Caches/WebKit/Profiles/<id>`, cookie file in its `Cookies/`) | cookies `wbsession=<id>` and `js_<id>=1`, `localStorage.who`, and the IndexedDB record all came back, each store only its own |
| libC (cookie file `Library/Cookies/probe-libC.binarycookies`) | all came back too |
| idD (`dataStoreForIdentifier:`) | nothing: no cookies, `localStorage` null, no IndexedDB (row 8 confirmed) |
| the app's own store, `HTTPCookieStorage.shared` | no cookies for the test server: nothing leaked |

Each store ran in its own web content process; the content rule list
blocked the probe's request in every store. So: **build as designed**,
one configured store per profile with its own cookie file. Both cookie
locations work on the TV; the design's choice between them stands.

**Deleting a live store crashes the app.** The probe's `cleanup` phase
deleted the profile folders with `FileManager` while the stores could still
be open: two runs ended in `EXC_BAD_ACCESS` on WebKit's
`com.apple.WebKit.WebsiteDataStoreIO` thread
(`Browser-2026-11-08-173206.ips`, `…173350.ips`). Deleting a profile must
close its web views, remove its data through WebKit
(`removeDataOfTypes:…`), release the store, and only then delete the
folders, in that order; a test should hold the build to it.

Left on the TV from the probe, since its cleanup did not finish: the test
server's cookies and storage under `Caches/WebKit/Profiles/` and
`Library/Cookies/probe-libC.binarycookies`, and the identifier store. Test
data only. The real profiles step removes them (names `cfgA`, `cfgB`,
`libC`, probe identifier). Main went back on afterwards (`493ccce`).

The first attempt, at 17:23, had installed nothing: the session's
permission check refused `scripts/device/install.sh` for the agent.

Both Release builds are ready on the external disk, so the run takes about
ten minutes once someone with permission starts it. From the worktree
`docs/profiles-design` (probe in the tree, uncommitted):

```bash
# 1. the lock (as testing.md says), then the probe build
DEVLOCK_TOKEN=<token> mise run owner-hold -- claim "profiles: data store probe" 1800
WB_ATV_UDID=<apple-tv-udid> WB_DERIVED_DATA=<probe DerivedData> scripts/device/install.sh --no-build
# 2. write: two Caches profiles, one Library/Cookies file, the public identifier store
xcrun devicectl device process launch --device <apple-tv-udid> --terminate-existing local.appletvbrowser -- \
  -WBProfileProbe write -WBProfileProbeBase http://<mac-lan-ip>:8613 -WBProfileProbeOnly cfgA,cfgB,libC,idD
WB_ATV_UDID=<apple-tv-udid> scripts/device/log.sh --wait 'phase write finished' | grep PROBE
# 3. kill and relaunch, read
xcrun devicectl device process launch --device <apple-tv-udid> --terminate-existing local.appletvbrowser -- \
  -WBProfileProbe read -WBProfileProbeBase http://<mac-lan-ip>:8613 -WBProfileProbeOnly cfgA,cfgB,libC,idD
WB_ATV_UDID=<apple-tv-udid> scripts/device/log.sh --wait 'phase read finished' | grep PROBE
# 4. remove what the probe made, then main back and the lock released
xcrun devicectl device process launch --device <apple-tv-udid> --terminate-existing local.appletvbrowser -- -WBProfileProbe cleanup
WB_ATV_UDID=<apple-tv-udid> WB_DERIVED_DATA=<main DerivedData> scripts/device/install.sh --no-build   # from a checkout of origin/main
devlock release appletv
```

The "shared" store is left out on the TV on purpose: it would put the test
server's cookies into the owner's own cookie file. What the run decides:

| Read after the relaunch | Then |
| --- | --- |
| cfgA and cfgB have their cookies, localStorage and IndexedDB | build as designed, cookie files in `Caches/WebKit/Profiles/<id>/Cookies`, with the per-profile Keychain copy for purges |
| libC has its cookies too | prefer `Library/Cookies/<id>.binarycookies` (outside what a purge takes, next to WebKit's own file); keep the Keychain copy anyway |
| cfgA and cfgB lose cookies but keep storage | WebKit cannot write a cookie file it did not choose: profiles would need the Keychain copy as the only cookie persistence, restored into the store at every switch (slower, and session cookies are lost) |
| idD keeps nothing | confirms row 8 of [webkit-capabilities](2026-11-07-webkit-capabilities.md) |

The per-suite defaults limit can be read on the TV the same way with
`-WBProfileProbe defaults`, but that phase makes the app's own
`DefaultsSize` cut the owner's fallback tabs to one for that run; it needs
the owner's say-so.

## Answers to the questions asked

- **Several persistent stores?** Yes, with the private configuration
  (simulator). The public `dataStoreForIdentifier:` works in the simulator
  but lives under `Library/WebKit` and refuses other folders, so it is no
  use on the TV.
- **Kept apart?** Yes, cookies included, if and only if each store gets its
  own cookie file.
- **Survive a kill and relaunch?** Yes in the simulator, for every kind of
  data probed. On the TV: open.
- **Paths?** Site storage and caches where the configuration says; cookies
  where `_setCookieStorageFile:` says; identifier stores under
  `Library/WebKit/<bundle>/WebsiteDataStore/<uuid>`.
- **Delete?** Configured stores: remove the data through WebKit, drop the
  store, delete the folder. Identifier stores:
  `removeDataStoreForIdentifier:` works.
- **The Keychain copy of the cookies?** It must be per profile: it copies
  one store's cookies, and a restore into the wrong store would sign one
  person in as another. One Keychain service per profile
  (`<bundle id>.cookie-backup.<id>`).
- **Content rule lists?** Shared; they attach per web view.
- **Memory?** Only the active profile's store is made; an idle store costs
  nothing but its files.

## Cleaned up

The simulator was shut down and deleted, the test server stopped, no
`xctest` ran. The probe's builds sit in DerivedData folders under
`WB_WORK_ROOT`, outside the repository.
