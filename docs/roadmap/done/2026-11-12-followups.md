# Follow-ups of 2026-11-12: Turkish strings, tracking prevention, Picture in Picture

Three small follow-ups the owner approved, on branch `fix/followups-1112`.

- **Turkish for every string.** Before: `bash scripts/strings-sync.sh`
  pulled five strings into the catalog with English only (the two save-error
  toasts for bookmarks and a setting, the two add-on messages for a TV with
  no room for a safe copy, and an extension's rule count), and nothing
  failed, so a Turkish TV showed them in English. Now each has Turkish in
  the catalog's existing terms, and `mise run lint` runs `lint:strings`
  (`scripts/lint/strings-turkish.py`), which fails on any string of a
  committed catalog, every plural case included, without a translated
  Turkish value. Stale strings and "Don't translate" ones are skipped. On
  main's catalog it named the one string already missing there.
- **Tracking prevention's records go with website data.** Before: Clear
  Cookies & Website Data and Reset Everything left WebKit's tracking
  prevention database (`ResourceLoadStatistics/observations.db` in the
  profile's WebKit folder), which lists each visited site with the third
  parties it loaded. Now they add the private
  `_WKWebsiteDataTypeResourceLoadStatistics`, guarded like the HSTS and
  HTTP/3 types (`PrivateWebsiteDataTypes`: `dlsym`, then WebKit's private
  list when it answers, else skipped with one `storage` line). Clear Site
  Data takes it for the one site, since WebKit keeps the records by site
  and they name the site as visited. Clear Cache leaves it. Described in
  [`privacy.md`](../../privacy.md#what-stays-on-the-tv).
- **Picture in Picture.** The owner confirmed the four choices the section
  already described: a private owning tab's close ends it and a normal
  one's does not, a new video replaces it, a menu closes on swapping back,
  and a PIN lock is checked when the app comes back.
  [`engine.md`](../../engine.md#picture-in-picture) marks them as the
  owner's decisions. No code changed.

Checked in the tvOS 27.2 simulator (pool simulator, Debug build): BBC's
home page left 5 sites in `ObservedDomains` (BBC's three domains and two
third parties) and rows in the third-party tables. Clear Site Data on
bbc.com removed bbc.com's row and its relations within a second and left
the other four. Clear Cookies & Website Data, with a local page on
screen, emptied every table; the file stays, as WebKit keeps it open. The
log read `Cleared HSTS hosts, HTTP/3 hints and tracking prevention
records: 5 sites before, 0 after`, and no line said a type was missing.
The fallback is tested with an injected lookup (`PrivateWebsiteDataTypesTests`,
7 tests, two of them new), and `scripts/lint/test_strings_turkish.py`
holds the lint to a new string, a plural case and the committed catalogs.
`mise run lint`, then every package test (1,201 and 33, none skipped) and a
Debug build for the simulator passed.

Not covered: `ResourceLoadStatistics/pcm.db` (Private Click Measurement,
`_WKWebsiteDataTypePrivateClickMeasurements`), the ad-click attributions
WebKit keeps next to it, was not part of this change.

Commits: `b37f5bb` (Turkish strings and the lint), `ae778da` (tracking
prevention), `fd2cefb` (Picture in Picture decisions), and the docs commit
that adds this file.
