# Site icons outlived Clear History

Status: fixed (a363b80e)

Found by reading, in the tracked-sources check of 2026-12-17
([`research/2026-12-17-tracked-sources.md`](../research/2026-12-17-tracked-sources.md#2-site-icons-outlive-clear-history)),
after sofa-tv-browser stopped keeping the icons of sites visited when
history is off. Not reproduced on the TV.

Seen in the code: Clear History (`BrowserViewController.clearHistory`, also
from the History panel and the phone) and Clear History On Exit
(`clearHistoryIfLeaving`) left `Caches/Favicons` alone. Only Clear Cookies &
Website Data and Clear History & Website Data emptied it. The folder keeps up
to 200 icons, one per site, each named by the SHA-256 of the site's origin
(`FaviconDiskCache.fileURL`). A hash of an origin is no secret: hashing a
list of sites tells which ones were visited, after the history itself was
gone. The folder is shared by every profile
([`design/profiles.md`](../design/profiles.md)); private tabs and Guest
store no icons.

Fix: both now keep only the icons of sites that a favourite or bookmark
names, of every profile, since the folder is shared
(`FaviconStore.removeAll(keeping:)`, `FaviconDiskCache.removeAll(keeping:)`,
`LibraryStore.everyProfilesBookmarkedPages`). The active profile's
bookmarks come from memory, the others' from their keep suites, read
without opening them, as the block lists read other profiles' choices.
Icons in memory and fetches still running for other sites go too. An open
tab, a Save for Later page or a history row of another profile fetches its
site's icon again when it is next shown; that costs a request to a site
whose history row is gone anyway.

`FaviconDiskCacheTests` holds the rule: only the named sites' files stay,
and anything else in the folder goes.
