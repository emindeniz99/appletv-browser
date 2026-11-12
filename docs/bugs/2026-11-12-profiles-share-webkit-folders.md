# Every profile's store shared WebKit's default folders, and each launch removed two of them

Status: fixed (8d41729)

On the Apple TV (main d205538) every launch logged `storage Removed 2
places of earlier layouts`, and right after a launch the container held
`Library/Caches/WebKit/NetworkCache` and `CacheStorage`, with
`AlternativeServices`, `HSTS` and `ServiceWorkers` beside them: the folders
of WebKit's default data store.

## What made them

Not the default store. In the tvOS 27.2 simulator, with breakpoints on
`+[WKWebsiteDataStore defaultDataStore]` and `nonPersistentDataStore`, a
launch made only the profile's store; `defaultDataStore` was never called.
The folders came from `-[_WKWebsiteDataStoreConfiguration init]`, which
`WebsiteData.makePersistentStore` called for every profile store: run on
its own in the app (from lldb), with the folders deleted first, it made
WebKit's default caches folders (`Library/Caches/<bundle id>/WebKit/` in
the simulator, `Library/Caches/WebKit/` on the TV) and its data folders
(`Library/WebKit/<bundle id>/WebsiteData/`), empty. `init` fills every
directory with WebKit's default and creates it. The app then set seven of
them to the profile's folder (site storage, service workers, the HTTP
cache, the Cache API, the cookie file), so the default `NetworkCache` and
`CacheStorage` stayed empty, and the launch sweep removed those two again
at the next launch (`ProfilePaths.oldCachesFolders` still named them from
the layout before profiles).

## The privacy part

The directories the app did not set stayed WebKit's defaults, the same for
every profile's store. Read back from the default profile's configuration
in the simulator (`hstsStorageDirectory` and the other getters):

| What | Folder of every profile's store |
| --- | --- |
| HSTS host list | `Caches/<bundle id>/WebKit/HSTS` (TV: `Caches/WebKit/HSTS`) |
| HTTP/3 (Alt-Svc) hints | `Caches/<bundle id>/WebKit/AlternativeServices` |
| Intelligent Tracking Prevention's database | `Library/WebKit/<bundle id>/WebsiteData/ResourceLoadStatistics` (428 KB after one launch in the simulator) |
| Media keys, the media device id salts | `Library/WebKit/<bundle id>/WebsiteData/MediaKeys`, `DeviceIdHashSalts` |

So one profile's HSTS hosts and HTTP/3 hints, which name sites it visited
over HTTPS, were read by every other profile's store, and survived
deleting the profile (they were not under `Caches/Profiles/<id>`). The
tracking database and the device id salt were shared the same way where
WebKit could write them (the simulator; on the TV WebKit's processes cannot
write under `Library`). From WebKit's data types (not measured): Clear
Cookies & Website Data in one profile would also have cleared the others'
media keys and salts, which are among `allWebsiteDataTypes`, and never the
HSTS hosts or hints, which are not. Cookies, site storage, the HTTP cache and the Cache API were each
profile's own all along.

Private tabs and Guest were not affected: their store is
`nonPersistentDataStore`, which keeps all of this in memory. No page loaded
through WebKit's default store: every web view the app makes sets its
store first (normal tabs the profile's, private tabs and extension pages a
non-persistent one).

Two paths could have fallen back to the default store, though nothing hit
them on tvOS 27.2: a normal tab whose profile had no store (the comment
said "fail closed"; the code left the configuration's default store in
place), and an extension page or background page without a non-persistent
store.

## The fix

- Each profile's store is made with `-[_WKWebsiteDataStoreConfiguration
  initWithDirectory:]` on `Library/Caches/Profiles/<id>/WebKit`, so every
  directory WebKit keeps, HSTS and the tracking database included, is the
  profile's own, and nothing of WebKit's default folders is made. The
  folders the app already set stay where they were.
- Before the store is made, the app reads each directory back and refuses
  a store with one outside the profile's folder (`StoreFolders.strays`):
  its normal tabs stay closed and a `storage` line names the directories.
- A normal tab without its profile's store, and an extension page without
  a non-persistent store, get no web view.
- The sweep of earlier layouts runs once per layout version
  (`storage.layout` in the standard suite), not at every launch, removes
  WebKit's default folders that earlier builds left (on the TV the shared
  HSTS hosts and hints among them), and names what it removed. A later
  launch that finds one back logs `storage Back after the clean-up: …`
  instead of deleting it again.

Checked in the tvOS 27.2 simulator over a container main had used: the
first launch of the fix logged `Removed what earlier layouts left:
Caches/<bundle id>/WebKit, Library/WebKit/<bundle id>`, and only
`initWithDirectory:` was called (no `init`, no `defaultDataStore`). Four
more launches, with pages loaded in a normal tab of the default profile,
in a second profile and in a private tab, logged no removal and nothing
back, and WebKit's default folders did not appear again. Each profile's
`Caches/Profiles/<id>/WebKit` now holds `HSTS`, `AlternativeServices`,
`ResourceLoadStatistics`, `MediaKeys`, `DeviceIdHashSalts` and the rest; the
second profile read none of the default profile's site storage, the
private tab none of either. Not yet checked on the Apple TV.
