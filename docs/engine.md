# Engine

WB shows pages in the system `WKWebView`. The tvOS SDK has no WebKit headers,
so the app loads WebKit at run time and calls it through Swift protocols. This
page explains that bridge, what each part does, and what the simulator has and
has not proven.

## Loading WebKit

`WebKitRuntime` (`Browser/Engine/WebKitBridge.swift`) checks for `WKWebView` by
name. On tvOS 27.2 the class is missing at launch, so it calls `dlopen` on the
first path that works:

1. `/System/Library/Frameworks/WebKit.framework/WebKit` (the one that loads in
   the tvOS 27.2 simulator; the binary lives in the dyld shared cache)
2. `/System/Library/PrivateFrameworks/WebKit.framework/WebKit`

Nebula and jvanakker also try `/System/Library/StagedFrameworks/Safari/...`;
we dropped it because nothing on 27.2 uses it.

For each class it needs, `WebKitRuntime` adds our protocol to the class with
`class_addProtocol` and casts the class to the protocol's metatype with `as?`.
A missing class gives `nil`, never a crash. Calls then go through the protocol,
so the compiler emits each message send from the declared signature. The app
has no hand-written `objc_msgSend`.

### Checking the bridge

Nothing checks the protocols' selectors at build time, so a tvOS update that
renamed or dropped one would crash at its first call. At engine load,
`WebKitRuntime.requirements` pairs every WebKit class the app calls (or gets
handed, like `WKNavigationAction`) with its protocol, and `BridgeCheck` in
BrowserCore reads each protocol's required selectors from the Objective-C
runtime (`protocol_copyMethodDescriptionList`: methods, property getters and
setters, initializers and class methods) and asks the class for each one
(`class_respondsToSelector`, on the metaclass for class methods). The
protocols are the list, so a selector added to one is checked from then on.
Only a class that passes adopts its protocol.

- A required part (`WKWebView`, its configuration, the user content
  controller, user scripts, and the navigation action, frame, security
  origin and script message WebKit hands to delegates) that fails makes
  the engine unavailable: no web view is made and the app shows "Web
  Engine Unavailable".
- An optional part turns off its feature: `WKWebsiteDataStore` (private
  tabs fail closed, clearing website data and the cookie backup do
  nothing), `WKHTTPCookieStore` (no cookie backup, no cookies for the
  native player), the controller's rule list methods, `WKContentRuleListStore`
  and `WKContentRuleList` (no ad blocking; the setting says it is not
  supported), the store's lookup, list and remove methods (every launch
  compiles the block lists), `_WKWebsiteDataStoreConfiguration` and
  `-[WKWebsiteDataStore _initWithConfiguration:]` (normal tabs use the
  default store, whose site storage does not survive a relaunch on the TV),
  `_WKContentRuleListAction` (no blocked counter),
  `WKContentWorld` (click and fill scripts run in the page world, no
  scripts in frames), `WKSnapshotConfiguration` (no tab thumbnails).
- Optional protocol members (`pauseAllMediaPlaybackWithCompletionHandler:`,
  per-frame `evaluateJavaScript`, `setWebsiteDataStore:`,
  `nonPersistentDataStore`, `defaultClientWorld`) are not part of the
  check; each call site asks for them and does without.

Each failure writes one `engine` line to the diagnostics log naming the
class, the protocol, the missing selectors and what was turned off.

## The protocols

Each one restates the members we call, copied from the iOS 27.2 SDK headers,
with the selector spelled out:

| Protocol | WebKit type | Used for |
| --- | --- | --- |
| `WebKitWebView` | `WKWebView` | create, load, history, KVO state, `customUserAgent`, `evaluateJavaScript` (also in one frame), `takeSnapshot`, `scrollView` |
| `WebKitWebViewConfiguration` | `WKWebViewConfiguration` | content controller, data store, inline media, autoplay |
| `WebKitUserContentController` | `WKUserContentController` | user scripts, script message handler, content rule lists |
| `WebKitUserScript` | `WKUserScript` | scripts at document start |
| `WebKitWebsiteDataStore` | `WKWebsiteDataStore` | default and non-persistent stores, clearing data |
| `WebKitHTTPCookieStore` | `WKHTTPCookieStore` | the tab's cookies for the native video player |
| `WebKitContentWorld` | `WKContentWorld` | the page world, for scripts run in one frame |
| `WebKitContentRuleListStore`, `WebKitContentRuleList` | `WKContentRuleListStore`, `WKContentRuleList` | compiling the block lists |
| `WebKitContentRuleListCache` | `WKContentRuleListStore` | looking up, listing and removing compiled lists |
| `WebKitWebsiteDataStoreConfiguration`, `WebKitWebsiteDataStoreWithConfiguration` | `_WKWebsiteDataStoreConfiguration`, `-[WKWebsiteDataStore _initWithConfiguration:]` (private) | the persistent store with site storage in Caches |
| `WebKitSnapshotConfiguration` | `WKSnapshotConfiguration` | thumbnail width |
| `WebKitNavigationAction`, `WebKitFrameInfo`, `WebKitSecurityOrigin`, `WebKitScriptMessage` | `WKNavigationAction`, `WKFrameInfo`, `WKSecurityOrigin`, `WKScriptMessage` | objects WebKit hands to delegates |
| `WebKitContentRuleListAction` | `_WKContentRuleListAction` (private) | the blocked-load counter |
| `WebKitNavigationDelegate`, `WebKitUIDelegate`, `WebKitScriptMessageHandler` | `WKNavigationDelegate`, `WKUIDelegate`, `WKScriptMessageHandler` | delegates we implement |

WebKit calls delegates through `respondsToSelector:`, so our delegate objects
only need the right selectors; they never claim Apple's protocols.

## BrowserWebView

`BrowserWebView` (`Browser/Engine/BrowserWebView.swift`) is the view a tab
shows. It wraps one `WKWebView` and gives `BrowserTab` a small Swift API:

- Loading, history, `stopLoading`, `reload`. Title, URL, loading state,
  `estimatedProgress` and back/forward come from key-value observation.
- Navigation policy: every navigation reaches `BrowserTab` as a
  `NavigationKind` plus a `NavigationTarget`: the main frame, a subframe, or
  a new window (WebKit gave no target frame). Schemes the TV cannot open
  (tel:, mailto:, app links) are cancelled. A new-window navigation leaves
  the tab's address and user agent alone; WebKit then asks for a web view,
  and that request opens a new tab.
- A web content process that ends (often memory on Apple TV) is logged to
  Diagnostics. The tab on screen reloads its page once; a second crash
  within 30 s leaves it stopped, with "This page stopped working. Click to
  reload it." over it, until the user clicks. A background tab drops its
  web view and loads the page again when it is next shown
  (`CrashRecovery` in BrowserCore). Before this, every crash reloaded, so a
  page that crashed while loading reloaded forever.
- `alert`, `confirm` and `prompt` arrive through the three `WKUIDelegate`
  panel methods and show as native alerts titled with the host of the
  frame that called them, so an ad in a frame cannot pass for the page.
  A tab in the background, or a page while a menu, prompt or the player
  is on screen, gets none: the call returns at once (`confirm` false,
  `prompt` null). Each completion handler sits in a `OnceReply`
  (BrowserCore), which answers exactly once, and answers "dismissed" by
  itself if the alert goes away unanswered.
- `customUserAgent` per view, chosen per page (see YouTube under Video).
  Switching the user agent reloads the page.
- `evaluate(_:) async -> String?` wraps `evaluateJavaScript`. Strings come back
  as they are, numbers and booleans as text, anything else as `nil`.
- `snapshot(maxWidth:) async` wraps `takeSnapshot` for tab thumbnails.

Only the four most recently used tabs keep a web view (`LiveEngines` in
BrowserCore). A tab past the limit that is still loading keeps its web
view for now but stays in the order, and is suspended on the next tab
switch or when its page finishes loading.

The engine view has `isUserInteractionEnabled = false`. The browser moves its
own pointer and sends clicks into the page with JavaScript, as Webby did.

### Page scripts

Two `WKUserScript`s run at document start:

- `PageScripts.bootstrap`, main frame only: routes `window.open` and
  `target=_blank` links to new tabs and adds the focus style. It posts
  `{cmd, value}` to the `__wbBridge` script message handler. The app ignores
  messages from subframes and opens only http(s) URLs.
- A page gets a window only within 2 s of a click the browser itself sent
  into it, and one window per click (`PopupPolicy` in BrowserCore). The
  check is native, so it covers the bootstrap's messages and WebKit's own
  new-window requests (forms, frames that reach the original `window.open`)
  alike. Other requests are dropped with a "Blocked a pop-up" toast; the
  rest of a burst after an honoured window is dropped quietly.
- Tabs have no limit, and none closes by itself. New Tab and an honoured
  window open a new tab; an `appletvbrowser://open` link does too, unless
  the current normal tab shows the start page, which then loads it. Close
  All in the Tabs screen clears them. At most four tabs keep a live engine
  (`LiveEngines`); a memory warning suspends the others and drops their
  thumbnails.
- `PageScripts.videoBridge`, every frame (see Video). It posts to its own
  `__wbVideo` handler, which takes messages from subframes too.

### Async JavaScript and the pointer

Every script call is async. Nothing waits for the page on the main thread or
runs the run loop, which tvOS 26 and 27 punish with re-entrant event delivery.

The click script and the scripts that act on what it found (filling a
field or sign-in form, choosing a `<select>` option, Send Enter) run in
WebKit's default client world through
`evaluateJavaScript:inFrame:inContentWorld:completionHandler:`. They share
the page's DOM but not its JavaScript, so a page cannot replace
`JSON.stringify` to forge the click's answer or plant the field the fill
writes into. A WebKit without content worlds runs them in the page world.
The hover test, Find, zoom, Dark Pages and the video scripts stay in the
page world.

The display link asks the page what is under the pointer at most about 8 times
a second, and only after the previous answer came back. An answer for a tab
that is no longer shown is dropped. Click, hover and form filling each take one
round trip.

The pointer position becomes page coordinates in Swift: convert the screen
point into the scroll view, then divide by `scrollView.zoomScale`
(`PageGeometry` in BrowserCore). The page script subtracts `scrollX/scrollY`
before it looks for the element under the point.

## Remote input

`BrowserViewController` turns the Siri Remote (and a keyboard) into a mouse.
The rules are pure functions in BrowserCore, each with tests; the numbers here
are their constants.

### Moving the pointer

- **Touch surface** (`TouchPointer`). The gain depends on the swipe's speed,
  smoothed over a few events: 0.35 below 200 touch points per second (a
  precision zone, after Eugene's `BrowserCursorSpeedScale`), rising to 1 at
  900 and to 1.7 at 3,900 and above. Cursor Speed multiplies it (Normal is
  1.6). The first 8 touch points after the thumb lands move nothing, so
  pressing the clickpad does not nudge the pointer. The old curve was 1 to 2.6
  with no dead zone. On the Apple TV, a pyatv swipe of 100 units in 1 s moved
  the pointer 118 points (the old curve gives about 360), and 250 units in
  0.3 s moved it about 1,000 points.
- **Arrow buttons** (`PointerKeys`, after TV Bro). The clickpad's edges and a
  keyboard's arrows move the pointer while Settings > Arrow Buttons is Move
  Pointer (the default): 18 points at once, and held past 0.25 s a glide from
  320 points per second, gaining 1,500 per second, up to 1,500. A held arrow
  crosses a 1920-point screen in about 1.9 s; Cursor Speed scales it. Every
  new press starts over from a step. A keyboard's two arrows together glide
  diagonally at the same speed. Touch moves are ignored while an arrow is
  down. In Scroll mode, and with a keyboard's Page Up and Page Down, the
  arrows jump the page as before; Scroll Page in the setting keeps the old
  jumps in Cursor mode too.
- **Screen edges.** A pointer pushed to an edge, by touch or a held arrow,
  scrolls the page (Scroll at Screen Edges).
- **Snap to Links** (`PointerMagnet`, on by default). 0.18 s after the
  pointer stops, the page reports the boxes of clickable elements (the hover
  test's selector) at 17 points within 28 points of it
  (`PageFunctions.clickableBoxes`), and the pointer eases onto the nearest:
  a small element's middle, or the nearest point 10 points inside a long
  one. It stays put when it is already on one, never pulls toward an element
  behind its last move (a row of arrow taps was pulled back after every tap
  on the TV), and drops an answer that comes back after the pointer moved.
- **Hover refresh.** Besides after each move, the hover state is checked
  again after a navigation, a tab switch, the end of an animated scroll, and
  when the page reports a change: the bootstrap watches DOM mutations and
  scrolls anywhere in the page and sends one `changed` message per burst,
  300 ms after it ends, or 1 s after it began for a page that never goes
  quiet (`PageFunctions.changeNotifier`). No timer runs while nothing
  changes.

### What the pointer reaches

`PageFunctions.deepElement` finds the element under a point for hover, click,
Snap to Links and drag. It looks into open shadow roots (a shadow root's
`elementFromPoint` takes the same viewport coordinates as its document, so
nothing is subtracted) and into same-origin frames: there it subtracts the
frame's box, border and padding and divides by the frame's scale. With the
browser's page zoom (CSS `zoom` on the root) the parent's boxes are zoomed
while the frame's document keeps its own pixels; on the TV at 200% a frame's
box was 1864 wide for an `innerWidth` of 900 plus 32 of border and padding.
A frame from another origin, and a closed shadow root, stop the walk at the
frame or host. After Nebula's `resolvedElementScriptForPoint`.

### Clicks

- The click script sends what a mouse sends, at the pointer
  (`PageFunctions.mouseClick`, after Eugene's AppleTVBrowser): pointerover,
  mouseover, pointermove, mousemove, pointerdown, mousedown, focus,
  pointerup, mouseup, then a `click` MouseEvent with `clientX` and `clientY`.
  `buttons` is 1 on the down events, pointer events are mouse-type and
  primary, events compose out of shadow roots and come from the frame's own
  constructors. Before, `element.click()` gave a click without a position.
  The mousemove before the press matters: some sites set a link's address in
  a mousemove handler.
- A second click within 300 ms and 10 points of the first is a double click
  (`ClickCounter`): its mousedown, mouseup and click carry `detail` 2, and a
  `dblclick` follows. The first click is never delayed.
- From Select's press until the click script has run, touch moves are
  ignored and Snap to Links waits (`PointerFreeze`, after Nebula's
  `BrowserRemoteInputController`), so a thumb that slides while pressing
  cannot move the click off its target. A hold releases it, a press without
  a click 0.35 s after it ends, and anything else after 1.2 s.
- Text fields, sign-in forms, `<select>`, Send Enter, the client world and
  the pop-up rule work as before; a field in a same-origin frame now opens
  the prompt and is filled.

### Drag mode

Click & hold on something that is dragged grabs it: a range input,
`[role=slider]`, `[draggable=true]`, a canvas, a Leaflet, Google Maps,
Mapbox or OpenLayers map, an SVG, or an element whose cursor is `grab`,
`grabbing` or `move` (`PageFunctions.grabKind`; a page's listeners cannot be
read). The grab sends pointerdown and mousedown at the pointer and enters
Drag mode: the pointer shows four arrows and a toast says "Dragging — click
to drop". Moves, by touch, arrows or edge scrolling, send pointermove and
mousemove with `buttons` 1, one at a time with the newest position next, to
the element under the pointer when it is in the grabbed element's document.
A click or Menu drops it with pointerup and mouseup. A range input also gets
its value from the pointer, with `input` and, on the drop, `change`: untrusted
mouse events do not move a native slider. A navigation, a tab switch, the
menu, Play Video and the app leaving the screen drop the grab; so does a page
that no longer holds it. Holding anywhere else switches to Scroll mode, as
before.

Settings > Switch Modes With > Double Click makes a double click cycle Cursor,
Scroll and Drag (which grabs whatever is under the pointer), and holding
Select does nothing. Each single click then waits until a second one is
ruled out, and the page gets no `dblclick`.

Every event the browser sends is untrusted (`isTrusted` false). A site that
checks this ignores the clicks and drags, and HTML drag and drop
(`dragstart`, `drop`) never starts from synthetic mouse events.

### Focus

While a page shows, focus sits on `RemoteSurfaceView`, a clear full-screen
view over the web view that takes the touches and presses. The start page,
the menu and the panels are SwiftUI in hosting controllers on top.

After Home in the menu, the start page once showed with nothing highlighted
and no press moved. In the simulator (UIFocusDebugger from lldb,
2026-11-07) focus had not gone: it stayed on the surface, now under the
start page. The start page fades in from alpha 0, the focus engine skips a
transparent view, so the update when it appeared found nothing better, and
the surface kept focus. Closing a screen presented over a start page that
appeared meanwhile (the search screen of a new tab) did the same: UIKit
hands focus back to the item focused before the presentation. Every press
then went to a view nobody could see. The first guard looked for "nothing
focused", so it never fired on these paths.

Three things now hold focus where it can be seen:

- The surface refuses focus while the start page covers it
  (`RemoteSurfaceView.isCovered`).
- The start page asks for focus again when its fade-in ends.
- Twice a second a guard checks where focus is (`FocusGuard`). It belongs
  inside the screen on top: the newest presented screen, else the start
  page, else the surface. Focus on nothing, or outside that screen, for
  0.4 s (longer than the fade) is handed back with a focus request to that
  screen, and logged once ("Focus was on a covered view; handed back to
  …"). Nothing is checked while the app is inactive or a screen is being
  presented or dismissed. With the first two removed, the guard alone
  recovered every transition in the focus UI tests
  ([`testing.md`](testing.md#focus-tests-in-the-simulator)).

### The menu

Play/Pause opens the menu over the page, on the system's glass tinted dark,
so the page stays visible. Layout (owner, 2026-11-07): no row scrolls
sideways, no row has more than eight stops, every button has a text label,
switches are drawn in the accent colour while on, and buttons keep their
places: a button that does not apply is dimmed, never removed.

- Header: the page's title, its site, a lock for https, the blocked count
  (the switch for blocking on this site, where that applies) and the
  context slot at the right. The slot shows Send Enter when a text field is
  active in the page (the field Send Enter would use), else Play Video when
  the page has a video or a captured stream, else nothing; it keeps its size
  when empty and fills in when the page answers (`MenuContext`).
- The address bar, where focus starts.
- TABS: the four most recent tabs as thumbnails, current first, then by
  last use, then the newest of the rest (`RecentTabs`); New Tab, All Tabs,
  Close Tab. Reopen Closed Tab is in All Tabs.
- GO: Back, Forward, Reload (Stop while loading), Home, Top, Bottom.
- PAGE: Find, Reader, Dark, Mobile (iPad or iPhone agent on, Desktop off),
  Zoom Out, the zoom level (resets to 100%), Zoom In, Scroll Mode.
- LIBRARY: Favorite, Bookmarks, History, Private Tab, QR Code, Phone Remote,
  Settings, Help (the remote's controls). Phone Remote says it is coming
  until roadmap step 8 wires `BrowserAction.phoneRemote`.

Every row and the header are focus sections, so Up and Down move between
them from any button.

## Website data

Normal tabs share one persistent store, `WebsiteData.persistentStore`. On
the Apple TV (tvOS 27.2) WebKit's default store kept localStorage and
IndexedDB in memory only: no `Library/WebKit` folder appeared, and test page
`/storage` found both empty after a kill and relaunch, even a minute after
writing them. Cookies survived. So the app makes the store with the private
`_WKWebsiteDataStoreConfiguration` and `-[WKWebsiteDataStore
_initWithConfiguration:]`, its site storage in `Caches/WebKit/WebsiteData`
(general storage in `Default`, the old LocalStorage, IndexedDB and service
worker folders beside it) and its HTTP and Cache API caches in
`Caches/WebKit`. With those folders under `Library/WebKit/WebsiteData`
WebKit wrote nothing and the data was gone after a relaunch; in Caches the
probe read both values back after a kill 2 s after writing them. Cookies
stay in `Library/Cookies`, where WebKit keeps them for the app: a signed-in
test site stayed signed in across a relaunch with the new store. Without the
private API, normal tabs use the default store and a `storage` line says so.
The cookie backup and Clear Cookies & Website Data use the same store.

Private tabs use one shared `nonPersistentDataStore`
(`Browser/Engine/WebsiteData.swift`, after nebula-browser `3d45067`):

- The store goes on the configuration before the web view exists, and every
  private web view shares it, so a sign-in carries from one private tab to the
  next.
- When the last private tab closes, the app drops the store. The next
  private tab starts empty. A suspended private tab loses only its web view;
  the store stays for it.
- It fails closed. If WebKit has no non-persistent store, the configuration
  cannot take one, or the new web view reports a persistent store, the tab gets
  no web view and shows a message.
- A tab is private from the moment it opens and stays so; links it opens in
  a new tab are private too.

Clear Cookies & Website Data removes every data type from the persistent store
through `WKWebsiteDataStore`, empties the site icon cache and resets the app's
own sessions. It leaves the private store alone. The app keeps no copy of
cookies in `UserDefaults`. [`privacy.md`](privacy.md) lists every request the
app makes outside WebKit and what a private tab changes.

## Content blocking

### The lists

The app bundles three compiled-list inputs, built by
`scripts/blocklists/build.sh` (see [`testing.md`](testing.md#block-lists))
from the default lists the owner chose:

| Group | Lists | WebKit rules | JSON |
| --- | --- | --- | --- |
| `ads` | uBlock filters (with its 10 `!#include` files), uBlock quick fixes, EasyList, AdGuard Turkish, uBlock Unbreak | 75,897 | 9.6 MB |
| `privacy` | EasyPrivacy, uBlock privacy, Peter Lowe's list, uBlock Unbreak | 62,291 | 6.6 MB |
| `badware` | uBlock badware risks, uBlock Unbreak | 6,164 | 0.8 MB |

Measured 2026-11-07 with SafariConverterLib v4.3.1 and
`--safari-version 26`. The converter drops what WebKit cannot express
(scriptlets, extended CSS, HTML filtering), about 3,600 source rules across
the three groups.

Three WebKit rules decide the grouping (`BlocklistGrouping` in
BrowserCore):

- A compiled list holds at most 150,000 rules.
- An `ignore-previous-rules` exception applies only to the rules before it
  in the same list, and the converter also drops a rule that an exception
  in the same input overrides. So uBlock's own fixes must sit next to the
  EasyList rules they fix: lists of a kind share one group, and the
  exception-only Unbreak list joins every group.
- A trigger takes one of `if-domain`, `unless-domain`, `if-top-url` or
  `if-frame-url`. The converter handles that.

A group past 150,000 rules continues in `ads-2` and so on, with Unbreak
again; a single list larger than that gets a group of its own, and
Settings warns that rules past the limit are left out. Kinds map to groups
as ads, regional and other to `ads`; privacy to `privacy`; malware to
`badware`; annoyances and social widgets to `annoyances`.

uBlock's lists use its preprocessor. The builder and the app read it the
same way (`FilterListText`): `!#include` pulls in a file from the same
folder on the same server, at most two levels deep, and a list whose
include fails is not used at all; `!#if` keeps the branches that are on
when only `env_safari` is true (WebKit, desktop pages, no scriptlets).
Without the includes, uBlock filters had 6,072 rules instead of 23,539.

### Compiling once

Each group compiles under `wb-blocklist-<group>-<first 8 bytes of the
SHA-256 of its JSON>` (`RuleListIdentifier`), after Eugene Zimin's
AppleTVBrowser fork. For a bundled group the digest comes from
`blocklist-manifest.json`, so a warm launch never reads the JSON. At launch
`ContentBlocker`:

1. deletes what a compile cut short left behind: in the store's folder every
   file not named `ContentRuleList-<identifier>`, and in `tmp` every file
   starting with `ContentRuleList`;
2. for each group, looks the name up (`lookUpContentRuleListForIdentifier:`)
   and compiles only on a miss, one group at a time, with the JSON read off
   the main thread and checked against its digest;
3. hands each list to live web views as it arrives
   (`contentBlockerDidChange`); a web view adds new lists before it removes
   old ones, so a swapped list leaves no gap;
4. removes our other names from the store (`getAvailableContentRuleListIdentifiers:`
   and `removeContentRuleListForIdentifier:`), the old single list
   `wb-block-list` included, and never touches a name that is not ours.

The three cache selectors form their own protocol,
`WebKitContentRuleListCache`, checked by `BridgeCheck` as an optional part:
without them every launch compiles, as before.

On the Apple TV (tvOS 27.2) the first launch compiled ads in 7.1 s, privacy
in 3.7 s and badware in 0.8 s, and the store then held 48.3, 25 and 3.8 MB.
The next launch found all three by name within the launch second. While
they compile, the first page loads unblocked: after an install or a purge
of Caches, the first 12 s or so of browsing go without blocking. The app's
memory footprint went from 9 to 16 MB during the cold compile and from 9 to
10 MB on a warm launch (`memory` lines in the diagnostics log). The web
content processes' memory was not measured: `devicectl` reports no memory
and `xctrace` did not attach to the TV.

The compiled lists live in a store at `Library/Caches/ContentRuleLists`
(`storeWithURL:`), not in WebKit's default store. On the Apple TV the
default store fails every compile with `WKErrorDomain` 6, "Unspecified
error during compile", while the simulator compiles there without
complaint. WebKit's processes cannot write under `Library` on the TV; site
storage hit the same wall ([`storage.md`](storage.md)).

`WKContentRuleListStore` is not in the tvOS SDK. If the run-time lookup
fails, there is no blocking and no fallback: the switch is disabled and
Settings says so.

### Choosing lists

Settings > Ad Blocking has the global switch, the compiled groups with
their rule counts and this TV's compile times, and a switch for every list
in uBlock Origin's `assets.json` and AdGuard's Safari `filters.json`,
grouped by kind (`BlocklistCatalog`). The owner's nine lists are on by
default and exist even without a catalog. A list both catalogs name appears
once: uBlock's copy of an AdGuard list gives way to AdGuard's Safari build,
and the same address in both catalogs keeps uBlock's entry. The app bundles
both catalogs and fetches them again every 7 days.

Each group uses, in order: JSON converted on the TV from exactly its lists,
the bundled JSON built from exactly its lists, or the bundled group of the
same name (`BlocklistPlan`). So until the TV can convert lists, a list
switched on that the build did not convert waits, a list switched off in a
bundled group keeps blocking, and a group with no bundled JSON
(`annoyances`) compiles nothing. Settings says which. A group whose lists
are all off goes at once.

### Refreshing

At launch and whenever the app comes back to the front, `BlocklistLibrary`
fetches what is past its interval: a list's own `! Expires:` line (kept
between 1 hour and 14 days), else the catalog's interval, else 4 days;
7 days for the catalogs. A list never fetched on the TV counts from the
build that bundled it. After a failed fetch the next try waits an hour.
Requests go over the app's ephemeral session with `If-None-Match` and
`If-Modified-Since` when a cached copy exists, and refuse bodies over
10 MB (lists) or 1 MB (catalogs), HTML, and text without rules. Any
failure keeps the last good copy (`BlocklistRefresh`). The launch argument
`-WBBlocklistExpiry <seconds>` shortens every interval: with `1`, the TV
fetched both catalogs into `Caches/Blocklists`.

The lists themselves refresh only through a `ListConverter`, which turns a
group's text into JSON on the TV. Which engine does that (SafariConverterLib
as a package, or a converter of our own) is the owner's open decision, so
the app ships without one and refreshes only the catalogs. The code for the
rest is in place: fetch each due list, keep its text in
`Caches/Blocklists/lists`, convert every group with a changed list, write the
JSON to `Caches/Blocklists/groups` under its identifier, compile it under the
new name and swap it into live web views; on any failure the last good JSON
stays, and the bundled one below it. `BGAppRefreshTask` exists on tvOS
(BackgroundTasks, tvOS 13 and later) but is not wired: without a converter
it would only refresh the catalogs.

### Blocking on This Site

The blocked count in the menu's header ("12 blocked", or "Blocking Off"
while off) is the switch: it turns blocking off
for the page's site: its host without `www.`, and its subdomains
(`BlockingOffSites`). The sites live in `UserDefaults` (`blocking.offSites`,
8 KB share). The tab reloads, its count starts again, and the status capsule
shows a crossed-out shield. Private tabs follow the list but offer no
switch, since they write nothing. Clear History empties it.

A tab detaches its compiled lists when WebKit asks about a main-frame
navigation to such a site and the browser allows it, before the first
request goes out, and attaches them again for the next site. The other way
would append an `ignore-previous-rules` rule with `if-top-url` for the
allowed sites to every group, since exceptions apply only within their
list. It matches by top URL inside WebKit, but every toggle would change
every group's JSON and recompile about 144,000 rules (12 s on the TV),
leaving the old state in force meanwhile. On the TV, `/trackers` loaded both
scripts with blocking off and blocked both with it on again.

### The counter

The count comes from the private
`_webView:contentRuleListWithIdentifier:performedAction:forURL:` delegate
method. WebKit calls it once for each list that blocked a load, and a
tracker is often in two lists (EasyPrivacy and Peter Lowe), so a report for
the URL just counted from a list that has not reported it yet counts as the
same load (`BlockedLoadCounter`). If WebKit stops calling the method, the
counter stays hidden. On the TV: `/trackers` 2, the BBC front page 23, a
YouTube watch page 11, which still played in the native player.

## Video

WebKit's own video full screen fails on tvOS 27.2: `webkitEnterFullscreen()`
makes WebKit call `-[AVPlayerViewController enterFullScreenAnimated:completionHandler:]`,
which answers "the feature is not supported", and the page then believes its
video is full screen. Element full screen is off (`requestFullscreen` is
undefined). So the browser plays videos in its own AVPlayerViewController
(`Browser/Video/NativeVideoPlayer.swift`, after Nebula's native player):

- `PageScripts.videoBridge` runs in every frame. It replaces
  `webkitEnterFullscreen` with a message to the browser carrying the video's
  source (`currentSrc`, then its `<source>` children), time, duration, play
  state and text tracks, and reports `webkitSupportsFullscreen` as true, so
  players show their full-screen button.
- The same script defines `Element.prototype.requestFullscreen` (and
  `webkitRequestFullscreen`), `document.fullscreenEnabled` (true),
  `fullscreenElement` (always null) and a no-op `exitFullscreen`, after
  Nebula's `BrowserFakeFullscreenScript`. A request posts the same message
  for the video it means (`PageFunctions.fullscreenVideo`): the element
  when it is a video, else its only video, else, walking up from what the
  last pointerdown hit, the first ancestor holding exactly one video, else
  the element's first video, else the page's first. `requestFullscreen`
  resolves when it found a video and rejects otherwise. The page never
  enters full screen itself, so no `fullscreenchange` fires. With the
  browser's double click, a player that goes full screen on `dblclick`
  opens the native player too. On the TV (`/fullscreen`), player 1's button
  and a double click on it, and a double click on player 2 whose handler
  asks for the container of both players, each opened the player's own
  video. Each video gets an id in a WeakMap
  so the browser can find it again.
- Three ways in: the page's full-screen button (either kind of request), Play Video in the
  menu's context slot (shown when the page has a video or a captured stream), and
  holding Play/Pause (the video under the pointer, else the one the user
  means among several: `PageFunctions.chooseVideo` skips videos under
  200 by 112 points and muted loops while another remains, puts a playing
  video before a paused one, then takes the nearest to the pointer by
  edge distance, so a control bar under a video counts, or without a
  pointer the largest; after Nebula. Before, it was the playing one, else
  the largest, so a muted preview loop won. On the TV, `/multi-video`:
  Play Video took the large paused video A over the playing muted loop C,
  and a held Play/Pause on B's control bar took B). A page's request counts only within 5 s of a click the
  browser sent (`NativePlayback` in BrowserCore). Play Video and the held
  button also reach videos in same-origin frames: the main frame's script
  walks into them and hands out ids like `1.0:5` (frame path, then the
  frame's own id), which the pause and handback scripts route back to that
  frame (`PageFunctions.videoRoute`). A frame from another origin is reached
  only through its own full-screen button.
- A video without a source yet is helped first (`VideoActivation`, after
  Nebula's priming and `activateVideoTargetAtDOMPoint`): a `preload=none`
  video is played and paused, and the browser asks for its source every
  0.1 s for up to 0.75 s; then the play control nearest the video's middle
  among its four nearest ancestors (`PageFunctions.looksLikePlayControl`:
  play, watch or resume in its id, class, label or title, not close or
  pause), else what is under the pointer, gets the browser's click, with up
  to 1.5 s for a source. These clicks do not count as the user's for
  pop-ups or full-screen requests. On the TV, `/lazy-video?kind=overlay`
  played after the overlay click and `?kind=preload` after the priming.
- The browser pauses the page video and starts the native player at the
  page's time; it plays unless the page's own button asked for a paused
  video. AVKit's transport bar gives play, pause, skip and scrubbing with
  the Siri Remote.
- When the player closes (or Picture in Picture ends without coming back),
  the page video moves to the native position. For a video in a subframe
  this runs in that frame through
  `evaluateJavaScript:inFrame:inContentWorld:completionHandler:`.
- The page gets no `webkitbeginfullscreen` or `webkitendfullscreen`. In
  tvOS 27.2, on the Apple TV and in the simulator, a `webkitendfullscreen`
  dispatched from script on a video makes WebKit stop drawing it: the
  video stays blank in the page, and black when enlarged again, while its
  time still runs, until `load()` starts its media again. A test page that
  enlarged and restored its own video kept it with the same CSS and no
  event, and lost it with the event alone.
- A video opened again from its start (the page at less than 5 s) starts
  where the player last stopped in it, if that was saved (see
  [`storage.md`](storage.md#the-store-in-caches)). The position is saved
  when the player closes and every 10 s while it plays, and the key leaves
  out the source's query and host within its site, so a signed or
  rotating address still matches (on the TV, `/video?signed=1`: played
  16 s, killed the app, relaunched with a new token: the player resumed
  at 10 s). AVKit has no public
  Resume / Start Over prompt: the tvOS 27.2 SDK's `AVPlayerViewController`
  has no start-time or resume property, and its info panel's default
  action is "Play From Beginning" (`infoViewActions`). So the player shows
  a Start Over contextual action (`contextualActions`, the control behind
  "Skip Intro") for 12 seconds, and the info panel keeps its own action.
- When AVPlayer cannot play the video (the item fails, or fails to play
  to the end), the player shows "Can't Play This Video" with the error's
  own description and the video's host; OK closes the player. A failure
  that comes while the player is still animating in waits until it shows,
  and one alert is shown per session (`PlaybackFailure` in BrowserCore,
  after Eugene's `pendingFailureError`). Before, failures went only to
  the diagnostics log. On the TV, `/broken-video` showed "Operation
  Stopped" and the Mac's address, and OK returned to the page.
- Speed: AVKit's own speed control (`AVPlayerViewController.speeds`, in the
  tvOS SDK since tvOS 16) offers 0.5×, 1×, 1.25×, 1.5× and 2×
  (`PlaybackSpeed` in BrowserCore); a rate in
  `AVPlaybackSpeed.systemDefaultSpeeds` keeps the system's name. The player
  starts at the page video's `playbackRate` when the menu has it, else at
  1×. On the way back the page gets the player's speed only if the user
  changed it there: pressing play in the page then goes on at the chosen
  speed, and a page's own speed control, which follows `playbackRate`,
  shows it. An untouched speed leaves the page's rate alone, so a page at a
  rate the menu lacks (1.75×) keeps it. Resetting to 1× was the other
  choice; it would throw away a speed the user just picked.
- `<track kind=subtitles|captions>` files are fetched from an ephemeral
  session and parsed by `WebVTT` in BrowserCore; tracks a page built in
  script send their cues. The player draws the current cue over the video
  and adds a Subtitles menu (Off and each track) to the transport bar.
- The cue follows the user's caption style (Settings > Accessibility >
  Subtitles and Captioning > Style), read from MediaAccessibility's
  `MACaptionAppearance` in the user domain when the player opens and again
  on `kMACaptionAppearanceSettingsChangedNotification`: the font, text
  colour and opacity, the background behind each line, the box around the
  lines (the style's window colour, opacity and corner radius) and the edge
  (outline or shadow). The size is 48 points at the system's 100% (about the
  TV app's own subtitles), scaled by the style's relative size and kept
  between 32 and 96 points (`CaptionStyle` in BrowserCore). Text with no
  background, no box and no edge gets a drop shadow, so it stays readable
  over a bright picture. Page subtitles carry no styling of their own
  (WebVTT markup is removed), so the style's "use the content's value"
  choices fall back to the user's values.
- The box sits 90 points above the bottom of the picture and is lifted to
  340 points while the transport bar shows (about 300 points tall at
  1080p), in step with its animation. The lift is measured to the box's
  bottom, so a larger font grows the box upward and never under the bar;
  its top stays at least 60 points below the top of the picture. A jump in
  the playback time (more than 1.5 s beyond what playback at the last rate
  explains) lifts it for 5 s too (`SubtitleLift`): in the simulator the
  short progress bar AVKit shows when a finished video plays again came
  without the transport-bar callback.
- A player that hides the video's tracks and draws the cues itself shows
  that captions are on only on its own button. When no track shows and the
  page has a captions button marked on (`PageVideo.pageCaptionsSelector`:
  a class containing `subtitles-button--enabled`, `subtitles--on`,
  `subtitles-on` or `captions-on`, or `.ytp-subtitles-button[aria-pressed=true]`,
  after Nebula), the player starts with the first subtitle track. On the
  TV, `/site-captions` started with "First subtitle line" and
  `/site-captions?button=off` without it, with the system setting off.
- With the system's Closed Captions and SDH on
  (`MACaptionAppearanceGetDisplayType` is `.alwaysOn`), a page video starts
  with a subtitle track on even when the page shows none: the first in one
  of the user's caption languages (`MACaptionAppearanceCopySelectedLanguages`,
  matched on the language alone), else the page's `<track default>`, else
  the first (`PageVideo.startingSubtitleIndex`). A track the page shows
  always wins. AVKit's `appliesMediaSelectionCriteriaAutomatically` covers
  only a stream's own text tracks, not the page's WebVTT drawn here.
- Requests: on the page's own site (registrable domain, approximated in
  `MediaRequest`) and without an https to http drop, the video and subtitle
  requests carry a Referer and the tab's cookies for that URL. The Referer
  follows strict-origin-when-cross-origin: the full page URL for the page's
  own origin, the page's origin alone for another origin of the same site.
  It goes through `AVURLAssetHTTPHeaderFieldsKey`, an undocumented
  AVFoundation key; cookies through `AVURLAssetHTTPCookiesKey`. Another site
  gets neither, which is stricter than a browser's default.
- Only http(s) sources open natively. A `blob:` source (a file the page
  fetched, or a Media Source stream) exists only inside the page, but the
  page usually fetched a playlist or a file to fill it. The stream
  capture (`PageScripts.streamCapture`, after Eugene's
  `BrowserMediaStreamCaptureScript`) runs at document start in every
  frame, in WebKit's default client world, and posts `{url, kind}` to a
  handler (`__wbStreams`) that exists only in that world, so the page can
  neither see the script nor post to its handler. It reads `fetch` and
  `XMLHttpRequest` loads from their resource timing entries
  (`PerformanceObserver`) and the `src` of `<video>` and its `<source>`
  children from a `MutationObserver` (the `src` property sets the
  attribute, so property, attribute and parser all show), rather than
  wrapping `fetch`, `XHR.open` and the `src` setters, which would put the
  handler in the page's world. Addresses whose path ends in `.m3u8`,
  `.mpd`, `.mp4`, `.m4v` or `.mov` count; segments do not. The tab keeps
  the newest 50, a repeat within 1 s once, and clears them when a
  navigation commits (`StreamCapture` in BrowserCore). For a video whose
  source is `blob:` or missing, and for Play Video on a page whose video
  sits in another origin's frame, the player takes the newest `<video>`
  source, else the first playlist of the newest burst (within 3 s: the
  master, not its variants), else the newest whole file; never a DASH
  manifest. Its Referer and cookies follow `MediaRequest` from the
  stream's own address and the tab's page, never from the frame. On the
  TV, `/stream` played `/hls/master.m3u8` with the page as Referer, and
  `/stream?frame=1` (the same page in a frame on the Mac's `.local`
  name) played it with neither Referer nor cookie. Without a captured
  stream, the page's own video is enlarged to fill the screen instead, after Nebula's
  CSS full-screen fallback: fixed position, the viewport's size divided by
  the page zoom, the web view's safe-area insets dropped meanwhile, and
  every same-origin frame on the way enlarged too. Back puts it all back,
  scroll position included, and pauses the video (see the next point). A
  `blob:` video in a frame from another origin, with no captured stream,
  gets a toast. A video with no source gets a toast that says so.
- While a page's video plays, the Apple TV sends the Siri Remote's
  Play/Pause to that video, not to the browser: no press reaches the app
  (`pressesBegan` sees nothing, the hold gesture never begins), and the
  video pauses. The next press, with the video paused, reaches the
  browser. Measured with a held press on tvOS 27.2 and a video with
  sound. A muted looping video playing on the page (`/multi-video`) did
  not take the held press: it reached the browser. A short press was not
  tried. The simulator's
  keyboard press always reaches the app. So a held Play/Pause over a page
  video that is already playing pauses it, and only the second hold
  plays it.
- A tab that leaves the screen pauses its media: in the simulator a muted
  autoplaying video reported `paused=true` at 7.5 s once another tab was
  selected, and stayed there. This uses WebKit's
  `pauseAllMediaPlayback`. Without it, a script in the client world
  (`PageFunctions.pauseEverything`) pauses the media of the page and its
  same-origin frames and sends YouTube embeds (`/embed/` on youtube.com
  or youtube-nocookie.com, which listen only with `enablejsapi=1`) and
  Vimeo's (`player.vimeo.com/video/`) their own `postMessage` pause
  command, addressed to that player's origin; other players in frames
  from another origin keep playing. The `-WBScriptMediaPause YES` launch
  argument takes this path on a WebKit that has the call. On the TV,
  `/embeds` with the argument: both embeds played, a new tab paused both
  (YouTube state 2, Vimeo `pause`), and the log read "media,embeds: 0,2".

Media Source Extensions are not available. `MediaSource`,
`ManagedMediaSource` and `WebKitMediaSource` are all undefined in the 27.2
simulator, and on the Apple TV (`/codecs`, 2026-11-07). On the TV the
page's media stack answers `canPlayType` with "probably" for H.264, HEVC
(`hvc1`, Main and Main 10; `hev1` gets no answer), AAC, Opus in Ogg and
FLAC in MP4, and with nothing for AV1, VP9 in WebM and Opus in MP4 or
WebM. VP9 in MP4 gets "probably" from `canPlayType` but "not supported"
from `mediaCapabilities.decodingInfo`; HEVC is supported there but not
"smooth" at 1080p30. The full table is in
[`device-checklist.md`](device-checklist.md#results). WKPreferences answers `_mediaSourceEnabled` and
`_managedMediaSourceEnabled` with NO; setting both to YES and turning on the
`MediaSourceEnabled` feature through `_setEnabled:forFeature:` (what Nebula
does) left all three undefined, so the browser sets none of them. HLS
(`canPlayType` "maybe") and MP4 ("probably") play inline.

YouTube: the desktop site (the default Mac user agent, and the Apple TV
setting's system agent) shows "Your browser can't play this video" and
leaves `<video>` without a source. With the iPhone or iPad user agent the
mobile site plays inline, from a progressive 360p MP4 (`itag=18` on
googlevideo.com), and Play Video or holding Play/Pause plays that file in
the native player. Nothing higher than 360p plays,
since every other YouTube format needs Media Source.

So youtube.com and its subdomains get the iPhone agent whenever the
setting is Desktop or Apple TV (`SiteUserAgent` in BrowserCore); an iPad
or iPhone choice stands. A load the browser starts sets the agent first.
A link or redirect into YouTube from another agent is cancelled and sent
again with the new one, so the server answers with the mobile page; going
back or forward, reloading and requests with a body change the agent
without a restart.

Picture in Picture is allowed on the player (`allowsPictureInPicturePlayback`,
audio session `.playback` with `.moviePlayback`, `audio` background mode in
Info.plist). The 27.2 simulator reports
`AVPictureInPictureController.isPictureInPictureSupported()` as false and the
transport bar shows no Picture in Picture button, so it has not started yet.

## What the simulator proved

On the `WebBrowser-Testbed` simulator (Apple TV 4K 2nd gen, tvOS 27.2, runtime
24K150), Xcode 27.2:

- WebKit loads from `/System/Library/Frameworks/WebKit.framework/WebKit`, and
  a `WKWebView` built through the protocols renders Google, Wikipedia, a
  w3schools video page and the GitHub sign-in page.
- Clicks land on the element under the pointer before and after scrolling.
  Every page tested laid out at 1760 CSS px with a zoom scale of 1, so only the
  unit tests cover a zoom scale other than 1.
- The bootstrap runs before page scripts: a `window.open` from an inline
  `<head>` script opened a new tab.
- Private pages got an ephemeral WebKit session (ID 9223372036854775810), never
  saw normal cookies or storage, shared a cookie between two private tabs, and
  started empty after a relaunch or after the last private tab closed.
  Clearing website data emptied the persistent store.
- The block list compiled and blocked googletagmanager.com and
  google-analytics.com loads from a local page, in normal and private tabs.
  The counter showed 2 there and 28 on the w3schools page.
- Inline video played. The native player took over from the page's
  full-screen button, Play Video and a held Play/Pause, for a local MP4,
  Apple's HLS sample, the w3schools video and mobile YouTube, and gave the
  position back (page 8.1 s in, native closed near 47 s, page at 47.2 s).
  WebVTT subtitles showed and switched from the transport bar.
- WebKit's default user agent on tvOS is a Mac Safari string without a
  version.

## What still needs the Apple TV

[`device-checklist.md`](device-checklist.md) turns these into ordered checks
with the test page and the expected result for each.

- The same `dlopen` path on hardware (tvOS 27.2 device build 24K122 ran
  `WKWebView` in the earlier `tvos-browser` project, not this code).
- The non-persistent store on the device, and what the persistent store keeps
  under storage pressure (it keeps cookies and site storage across restarts;
  site storage now sits in Caches).
- The native player on the device: touch-surface scrubbing (the simulator
  was driven with arrow presses), subtitles at TV distance, and whether
  Picture in Picture starts.
- Memory with four live web views, and web content process crashes.
- Remote input timing: hover and click latency with real touches, and the
  Select freeze with a real thumb (pyatv cannot slide while it presses).
- The tvOS 26 floor: no tvOS 26 device or simulator exists here.

Everything here uses private API, and a tvOS update can remove or change any of
it. If WebKit, a required class or a method the app calls on it disappears,
the app shows "Web Engine Unavailable" and logs what was missing (see
[Checking the bridge](#checking-the-bridge)); a missing optional piece turns
off only its feature.
