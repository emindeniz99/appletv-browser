# What we kept from Webby: UI, settings, data, search and Top Shelf

Date: 2026-12-07. An audit of the code and behaviour this app inherited
from Webby (its first 13 commits, `f63eac29` to `fcbffaa6`), limited to the
UI, settings, the library and history, search, URL handling, the Top Shelf
and the app's Info.plist. A second audit covers the browser core
(view controller, tabs, pointer, page scripts, blocking, private browsing).
Nothing in the app changed; the open findings have bug files.

Each finding says how it was checked:

- **read:** from the code, its callers and the docs.
- **test:** a Swift Testing probe in the BrowserCore package, run with
  `mise run test:only -- WebbyAuditProbe` and deleted afterwards. The probe
  is under [Probe test](#probe-test).
- **probe:** a small program in
  [`2026-12-07-webby-audit-ui/`](2026-12-07-webby-audit-ui/), run on the
  Mac (macOS 27.2) and, for ATS, in a tvOS 27.2 simulator from the pool.

Nothing ran on the Apple TV.

## Summary

- Webby's guide lists 10 problems in this audit's sections (the "(default)"
  label is fixed on its own branch and left out). 5 are fixed, 3 are still
  true, and 1 no longer applies as written. Webby's dead
  `LibraryStore.updateTitle` is fixed too.
- New findings: no high, 8 medium, 11 low.
- Two medium findings were proved by running something: the app's own
  requests to a named http host fail App Transport Security (M1, in the
  simulator), and Dark Pages takes light pages written with `oklch()`,
  `lab()` or `color()` for dark ones (M2, in the Mac's WebKit). Two more
  were proved with package tests (M3, M4).

## Webby's gotchas in these sections

| Webby's gotcha | Status | Evidence |
| --- | --- | --- |
| Switching back to the Apple TV agent registers a placeholder string ("CPU OS 18_0") until a relaunch | Fixed | `ff23977a` (pages in WKWebView) removed `systemUserAgentPlaceholder`. Apple TV now sends WebKit's own agent (`UserAgentMode.userAgent` returns nil), set per navigation. Read. |
| The menu's Desktop/Mobile button toggles Desktop and iPad, labelled "Mobile Site" | Fixed | `27e9d29c` removed the button; `678c299a` added Request Desktop Website (`SiteSwitches.toggled`). Its own problem is M8. Read. |
| Suggestions always come from Google, and private tabs fetch them too | Fixed | `95a1be2a` asks only the chosen engine (`SearchEngines.request`), and another engine's keyword asks nothing. Private tabs asking is the owner's choice of 2026-12-05 (`e33d3c5e`); the Settings footer says so. Read. |
| Reset Everything keeps bookmarks and every setting | Still true | The alert now says "Bookmarks are kept", but the button still says Everything and keeps much more (M7). Read. |
| iCloud sync is last-writer-wins for the whole bookmark list, by each TV's clock | No longer applies as written | `960adbc4` removed Webby's sync, which never ran (no entitlement). The new sync (`bbf4c666`) is per unit, and when both TVs changed a unit the later change wins, by `t` and each TV's clock. [`storage.md`](../storage.md) states this on purpose. Read. |
| Top Shelf tiles are cached forever; a failed favicon fetch keeps the monogram | Still true | Pictures are now named by `drawingVersion` and the host, and the same rule holds (M5). Read. |
| Top Shelf identifiers include the list index | Still true | `ShelfSection.sections` and `ShelfCarouselItem.items` build `"\(index)-\(url)"` (L9). Read. |
| `LibraryStore.updateTitle(_:for:)` is never called (from "Dead or unused code") | Fixed | `343056d2` calls it from `BrowserTab` for a title that arrives after the load. Read. |
| `project.yml` still holds the `DEVELOPMENT_TEAM` ID | Fixed | `887f1f07` moved the team out of the repository; `1df90f92` replaced `project.yml` with a committed Xcode project. `Config/Signing.xcconfig` leaves `DEVELOPMENT_TEAM` empty. Read. |
| No tests and no CI | Fixed | `6556081b` added the first BrowserCore tests (`1cf193c8` made the package), `142d1130` added CI. Read. |

## New findings

Severity: **high** is wrong behaviour you hit in normal use, **medium** is
wrong in an edge case or misleading text, **low** is dead code or a
cosmetic slip.

### M1. The app's own http requests fail App Transport Security

- **Where:** `Browser/Resources/Info.plist:47-50` (Webby's lines).
- **What is wrong:** Info.plist sets `NSAllowsArbitraryLoads` and
  `NSAllowsArbitraryLoadsInWebContent` together. Apple documents that the
  presence of `…InWebContent` makes the system ignore
  `NSAllowsArbitraryLoads`. Pages still load over http, through WebKit.
  Every request the app makes itself to a named http host fails with
  `NSURLErrorDomain` -1022: site icons of http sites (`FaviconStore`),
  block lists, userscripts and extensions served over http, and the native
  player's streams through `PlaybackLoader`. AVFoundation's own loads fall
  under ATS too, so turning Check Video Streams off should not help. IP
  addresses, `localhost` and `.local` names are exempt from ATS, which is
  why the test server never showed it. This answers the open question in
  [`2026-12-05-mixed-content-in-streams.md`](2026-12-05-mixed-content-in-streams.md).
- **How checked:** probe. [`ats-probe.sh`](2026-12-07-webby-audit-ui/ats-probe.sh)
  builds a small app three times with a different ATS dictionary and asks
  for `http://example.com/`:

  | ATS keys | macOS 27.2 | tvOS 27.2 simulator |
  | --- | --- | --- |
  | none | FAIL -1022 | FAIL -1022 |
  | `NSAllowsArbitraryLoads` | OK 200 | OK 200 |
  | both (the app's) | FAIL -1022 | FAIL -1022 |

  The native player failing on an http video is inferred from this, not
  played.
- **Severity:** medium. http-only sites are rare, and their videos, icons
  and downloads all fail.
- **Fix:** keep `NSAllowsArbitraryLoads` alone, which covers web content
  and media as well, and add a test that reads Info.plist and fails when a
  key that disables it is present.
- **Bug:** [`2026-12-07-ats-blocks-own-http-requests.md`](../bugs/2026-12-07-ats-blocks-own-http-requests.md)

### M2. Dark Pages reads modern colour functions as dark

- **Where:** `Packages/BrowserCore/Sources/BrowserCore/DarkPagesStyle.swift:79-88`,
  `lum()` and `ownDark()` (Webby's luminance test).
- **What is wrong:** `lum()` takes the first three numbers of the computed
  `background-color` as 0 to 255 sRGB channels. WebKit keeps
  `oklch()`, `lab()` and `color()` values in their own syntax, so a white
  or light grey body reads as dark, the page gets `own`, and Dark Pages
  leaves it white. Tailwind 4's default palette is `oklch()`. In the other
  direction, a dark site that paints its background on a wrapper element,
  with a transparent body and root, reads as light and gets inverted into
  a light page.
- **How checked:** probe.
  [`dark-pages-probe.swift`](2026-12-07-webby-audit-ui/dark-pages-probe.swift)
  runs the same `lum()` in a WKWebView on macOS 27.2, the WebKit release
  tvOS 27.2 runs:

  | Body background | Computed value | Decision |
  | --- | --- | --- |
  | `#fff` | `rgb(255, 255, 255)` | darkened (right) |
  | `oklch(98.5% 0.002 247.8)` | `oklch(0.985 0.002 247.800003)` | left light (wrong) |
  | `lab(98 0 0)` | `lab(98 0 0)` | left light (wrong) |
  | `color(display-p3 1 1 1)` | `color(display-p3 1 1 1)` | left light (wrong) |
  | `#111` | `rgb(17, 17, 17)` | left alone (right) |
  | transparent body, `#111` on a full-page `div` | `rgba(0, 0, 0, 0)` | darkened (wrong) |

  Not run in the tvOS simulator.
- **Severity:** medium.
- **Fix:** let WebKit convert the colour: fill a 1×1 canvas with the
  computed value and read the pixel back as sRGB. Also test the element at
  the screen's centre when `body` and the root are transparent.
- **Bug:** [`2026-12-07-dark-pages-misreads-modern-colours.md`](../bugs/2026-12-07-dark-pages-misreads-modern-colours.md)

### M3. Two pages whose addresses differ in case count as one

- **Where:** `Packages/BrowserCore/Sources/BrowserCore/URLResolver.swift:121-133`,
  `normalizedForComparison` (Webby's).
- **What is wrong:** the key lowercases the whole address, path and query
  included. Paths are case-sensitive, so Wikipedia's
  `/wiki/Red_Dwarf` (the TV series) and `/wiki/Red_dwarf` (the star) get
  the same key. Bookmarks (`isBookmarked`, `addFavorite`,
  `toggleBookmark`), history (`BrowserStore.recordVisit` merges them into
  one row and keeps the last address), Save for Later and video positions
  (`PlaybackResume`) all use the key, 58 call sites in all. Bookmark the
  star and the series page shows as bookmarked; visit both and History
  shows one row.
- **How checked:** test. Both Wikipedia pairs and
  `example.com/Docs/` and `/docs` printed `true`.
- **Severity:** medium.
- **Fix:** lowercase only the scheme and host; keep the path, query and
  fragment as they are. History rows and video positions keyed the old way
  need a migration step or a decision to keep them as they are
  (AGENTS.md, stored formats).
- **Bug:** [`2026-12-07-address-case-merges-pages.md`](../bugs/2026-12-07-address-case-merges-pages.md)

### M4. A LAN name with a port, or an IPv6 address, is searched

- **Where:** `Packages/BrowserCore/Sources/BrowserCore/URLResolver.swift:81-110`,
  `looksLikeHost` and `isIPAddress` (Webby's).
- **What is wrong:** a host must have a dot and a letter-only TLD, unless
  it is `localhost` or a dotted IPv4 address. A device name with a port,
  the usual way to reach a LAN service from a TV, goes to the search
  engine. So does any IPv6 literal.
- **How checked:** test:

  | Typed | Result |
  | --- | --- |
  | `nas:5000`, `raspberrypi:8080`, `homeassistant:8123/lovelace` | search |
  | `[::1]`, `[::1]:8080`, `::1`, `fe80::1`, `[2001:db8::1]:8080/x` | search |
  | `localhost:8080`, `192.168.1.1:8080/a`, `router.lan` | opened (right) |

- **Severity:** medium.
- **Fix:** treat a single label followed by `:<port>` as a host over http
  (the way `.local` is), and a bracketed IPv6 literal as an IP address.
  Leave a bare single word a search.
- **Bug:** [`2026-12-07-lan-name-with-port-searched.md`](../bugs/2026-12-07-lan-name-with-port-searched.md)

### M5. A Top Shelf tile drawn without its icon keeps the monogram

- **Where:** `Browser/Store/TopShelfPublisher.swift:42-66` and `:213-237`.
- **What is wrong:** a favourite's square tile is named from
  `drawingVersion` and the host alone, and a tile is drawn only when no
  file has that name. When the icon fetch fails, or the favourite's large
  icon (`FavoriteIcon`, from the site's manifest) arrives after the first
  draw, the tile keeps its monogram or small icon. The observed
  favourites carry only the title and address, so a new large icon does
  not even republish the shelf. The tile changes only when the host leaves
  the shelf, the profile changes, or someone raises `drawingVersion`.
  The start page shows the large icon meanwhile.
- **How checked:** read.
- **Severity:** medium.
- **Fix:** put what the tile shows into its name (`icon?.file`, or "none"
  when it fell back to the monogram), add the icon to `Observed`, and let
  a tile drawn without an icon try again on the next publish.
- **Bug:** [`2026-12-07-top-shelf-tile-keeps-monogram.md`](../bugs/2026-12-07-top-shelf-tile-keeps-monogram.md)

### M6. History's older entries show only a time of day

- **Where:** `Browser/UI/LibraryViews.swift:694` and `:703-728`.
- **What is wrong:** each row shows `Text(entry.lastVisited, style: .time)`,
  Webby's choice. Under This Week and Older you see "14:32" with no day,
  so a visit from March reads like one from this afternoon. This Week is
  also the last seven days rather than the calendar week.
- **How checked:** read, against Webby's `LibraryViews.swift` at
  `fcbffaa6` (line 181).
- **Severity:** medium.
- **Fix:** show the time under Today and Yesterday, the weekday under the
  last seven days, and the date under Older; name the group "Previous 7
  Days".
- **Bug:** [`2026-12-07-history-rows-show-only-time.md`](../bugs/2026-12-07-history-rows-show-only-time.md)

### M7. Reset Everything keeps most of the profile

- **Where:** `Browser/UI/SettingsView.swift:67-80` and `:861-868`.
- **What is wrong:** the button says Reset Everything and the alert asks
  "Reset Web Browser?". It clears website data, history, Continue
  Watching, per-site settings and Recently Closed. It keeps every setting,
  bookmarks and favourites, Save for Later, search engines, userscripts
  and extensions, block list choices, other profiles and paired phones.
  The alert names only the bookmarks. [`privacy.md`](../privacy.md) lists
  the kept items row by row, so the behaviour is deliberate; the label is
  what misleads.
- **How checked:** read (`DataCleaner.clearWebsiteData`,
  `BrowserViewController.clearHistory`, `BrowserStore.clearHistory`).
- **Severity:** medium.
- **Fix:** either rename the button (for example "Clear History and
  Website Data") and list what stays in the alert, or make it reset the
  profile's settings and lists as the name says. The owner chooses.
- **Bug:** [`2026-12-07-reset-everything-keeps-most.md`](../bugs/2026-12-07-reset-everything-keeps-most.md)

### M8. Turning off Request Desktop Website still sends a Mac agent

- **Where:** `Packages/BrowserCore/Sources/BrowserCore/SiteSwitches.swift:18-22`.
- **What is wrong:** with the default agent, Desktop, the switch is on for
  every site. Turning it off gives the site the Apple TV agent, which
  [`engine.md`](../engine.md#user-agent) measured as WebKit's own Mac
  string without `Version/` and `Safari/`. The site still gets a desktop
  page, or a browser warning, and you cannot reach a mobile page from the
  page menu. Webby's button had the opposite slip: it promised a mobile
  site and sent an iPad agent. This touches the same choice as the
  "(default)" label fix on `fix/agent-default-label`.
- **How checked:** read, with the agents measured in `engine.md`.
- **Severity:** medium.
- **Fix:** when Default is Desktop, let the switch turn off to the iPhone
  agent, so off means a mobile page; or name the Apple TV choice for what
  it sends. Decide it together with the label fix.
- **Bug:** [`2026-12-07-request-desktop-off-stays-desktop.md`](../bugs/2026-12-07-request-desktop-off-stays-desktop.md)

### Low

| # | Where | What | How checked | Fix |
| --- | --- | --- | --- | --- |
| L1 | `BrowserViewController.swift:4148-4161`, `MenuActions.swift:21` | `BrowserAction.toggleBookmark` has no sender (the sidebar and All Tabs call `library.toggleBookmark` only for pages not yet bookmarked). Its handler would delete a plain bookmark and say "Removed from Favorites". | read (no caller in `Browser` or `Packages`) | Remove the action and `toggleBookmark`'s remove branch, or make it `addFavorite`. |
| L2 | `URLResolver.swift:88` | `labels.allSatisfy { !$0.isEmpty }` can never fail: `split` drops empty pieces. `a..com` opens as an address. | test | Split with `omittingEmptySubsequences: false`. |
| L3 | `URLResolver.swift:81-89` | `user@example.com` opens `https://user@example.com` (example.com with a user name) where other browsers search for the address. | test | Treat input with `@` before the host and no scheme as a search. |
| L4 | `URLResolver.swift:113-116` | `displayHost` shows IDN hosts in punycode: `bücher.de` reads `xn--bcher-kva.de` on tiles, History and the Top Shelf. | test | Decode punycode for display, with the usual mixed-script checks; the punycode dependency work may cover it. |
| L5 | `URLResolver.swift:87-88` | A punycode TLD typed as such (`example.xn--p1ai`) is searched: the TLD test wants letters only. The Unicode form (`пример.рф`) opens. | test | Accept `xn--` TLDs. |
| L6 | `SettingsView.swift:481`, `BrowserSettings.swift:780-784` | Home Page accepts any text; a word such as `news` silently becomes a Google search address for the home page. | read | Say in the field's footer what the text resolves to, or refuse text that is not an address. |
| L7 | `LibraryViews.swift:600` | `onClear`'s comment says it clears history, zoom and Recently Closed; it also clears per-site settings, player choices, blocking exceptions and tab histories. | read | Point the comment at `clearHistory()`. |
| L8 | `LibraryStore.swift:221-233` | `addFavorite` says the favourite is "put first"; an existing bookmark made a favourite keeps its place among the favourites. | read | Move it to the front, or fix the comment. |
| L9 | `ShelfFavorites.swift:136,142`, `ShelfLayout.swift:83,90` | Webby's gotcha: Top Shelf identifiers include the index, so a reorder changes every identifier and tvOS treats the items as new. | read | Use the address alone, with a suffix only for a duplicate. |
| L10 | `FindBarView.swift:101-117` | Clearing the field and pressing Search leaves the old highlights on the page; two quick searches race, and the older answer can overwrite the newer status. | read | Call `onFind("")` for an empty field; keep one task and cancel it on a new search. |
| L11 | `SearchEngine.swift:45` | The fallback `URL(string: "https://duckduckgo.com")!` cannot run (the query is percent-encoded) and names an engine that is not the default. | read | Force-unwrap with a comment, or fall back to the engine's home page. |

Two smaller notes, not counted: the Top Shelf's carousel and VoiceOver
title use the bookmark's title while the start page shows the manifest's
short name (`tileTitle`); and `ITSAppUsesNonExemptEncryption` is `false`,
Webby's answer from before the phone remote ran its own TLS server and
pairing crypto. Check the export answer before any TestFlight or App Store
upload; this audit did not.

### Privacy

No leak found. Suggestions go only to the chosen engine, without cookies,
from private tabs by the owner's choice. Top Shelf pictures come from
normal tabs and never from Guest or a profile with a PIN.

## Probe test

The package test used for M3, M4 and L2 to L5, run once and deleted:

```swift
@Suite struct WebbyAuditProbe {
    @Test func resolverProbe() {
        for input in ["nas:5000", "homeassistant:8123/lovelace", "[::1]:8080", "fe80::1",
                      "a..com", "user@example.com", "example.xn--p1ai", "bücher.de"] {
            let r = URLResolver.resolve(input, engine: .google)
            print("PROBE \(input) -> \(r.url.absoluteString) fallback=\(r.httpFallback?.absoluteString ?? "nil")")
        }
    }

    @Test func normalizedProbe() throws {
        let a = try #require(URL(string: "https://en.wikipedia.org/wiki/Red_Dwarf"))
        let b = try #require(URL(string: "https://en.wikipedia.org/wiki/Red_dwarf"))
        print("PROBE same: \(a.normalizedForComparison == b.normalizedForComparison)")  // true
        print("PROBE display: \(URLResolver.displayHost(URL(string: "https://bücher.de/")))")  // xn--bcher-kva.de
    }
}
```

## Not verified

- M1 in the app itself: no http video was played and no http block list
  added. The probe shows the ATS rule the app's Info.plist triggers.
- M2 in the tvOS simulator or on the TV; the Mac's WebKit stood in.
- M5 to M8 by running the app; they rest on the code and the docs.
