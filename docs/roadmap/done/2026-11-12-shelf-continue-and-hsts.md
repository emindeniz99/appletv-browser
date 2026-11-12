# Clearing HSTS hosts and HTTP/3 hints; Continue Watching on the Top Shelf

Decided by the owner on 2026-11-12; branch `feat/shelf-continue-and-hsts`.

## HSTS hosts and HTTP/3 hints

Clear Cookies & Website Data now removes the hosts that sent HSTS and the
HTTP/3 hints (`Alt-Svc`), which WebKit's public `allWebsiteDataTypes` leaves
out ([`privacy.md`](../../privacy.md#what-stays-on-the-tv)). It adds WebKit's
private `_WKWebsiteDataTypeHSTSCache` and
`_WKWebsiteDataTypeAlternativeServices`, each only when WebKit exports the
constant (`dlsym`, nothing read through it) and, if WebKit answers
`_allWebsiteDataTypesIncludingPrivate` (asked through `respondsToSelector:`),
lists it (`PrivateWebsiteDataTypes` in BrowserCore). A missing one is left
out and the first clear of the run logs one `storage` line naming it and the
tvOS version. Clear Site Data passes them too. Clear Cache does not. Deleting
a profile already removed them with its folder.

Checked in the tvOS 27.2 simulator: YouTube left `www.youtube.com` and
`m.youtube.com` in the profile's `WebKit/HSTS/HSTS.plist` and 6 to 9 rows in
`WebKit/AlternativeServices/AlternativeService.sqlite`. After Clear, with the
YouTube tab in the background and a local page on screen, the plist's
session held no host and the table no row 20 s later, and the log read
`Cleared HSTS hosts and HTTP/3 hints: 4 sites before, 0 after` (sites listed
by `fetchDataRecordsOfTypes:` with the two private types). With YouTube on
screen, the page learnt both again within a second of the clear. No line
said a type was missing, so tvOS 27.2 has both. The fallback (neither
exported, or exported but not listed) is tested with an injected lookup.

Clear Site Data, on a site whose HSTS host is not on the preload list (a
streaming site that sends `includeSubDomains` without `preload`): its record
listed `HSTS Cache`, and the host was gone from the plist at once. On
YouTube the record listed `Alternative Services` and no `HSTS Cache`, and
`www.youtube.com` stayed: WebKit's records leave out hosts that are on the
HSTS preload list (its `filterPreloadHosts`), so a one-site clear cannot
reach their entries. Clear Cookies & Website Data removes them, since it
asks WebKit to forget every host, not those of a record. Such a host keeps
HSTS from the preload list anyway; what stays is the time it was seen.

## Continue Watching on the Top Shelf

A Continue Watching section above the favourites shows the start page's row:
at most 10 videos of normal tabs, newest first, each with the page's title
(or its site), a progress bar (`playbackProgress`, only when the length is
known, in whole percent) and its site's tile in the favourites' style.
Selecting one opens its page in the app through the shelf's existing link.
The store tells the publisher of every change to the positions
(`BrowserStore.onPositionsChange`): a save, Remove from Continue Watching,
watching to the end, Clear History. The data sits in the App Group under
`shelf.watching`; the same rule as the favourites (`ShelfFavorites.mayShow`)
clears it for Guest and PIN profiles. The extension builds both sections
from `ShelfSection` in BrowserCore, which the tests check.

No page picture: `PageSnapshots` are kept per tab and node at 320 × 180, so
none can be found by a page's address, and one would be too small for a
shelf tile.

Checked in the tvOS 27.2 simulator, the app in the top row: after 15 s of
the 30 s test video in the native player, the group held
`{"title":"Video with subtitles",…,"progress":0.51}` and the Home Screen
showed Continue Watching above Favorites with a half-full bar; selecting it
opened the page in the app. After Clear History the group held no item and
the shelf showed Favorites only. Device check: item 63 of
[`device-checklist.md`](../../device-checklist.md).

Commits: `3233f38` (the docs), `38ebdd7` (HSTS hosts and HTTP/3 hints),
`28d096b` (Continue Watching), and the docs commit that adds this file.
