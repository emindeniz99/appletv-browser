# Phone remote

A phone's browser becomes a trackpad and keyboard for the TV, with no app
to install. The TV serves a small page; the phone opens it by scanning a QR
code. A roadmap step under Next; design chosen by the owner on 2026-11-07.

Code: `Packages/BrowserCore/Sources/BrowserRemote` (server, protocol,
encryption, the panel's files in `Panel/`, what the phone may see of a
screen in `RemoteScreen.swift`) and `Browser/Remote/PhoneRemote.swift`
(turning commands into the browser's own pointer, click and scroll calls);
`PhonePage.swift` for the Page tab, `PhoneScreen.swift` for the screen list
and the remote's buttons on screens without the pointer, and
`AgentInspector.swift` for agent access (below), which the screen list
reads the screen with.

## When the server runs

Only while Settings > Phone Remote (or Turn On in the menu's Phone Remote)
is on **and** the app is in front. It stops when the app goes to the
background and starts again when it comes back. It is off by default.

It listens on TCP port 47801, or 47802 or 47803 when that is taken, on
every interface, over plain HTTP: a page on a LAN address cannot get a
certificate a phone trusts, which is why the traffic is encrypted inside
the WebSocket instead (below).

## Pairing

1. The TV keeps a 32-byte random secret in the Keychain (this device only).
   Forget Paired Phones (Settings, or the Phone Remote panel) replaces it.
2. The QR code holds `http://<host>:<port>/#s=<secret, base64url>`, where
   `<host>` is the TV's `.local` name (`<tv-name>.local`) once the TV has
   found one that resolves to its own address, and its IPv4 address until
   then. The name survives a new address from the router; the panel's
   `localStorage` is keyed by it too, so a phone stays paired. The
   secret is in the fragment, which a browser never sends to a server, so
   it is not in any request or log. Only the address without it is written
   under the code.
3. The panel stores the secret in its own `localStorage` (the TV's origin)
   and removes the fragment from the address bar, so a shared or
   bookmarked address does not carry it.
4. From the secret both sides derive, with SHA-512 (`nacl.hash` on the
   phone, CryptoKit on the TV):
   - the **key**: the first 32 bytes of SHA-512(`tvremote/v1/key` ‖ secret);
   - the **token**: base64url of the first 18 bytes of
     SHA-512(`tvremote/v1/token` ‖ secret).

### The TV's `.local` name

The Apple TV advertises a Bonjour host name that stays the same when the
router gives it another address. The server accepts it as a Host and the QR
code uses it. How the app learns the name (`LocalAddresses`,
`RemoteServer.findNames`):

- `gethostname`, with `.local` added when missing, is read at once. It
  does not block.
- `ProcessInfo.hostName` is read on a background queue, because it asks the
  resolver and held the start back by 35 s in the simulator when read
  inline.
- Both are accepted as Host values. The first one that `getaddrinfo`
  resolves to one of the TV's own IPv4 addresses goes into the code, so a
  name a phone could not reach never replaces a working address.

On the simulator both give the Mac's name. On the TV they can differ from
the name Bonjour advertises (the device name with spaces and punctuation
turned into hyphens, or a `-2` suffix after a clash); that was not measured
here, and the TV is the check: the panel shows the host under the code, and
`curl http://<tv-name>.local:47801/` must answer 200. When no candidate
resolves, the code keeps the IP address.

Idea, not built (the panel is due a rewrite): remember the last address and
the name, try the name first, then the address, then ask to scan again.

## Protocol

| Request | Answer |
| --- | --- |
| `GET /`, `/app.js`, `/app.css`, `/nacl.js` | The panel's files: the same for everyone, no secrets in them. `Cache-Control: no-store`, a CSP that allows only the TV's own scripts and its own WebSocket, `X-Frame-Options: DENY`, `Referrer-Policy: no-referrer`. |
| `GET /ws` with `Sec-WebSocket-Protocol: tvremote.v1, tvremote.token.<token>` | The WebSocket. The token travels as a protocol name because a browser cannot add other headers to a WebSocket, and a query string would put it in the address. |
| anything else | 404, or 405 for any method but GET. |

Every WebSocket message, both ways, is a binary frame: a fresh random
24-byte nonce, then `nacl.secretbox` of a JSON object under the key.

- The TV's first message is `{"t":"hello","ch":<16 random bytes>}`, a
  challenge made for this connection.
- Every phone message carries `ch` (that challenge) and `n`, a counter
  that must rise. A message recorded on another connection has the wrong
  challenge; one replayed on its own connection has a used counter. Both
  are dropped. A message that does not open (a wrong key) closes the
  socket with 1008 and counts as a failed pairing.
- The TV's messages carry their own rising `n`; the panel drops an old one.

Phone to TV (`t`):

| `t` | Fields | Does |
| --- | --- | --- |
| `m` | `dx`, `dy` (points, clamped to ±500) | moves the pointer, as a swipe on the Siri Remote does |
| `s` | `dx`, `dy` | scrolls the page (times the Scroll Speed setting) |
| `c` | | a click under the pointer (`detail` 1) |
| `d` | | the second click of a double click (`detail` 2) |
| `open` | `text`, `newTab` | an address or a search, in the tab on screen or a new one |
| `type` | `text`, `submit` | fills the TV's open text prompt; `submit` presses its Go button |
| `tab` | `op`: `select`, `close` with `id`; `new` | tab list actions, normal tabs only |
| `fav` | `id` | opens a favorite in the tab on screen |
| `media` | `op`: `toggle`, `skip` with `by`, `seek` with `to` | the native player, or else the page's main video |
| `btn` | `b`: `back`, `menu`, `home`, `select` | the Siri Remote's buttons (below) |
| `zoom` | `op`: `out`, `in`, `reset` | Zoom Out, Zoom In and the zoom level of the menu's PAGE row |
| `site` | `key` and `value` (a choice, or null for Default) | one of This Site's choices for the page's site (below) |
| `site` | `op`: `fit`, `clear`, `reset`, `home` | Fit to Width, Clear Site Data, Reset This Site (the panel asks first for these two), Set as Home Page |
| `ctl` | `id`, `i` | presses control `i` of the listed screen `id` (below) |
| `k` | | keepalive, every 15 s |
| `ui` | `all` | agent access only: what is on screen, as text (below) |
| `press` | `id` or `label`, `index` | agent access only: activates that element |
| `key` | `key`: `playpause`, `menu` | agent access only: opens the menu, or closes the panel on top |

The iPhone's own Apple TV keyboard does not go through this server; it is
tvOS's remote text session (see `testing.md`, Typing from the iPhone
keyboard).

TV to phone: `state` (the page on screen, the normal tabs, favorites, an
open prompt, Now Playing, `site` for the Page tab, `screen` for the screen
list), and `notice` with a code when a command could not run (`no-prompt`,
`tab-gone`, `favorite-gone`, `no-media`, `busy`, `no-page`, `no-site`,
`dimmed`, `screen-changed`, `disabled`, `not-pressed`, `nothing-focused`,
`clear-unsupported`) or, with `warn: false`, when it finished (`cleared`,
`reset`, `home-set`).
With agent access, `ui` answers `ui`, `press` and `key`: `text`, and
`result` or `error`.

The server adds up the moves and scrolls that arrive between two hops to
the main thread, keeping their order with the other commands. The panel
sends at most one move and one scroll per animation frame, as whole
points, and keeps the fraction for the next frame (Nebula rounded each
frame's sum, so slow moves were lost). A tap is under 200 ms and 10 px; a
second tap within 300 ms sends `d`. Two fingers scroll. The playhead is
sent only when the phone's own estimate would be off by more than a
second (a pause, a seek, a new rate); the panel moves it on in between.
The panel reconnects with a jittered backoff from 0.5 s to 10 s; the TV
closes a socket that has been silent for 45 s.

## The Page tab

The panel's Page tab shows the page on screen: its site, Zoom Out, the zoom
level (a tap resets it to 100%) and Zoom In, Fit to Width, Set as Home
Page (as Settings > Set Current Page as Home Page; dimmed over a private
tab), This Site's
choices in This Site's order (Block Ads and Trackers, Dark Pages, Request
As; Page: Pointer Mode, Pop-ups, Autoplay; Reading: Minimum Font Size,
Text Size, Bolder Text, Hide Sticky Bars; Privacy & Security: Answer
Cookie Banners, Remove Tracking Parameters, JavaScript), Clear Site Data
and Reset This Site (owner, 2026-11-07; the reading rows since
2026-11-08). A reading choice changes the page on screen without a
reload, as This Site's do. The TV sends the allowed values of the two
numbers (Minimum Font Size, Text Size) in each setting's `choices`, so the
panel holds no list of them; a command with a number the TV does not offer
is refused (`dimmed`).
Nothing changes until you pick a choice or press a button; the panel asks
before Clear Site Data and Reset. There is no pinch zoom: the owner expects
to pinch by accident while scrolling with two fingers.

The TV reads and writes these through `SiteSettingsModel`, the same model
This Site's panel binds to, so the phone dims what This Site dims and
writes what it writes ([`engine.md`](engine.md#this-site)). A change applies
at once: every tab takes a new agent or Dark Pages, and the page reloads
for a change that needs a new load (JavaScript and the three switches), as
This Site does when it closes. Over a private tab the choices work as in
This Site, for private tabs only and in memory until they are closed; the
phone gets no site name, and no value for a choice it cannot change.

## The remote's buttons

Back, Menu, Home and Select sit above the trackpad and the screen list.

- **Back** over a page does what the Siri Remote's does up to the tab's
  first page: stops Hide an Element, puts an enlarged video back, leaves
  Scroll or Drag mode, goes back. There it stops. The remote's Back would
  then close the tab, show the start page and at last let tvOS leave the
  app; the phone's never leaves the app (owner, 2026-11-07). On the start
  page it goes back to the page the start page covers, and does nothing on
  a new tab. On other screens it closes one level: an alert's Cancel, a
  pushed page (Settings' lists), a panel through its own dismiss (This
  Site still reloads the page for a change that needs it), else the screen
  on top. Over the native player it closes the player.
- **Menu** is Play/Pause: it opens the menu over the page or the start
  page, and closes the menu again.
- **Home** loads the home page, or shows the start page, as the menu's
  Home does; it closes the menu or a panel first.
- **Select** over a page is the remote's Select (a click at the pointer, or
  out of Scroll or Drag mode). On other screens it activates the focused
  control, as VoiceOver does.

Select and Back go through accessibility, not a made-up press. A `UIPress`
subclass sent to the focused item reached nothing: SwiftUI's focus items
are not responders (`UIKitFocusableViewResponderItem`), and the press went
up the hosting view's chain unhandled (simulator, 2026-11-07). VoiceOver's
escape (`accessibilityPerformEscape`) from the focused control up its
containers was not taken either, so Back pops a `UINavigationController`,
presses an alert's cancel action, or calls the dismiss each
`PanelContainer` registers (`PanelDismissals`).

## The screen list

On a screen without the pointer (the menu, the start page, a panel, the tab
grid, the search screen, an alert) the Remote tab shows the screen's
controls instead of the trackpad, and a tap presses one (option A, owner,
2026-11-07). The TV reads the screen the way agent access does
(`AgentInspector.capture`) and sends `screen`: an `id` and sections, each
with the header above it (`SectionHeader` carries the header trait) and
controls with a label, a value, a kind (`button`, `toggle`, `field`,
`link`, `adjustable`) and flags for focus, dimmed and selected. Rows read
top to bottom, each left to right; a header beside a row of taller
controls (the menu's TABS) leads that row. A tap sends `ctl` with the list's
`id` and the control's place; a list the TV has replaced since answers
`screen-changed` and presses nothing. The press is `accessibilityActivate()`
on the element, as for agent access; focus does not move.

The TV pushes the list; the phone never asks. It reads the screen again
when focus moves (`UIFocusSystem.didUpdateNotification`), when a remote
button goes down on the TV (a recognizer on the window notes every press
and steps aside, since a switch flipped with Select moves no focus), when
the screen on top changes (checked with the state's half-second tick, an
identity comparison), and after each phone command, and sends it only when
it differs. Over a page with nothing on it, and over the native player
(the phone's Now Playing drives it), there is no list. In the tvOS 27.2
simulator a read took 1 to 8 ms (the menu's 38 elements about 7 ms; the
first read of Settings 24 ms).

What a paired phone may see of a screen is decided in `RemoteScreen.listing`
and tested there:

- only what a press can act on, and headers;
- never a field's value: a field is listed by its label, or as "Text
  field";
- never a private tab's title, address, host or site, on any screen: an
  element whose label or value contains one is left out (the tab grid and
  the menu's thumbnails show private tabs while a normal tab is on screen);
  a title of one or two characters hides only a label that is exactly it;
- while a private tab is on screen, only the browser's own controls: those
  with an accessibility identifier, which the app's code sets and a page
  cannot. Section headers carry the identifier `header` for this. Rows
  without an identifier (Settings' lists, the start page's favorites, the
  search screen's suggestions) are not listed then; use a normal tab or the
  Siri Remote for them.

### The accessibility runtime

SwiftUI makes accessibility elements only while the app's accessibility
runtime runs (Agent access, below). The app now starts it before the first
view whenever Settings > Phone Remote is on (or a test secret turns the
remote on), and, when you turn the remote on later, when the server
starts; screens made after that list their controls. A screen already on
screen then (a start page left showing, an open panel) lists nothing until
it is shown again; UIKit views list either way. Measured on 2026-11-07:

- Start: 113 to 311 ms on the main thread at launch in the simulator; on
  the Apple TV the diagnostics log said 0 ms (rounded) in four launches.
- Memory: 48 MB against 44 MB physical footprint at launch in the
  simulator, the same page, with and without it (`footprint`, two runs
  each). Not measured on the TV.
- Reading a screen costs only while a phone is connected (above).

Risk: the start is private API (UIKit's accessibility bundle's principal
class, then `_accessibilityStartServer`, reached by selector). A tvOS that
drops or renames it logs "Accessibility runtime not available", and the
phone's list comes back empty on SwiftUI screens; the trackpad, the
buttons over a page and the Page tab keep working, and nothing else in the
app depends on it. App Review would see the selectors; the app is not on
the App Store.

## Agent access

Test agents on the Apple TV used to read the screen from screenshots and
move focus by counting arrow presses, which was slow and once flipped the
owner's settings with a press too many. Agent access lets a script read the
screen as text and press a control by its accessibility identifier, over
this channel. `scripts/remote/wb.mts` is the client
([`testing.md`](testing.md#reading-the-screen-as-text)).

It is on only for a launch with both `-WBPhoneRemoteSecret <secret>` (a
test secret for that launch, never stored) and `-WBAgentAccess YES`.
Without the flag the server treats `ui`, `press` and `key` as unknown
commands and logs "agent command without agent access"; the Keychain
pairing, which every phone that scanned the code uses, never has it. The
"Phone remote connected" toast is skipped in this mode, because the client
connects for every command.

What `ui` sends: the controllers on screen, the page (title, address,
private or not, the pointer and the input mode), the element with focus,
then one line per element: identifier, traits, label, value and frame in
screen points, `*` on the focused one. Without `all`, only what a press
can act on and headers. The app walks the topmost presented controller's
view (what lies under a full-screen panel cannot take focus) through each
object's accessibility elements, sorted top to bottom. The page's own
content is not in it: WebKit runs in another process.

SwiftUI makes accessibility elements only while the app's accessibility
runtime runs, which tvOS starts for VoiceOver or a UI test. In agent mode
(and whenever the phone remote is on, for the screen list) the app starts
it itself at launch, the way UIKit does when the system setting turns on: UIKit's accessibility bundle's principal class, then
`_accessibilityStartServer`. That is private API, reached by selector; it writes no setting. In the tvOS 27.2 simulator with
the system's application accessibility off, the menu listed 0 elements
without it and 28 with it. A hosting view made before the runtime started
lists nothing, which is why it starts before the first view.

`press` finds the element (an identifier exactly; a label exactly, ignoring
case, then as part of a label; buttons before plain text; `index` picks
among several) and calls `accessibilityActivate()` on it, as VoiceOver
does. A disabled element is refused. Focus does not move: the focus engine
ignores a request for an item outside the focused environment, and
`UIFocusSystem.requestFocusUpdate(to:)` on a menu button did nothing
(simulator, 2026-11-07). Move focus with pyatv's arrows when a check needs
it. The answer comes 1.5 s later, after the screen has settled: at 0.8 s
focus had not yet reached Settings' first row. `key playpause` does what Play/Pause does with nothing
over the page (opens the menu); `key menu` closes the topmost panel, all of
it, not one level. Arrows and Select have no public way in; `press` or
pyatv covers them.

## Crypto choice

**XSalsa20-Poly1305 (NaCl `crypto_secretbox`) on both sides**: tweetnacl-js
1.0.3 in the panel, a Swift port of TweetNaCl's secretbox on the TV
(`SecretBox.swift`, about 200 lines).

- The panel needs a library because Safari offers no `crypto.subtle` on a
  plain-HTTP LAN page (it is limited to secure contexts).
  `crypto.getRandomValues` does work there, and tweetnacl uses it for nonces.
- tweetnacl-js is small, has no dependencies, and was audited by Cure53
  (2017). Its `nacl.js` is a line-by-line port of TweetNaCl, so a Swift
  port of the same C functions can be checked function by function.
- CryptoKit has no XSalsa20 and no bare Poly1305, so the TV cannot use it
  for the box. The alternative was IETF ChaCha20-Poly1305, which CryptoKit
  has, with a second JS library on the phone (tweetnacl has no ChaCha).
  That trades a small, reviewed Swift port for a larger JS dependency in the
  page that holds the key; the port was the smaller surface, and the
  roadmap had named tweetnacl.
- CryptoKit does the SHA-512 for the key and token, and the SHA-1 of the
  WebSocket handshake.

**Interop proof.** `scripts/remote/vectors.mts` runs the vendored
`nacl.js` under Bun and writes
`Packages/BrowserCore/Tests/BrowserRemoteTests/Resources/interop-vectors.json`:
boxes of six messages (empty, one byte, a command, a block, Turkish UTF-8,
1,000 bytes) under a fixed key and nonce, the key and token of a fixed
secret, and NaCl's own `tests/secretbox.c` vector. `SecretBoxTests` checks
that Swift seals exactly those bytes and opens them, that NaCl's vector
comes out the same in Swift and in `nacl.js`, and that a flipped bit, a
wrong key or a wrong nonce opens nothing. The end-to-end script then runs
the real exchange with the app.

## Threat model

Who can reach the port: anything on the same network while the remote is
on and the app is in front.

| Threat | Defence |
| --- | --- |
| Someone on the network without the secret | No token, no WebSocket (401). Five failed pairings from an address lock it out until they refill (5 a minute). Without the key nothing they send opens. |
| A web page the user visits elsewhere (CSRF) | It cannot read the token. A WebSocket from its origin fails the Origin check (403); `Sec-Fetch-Site: cross-site` or `same-site` is refused; no GET acts and nothing else is accepted, so links and forms do nothing. There is no CORS, so no other origin can read an answer. |
| DNS rebinding (a site that points its name at the TV) | The Host header must be exactly one of the TV's own IPv4 addresses or its own `.local` names with the server's port (421 otherwise). Case and a final dot after the name are ignored; another `.local` name, a name that only ends with ours and a public name are refused. Accepting our own `.local` name keeps the protection: a page on the internet cannot make a phone send that Host to us, because it would have to answer for the name in mDNS on this LAN, which is the active LAN attacker already accepted below. |
| Replay of recorded traffic | Per-connection challenge and rising counter (above). |
| Eavesdropping on the Wi-Fi | Contents are encrypted and authenticated. Message sizes and timing are visible; the panel's files are public anyway. |
| Floods | 8 connections, 4 WebSockets; 30 requests per address (3 a second refill); 240 messages per socket (120 a second refill); 8 KB headers, 16 KB messages; 10 s to send a request. |
| A phone that should no longer have access | Forget Paired Phones makes a new secret and closes every socket with 4401; the panel then forgets its copy. |
| A lost or shared phone | Same as above. The secret on the phone is in that origin's `localStorage`. |
| A paired phone reading what is on screen | Since round 2 the pairing reads the labels of the controls on screens without the pointer (the screen list) and can press any of them, Settings' too, as the Siri Remote can. It never gets a field's value, a private tab's title, address or site, or, while a private tab is on screen, a control without an identifier (`RemoteScreen.listing`). History and bookmarks show when those panels are open. |
| Agent requests (`ui`, `press`, `key`) from a paired phone | Refused: they need a launch with `-WBAgentAccess YES` and a test secret, which only a Mac that can launch the app on the TV (a paired Xcode device) can give. The next normal launch ends it. |
| Someone who learns an agent launch's secret | They can read every label on screen, private tabs included, and press any control, settings too. The secret is made per launch by `wb.mts`, kept in a mode 0600 file outside the repo, never printed or logged; it travels to the TV as a launch argument over the paired device connection. |

What the phone learns is in [`privacy.md`](privacy.md#phone-remote): never
a private tab, never what a field holds.

Out of scope: an attacker who already has the secret (it is the
credential), and someone who can photograph the QR code while it is on
screen.

Accepted for a home LAN, with what limits them:

- **An active attacker on the LAN.** The panel's files come over plain
  HTTP, and only what travels inside the WebSocket is encrypted. Someone
  who can put themselves between the phone and the TV when the phone opens
  the panel (ARP spoofing, a rogue access point with the home network's
  name) can serve a modified panel. That page runs in the TV's origin, so
  it can read the `#s=` secret from the address or from `localStorage`,
  send it away, and then drive the browser like a paired phone. What
  limits it: the server runs only while Phone Remote is on and the app is
  in front, and the port is closed otherwise; pairing happens on demand,
  when the user opens the code; Forget Paired Phones makes a new secret
  and closes every socket, which ends access learned this way.
- **The TV's address moving to another device.** The panel keeps the
  secret in `localStorage` for its origin, `http://<tv-name>.local:47801`
  (or `http://<tv-ip>:47801` while no name is known, or the port it was
  served on). A name follows the TV; an IP address does not. If the router later gives that address to
  another device that serves a page on the same port, a phone that opens
  the bookmarked or remembered panel address runs that device's page in
  the same origin, and the page can read the stored secret. Forget Paired
  Phones on the TV recovers: the old secret then opens nothing.

## Local network access

`Info.plist` carries `NSLocalNetworkUsageDescription` (English and
Turkish, `InfoPlist.xcstrings`).

On the Apple TV (tvOS 27.2, 2026-11-07), with the app built without that
key: a screenshot 4 s after the server started, before any phone had
connected, showed no prompt. The Mac then reached the panel and ran the
whole end-to-end script over the LAN (26/26) before anyone had answered a
prompt, so inbound connections are not held back while it is pending. The
owner did answer a permission prompt on the TV during that run, most
likely tvOS's local-network prompt raised by the first incoming
connection; it was not on any of our screenshots, so the exact moment is
not known. After it, the Mac's default browser opened a pairing address of
the QR code's form (with a test secret) and the TV showed "Phone remote
connected".

Not yet checked: scanning the code with an iPhone camera, and the prompt on
a TV that has never answered it.
