# Nebula's settings against ours

Read on 2026-11-07. The question: what does Nebula let the user set, how
does it work, and what should we take.

## What was read

- **Nebula**, [alan-maldonado/appletv-nebula-browser](https://github.com/alan-maldonado/appletv-nebula-browser)
  at `0185dba` (2026-11-03). That is still the head of `main`, so nothing is
  newer than our last full review. Read from GitHub into a scratch folder;
  nothing was built or run. All `file:line` below are `_Project/Browser/` at
  that commit. "Sourced" means the line was read; "inferred" means worked
  out from the code, not run.
- **Our private downstream of jvanakker/tvOSBrowser** (kept outside this
  repository) is *not* Nebula. It is a
  subset of Nebula's ancestry with 8 settings keys and no themes, search
  engines or privacy options. Nebula's code lives only on GitHub.
- **Forks.** `johncapfull/tvbro` (`jay`) has exactly the same eight keys as
  tvOSBrowser (`BrowserPreferencesStore.m:3-10`), so it adds no setting.
  `jacknjill1689/appletv-nebula-browser` `main` differs from Nebula by a
  README only; its code is on `contrib/01..05` branches (video playback,
  native subtitles, a favourites landing page, native clicks, a play guard).
  Those branches share no ancestor with Nebula's history, so GitHub cannot
  diff them; I did not read them for settings. Their README lists none.
- **Ours**: `origin/main` (`b4f43a1`) plus the Reading section of
  `origin/feat/readability`'s `docs/engine.md`.

## How Nebula does text size (sourced)

`ViewController.m:663-704`, `updateTextFontSize`. Only a JavaScript loop; no
WebKit text-zoom API:

1. Sets `-webkit-text-size-adjust` and `text-size-adjust` to `N%` with
   `!important` on `<html>` and `<body>` (`:672-679`). We measured the same
   properties as doing nothing on tvOS 27.2 (engine.md, Reading), so this
   part is dead weight.
2. Walks `querySelectorAll('body, body *')` (`:681`), skipping `script`,
   `style`, `noscript`. For each element it reads the computed
   `font-size`; if it is in `px`, it stores the number once in the
   attribute `data-browser-original-font-size` (`:687-695`) and writes
   `font-size: original × N/100 px !important` inline (`:696-698`). The
   stored original is why repeated changes do not compound.
3. The percentage is `TextFontSize` in `NSUserDefaults`, 50 to 200, clamped
   in the store (`BrowserPreferencesStore.m:22-24, 131-144`) and stepped by
   5 with Left/Right in the menu (`BrowserMenuCoordinator.m:1425-1442`).
4. When it runs: after a page load, a tab switch and any
   `refreshActiveTabUI` (`BrowserTabCoordinator.m:219-235, 666-688`), and on
   each menu step.

What follows from that (inferred, not run):

- It runs at 100% too, so every element on every page gets an inline
  `!important` pixel size, which pins the page's responsive font sizes.
- No `MutationObserver`: text added after the load, and single-page-app
  route changes, stay at the old size.
- Line height is not scaled, `rem` and `em` children get an absolute size
  from their computed value, pseudo-elements and `::placeholder` are not
  touched, and frames are skipped.
- Global only: no per-site value, no minimum, no off switch except 100%.

Ours (feat/readability, `ReadingScript`) is the same idea done properly:
the same per-element pixel size, but read with the page's own sheet off,
scaled line height, a `MutationObserver`, a per-site value, a minimum font
size through WebKit's own preference, and a clean undo. Nebula's one
advantage: it can go below 100% (50 to 200); ours is 100 to 200.

## How Nebula scales a page (sourced, behaviour inferred)

"Scale Pages to Fit" (`BrowserMenuCoordinator.m:1318-1326, 895-902`):
`BrowserWebView.m:1323-1352` computes `bounds.width / scrollView.contentSize.width`,
clamps to 0.25 to 1.0, and calls `-[WKWebView setPageZoom:]` if the object
responds to it, else sets CSS `zoom` on `html` and `body`. It runs on every
`layoutSubviews` and after each load. It can only shrink. Once the zoom has
shrunk the content, `contentSize.width` is about the bounds width and the
ratio is 1, so the next call would put the zoom back to 1 (inferred; I did
not run it). Our Fit to Width measures the page's column at zoom 1 and also
grows narrow pages (engine.md, Fit to Width), so ours is the better design.
Whether `setPageZoom:` answers on tvOS is not established here.

## Every Nebula setting

Nebula has one menu, "Advanced Menu" (double Play/Pause), built in
`advancedMenuSections` (`BrowserMenuCoordinator.m:1496-1574`). Rows marked
"‹ ›" change in place with Left/Right (`:605-643`); a card on the left shows
an "ABOUT THIS SETTING" text for rows that have one (`:491-567`). All values
live in `NSUserDefaults` (`BrowserPreferencesStore.m`).

"Have" column: **have** = same thing here; **better** = ours does more;
**lack** = we do not have it; **n/a** = not applicable to our engine or
design.

### Navigation

| Setting | What it does and how | Have? |
| --- | --- | --- |
| Go To Home Page (`:1165`) | Loads `homepage` (default key `homepage`, `.m:17, 257-265`), or shows the Favorites grid | have: Home button; Settings > Search > Home Page |
| Set Current Page As Home Page (`:1192-1201`) | Stores the current URL as home. The phone panel does the same with `useCurrent` (`ViewController.m:1536-1546`) | **lack.** Ours is a text field; typing a URL with the TV keyboard is slow |
| Favorites as Home Page ‹ › (`:1173-1190`) | Home, new tabs and "On Launch: Home Page" show a favourites grid (`BrowserFavoritesHomeController.m`) instead of the URL | have: the Start Page shows favourites |
| Favorites / History / Show Tabs / Open New Tab (`:1273-1303`) | Menu entries for the lists (history capped at 100, `BrowserNavigationService.m:7`) | have (Menu, Library) |
| Arrow Double-Press Shortcuts ‹ › (`:1375-1392`) | Double press within 0.45 s: Up Tabs, Down Favorites, Left History, Right New Tab; single Up at the top focuses the bar (`BrowserRemoteInputController.m:422-459`) | lack. Our arrows step the pointer, and the two clash. Different design; see below |
| Nebula Remote ‹ › (`:1394-1423`) | Starts an HTTP and WebSocket server on port 8080 for a browser on the LAN (type, trackpad, tabs, favourites, now playing, home settings). Default on; stopped in the background (`ViewController.m:498-517`) | have, and better: Phone Remote, paired and encrypted, off by default (docs/remote.md) |

### Appearance

| Setting | What it does and how | Have? |
| --- | --- | --- |
| Theme ‹ › (`:1116-1137`) | 10 accent colours (`BrowserPreferencesStore.m:36-61`), live re-tint of the open menu (`:647-655`), a preview image, and the app icon changes with it through `setAlternateIconName:` (`:1139-1163`), hiding the system alert by swizzling `presentViewController` (`:17-28`) | have 6 of 10 (no Classic white, Crimson, Sky, Gold). No icon switch, no preview image |
| Top Navigation Bar ‹ › (`:1096-1114`) | Shows or hides its toolbar; a tip appears three times in the Quick Menu while it is hidden (`ViewController.m:795-808`) | n/a: we have no toolbar, the pointer owns the screen |
| Scale Pages to Fit (above) | Shrinks to content width | better: Fit to Width, Fit Narrow Pages, Page Zoom 50-300% per site |
| Font Size ‹ › 50-200% (above) | JS per-element px | better: Reading > Text Size (branch), but 100-200 only |

### Video playback

| Setting | What it does and how | Have? |
| --- | --- | --- |
| Full Screen Player ‹ › (`:1338-1354`) | On: a tap opens the page's video in Nebula's own `AVPlayer` UI; off: inline, double-tap for full screen | better: video opens in the system player by default, with resume positions, speeds and captions in the system style (engine.md, Video) |
| Player Time ‹ › (`:1356-1373`) | Right label of its own HUD shows time remaining or total (`BrowserNativeVideoPlayerViewController.m:934`) | n/a: we use AVKit's player, whose labels are the system's (inferred) |
| Fast-forward 2x to 32x, scrub, resume | Behaviour of its own player, not a setting | n/a (AVKit) |

### Search

| Setting | What it does and how | Have? |
| --- | --- | --- |
| Search Engine ‹ › (`:1203-1219`) | Google, Bing, DuckDuckGo, Yahoo, Ecosia, Brave, Startpage as `%@` URL formats (`.m:68-78`, used at `BrowserNavigationService.m:112`) | have: same seven (we took them from Nebula), plus Search Suggestions |

### Privacy

| Setting | What it does and how | Have? |
| --- | --- | --- |
| On Launch ‹ › (`:1446-1460`) | Last Session or Home Page (`ViewController.m:435`) | have |
| Clear History On Exit ‹ › (`:1462-1477`) | Removes the `HISTORY` default on resign, background and terminate (`ViewController.m:520-526`) | have; ours also clears Continue Watching and Recently Closed |
| Privacy Mode ‹ › (`:1479-1494`) | A black cover with the logo goes over the page on resign and background, so the app switcher shows no page (`ViewController.m:492-554`) | lack for normal tabs. We cover only a private page (`SceneDelegate.sceneWillResignActive`, `coverIfPrivate`) |
| Sign-ins kept | Not a switch. A custom `WKWebsiteDataStore` built from private `_WKWebsiteDataStoreConfiguration` with web storage, IndexedDB, service workers under `Library/Caches/NebulaWebsiteData` (`BrowserWebView.m:1623-1660`); the finding that tvOS's default store keeps local storage in memory only | have: the same finding and fix, plus a Keychain copy of cookies (docs/storage.md) |

### Compatibility

| Setting | What it does and how | Have? |
| --- | --- | --- |
| Switch To Mobile/Desktop User Agent (`:1305-1316, 879-893`) | Two fixed strings (Safari 17 on macOS, iPhone iOS 17; `.m:28-34`). Changing it wipes all website data, then recreates the web view | better: Apple TV, iPhone, iPad, Desktop, global and per site, no data wipe |

### Maintenance and diagnostics

| Setting | What it does and how | Have? |
| --- | --- | --- |
| Clear Cache (`:904-910`, `BrowserWebView.m:1780-1791`) | Removes every WebKit data type except cookies, so also local storage, IndexedDB, service workers; reloads | lack as a separate action. Ours has one "Clear Cookies & Website Data"; and per-site Clear Site Data |
| Clear Cookies (`:912-918`, `BrowserWebView.m:1793-1830`) | Deletes each cookie through the cookie store; reloads | have, and also removes the Keychain copy |
| Media Diagnostics, Inspect WebKit Media Prefs (`:1497-1502`, `:1008-1095`) | Alerts listing `canPlayType` and WebKit media flags | have, as the diagnostics log; no media-capability alert |

### Help

| Setting | What it does and how | Have? |
| --- | --- | --- |
| Usage Guide (`:1231`), Show Guide On Launch (`:1239-1252`) | Text alert of controls, shown on launch unless turned off (`ViewController.m:447-454`) | have: Remote Controls Guide, Show Hints |
| Support Nebula (`:1221-1229`) | QR code for donations; shown every 10th launch outside Debug (`ViewController.m:466-480`) | n/a |

### Quick Menu (single Play/Pause, `ViewController.m:743-808`)

URL or search, reload, forward, "Go to <host>" (jump to the site root,
`:770-786`) and Settings. Ours: Go to is in This Site; the menu is richer.

### Not set by the user

Cursor and scroll speed are fixed in Nebula (no keys for them); ours has
Cursor Speed, Scroll Speed, Edge Scrolling, Snap to Links, Touch Surface,
Switch Modes With. Tab limit comes from `BrowserViewModel
maximumTabCount`. No per-site settings of any kind exist in Nebula.

## What to take, ranked

Each source is Nebula at `0185dba` unless noted.

1. **Set Current Page as Home Page** (XS). A Settings button that writes the
   active tab's URL (not a private tab's, not the start page) into
   `settings.homePage`; the phone remote's Page tab gets the same. Source:
   `BrowserMenuCoordinator.m:1192-1201`, `ViewController.m:1536-1546`. Why
   first: the TV keyboard is the slowest input we have.
2. **Privacy Mode for every tab** (XS). A Settings toggle ("Hide Pages in
   the App Switcher", off) that makes `coverIfPrivate` cover normal tabs
   too. The cover already exists. Source: `ViewController.m:492-554`.
3. **Clear Cache that keeps sign-ins** (S). Add a Privacy button that
   removes only caches (WebKit's disk, memory, offline-application and
   fetch caches) and `URLCache`, and leaves cookies, local storage and
   IndexedDB. Do not copy Nebula's version as is: it clears everything
   except cookies, which logs out sites that keep their session in local
   storage (`BrowserWebView.m:1783-1790`; inferred consequence). Our
   `WebsiteData.clearAll` is the place to add it.
4. **An explanation line for the focused row** (S to M). Nebula shows an
   "ABOUT THIS SETTING" card beside the menu for rows with a longer
   explanation (`:491-567`). On tvOS SwiftUI the same is a footer that
   follows focus. Worth it for Reading, Page Margins, Switch Modes With,
   Touch Surface, where the name does not say enough. Nebula does this
   better than we do.
5. **Text Size below 100%** (XS, optional). Nebula allows 50 to 200 in
   steps of 5. TV-first sites with huge type exist, but This Site's Page
   Zoom already covers it. Only worth it if it costs nothing in
   `ReadingOptions`. Source: `BrowserPreferencesStore.m:22-24`.
6. **Four more accent colours** (XS): Classic (white), Crimson `#FF453A`,
   Sky `#64D2FF`, Gold `#FFD60A`. Source: `BrowserPreferencesStore.m:36-61`.
   Needs names in the string catalog (English, Turkish).
7. **Arrow double-press shortcuts** (M, probably not). They fit a design
   where arrows scroll. Ours step the pointer in Move Pointer mode, and a
   0.45 s wait on every arrow press (Nebula defers a single Up for that
   long, `BrowserRemoteInputController.m:470-476`) would make the pointer
   feel slow. At most: only when Arrow Buttons is Scroll Page. Source:
   `:422-459`.
8. **App icon follows the accent** (M, low). Uses
   `UIApplication.setAlternateIconName`, which pops a system alert that
   Nebula hides with a `presentViewController` swizzle
   (`BrowserMenuCoordinator.m:17-28, 1139-1163`). Needs 6 more icon sets and
   a swizzle. I did not check that tvOS 27 still accepts it. Skip unless
   wanted.

Not worth taking: top bar toggle, donation screen, Player Time (AVKit),
the 100% rewrite of every element's font size, Nebula's user-agent wipe,
its always-on LAN server.

## Where Nebula is better than we are

- The per-row explanation card (take 4).
- Set Current Page as Home (take 1).
- Privacy Mode covers everything on request (take 2).
- A cache clear that is separate from cookies in concept (take 3 fixes its
  flaw).
- Four more colours, and the icon following the theme.

Everywhere else, ours does more: per-site settings, four user agents
without a data wipe, Fit to Width, Reading, content blocking, cookie
banners, userscripts and extensions, private tabs, a paired and encrypted
phone remote, Safe Area margins, and tuned pointer input.

## Licence note

Nebula has no licence. Code from a repository without a licence is never
copied or adapted; such repositories are sources of ideas and behaviour
only, re-implemented from our own understanding (`docs/SOURCES.md`).
Items 1 to 6 would be written in Swift against our own types; only the
ideas come across, and plain values such as the colours, which describe the
behaviour rather than being code. The source lines cited above say where the behaviour
was observed, not code to take.
