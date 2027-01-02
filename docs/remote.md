# Phone remote

A phone's browser becomes a trackpad and keyboard for the TV, with no app
to install. The phone scans a QR code, which opens a small page, the
loader; the loader connects to the TV, asks it for the panel and runs it.
Design chosen by the owner on 2026-11-07; the loader and the secure
transport on 2026-11-08, when the owner also saw the secure remote work
between their Apple TV and iPhone. Each phone has its own credential since
the same day, so Settings lists the paired phones and removes one at a
time (protocol v2, below).

Code: `Packages/BrowserCore/Sources/BrowserRemote` (server, protocol,
encryption, the panel's files and the built loader in `Panel/`, the
secure transport in `WebTransport/`, the certificate in
`RemoteCertificate.swift` and `RemoteCertificates.swift`, what the phone
may see of a screen in `RemoteScreen.swift`, the code's secret and the
phones' credentials in `RemoteKeys.swift`, the browser's mark in
`BrowserMark.swift`), the list of paired phones in
BrowserCore's `PairedPhones.swift` and Settings' `PairedPhoneRow.swift`,
the loader's source in
`Packages/BrowserCore/Loader/src` (built by `scripts/remote/loader.mts`
into `Panel/loader.html` and the public copy in `Loader/site`), the
panel's in `Packages/BrowserCore/PhonePanel` (React, built by the same
script into `Panel/app.js` and `app.css`, and its strings into one table
per language in `Panel/strings`; [The panel](#the-panel)), and
`Browser/Remote/PhoneRemote.swift`
(turning commands into the browser's own pointer, click and scroll calls);
`PhonePage.swift` for This Site on the phone, `PhoneScreen.swift` for the screen list
and the remote's buttons on screens without the pointer, and
`AgentInspector.swift` for agent access (below), which the screen list
reads the screen with, and `SystemAlertPress.swift` for a press on a
system alert's button ([The screen list](#the-screen-list)).

## When the server runs

Only while Settings > Phone Remote is on (Pair a Phone there turns it on,
and so does Turn On on the Phone Remote screen) **and** the app is in front. It stops when the app goes to the
background and starts again when it comes back. It is off by default.

It listens on the TV's own TCP port, or on the next one or the one after
when that is taken, on every interface, over plain HTTP: a page on a LAN
address cannot get a certificate a phone trusts, which is why the traffic
is encrypted inside the WebSocket instead (below). When the build names a
public loader (This Network, below), it also listens on the same UDP
ports for QUIC, with the TV's own certificate.

**The TV's port.** At the server's first start each TV draws a base from
20000 to 44997 and keeps it in the Keychain beside the paired phones'
credentials (`RemotePorts.choose`, `PairingKeychain` in
`PhoneRemote.swift`). It listens on the base, the base + 1 or the base +
2, the first one free, over TCP and UDP. A phone keeps its credential in
the page's origin (scheme, host and port), so two TVs with the same
`.local` name or the same private address in different homes give the
phone two origins
([`2026-12-05-same-name-tvs-share-a-page.md`](bugs/2026-12-05-same-name-tvs-share-a-page.md)).
The range sits:

- below 49152 to 65535, where Darwin picks the source ports of outgoing
  connections. A busy outgoing socket must not push the TV off its port:
  a new port is a new origin, and every phone pairs again.
- above the Apple TV's own service ports (3689, 5000, 7000, 7100) and
  every port the Fetch standard blocks (the highest is 10080).
- clear of 47801 to 47803, which every TV used before, and of the test
  ranges (the pool's from 47811, and 48000 to 48992).

Earlier builds listened on 47801 on every TV. A TV updated from one has
paired phones and no base, so it forgets every phone once and then stores
its base. Those phones keep their credentials in the shared 47801 origin,
where a TV with the same name can still read them, and they must scan
again anyway, because the new port is a new origin with empty storage.
The Open on TV Shortcut holds the TV's address with its port, so you add
it again too.

A test launch moves the ports: `-WBRemotePortBase <n>` (or the same key
in a simulator's global defaults) makes the range n to n + 2, over TCP
and UDP, so each simulator has its own
([`testing.md`](testing.md#the-simulator-pool)). A launch with
`-WBPhoneRemoteSecret` and no base listens on 47801 to 47803, where the
scripts look. Neither kind reads, stores or forgets a base.

## Pairing

1. The TV makes a 32-byte random secret for the code, in memory only. It
   enrols one phone (step 5) and opens nothing else; then it is used up
   (The one-time code, below).
2. The QR code opens the loader (below) with everything in the fragment,
   which a browser never sends to a server, so none of it is in any
   request or log (`PairingLink`):

   | Field | Value |
   | --- | --- |
   | `v` | `2`, the loader protocol |
   | `a` | the TV's `.local` name (`<tv-name>.local`) once the TV has found one that resolves to its own address, else its IPv4 address |
   | `w` | the HTTP port |
   | `p` | the secure transport's UDP port (public loader only) |
   | `c` | the base64url SHA-256 of the TV's certificate in use and of the next one, comma-separated (public loader only) |
   | `s` | the code's secret, base64url |

   Which loader it opens is This Network's choice: the TV's own copy,
   `http://<host>:<port>/#v=2&a=…&w=…&s=…`, or the public copy,
   `<public loader>#v=2&a=…&w=…&p=…&c=…&s=…`. Only the address without the
   fragment is written under the code. The name survives a new address
   from the router, and the TV's own copy keeps its storage per origin, so
   a phone stays paired.
3. The loader stores the pairing in its own origin's `localStorage`
   (`tvremote.v1.pairings`, one entry per TV address and HTTP port; the
   key kept v1's name, so a v1 pairing is read and tried) and removes
   the fragment from the address bar, so a shared or bookmarked address
   does not carry it. Opened without a fragment, it uses the pairing it
   used last. Safari's history still keeps the address as it arrived,
   fragment included (iOS 27.2 simulator, 2026-11-08,
   [`design/open-on-tv.md`](design/open-on-tv.md)); the code there is
   used up or replaced within minutes. Safari may delete this storage
   after about 30 days of Safari use without a tap on the page (WebKit's
   page says 7; never seen here). The phone then scans the code again and
   the TV replaces its old entry (step 8;
   [`2026-11-08-safari-drops-pairing.md`](bugs/2026-11-08-safari-drops-pairing.md)).
4. From a secret both sides derive, with SHA-512 (`nacl.hash` in the
   TV's copy of the loader, `crypto.subtle` in the public one, CryptoKit
   on the TV):
   - the **key**: the first 32 bytes of SHA-512(`tvremote/v1/key` ‖ secret),
     which seals the WebSocket's messages;
   - the **token**: base64url of the first 18 bytes of
     SHA-512(`tvremote/v1/token` ‖ secret), which opens the WebSocket and,
     on the secure transport, only names the secret;
   - the **proof key**: the first 32 bytes of SHA-512(`tvremote/v2/auth` ‖
     secret), which answers the secure transport's challenge
     ([The secure transport](#the-secure-transport)) and never travels.
5. **Enrolment.** A session opened with the code's token may do one thing:
   enrol. Its hello carries `"enrol": true`; the loader answers
   `{"t":"enrol","name":"iPhone · Safari"}` (the kind of device and
   browser, from the user agent); the TV makes the phone a 32-byte
   credential of its own and answers `{"t":"enrolled","secret":<base64url>}`.
   The loader keeps the credential in place of the code's secret, and the
   session goes on as that phone (it asks for the panel). From then on the
   phone connects with its credential, over either transport: the key and
   token come from it the same way, so a credential made over one
   transport works over the other. Until it enrols, a session gets no
   panel and no state, and its commands are refused. The enrolment uses
   the code up: the TV makes a new one at once.
6. A phone that scans the code again while it is enrolled keeps its
   credential (so the TV lists it once) and holds the new code only until
   the TV next accepts the credential; if the TV refuses the credential
   (the phone was removed), the loader enrols once with that code.
7. The TV keeps every credential in the Keychain (one item, by phone id)
   and the list in `UserDefaults` (`remote.pairedPhones`, 2 KB of the
   defaults budget, [`storage.md`](storage.md)): the name, when it was
   paired and last seen, and the transport it last used. At most 8 phones;
   a ninth enrolment ends with 4429 and the loader says to remove one on
   the TV.
8. **The browser's mark.** Every load of the TV's page (`GET /`) sets a
   cookie, `tvremote_browser`: 16 random bytes, `HttpOnly`, `Path=/`,
   `SameSite=Lax`, 400 days, host-only. A load that sends a valid one gets
   the same value back, so a browser that uses the remote keeps it. The
   WebSocket's handshake carries it, and the TV keeps a digest of it (the
   first 16 bytes of SHA-256 over `tvremote/v2/mark`, a newline and the
   value) with the phone that enrolled or last connected with it
   (`BrowserMark`, `RemoteKeys.marks`, the record's `m`). Safari deletes
   the loader's `localStorage` but keeps a cookie a server set, so a
   browser that lost its pairing comes back with its mark. When an
   enrolment carries the mark of a paired phone that is not connected, the
   TV revokes that phone's credential, drops its entry and gives the new
   one its name: the phone stays listed once, also with eight phones
   paired. A connected phone is never replaced; that enrolment is another
   tab of the same browser and adds a phone. The secure transport carries
   no cookies, so this covers the TV's own page only.

### Paired phones

Settings > Phone Remote lists the paired phones, newest first, so they
can be told apart (owner, 2026-11-08). Each row shows:

- the name: what the phone was named when it paired, or a name given on
  the TV;
- what the phone says it is, from its user agent: the system ("iOS 27.2",
  "Android 15") and the browser ("Safari"), and "Home Screen" for the
  Home Screen copy of the page;
- the home-network address it was last seen at (a private IPv4 address:
  10/8, 172.16/12, 192.168/16 or 169.254/16; any other is not kept);
- Connected (green), or when it was last seen, the transport it used last
  (Protected connection, or Home network), and when it was paired.

Right after pairing, the panel asks once, at its top, "Name
this phone", prefilled with "iPhone · Safari" and the like; Save sends it
(`{"t":"name","name"}`, only from a paired phone), Not now keeps the
prefilled name. On the TV, pressing a row offers Rename and Remove, and
Ask Again while the phone's shared links open without asking ([Shared
links](#shared-links)). Rename
asks for a name (empty keeps the old one). Names are at most 40
characters, the system and browser at most 24 each (letters, digits,
spaces, dots and dashes only, so a record stays small), and the whole list
fits a 3 KB share of the defaults budget ([`storage.md`](storage.md)).
Names and addresses are never written to the diagnostics log.

What a web page cannot learn, so the list cannot show it: the phone's MAC
address (a browser never exposes it, and iPhones use a private Wi-Fi
address for each network anyway) and its exact model (the user agent
says only "iPhone"). Safari on iOS 26 and later also reports a frozen
system version in the user agent ("iPhone OS 18_7" in the iOS 27.2
simulator), so the loader takes Safari's own `Version/` instead; other
browsers on iOS may report the frozen one.

Remove asks "Remove <name>?" and revokes that phone only: its sessions
close with 4401, its credential opens nothing, and the code is replaced,
so a copy of the old code the removed phone kept cannot enrol it again.
The other phones stay paired and connected. Forget All Phones (in
Settings and on the Phone Remote screen) replaces the code and revokes
every credential. A removed phone that was not connected learns it the
next time it connects: the TV answers its credential with 4401, and the
loader forgets the pairing and asks to scan the code.

A phone that lost its storage enrols again in its old row's place
(Pairing, step 8). One whose cookie went too (Clear History and Website
Data, another browser, Private Browsing), one on the public page, or one
whose `enrolled` answer never arrived is listed twice; remove the stale
row, which says when it was last seen.

### The one-time code

The code always changes (owner, 2026-11-08). When a phone enrols with it,
the TV makes a new code and the Phone Remote screen shows the new QR code
at once; the enrolled phone keeps its credential. Every other session
still open with the used code (a second phone that scanned the same code)
ends with 4410, and a later one with that code (a photo of the old QR
code) gets 4410 at once: the loader forgets it and says "This code was
already used. Scan the code on the TV again." The TV remembers the last 8
used codes for this run of the app, in memory, to tell them from unknown
tokens; an older one, or one from an earlier run, gets 4401 like any
unknown token, and a phone that never enrolled then reads "This code is no
longer valid. Scan the code on the TV again." Both count as a failed
pairing, so they share the lockout. Remove and Forget All Phones replace
the code too.

An unused code also has a lifetime (`CodeSchedule`, one named constant
each):

- It lives in memory only, so every launch starts with a new one. Builds
  before this one kept the code in the Keychain (item "pairing"); the app
  deletes that item at launch.
- **On screen it rotates every minute** (`CodeSchedule.rotation`, owner,
  2026-11-08: a photo of an idle screen must stop working). The minute
  counts from when the code first appeared on the Phone Remote screen;
  closing and reopening the screen does not restart it, and a code whose
  minute ran out while the screen was closed is replaced as soon as the
  screen opens again. A code an enrolment, Remove or Forget All made gets
  a full minute. The QR code just changes: the screen shows no countdown
  (owner, 2026-11-08).
- **The code a rotation replaced still pairs one phone for 15 seconds**
  (`CodeSchedule.rotationGrace`), for a camera that was reading it as it
  changed (`RemoteKeys.graceCode`). A session opened with it in time may
  still enrol; that uses it up (4410 for it from then on) and leaves the
  code on screen as it is. After the grace it is an unknown token (4401,
  "no longer valid"), and a session still open with it that has not
  enrolled is closed with 4401 (the server checks every 2 s). A session
  opened with the code on screen is not touched when a grace or a
  transfer secret ends; only replacing that code closes it
  ([`2026-12-18-new-code-session-closed-by-grace-end.md`](bugs/2026-12-18-new-code-session-closed-by-grace-end.md)).
  So at most two codes pair at any moment. Remove, Forget All and the
  expiry below end a grace at once.
- When the Phone Remote screen closes, the code stays valid for two more
  minutes and is then replaced (`CodeSchedule.closedGrace`); opening the
  screen again in time keeps it. The grace is for a phone that scanned the
  code just before Done was pressed: its page may take a few seconds to
  load and connect. It does not rotate while the screen is closed, so a
  code seen just before the screen closed stays valid up to two minutes,
  longer than a minute on screen; shortening `closedGrace` would close
  that gap.
- The typed code (below) has a secret and a schedule of its own, longer
  than the QR code's.
- The app checks the schedules with its state tick, twice a second while
  the server runs (`PhoneRemote.checkCodeSchedule`), on the monotonic
  uptime clock.

The code is shown nowhere else (Settings has no QR code), so "on screen"
means the Phone Remote screen.

### The typed code

For a phone that cannot scan, the Phone Remote screen shows a code of
seven characters under the QR code ("Or type K7Q-4MZ8", `ShortCode`):
digits and capitals without 0, 1, I, L and O. Under it a line says where
to type it: "No camera? Open http://<host>:<port> in your phone's browser
and type the code." The address is always the TV's own page, also with
Shared chosen, because the public page takes a typed code only from a
phone that paired before. The "Not paired" page has a field, "Or type the
code shown under it on the TV". The page turns what was typed into a
secret (the first 32 bytes of SHA-512(`tvremote/v2/short` ‖ the seven
characters)), which gives a token and a key like any other, and connects.

The seven characters come from a secret of their own (the first 8 bytes of
SHA-512(`tvremote/v2/short-of` ‖ secret), in base 31; `RemoteKeys.typedCode`),
not from the QR code's, so the two change on their own schedules
(`CodeSchedule(.typed)`; C59, 2026-12-18):

- **On screen it changes every 3 minutes** (`CodeSchedule.typedRotation`),
  and the code it replaced still pairs for 2 minutes more
  (`CodeSchedule.typedRotationGrace`). So whenever someone reads it, it
  pairs for at least 2 minutes after; at most two typed codes pair at
  once.
- Like the QR code, it is one-time (its enrolment makes a new one; the QR
  code stays), it is replaced two minutes after the screen closes and at
  every launch, and Remove and Forget All Phones replace both codes.

Why it may live longer than the QR code: a typed code never pairs on its
own. The QR code's minute (owner, 2026-11-08) is there so a photo of an
idle screen stops working; a photo of the typed code still needs someone
at the TV to choose Allow. Until 2026-12-18 the typed code was made from
the QR code's secret and changed with it, so it paired for 15 to 75 s
after it was read. The new-user walkthrough needed a little over a minute
from reading it to typing it on the phone, and failed
([`2026-12-17-new-user-walkthrough.md`](research/2026-12-17-new-user-walkthrough.md),
finding 4).

A typed code does not pair at once. When the page asks to enrol, the TV
uses the code up (a new one appears), answers `{"t":"pending","match":"47"}`
and asks over whatever is on screen: "Allow a new phone?" with the phone's
name and the number, which the page shows too ("Check that the TV shows
47, then choose Allow on the TV"). Allow gives the phone its credential;
Deny, or no answer within 60 s (`RemoteServer.approvalTimeout`), ends the
session with 4403 and the page says "The TV did not allow this phone." One
request waits at a time; another gets 4403. The QR code needs no approval:
scanning the screen already shows the phone is in the room (owner,
2026-11-08). The question (`PhoneApprovalView`) is answered with the Siri
Remote only. Deny comes first and has focus at the start, so a stray
Select refuses, and Menu denies too. Its buttons' identifiers start with
`tvOnly.` (`AgentSnapshot.tvOnlyPrefix`), so no phone's screen list shows
them (`RemoteScreen.listing`) and agent access refuses to press them; and
while it is open the app refuses every phone command but the keepalive
(a `busy` notice; agent access may still read the screen), so a paired
phone's Select, Back or Home cannot answer or close it (owner,
2026-11-08). A test launch can answer it by itself
(`-WBPhoneRemoteAutoApprove allow,deny`, one answer per question, five
seconds after it opens), since the end-to-end checks have no Siri
Remote.

Where the page can take a typed code: the TV's own page always (the TV is
the page's origin; the page knows it is the TV's copy because only the TV
serves `nacl.js`). The public page needs the TV's address and certificate
hashes, which it remembers from its last pairing (`tvremote.v1.tv`, no
secret in it); without them it says to open it once from the QR code, or
to use the TV's own page.

On the TV's own page the session is sealed with a key made from the typed
code, which is short enough to guess offline from a recording of the
WebSocket (the token is in its handshake). So the credential never travels
under it: the page sends an X25519 public key with `enrol` (`pk`, from
`nacl.box.keyPair`), and the TV answers `{"t":"enrolled","pk":<its key for
this answer>,"box":<nonce ‖ secretbox of the credential>}`, sealed under
the first 32 bytes of SHA-512(`tvremote/v2/enrol` ‖ the X25519 output)
(`LoaderProtocol.enrolled(_:to:)`). Then the TV closes the WebSocket and
the page reconnects with its credential, so nothing else travels under the
code's key either. The same happens for a QR code on the TV's own page.
Over the secure transport TLS already protects it; the credential goes as
`secret`.

**Guessing.** There are 31^7, about 2.75 × 10^10, codes. Every failed
pairing counts twice: against its address (5, then 5 a minute; past that
the address is refused) and against a budget for the whole TV
(`RemoteServer.typedGuessBudget`: 20, then 20 a minute). While the TV-wide
budget is used up, even the right typed code is refused like a wrong one,
so guesses from many addresses cannot add up; the QR code and the phones'
credentials do not depend on it. A typed code pairs at most 5 minutes:
3 on screen and the 2-minute grace, or less than 3 on screen and two
minutes after the screen closes. In that time the budget allows 20 + 100
= 120 guesses, a chance of 120 / 2.75 × 10^10, about 4.4 × 10^-9, per code
(before C59: 80 guesses, about 3 × 10^-9). Over an hour the budget allows
1,220 guesses whatever the codes' lives, and each can hit one of at most
two codes, so the chance stays under 10^-7 an hour. A right guess still
only asks the TV, which shows "Allow a new phone?" and a number on no
phone of the owner's. The cost: someone failing pairings on purpose can
keep the typed code from working (the QR code still works).

### Add to Home Screen

A paired page that is not running from the Home Screen offers "Add to
Home Screen" in This phone (the status pill opens it); it opens a sheet
with the steps. iOS gives a Home Screen copy its
own storage, apart from Safari's, so the copy must pair on its own, and
iOS starts it at the address it was added from: with no web app manifest
(the loader has none, and a test keeps it that way) there is no other
`start_url`, and the address keeps its fragment. Not checked on an iPhone
yet.

No address of the page ever holds a phone's credential (a shared link
would hand it over), and the page's own address is never changed (owner,
2026-11-08). The copy is added from a separate **transfer address**: the
page's address with a transfer secret from the TV in its fragment (`x=`,
with the TV's address and, for the public page, its port and certificate
hashes). The secret (`{"t":"transfer"}`, answered with
`{"t":"transfer","secret","ttl"}`; `RemoteKeys.issueTransfer`) is 32
random bytes, one-time, valid for ten minutes, one per phone; the page
asks for one as soon as the panel runs and again when it runs out, so the
button can act within the tap (sharing and opening a window need the
tap's user activation, which a round trip to the TV could lose).

- The loader keeps the transfer address and hands it to the panel
  (`tvRemote.home`); the sheet's button acts on it within the tap.
- On the public HTTPS page the button calls `navigator.share({ url:
  <transfer address> })`. Whether iOS's share sheet then offers Add to Home
  Screen for a shared address, and not only for the page on screen, is
  not known yet; so the page also shows "or open it in a new tab".
- On the TV's own HTTP page there is no `navigator.share` (it needs a
  secure context), so the button opens the transfer address in a new tab.
- In a tab the transfer address shows one line, "Share → Add to Home
  Screen", keeps its fragment and pairs nothing. Added to the Home Screen
  and launched from there (`navigator.standalone`), it reads the secret,
  clears its own address and enrols with it like a code, without approval
  (a paired phone asked for it), as a phone of its own ("iPhone · Home
  Screen").
- The secret is then used: the same address added again, or shared later,
  opens nothing (4410), and an unused one expires (4401). Removing the
  phone that asked drops its open transfer secret.
- If the user turns off "Open as Web App" when adding it, the Home Screen
  icon opens a Safari tab, which only shows the line; add it again with
  that on.

The fallback link of the public page, "Open the TV's own page (not
protected) and type the code shown on the TV" (when the browser cannot
open a protected connection), carries no secret either: there the phone
pairs anew with the typed code, which the TV approves. It used to carry
the phone's credential in its fragment; a typed code was the simplest
safe way, because that page has no session to ask for a transfer secret
with.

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
here, and the TV is the check: the panel shows the host and port under the
code, and `curl http://<tv-name>.local:<port>/` must answer 200. When no candidate
resolves, the code keeps the IP address.

Idea, not built: remember the last address and
the name, try the name first, then the address, then ask to scan again.

## This Network

Settings > Phone Remote > This Network, and the same choice on the Phone
Remote screen, picks the page the code opens (owner, 2026-11-08). The TV
keeps the choice. Both open the same loader and the same panel; only the
transport differs.

| Choice | The code opens | Transport | Safe against |
| --- | --- | --- | --- |
| **Home (private network)**, the default | the TV's own copy, `http://<tv>:<port>/` | the TV's WebSocket, sealed with the pairing key | eavesdroppers; not someone who can change traffic on the network (Accepted for a home LAN, below) |
| **Shared or public network** | the public copy on HTTPS | WebTransport to the TV, pinned to the TV's certificate | anyone on the network |

Home is the default because Shared also trusts whoever hosts the public
loader (the repository's owner and the host), while at home the owner's own network is the party the owner
trusts most. Home needs no internet and is faster. On a shared network
(a hotel, a dormitory, an office) the user switches to Shared once and the
TV remembers it.

**The loader needs an origin of its own.** Every page on its origin shares
its `localStorage`, which holds every TV's credential the phone has. A
GitHub Pages project site (`<user>.github.io/<repo>/`) shares its origin
with all of that user's project sites, so any of them could read every
pairing: host it on a custom domain, or on a user or organisation site
that serves nothing else
([design note](design/2026-11-16-loader-transport-security.md)).

Shared needs a public loader: the build setting `PHONE_REMOTE_LOADER_URL`
in `Config/App.xcconfig` (`Info.plist` key `WBRemoteLoaderURL`), or the
launch argument `-WBRemoteLoaderURL <address>` for a test copy. Without
one the choice is dimmed and says why, and the code opens the TV's own
page. `//` starts a comment in an xcconfig, so the value is written
`https:/$()/<host>/<path>/`. Shared stays off for now (owner,
2026-12-05): no build names a public loader until the panel runs in a
sandboxed frame and the loader is hosted as
[`design/2026-12-05-public-loader-and-the-pin.md`](design/2026-12-05-public-loader-and-the-pin.md)
plans.

## The loader

One page, `loader.html`, about 64 KB (24 KB gzipped, 2026-12-05): inline JavaScript compiled from
`Packages/BrowserCore/Loader/src/loader.ts` and an inline style, protocol
v2. It draws the screens before the panel (connecting, Not paired with the
typed code, the number to check, the refusals) in the panel's look, light
and dark, inside the safe areas. `mise run loader` builds it, and the
panel ([The panel](#the-panel)), into the TV's copy
(`BrowserRemote/Panel/loader.html`, served at `/`) and the public copy
(`Packages/BrowserCore/Loader/site/index.html` with its service worker
`sw.js`); the two are the same bytes. `mise run lint` fails when either
differs from a fresh build (`lint:loader`), and a Swift test checks that
the loader reads the fields, path and messages the TV writes.

It always runs the same steps:

1. Read the pairing from the fragment (or storage), keep it, clear the
   fragment. It reads `v=1` codes too: their fields are the same. A link
   names only a TV on the local network: `a` must be a `.local` name or an
   IPv4 address in 10/8, 172.16/12, 192.168/16, 169.254/16, 100.64/10 or
   127/8 (`onLocalNetwork` in `Loader/src/pairing.ts`); any other link is
   ignored. A link to a TV the page already holds, on any port, keeps that
   TV's credential (`heldFor`). While a TV that proved the key sent its
   certificate hashes less than ten days ago (the longest a confirmed pair
   stays in use) the link changes none of them; older ones take the link's,
   at most four (`fromLink`). A link to a TV on another address while the
   page holds one asks first: "Pair with another TV?", with the address, and
   Cancel goes back to the last TV used. The first pairing on a phone does
   not ask.
2. Connect. A page whose address is the TV's own (`a` and `w`) uses the
   TV's WebSocket with `nacl.js`, which it fetches from the TV and runs as
   a `blob:` script, and shows "Not protected against others on this
   network." above the panel. Any other page needs a secure context and
   `WebTransport`, and connects to `https://<a>:<p>/tvremote/v1` with
   `serverCertificateHashes` set to every hash it holds; without them it
   says the browser cannot connect securely and offers the TV's own page,
   marked as not protected.
3. Enrol when the hello says so (Pairing, step 5).
4. Ask the TV for the panel and the phone's language's table
   (`{"t":"bundle","lang":"de"}`, bundle v2) and run it: the panel's
   markup goes into the page, its CSS and script become `blob:` URLs. No
   `eval`, no inline handlers. The language is `pickLanguage` of the
   phone's over the languages the loader holds pins for; one without a
   table reads English. On the secure transport it runs only the panel it
   was built with: `scripts/remote/loader.mts` builds the panel first and
   puts the SHA-512 of the three files (`JSON.stringify([html, css, js])`,
   base64url) into the loader as `PANEL_SHA512`, and the SHA-512 of each
   language's table as `TABLE_SHA512`; the table must match the pin of the
   language asked for. On either transport the table must read as a table
   (`tableOf` in `pairing.ts`: names to strings or count forms, nothing
   else). Anything else runs nothing: the loader ends the session and says
   the page and the TV run different versions, with the TV's own page as
   the way out. So a public loader is published again with every build
   that changes the panel or a table. The TV's own copy skips the hashes:
   the TV that sends the panel served the page too. Why one pin per table
   and the table inside the bundle:
   [`2026-12-03-panel-language-tables.md`](design/2026-12-03-panel-language-tables.md).

The panel (`Panel/panel.html`, `app.js`, `app.css`, and one of
`Panel/strings/<lang>.json`) reaches the phone only inside a paired
session; the TV serves none of them over HTTP. It
gets one object from the loader, `window.tvRemote`: `send(message)`,
`onmessage`, `onstatus` (`connecting`, `open`, `offline`, `forgotten`),
`status`, `close()`, `secure`, `phone` (the name the loader proposes,
whether it paired in this page load, whether it runs from the Home
Screen) and `home` (the Add to Home Screen transfer address, kept fresh,
with an `onchange` the panel sets; null on the Home Screen copy) and
`strings` (the language and its table, checked). Messages that arrive before the panel
listens are kept for it. The loader reconnects (jittered backoff, 0.5 s
doubling to 10 s), drops the connection while the page is hidden, and
forgets the pairing on 4401, and on 4403, 4410 and 4429, each with its own
message. On 4409 (a pinned hash that is not the TV's, or a hello without
the TV's proof) it keeps the pairing and asks for a new scan. On the secure
transport these come before the TV can prove anything, so a paired page
keeps its pairing on 4403, 4410 and 4429, which answer a code and never a
credential, and on 4401 tries the code it kept from a scan only when a TV
that proved the key sent its hashes in the last ten days.

### Protocol v2

v2 (2026-11-08) changed one thing against v1: the code's secret only
enrols, and each phone then connects with its own credential. The
framing, the token and key derivation, the bundle, the commands and the
state are v1's, and so are the endpoint path and the storage key. The
version is in the fragment (`v=2`), the WebSocket's protocol name
(`tvremote.v2`), the secure transport's `auth` (`"v":2`) and its hello.

The bundle has a version of its own, in its `v`. Bundle v2 (2026-12-03)
carries one language's table beside the panel, where v1's script held
all twelve. The TV answers only v2: in Home mode it serves the loader
itself, so the two always match, and on the secure transport an older
public loader already refuses a newer panel by its pin (none was ever
published).

Why a version and not only an added message: a v1 loader treats the code's
secret as a full pairing, so a TV that let it in would let in a phone that
never got a credential and that Remove could not revoke. A v2 TV refuses
v1 outright (401 on the WebSocket, 4401 on the secure transport), and a v1
loader then asks to scan again, which opens the TV's current copy. In the
other direction the change is safe: the v2 loader reads v1 codes and v1
pairings stored on a phone and tries to enrol with their secret. Since
the [one-time code](#the-one-time-code) the TV makes a new code at every
launch, so in practice such a phone is told the code is no longer valid
and scans once more. No public copy
of the v1 loader was ever published (the build names none), so only TV
copies open on a phone ran v1. The loader grew by 1.3 KB (enrolment, the
device name, the 4429 message), and by 0.3 KB more for the one-time code's
messages (4410, and the code no longer valid). The one-time code needed
no protocol change: a v2 loader already forgets a refused code, and 4410
only picks the message.

The loader's CSP, in a `<meta>` tag so the public host needs no headers:
`default-src 'none'`, the inline script and style by SHA-256, `blob:` for
the panel's script and style, `connect-src 'self' https: ws:` (WebTransport
to any TV address, the TV copy's WebSocket), `worker-src 'self'`. The TV
sends its copy with a header CSP as well, which narrows `connect-src` to
that TV and adds `frame-ancestors 'none'` (`LoaderPage`).

The public copy registers `sw.js` on a secure origin: after the first
visit the loader opens from the cache with no internet, and the copy on
the host replaces it for the next visit. Only the page is cached.

## The panel

React 19 and TypeScript in `Packages/BrowserCore/PhonePanel` (owner,
2026-11-08: ROADMAP, the phone remote in React). The layout mixes the
three directions of the
[mockup](design/2026-11-08-phone-remote-mockup.html):

- **Top:** a status pill with the page's title and site (B's page line;
  "Private tab" over one, "Start Page" without a page), the connection's
  state when it is not open, and aA at its right for This Site (a sheet).
  A tap on the pill opens This phone: Home or Shared and what each
  protects against, the status, the connection, pointer speed, Rename and
  Add to Home Screen, which lives only there (owner, 2026-11-08: no chip
  on the main screen, nothing pushes it). The connection (C43,
  2026-12-18) is the path and the round trip, "Home network · 7 ms" or
  "Protected connection · 7 ms": the time from a keepalive with a probe
  number to the TV sending the same number back, timed on the phone when
  the socket opens, when This phone opens and every 15 s. The answer
  comes from the server's own queue, not the TV's main thread, so it
  measures the network and the TV's network stack, not a busy page. It
  names no address or host: the TV's address is in the page's own URL
  already, and a screenshot of the sheet should not carry it. Under the pill, the yellow "Not protected"
  banner on the TV's own page (a tap opens This phone) and "Name this
  phone" once after pairing.
- **"Not protected" closes for good** with its ✕ (owner, 2026-11-08:
  "seeing it once is enough"); This phone keeps saying it. The page
  remembers it in its storage (`tvremote.notProtectedClosed`, so per phone
  and per page), and shows the banner again when it matters: when the
  phone pairs anew (a new pairing, or after the TV forgot it) and when the
  TV's This Network goes from Shared back to Home (the state's `network`;
  the page keeps the last value it saw in `tvremote.lastNetwork`).
- **The keyboard:** iOS Safari keeps the page's size when the keyboard
  opens and pans the visible area over it, which pushed the status pill
  under the clock in Type. While the keyboard is up the panel's column
  follows the visual viewport instead (`viewport.ts`: its height and top),
  and the banner and the mode bar step aside; without the keyboard it is
  100dvh, which stops above Safari's floating bottom bar.
- **The active profile's picture** (its symbol on its colour, Guest a
  question mark on grey) sits at the pill's left; a tap opens Profiles.
- **Profiles:** a sheet listing the profiles and Guest, the active one
  checked; a tap sends `profile`. A profile with a PIN then gets the TV's
  pad, and the **PIN sheet** opens by itself while the state carries
  `pin`: the profile's name, what the pad asks (the PIN, a new PIN, the
  new PIN again), four dots from `digits`, the wrong-PIN or wait line, the
  keys 0 to 9 and Delete Last Digit, and Cancel. Each key sends one `pin`
  message; closing the sheet cancels the pad on the TV. The pad replaces
  any other sheet. A switch shows "Switched to Kids" as a notice. Under
  the active profile, Back Up This Profile… and Restore… open their sheets
  ([Backup and Restore](#backup-and-restore)); Guest has neither. Each
  profile's "…" has Edit…, Copy Into Another… and Delete…, and Add
  Profile… ends the list ([Profiles on the phone](#profiles-on-the-phone)).
- **Bottom:** a mode bar, Pointer, Scroll, Type, Tabs and Media (C's
  frame); each mode fills the screen. A red dot marks Type while the TV
  asks for text and Media while something plays, and a new prompt
  switches to Type.
- **Scroll at Screen Edges** (the profile's input setting, on by
  default, shared with the Siri Remote): the TV turns the phone's pointer
  moves that push the pointer against an edge into scrolling that way, as
  the remote's resting finger does (`EdgePush` in BrowserCore). The pushes
  add up, so the page scrolls faster the further the pointer is pushed
  past the edge, up to the remote's edge speed; a move away from the edge,
  or 0.3 s without a push, stops it. The phone sends moves only while its
  finger moves, so a finger resting on the phone stops the page where a
  resting finger on the remote would not. Nothing changes on the phone.
- **Pointer:** the trackpad (one finger moves, a tap clicks, a second tap
  within 300 ms double-clicks, two fingers scroll), with directions A and
  B's scroll strip on its right edge for one-handed use (owner,
  2026-11-08): one finger dragged along it scrolls the page. The strip is
  44 points wide and the whole height; a drag that starts on it never
  moves the pointer (its events stop there, and the pad counts only the
  fingers that started on the pad itself), and `e2e-secure.mts` checks
  that. While the TV shows a screen without the pointer, the screen list
  takes the trackpad's place (title, the line under it, value; the TV's
  focus as a tint, a selected choice as a check, destructive buttons last
  and in red, dimmed rows with a dashed edge). On a computer (the page's
  main pointer hovers and is precise; C39, 2026-12-18) the pad follows
  the mouse: moving over it moves the TV's pointer, a click clicks, the
  wheel scrolls, and the hint says so. Capture Mouse, at the pad's lower
  left, takes the mouse with Pointer Lock: the page's own pointer stops
  and every move goes to the TV, until Esc
  ([research](research/2026-12-18-desktop-mouse-mode.md)). Under both,
  A's round Back, Menu, Home and Select, in four equal columns; a long
  label wraps into two balanced lines and hyphenates in the page's
  language rather than widen its column.
- **Scroll:** a one-finger scroll surface, Page Up and Page Down (one
  scroll command of 500 points each, the most one carries; the protocol
  has no page step), and Zoom Out, the zoom level, Zoom In and Fit to
  Width (with its label beside the icon, owner 2026-11-08).
- **Type:** the TV's prompt when it asks (a password field for a secure
  one; Fill and Fill and Go), an address or search with Open and Open in
  New Tab, and the favorites. The TV's search screen counts as a prompt
  ("The TV asks for a search or website"): Fill puts the text in its
  field, where the TV's suggestions follow it, and Fill and Go searches
  or opens it as Return on the TV would. The state marks it `search`, with
  no title and never what the field holds. Before 2026-12-18 the screen
  said to type on the phone while the phone showed only its own address
  box
  ([C61](roadmap/candidates/c61-phone-types-into-tv-search.md)).
- **The favorites are the start page's:** the ones its shelf shows (the
  first two rows, `StartPageShelf.shownFavorites`), in its order, each with
  the tile's title and the tile the TV draws without an icon: the letter
  and colour of `SiteMonogram`, black or white as on the TV, or the globe
  for an address. The TV sends the tile, so the phone has no colours of its
  own to drift. The whole list is in the Library's Favorites.
- **The address field works as Safari's address bar on the iPhone**
  (owner, 2026-11-15). While it is empty it shows the site on the TV
  (`example.com`) where it would show "Address or search". A tap puts the
  page's whole address in it, selected, so typing replaces it and a second
  tap places the cursor to edit it; ✕ (Clear Text) empties it. Open loads
  the result in the tab on screen, Open in New Tab in a new one. An address
  filled in and left as it was follows the next page the TV opens; one
  being edited is kept. The address is the state's `page`, which the TV
  already sends: the protocol is unchanged.
- **A private tab's address never reaches the phone.** The TV sends no
  `page` while a private tab is on screen, so the pill says "Private tab"
  without its title, and the address field shows "Address or search" and
  fills nothing. The address follows the same rule as the title: no
  separate choice for it (decided 2026-11-15, when the field began to
  fill). While a profile waits for its PIN there is no `page` either.
- **Tabs:** the TV's normal tabs (select, close), a page's pop-up window
  among them as a tab of its own, each with the same tile
  its site's favourite has: the TV sends the letter, colour and ink of
  `SiteMonogram`, the globe for an address, and nothing for a tab on the
  start page, which gets the house the TV's sidebar draws (the phone's own
  eight colours went on 2026-12-17). New Tab, Tab History and
  Library, a sheet with the profile's favourites, bookmarks, history and
  website settings ([The Library on the phone](#the-library-on-the-phone)).
- **Media:** Now Playing: the seek bar, back and forward 10 s, and
  play/pause (held: the toolbar with the media playing); below it, Add
  Subtitles… and the phone's subtitle file
  ([Subtitles from the phone](#subtitles-from-the-phone)).

React Aria Components gives the sheets and alerts (focus kept inside,
Escape and a tap outside close), the pickers and switches of This Site,
the text fields and the mode bar (a tab list). Icons are Lucide's. The
glass is plain CSS (`backdrop-filter: blur() saturate()`, never `url()`,
which Safari does not draw), light and dark with the system, solid under
Reduce Transparency, and the page lays itself out inside the safe areas
(`viewport-fit=cover`, `env(safe-area-inset-*)`). Text follows the
iPhone's text size. A small store around `window.tvRemote`
(`src/store.ts`) holds the connection's status, the TV's last state and
when it came (the playhead moves on from it), the last notice and the
Home Screen address; components read it with `useSyncExternalStore`.
Every string is in English (`src/strings.ts`) and in each other language of
the app (`src/languages/<lang>.ts`, with the app's terms; the loader's in
`Loader/src/languages`); the loader picks the phone's with `pickLanguage`
(`Loader/src/language.ts`, [`localization.md`](localization.md)). The
panel holds no table: it reads the one the loader took from the bundle
(`tvRemote.strings`), and shows each string as text, never as markup
(`PanelStringsTests`).

**Build.** `mise run loader` installs the panel's packages from
`PhonePanel/bun.lock` (`--frozen-lockfile`) and builds `src/main.tsx`
into `Panel/app.js` and `src/panel.css` into `Panel/app.css` with
`Bun.build` (minified, one IIFE, `process.env.NODE_ENV` set to
`production`: without it Bun bundles React's development build, about
200 KB more; the build fails if it finds that build). Each language's
table goes to `Panel/strings/<lang>.json`, and the build fails if a
sentence of one is in `app.js`. `Panel/panel.html`
is `<div id="root">`. `lint:loader` fails when the built files differ
from a fresh build, `lint:ts` type-checks the panel with `bun check`, and
`PanelStringsTests` checks that every setting, word value and notice code
the TV sends has a string. Sizes on 2026-12-03: app.js 780 KB (223 KB
gzipped), app.css 27 KB, and one table of 34 to 62 KB; the TV sends them
once per page load, about 0.85 MB in all. With every table inside it,
app.js was 1.27 MB.

**Dependencies** (`PhonePanel/package.json`, exact versions;
`PhonePanel/bunfig.toml` refuses a release younger than seven days and
runs no install scripts): react and react-dom, react-aria-components,
lucide-react, and the types @types/react and @types/react-dom. With their
dependencies, 20 packages. The versions, and what was read of each update,
are in [the dependency note](research/2026-12-08-dependencies.md). Read
before they came in (2026-11-08): no install scripts, no
network, `eval` or storage access in any of them; react, react-dom and
lucide-react carry npm provenance pointing at their release tags, and
react-aria-components' published sourcemaps match its release tag file
for file. Licences in [`THIRD_PARTY_NOTICES.md`](../THIRD_PARTY_NOTICES.md).

## Protocol

| Request | Answer |
| --- | --- |
| `GET /`, `/nacl.js` | The loader and the box it needs on the TV's copy: the same for everyone, no secrets in them. `Cache-Control: no-store`, `X-Frame-Options: DENY`, `Referrer-Policy: no-referrer`, and for the loader the CSP above and the browser's mark (Pairing, step 8). |
| `GET /ws` with `Sec-WebSocket-Protocol: tvremote.v2, tvremote.token.<token>` | The WebSocket. The token travels as a protocol name because a browser cannot add other headers to a WebSocket, and a query string would put it in the address. A token the TV knows (the code's or a phone's) opens it; any other gets the socket and a close with 4401 at once, no hello, and counts as a failed pairing, so a removed phone's loader forgets its credential instead of retrying; a used code gets 4410 the same way. No token, two tokens or a v1 protocol: 401. |
| anything else | 404, or 405 for any method but GET. |

Every WebSocket message, both ways, is a binary frame: a fresh random
24-byte nonce, then `nacl.secretbox` of a JSON object under the key.

- The TV's first message is `{"t":"hello","ch":<16 random bytes>}`, a
  challenge made for this connection, with `"enrol": true` when the token
  was the code's.
- Every phone message carries `ch` (that challenge) and `n`, a counter
  that must rise. A message recorded on another connection has the wrong
  challenge; one replayed on its own connection has a used counter. Both
  are dropped. No command has a field of its own named `ch` or `n`. A message that does not open (a wrong key) closes the
  socket with 1008 and counts as a failed pairing.
- The TV's messages carry their own rising `n`; the panel drops an old one.
- While the secure transport runs, the hello also carries
  `"secure": {"port", "certs"}`, for tools (`e2e-secure.mts`); the loader
  does not use it.

### The secure transport

WebTransport over HTTP/3 on the UDP port, written here on Network
framework's QUIC (`QUICListener`); HTTP/3, QPACK (static table only) and
WebTransport framing are ours (`WebTransport/`), from the prototype of
2026-11-08 ([research note](research/2026-11-08-webtransport-remote.md)),
which records what each browser needs. The TV accepts an extended
CONNECT only if:

- its `Origin` is exactly the origin of the configured public loader
  (`LoaderOrigin`; a test origin comes from `-WBRemoteLoaderURL`);
- its `:authority` is one of the TV's own `host:port` names, as for HTTP;
- its path is `/tvremote/v1`;
- the address is within the request limit and not locked out.

The session's first bidirectional stream carries the messages: a 4-byte
big-endian length, then a JSON object. Authentication takes four
messages, the first three within 10 s (`SecureAuth`; [design
note](design/2026-11-16-loader-transport-security.md), S5 and M2):

1. The phone: `{"t":"auth","v":2,"token":<token>}`. The token only names
   the secret: Home mode sends it in the clear, so it opens nothing here.
2. The TV, for a token it knows: `{"t":"challenge","ch":<32 random
   bytes>}`, one per session.
3. The phone: `{"t":"proof","certs":[the hashes it pinned],"mac","nonce"}`,
   the MAC being HMAC-SHA-256 under the proof key over `tvremote/v2/proof`,
   a newline, the challenge and the hashes joined by commas, and the nonce
   32 random bytes for this session.
4. The TV: `{"t":"hello","v":2,"certs":[in use, next],"mac"}`, with
   `"enrol": true` for a code's. Its MAC is HMAC-SHA-256 under the same
   proof key over `tvremote/v2/hello`, a newline, the challenge, the
   phone's nonce and the hashes it names joined by commas.

The TV accepts the proof once. A wrong one, someone holding only the
token, counts as a failed pairing and ends with 4401. A right one over a
hash that is not one of the TV's certificates (in use, next, or one of the
last eight it retired), or over more than four, means the phone's TLS may
have ended at someone else, who relays the TV's challenge: a failed
pairing, closed with 4409, and the loader keeps its pairing and asks for a
new scan. A token the TV
does not know, or a v1 `auth`, counts as a failed pairing at step 1; the TV
answers `{"t":"close","code":4401}`, and half a second later ends the
stream and closes the session (WebKit drops unread stream bytes when a
session closes, and dropped the message when the stream's end came with
it after an earlier message), and the loader forgets the pairing. A used code ends the
same way with 4410, and a refused enrolment with 4429.

The loader opens the session only when the hello's MAC checks out: a
certificate it pinned proves the TV only while the pin came from the TV,
and a link can name any. Without the proof it ends the session as for
4409. Until then it reads only the challenge, the hello and a refusal
([design note](design/2026-11-16-loader-transport-security.md#what-the-loader-reads-before-the-tv-proves-itself),
`PRE_PROOF` in `Loader/src/pairing.ts`). It then stores the hello's hashes
with the time (`provenAt`). After that the messages are the commands and
the state below, with no `ch` or `n`: TLS already ties them to this
session. `{"t":"certs"}` announces a new next certificate, and the loader
stores it as the hello's.

Limits: 4 QUIC connections, one session each, 4 secure phones; 32 open
streams, 4 KB control frames, 8 KB header frames and 8 KB of decoded
headers per connection; 16 KB messages; 240 messages per phone (120 a
second refill); 45 s without a message closes a session, as for the
WebSocket. A connection that breaks a limit is closed with an HTTP/3
error.

Phone to TV (`t`), over either transport:

| `t` | Fields | Does |
| --- | --- | --- |
| `enrol` | `name` (at most 40 characters kept; control characters become spaces), `os`, `browser`, `home` (the Home Screen copy), `pk` on the TV's own page | only from a session opened with a code, a typed code or a transfer secret: answered with `enrolled` and the phone's credential (Pairing, step 5), sealed to `pk` when there is one; a typed code first gets `pending` and waits for Allow ([The typed code](#the-typed-code)) |
| `name` | `name` (at most 40 characters) | only from a paired phone: the name the TV lists it by ([Paired phones](#paired-phones)) |
| `transfer` | | only from a paired phone: a one-time transfer secret for its Home Screen copy ([Add to Home Screen](#add-to-home-screen)) |
| `bundle` | `lang` | the panel's three files and that language's table as the build wrote it, as `{"t":"bundle","v":2,"html","css","js","lang","strings"}`; a language the TV has no table for, or none, gets English's |
| `m` | `dx`, `dy` (points, clamped to ±500) | moves the pointer, as a swipe on the Siri Remote does |
| `s` | `dx`, `dy` | scrolls what is under the anchor, else the page (times the Scroll Speed setting; [`engine.md`](engine.md#scrolling-what-is-under-the-pointer)) |
| `c` | | a click under the pointer (`detail` 1) |
| `d` | | the second click of a double click (`detail` 2) |
| `open` | `text`, `newTab`, `library` | an address or a search, in the tab on screen or a new one; the TV's sidebar and toolbar close over it, as for a page chosen on the TV. An address is listed on the start page's From Your Phone once it has opened, unless `library` is true: the Library's pages are the TV's own |
| `open` | `share: true`, `text`, `newTab` (default true) | a link from Open on TV: only an `http` or `https` address; answered with a notice ([Shared links](#shared-links)) |
| `type` | `text`, `submit` | fills the TV's open text prompt or search screen; `submit` presses its Go button, or Return on the search screen |
| `tab` | `op`: `select`, `close` with `id`; `new` | tab list actions, normal tabs only |
| `fav` | `id` | opens a favorite in the tab on screen |
| `fav` | `op`: `add`; `rename` with `id` and `title` (1 to 200 characters once white space is collapsed); `move` with `id` and `to` (0 to 10,000, a place among the favourites); `delete` with `id` | changes the active profile's favourites ([Bookmarks on the phone](#bookmarks-on-the-phone)); the panel sends `add` and `move`, the Library's Edit and Delete replaced `rename` and `delete` |
| `lib` | `op`: `bookmarks`; `history` with `q` (the search, may be empty), `from` (0 to 1,000,000) and `count` (1 to 500, default 50); `websites` | reads one of the Library's lists, answered to this phone only ([The Library on the phone](#the-library-on-the-phone)) |
| `bm` | `op`: `add` with `url`, `title` (may be empty) and `fav`; `edit` with `id` and one or more of `title`, `url` and, for a favourite, `app` (Always Open as App): only what the phone changed, as a field left out stays as the TV has it; `delete` with `ids`; `favorite` with `ids` and `on`; `sort`; `deleteAll` with `scope` (`favorites` or `all`) | changes the bookmarks; `ids` holds 1 to 300 ids, applied together |
| `hist` | `op`: `delete` with `ids`; `site` with `id` (an entry of the site); `clear` with `range` (`hour`, `today`, `yesterday`, `all`) | deletes from the profile's history |
| `web` | `op: reset` with `sites` (1 to 200), or with `site` and `kind` (a `WebsiteSettingsIndex.Kind` name) | resets whole sites, or one setting of one site |
| `set` | `op`: `get`; `set` with `id` (at most 64 ASCII letters, digits, `.`, `-`, `_`) and `value` (a JSON boolean for a switch, else a string of one line) | reads the settings' description for this phone only, or changes one setting ([Settings on the phone](#settings-on-the-phone)) |
| `engine` | `op`: `add` with `name`, `url` (with `%s`) and `keyword` (may be left out); `edit` with `id` and one or more of `keyword` and, for a custom engine, `name` and `url`: only what the phone changed; `delete` with `id` | edits the active profile's search engines |
| `import` | `id` (1 to 32 letters, digits, `-`, `_`), `seq` (from 0), `data`, `last` | one part of a bookmark file; the server puts the parts together |
| `import` | `id`, `op`: `add` or `cancel` | adds what the preview of that file listed, or forgets the file |
| `export` | | the active profile's bookmarks as a bookmark file, for this phone only |
| `backup` | `op`: `info` | what each section of the active profile holds ([Backup and Restore](#backup-and-restore)) |
| `backup` | `op`: `make`, `id`, `sections` (1 to 16 names) | a backup file of those sections, for this phone only, in parts |
| `restore` | `id`, `seq` (from 0), `data`, `last` | one part of a backup file to restore; the server puts the parts together |
| `restore` | `id`, `op`: `apply` with `sections` and `mode` (`merge` or `replace`), or `cancel` | restores those sections of the previewed file, or forgets it |
| `media` | `op`: `toggle`, `skip` with `by`, `seek` with `to`; `play` with `url` | the native player, or else the page's main video; `play` opens `url` in the native player ([Play Stream Address](#play-stream-address)) |
| `diag` | `op`: `get` with `id`; `clear` | the diagnostics log for this phone only, or Clear Log ([Diagnostics on the phone](#diagnostics-on-the-phone)) |
| `btn` | `b`: `back`, `menu`, `home`, `select`, `history`, `menuhold` | the Siri Remote's buttons, held Back and held Play/Pause (below) |
| `zoom` | `op`: `out`, `in`, `reset` | Smaller, Larger and the zoom level of the page menu's Zoom row |
| `site` | `key` and `value` (a choice, or null for Default) | one of This Site's choices for the page's site (below) |
| `site` | `op`: `fit`, `clear`, `reset`, `home` | Fit to Width, Clear Site Data, Reset This Site (the panel asks first for these two), Set as Home Page |
| `ctl` | `id`, `i` | presses control `i` of the listed screen `id` (below) |
| `profile` | `id` (`default`, `guest` or 8 hex digits) | switches profile ([Profiles](#profiles)) |
| `pin` | `digit` (0–9), or `delete: true`, or `cancel: true`; exactly one | one key of the PIN pad on the TV, only while one is up |
| `prof` | `op`: `add` with `name`, `symbol` and `color`; `edit` with `id` and one or more of `name`, `symbol`, `color`; `delete` with `id`; `preview` with `from` and `to`; `copy` with `from`, `to`, `sections` (1 to 16 names) and `mode` (`merge` or `replace`); `unlock` with `id` and `pin` (four ASCII digits, or a pattern of 4 to 6 of `U`, `D`, `L` and `R`) | manages profiles ([Profiles on the phone](#profiles-on-the-phone)) |
| `k` | `p` (a whole number, 0 to 2³⁰; may be left out) | keepalive, every 15 s; with `p`, the TV answers `{"t":"k","p":…}` with the same number to this phone at once, for the round trip in This phone |
| `ui` | `all` | agent access only: what is on screen, as text (below) |
| `press` | `id` or `label`, `index`, `settle` | agent access only: activates that element |
| `key` | `key`: `playpause`, `menu`, `tap`; `settle` | agent access only: Play/Pause (the toolbar since design stage 6a), closes the panel on top, or a clickpad tap as Tap to Click takes it (the error says why one did nothing) |
| `vision` | `level` (`accurate`, the default, or `fast`), `width` (64 to 3,840 points; the page's own width by default) | agent access only: reads the current page's text with Vision and answers, in `result`, what it cost and each line with its box in screen points ([research](research/2026-11-16-vision-smart-focus.md)); refused in a private tab, and answers `locked` while a profile waits for its PIN (the page is behind the picker) |

An edit of a record the TV keeps (`bm`, `engine` and `prof` with `op:
edit`) names only the fields the phone changed; the TV keeps every field
it leaves out. The phone's editor starts from its copy of the record,
which can be older than the TV's: the TV sends a list again a moment after
it changed, and another phone or the TV may change the record while the
editor is open. The phone shows its own edit in its copy at once, until
the TV's list shows it (`edits.ts`; [the
bug](bugs/2026-12-18-phone-edit-sends-stale-bookmark.md)). A site's CSS
(`addons` with `op: css`) is one text, sent whole, and shows at once the
same way.

The iPhone's own Apple TV keyboard does not go through this server; it is
tvOS's remote text session (see `testing.md`, Typing from the iPhone
keyboard).

TV to phone: `state` (This Network's choice as `network`, `home` or
`shared`; the page on screen, the normal tabs, favorites, an
open prompt, Now Playing, `site` for This Site, `screen` for the screen
list, `profile`, `profiles` and `pin` for [Profiles](#profiles), and
`library` for [the Library](#the-library-on-the-phone), `settings` for
[Settings](#settings-on-the-phone)), and
`notice` with a code when a command could not run (`no-prompt`,
`tab-gone`, `favorite-gone`, `no-media`, `busy`, `no-page`, `no-site`,
`dimmed`, `screen-changed`, `disabled`, `not-pressed`, `nothing-focused`,
`clear-unsupported`, `locked`, `profile-gone`, `bookmarks-full`,
`guest-bookmarks`, `guest-backup`, for profiles `guest-profiles`,
`profile-default`, `copy-same`, `profiles-full`, `profile-name-empty`,
`profile-name-taken`, `profile-invalid`, `copy-sections`, for the Library `bookmark-gone`, `bookmark-exists`,
`bookmark-invalid`, `history-gone`, `site-gone`, `guest-library`, for
Settings `setting-gone`, `setting-invalid`, `guest-settings` and
`engine-` with a `SearchEngines.Refusal` (`engine-scheme`,
`engine-keyword-taken`…), and for
a shared link `share-rejected`, `share-timeout`, `share-invalid`) or,
with `warn: false`, when it finished (`cleared`, `reset`, `home-set`,
`favorite-added`, `favorite-exists`, `bookmark-added`, `history-cleared`,
`websites-reset`, `engine-added`, `diag-cleared`, `profile-added`,
`profile-saved`, `profile-deleted`, `profile-copied`, and `opened` for a
shared link).
`k` with `p` answers a keepalive that carried one, to that phone only.
`sent` goes to every phone that may see the active profile when the TV's
Share menu sends a page ([Send to Phone](#send-to-phone)). To the phone that
asked: `import` (a bookmark file's `preview`, `done` or `failed`),
`export` (the file), `lib` (one of the Library's lists), `set` (the
settings' description), `backup`
(`info`, `ready` and `part`s, or `failed`), `restore` (`preview`,
`done` or `failed`), `diag` (`ready` and `part`s) and `prof` (`pin`,
`unlocked`, `preview`, `copied`).
With agent access, `ui` answers `ui`, `press`, `key` and `vision`: `text`, and
`result` or `error`. The answer to a press or key describes the screen 1.5 s
later, once focus has settled; `settle` (0 to 1.5) asks for less. The e2e
scripts send `settle: 0` and then read the screen with `ui` until what they
expect is there.

The server adds up the moves and scrolls that arrive between two hops to
the main thread, keeping their order with the other commands. Only those
that go the same way on both axes add up (`RemoteCommand.merged`): the
pointer stops at the screen's edge and Scroll at Screen Edges reads each
move's direction, so a push past the bottom edge and the move back up,
queued behind a busy main thread, once summed to a push that kept the page
scrolling ([bug](bugs/2026-11-15-edge-scroll-keeps-going.md)). The panel
sends at most one move and one scroll per animation frame, as whole
points, and keeps the fraction for the next frame (Nebula rounded each
frame's sum, so slow moves were lost). Moves and scrolls together keep
to 100 messages a second (`RATE` in `motion.ts`): a frame that finds the
budget spent keeps adding up and sends on a later frame, so the pointer
gets fewer, larger moves and none is dropped by the TV's 120 a second.
A click or a button sends what waits first, whatever the budget
(`motion.test.mts`). A tap is under 200 ms and 10 px; a mouse press on a
computer clicks however long it is held; a second tap within 300 ms
sends `d`. Two fingers scroll. The playhead is
sent only when the phone's own estimate would be off by more than a
second (a pause, a seek, a new rate); the panel moves it on in between.
The loader reconnects with a jittered backoff from 0.5 s to 10 s; the TV
closes a socket or session that has been silent for 45 s.

### Profiles

A paired phone drives whichever profile is active and can switch
([`design/profiles.md`](design/profiles.md#paired-phones), option A). The
state carries:

```json
"profile": {"id": "0a1b2c3d", "name": "Kids", "symbol": "star.fill", "color": "#B3261E"},
"profiles": [
  {"id": "default", "name": "Me", "symbol": "person.fill", "color": "#1F5FBF"},
  {"id": "0a1b2c3d", "name": "Kids", "symbol": "star.fill", "color": "#B3261E"},
  {"id": "guest", "name": "Guest", "guest": true}
],
"pin": {"profile": "Kids", "digits": 2, "step": "current", "msg": "wrong"}
```

`symbol` is one of the TV's twelve SF Symbols names, `color` one of its
eight colours; Guest has neither and comes last, named in the TV's
language. Nothing says whether a profile has a PIN (`ProfilesRemoteTests`
holds the keys). `pin` is there only while the TV shows its PIN pad
(`PinPadModel.active`): `step` is `current` (the profile's PIN), `new` or
`confirm` (a new PIN in Edit Profile), and `msg`, when present, `wrong`,
`mismatch` or `wait` (the phone gets no countdown; the line goes when the
wait ends). The digits stay on the TV. Each key and each change of the
pad sends a new state.

`{"t":"profile","id":"…"}` does what a card of the picker does. A profile
without a PIN, or Guest, opens at once; one with a PIN shows the TV's pad
(purpose unlock) over whatever is on screen, and the phone then sees
`pin` and types on it. The right PIN opens the profile; a wrong one
counts against the same attempts and waits as on the TV. Neither path
answers anything, so the phone learns of a PIN only from the pad itself;
the refusals come before the profile is looked at (`busy` while a switch
runs or a pad is already up) or do not depend on it (`profile-gone` for
an id the TV does not have). The active profile asks for nothing unless
it is locked. While a switch runs, every other command that would act
answers `busy` too: it would act in the profile being left
([bug](bugs/2026-12-23-command-during-a-switch-opens-in-the-old-profile.md)).
While "Who's browsing?" or a profile's PIN pad is up, what would close it
answers `busy` as well: Open, New Tab, a favorite, Home, Tab History, a
shared link, an install sheet, an extension's page, a restore and a copy
into the open profile
([bug](bugs/2026-12-24-phone-open-closes-the-profile-picker.md)). Back
still closes it, as Menu does on the TV.

`{"t":"pin","digit":7}`, `{"t":"pin","dir":"U"}` (a pattern's step: `U`,
`D`, `L` or `R`), `{"t":"pin","delete":true}` and
`{"t":"pin","cancel":true}` act on the pad on screen and do nothing
without one. A pad for a direction pattern carries `"kind":"pattern"` and
`"of"` (its length, 4 to 6) in `pin`; digits do nothing on it, and steps
nothing on a PIN's pad ([`design/profiles.md`](design/profiles.md#the-pattern)). The phone's Back over a pad cancels it, as Menu does on the
TV.

A switch replaces the browser; the phones stay connected, the screen list
follows the new browser, and the next state carries the new profile's
tabs and page.

**Locked.** While a profile is locked behind its PIN (the picker over its
pages after Lock After), the state carries no page, tabs, favorites,
prompt, Now Playing or This Site, only the profiles, the screen list (the
picker) and `pin`. The phone may then only switch, type on the pad, press
a listed control (the picker's cards) and Select; anything else answers
`locked` (pointer strokes are dropped without a notice). Back and Home
would close the picker and leave the pages open without the PIN, so they
are refused too.

**Each phone session is locked to a profile with a PIN** (owner,
2026-11-08: a paired phone is not the profile's owner). While the active
profile has a PIN, every phone session starts locked, even with the TV
itself unlocked and in use (`SessionLocks` in BrowserRemote, kept by the
server per session). A PIN typed at the TV never opens a phone, so
switching on the TV to a profile with a PIN means typing it again on each
phone. That is the owner's choice (2026-12-17), made after one night in
which a phone rode on the TV's unlock (`c6b49d8d`, reverted): the PIN
typed once let another person's paired phone, out of sight, read the
profile's tabs, history and bookmarks and save an unencrypted backup of
them for as long as the TV stayed unlocked.

- A locked session gets only `{"phoneLocked": true, "profile": …,
  "pin": {"profile": "Kids", "digits": n, "step": "current", "msg": …}}`:
  no page, tabs, favorites, prompt, Now Playing, This Site, screen list
  or list of profiles. A plain broadcast never reaches it.
- Every command but a PIN key and the keepalive answers `locked` (pointer
  strokes are dropped without a notice), agent access included; the test
  phone of a launch with `-WBPhoneRemoteSessionUnlocked YES` skips the
  lock.
- Its `pin` keys go to that session's own pad on the TV (the server turns
  them into `sessionPIN`), never the TV's pad. The fourth digit checks the
  PIN with the same attempt count and waits as the TV's pad (`ProfilePIN`,
  the Keychain); the right PIN unlocks that session. When the TV itself
  waits for that profile's PIN (its locked picker, or its pad for that
  profile), the right PIN unlocks the TV too, so nobody types it twice
  (2026-11-15; `PhoneRemote.unlockTV`). A TV pad for another profile is
  someone at the TV choosing another card: it stays, and the TV stays
  locked. Other sessions, of the same phone or another, stay locked until
  they type it. The digits never leave the TV.
- Switching to a profile with a PIN, a new PIN on the open profile, Lock
  After and the TV's sleep lock every session again. The phone that
  switched by typing the profile's PIN on the TV's pad itself stays
  unlocked: only when it typed every digit of the entry that was right
  (`PinEntryTypists`, `PinPadModel.rightEntryPhone`). A PIN typed at the TV,
  or one the phone typed only part of, unlocks the TV and no phone; before
  2026-11-15 a count of the phone's digits since its request was enough, so
  four wrong ones and the right PIN at the TV unlocked it too
  ([bug](bugs/2026-11-15-tv-pin-unlocks-asking-phone.md)). A profile without
  a PIN, and Guest, need no unlocking. A new
  session (the panel reopened, the app back from the background) starts
  locked.
- The lock is checked twice: when a message arrives, and again just before
  the app runs its command on the main thread. A command that waited while
  its session locked (a switch, Lock After) answers `locked` and does not
  run (`RemoteServer.enqueue`, `SessionLocks.runsWhileLocked`;
  [bug](bugs/2026-11-15-command-runs-after-session-locked.md)).
- The panel shows a lock screen with the profile's picture and the pad
  instead of its modes. "This phone unlocks Kids" without the PIN
  (option C) is a later step.

### Profiles on the phone

Roadmap step 11, item 8 (owner, 2026-11-10): the Profiles sheet creates,
edits, deletes and copies profiles, which takes many presses with a Siri
Remote. `PhoneProfiles` in the app; who may do what is `ProfileManagement`
in BrowserCore, and a copy is `ProfileCopy`.

- **Add Profile…** (dimmed with five profiles, the TV's limit): a name (20
  characters, unique ignoring case, as on the TV), one of the TV editor's
  twelve symbols and eight colours (`ProfileAvatar`; `PanelStringsTests`
  holds the panel's lists to the TV's), the first unused colour chosen.
  The new profile comes last and is not opened.
- **Edit…** renames the profile and changes its picture; the default
  profile can be renamed too.
- **Delete…**, after a question, deletes it as Settings > Profiles does
  (`ProfileActions.delete`); deleting the active profile opens the default
  profile first, as on the TV, behind the TV's locked picker when the
  default profile has a PIN (every phone session locks again then). The default profile cannot be deleted
  (`profile-default`).
- **Copy Into Another…** picks the profile to write into, then asks
  `{"t":"prof","op":"preview","from","to"}`; the TV answers this phone with
  `{"t":"prof","op":"preview","from","to","sections":[{"id","on","source",
  "here","merge","replace"}]}`, the counts a restore's preview gives
  ([Backup and Restore](#backup-and-restore)). The sheet lists the eight
  sections with switches (the Back Up sheet's defaults: tabs, history and
  videos off), Merge (chosen) and Replace, each section's effect, and what
  a copy leaves out. Copy asks once and sends `copy`; the TV answers
  `{"t":"prof","op":"copied","from","to","mode","sections":[{"id","report"}]}`.
  Copying into the active profile reopens it, as a restore does (its
  private tabs close), and the TV shows "Copied from Kids"; into another
  profile it writes while that profile stays closed, and the TV stays where
  it is. What a copy takes and leaves out: [`storage.md`](storage.md#copying-a-profile).
- **The PIN first.** Any of these on a profile with a PIN (an edit, a
  delete, a copy from it or into it, a preview) answers
  `{"t":"prof","op":"pin","id"}` until this session has typed that
  profile's PIN, even when it is the active profile and the session is
  unlocked to use it: unlocked to use is not unlocked to change. The panel
  then opens its own pad for that profile, keeps the four digits until the
  fourth and sends `{"t":"prof","op":"unlock","id","pin"}` once. For a
  profile locked with a pattern the `pin` answer adds `"kind":"pattern"`
  and `"of"` (the length); the pad then shows four arrows and sends the
  steps as letters, `"pin":"ULDR"`, once the last one is entered. The TV
  checks it with `ProfilePIN`, the same attempt count and waits as its own
  pad; a wrong PIN answers `pin` with `msg: "wrong"`, a wait `msg: "wait"`,
  and the right one `{"t":"prof","op":"unlocked","id"}`, after which the
  panel sends the action again. The right PIN lets that session act on
  that profile for five minutes (`ProfileGrants`); a copy between two
  profiles with a PIN asks for the source's, then the target's. A new,
  changed or removed PIN, a switch to a profile with a PIN, Lock After and
  the TV's sleep end the grants. The phone learns that a profile has a PIN
  only by acting on it, as it does by switching to it; refusals come before
  the PIN and depend only on what the phone sees.
- **TV only:** setting, changing or removing a PIN, Ask at Launch and
  Lock After, as Settings on the phone decided.
- **Who may:** in Guest every `prof` answers `guest-profiles`, and nothing
  acts on Guest. A session locked to the active profile's PIN gets
  `locked` (`SessionLocks`), and so does every phone while the profile
  waits for its PIN on the TV; `busy` while a switch runs.
- The TV's Profiles screens show a change from the phone at once (they
  read `Profiles`), and the phone's list follows a change on the TV with
  the next state.
- The diagnostics log names profiles by place ("A phone added profile 3",
  "A phone copied profile 1 into profile 3 (merge): bookmarks added 10"),
  never by name.

## Shared links

Open on TV ([`design/open-on-tv.md`](design/open-on-tv.md)): an iOS
Shortcut hands the remote's page a link, and the page sends it as `open`
with `share: true`. The loader checks the link's key and time, keeps it
while the phone pairs or types a profile's PIN, and sends it once; the
panel shows how it went and offers This phone > Add Open on TV Shortcut.
The bundle carries the Shortcut's iCloud link (`shortcut`) when the build
names one (`OPEN_ON_TV_SHORTCUT_URL`).

- The TV opens only an `http` or `https` address with a host, at most
  2,048 characters, with no spaces (`SharedLink`); anything else gets
  `share-invalid` from the server and never reaches the app.
- `newTab` (the default) opens a new tab after the tab on screen, of the
  same kind: over a private tab, a private one. Otherwise the tab on
  screen. The native player answers `busy`, as for the Type screen's Open.
- Every shared link gets one notice: `opened`, `share-rejected`,
  `share-timeout`, `share-invalid` or `busy`.
- The page is listed on the start page's From Your Phone once it has opened in
  a normal tab ([`engine.md`](engine.md#the-start-page-launch-and-the-error-screen)).
- A link that opens without a question shows the toast "Opened a link from
  <phone name>".
- **Ask Before Opening Shared Links** (Settings > Phone Remote, off by
  default): each link waits for "Open a link from <phone>?" on the TV
  (`SharePromptView`), with the site from the TV's own reading of the
  address. Accept Once (focus at the start), Accept for a Day (that
  phone's links open without asking for 24 hours, `PairedPhone.sharesUntil`),
  Reject, and Reject and Remove Phone, which removes it as Settings' Remove
  does. Menu rejects; no answer in 30 s is `share-timeout`. Only the Siri
  Remote answers (`tvOnly.` identifiers); while it is open, phone commands
  other than the keepalive and shared links get `busy`.
- One question at a time; up to three more links wait, TV-wide
  (`ShareQueue`), and another gets `busy`. A link that waits 60 s in line
  gets `share-timeout`. The same link from the same phone joins the one
  waiting. Links wait behind "Allow a new phone?". A link that would open
  without a question gets `busy` while the TV asks one: opening it would
  close the question.
- Turning the setting off ends every phone's day; Ask Again ends one.
  Removing a phone drops its waiting links.
- The diagnostics log says what happened to each link, never the link,
  the site, the phone's name or its address.

## Bookmarks on the phone

Comparison candidates C31 and C38 (owner, 2026-11-09). The Library's
Favorites and Bookmarks pages ([next section](#the-library-on-the-phone))
hold the active profile's favourites and bookmark files. In Guest the
Library says Guest keeps no bookmarks, and the TV refuses every command
below with `guest-bookmarks`; opening a favourite still works. A session
locked to a profile's PIN gets none of it (`locked`, `SessionLocks`), and
nor does any phone while the profile waits for its PIN on the TV.

**Favourites.** Add the Page on the TV makes the page on screen a
favourite, first, as the TV's Favorite does (dimmed without a page; a
private tab's page is never added: the phone does not know it, and the TV
answers `no-page`). Each favourite's menu has Move to Top, Move Up and
Move Down, which send `fav move`; Edit and Delete are the Library's
(`bm`). Every edit names the favourite by its id, so a list the phone has
not refreshed yet changes nothing it did not mean: a gone id answers
`favorite-gone`. A move permutes the favourites among their own places in
the bookmarks (`FavoriteOrder`), so other bookmarks keep theirs. A renamed
favourite's tile shows the new title rather than the site's short name.
Each change is on the TV's start page at once and in the next state.

**Import.** Import… (on the Library's Bookmarks page) picks a file on the phone: a bookmark file exported
from Safari, Chrome, Firefox or Edge (the Netscape format), or a plain
list with one `URL name` per line. The phone leaves out `ICON` attributes
(a browser's export can carry every site's icon as a `data:` address),
refuses a file over 1 MB after that, and sends it in parts of at most
12 KB of JSON, pausing 0.6 s after every 50 parts to stay under the
message rate. The server puts the parts together (`BookmarkUploads`): in
order, at most 1 MB, at most 30 s between parts, one file per session and
two sessions at a time; a broken upload answers
`{"t":"import","op":"failed","id","code"}` once (`import-failed`,
`import-too-large`, `busy`) and never reaches the app. The app reads the
whole file (`BookmarkFile` in BrowserCore) and answers with a preview of
what it would add, changing nothing: `{"t":"import","op":"preview","id",
"favorites","bookmarks","duplicates","skipped","full"}`. Add sends `op:
add`; the TV merges the file again against the bookmarks as they are then
and answers `done` with the same counts. A preview waits five minutes, one
per session and two on the TV in all (the newest), and goes when its
session ends or the profile switches (`import-gone`, `PendingPreviews`).

- The TV keeps no folders. The links directly in the browser's bar folder
  become favourites: the folder marked `PERSONAL_TOOLBAR_FOLDER="true"`
  (Chrome, Firefox, Edge, this app's export), or Safari's Favorites, which
  its export does not mark (the first top-level folder of a file with
  Safari's Reading List, or one with Safari's name for Favorites in any
  of the twelve languages, `PageWords`). Links in folders under
  the bar, and all others, become bookmarks only. Every line of a list
  becomes a favourite.
- Only `http` and `https` addresses with a host, at most 2,048
  characters, come in; bookmarklets and the like count as `skipped`.
  Titles become one line of at most 200 characters (the site's name when
  empty). At most 5,000 links are read from a file.
- An address the profile has (by `URL.normalizedForComparison`, as the
  TV's Favorite compares), or one earlier in the file, counts as
  `duplicates` and is not added. New bookmarks go after the others, in
  the file's order.
- They are added while the bookmarks fit their share of the defaults
  budget, 10,000 and 304 KB ([`storage.md`](storage.md#the-keep-suites-shares));
  the rest count as `full` and the panel says "Skipped, storage full".
  Nothing saved is changed or dropped.

**Export.** Export asks for `{"t":"export"}`; the TV answers this phone
only with `{"t":"export","name":"bookmarks-<date>.html","data","count",
"favorites"}`: every bookmark of the profile in the Netscape format, the
favourites in a folder named Favorites (in the TV's language) marked as
the bar's, with each `ADD_DATE`. Save File saves it (a `download` link on
a `blob:` address), and Share hands it to the iPhone's share sheet where
the browser can share files. Read back by Import, it gives the same
bookmarks. JSON and a text list are not offered: the HTML file carries
all the TV keeps (title, address, favourite, date added).

The diagnostics log gets counts only: links read, added, already there,
without room; never an address or a title from a file.

## The Library on the phone

Tabs > Library (owner, 2026-11-10; branch `feat/phone-library`) is for
the edits that are slow or impossible with a Siri Remote: many items at
once, typed addresses, search. The sheet opens on a root list, Favorites,
Bookmarks, Save for Later, History, Websites, Settings and Add-ons, and each row pushes its page, with Back
in the sheet's header; it starts at the root each time it opens. The rows
are one list in `Library.tsx` (`PAGES`): a new row is one more entry.

**Reading.** The TV answers each read to the phone that asked, never in
the broadcast state: `{"t":"lib","op":"bookmarks","items":[{"id","title",
"url","fav","app"}]}` (every bookmark, in the TV's order; `app` is Open as
App), `{"t":"lib","op":
"saved","items":[{"id","title","url","read","at"}]}` (every page of Save for
Later, newest saved first; `at` is when it was saved), `{"t":"lib","op":
"history","q","from","more","items":[{"id","title","url","at"}]}` (`at`
in seconds since 1970) and `{"t":"lib","op":"websites","items":[{"site",
"set":[{"k","v"}]}]}`. The state carries `"library": {"bookmarks",
"saved","history","websites"}`, numbers that change when a list changes on the
TV, whoever changed it (the bookmarks' and history's revisions in
`LibraryStore`, a hash of the per-site lists); an open page asks for its
list again then, after a profile switch and when the connection comes
back. History asks again for as many entries as it shows (`count`, at
most 500). The numbers say nothing about what is in the lists; they are absent
in Guest and while the profile is locked.

**Who may.** Guest keeps no bookmarks, history or website settings: the
Library says so, and the TV answers `guest-bookmarks` to the bookmark
commands and `guest-library` to the others. A session locked to a
profile's PIN gets `locked` (`SessionLocks`), and so does every phone
while the profile waits for its PIN on the TV, as for the bookmark files.
Private tabs write no history, so they never appear.

**Favorites and Bookmarks.** The TV keeps no folders: a bookmark is a
favourite or it is not, and the Favorites page is the bookmarks marked
so, in the start page's order. Both pages search the list on the phone
(title and address, case and accents ignored; the list is whole, held to
the bookmarks' 304 KB share). Each row opens its page on the TV with a
tap; its menu has Open in New Tab, Edit…, Make Favorite or Remove from
Favorites, and Delete (after a question).

- **Add…** takes an address and a name. The TV reads the address as the
  address bar does: a full `http` or `https` address, or a host, which
  gets `https`; anything it would search for gets `bookmark-invalid`
  (`BookmarkBatch.address`). The new bookmark goes first, as the TV's
  Favorite puts one; an empty name becomes the site's. An address the
  profile has answers `bookmark-exists`, except that Add on Favorites
  makes a bookmark that is not a favourite one, in its place.
- **Edit…** changes the name and the address. The address stays unique
  among the bookmarks (`bookmark-exists`), and an edit that makes the
  bookmark larger must leave the bookmarks within their share
  (`bookmarks-full`). Another site drops the favourite's large icon; a
  new name replaces the site's short name on its tile. A favourite's Edit
  also has Always Open as App (C32): full screen in a tab of its own on
  the TV, without the toolbar.
- **Select** (both pages): Delete, after one question with the count;
  Make Favorite and Remove from Favorites. A bookmark keeps its place, so
  a new favourite takes the place among the favourites that its bookmark
  has.
- **Favorites only:** Add the Page on the TV; reorder by dragging (React
  Aria's drag and drop: a long press, then a drag, on touch; a drag handle
  for VoiceOver), with Move to Top, Move Up and Move Down in each row's
  menu as well, which send `fav move`; Sort A–Z, the favourites in their
  titles' order within their own places (`BookmarkBatch.sortingFavorites`,
  titles compared as Finder does); the other bookmarks keep theirs.
- **Delete All**, after a question: on Favorites every favourite and its
  bookmark, on Bookmarks every bookmark.
- **Bookmark files** (Import…, Export) are at the end of Bookmarks
  ([Bookmarks on the phone](#bookmarks-on-the-phone)).

An edit of many bookmarks is one command with their ids, at most 300
(about 12 KB, within the 16 KB a phone's message may hold); a larger
selection goes in commands of 300. The TV makes the change against the
bookmarks as they are (`BookmarkBatch` in BrowserCore), sets them once
(`LibraryStore.apply`) and saves at once, so the start page shows it at
once. Ids that are gone are left out; when none is left, `bookmark-gone`.

**Save for Later.** The profile's saved pages
([`storage.md`](storage.md#save-for-later)), whole, newest saved first,
searched on the phone as the bookmarks are; an unread page says Unread
under its title. A tap opens the page in the tab on screen and marks it
read, as opening it from the TV's list does; the row's menu has Open in
New Tab, Mark as Read or Mark as Unread, and Delete (after a question).
Show Unread hides the read pages. Select marks many as read or deletes
them (`{"t":"saved","op":"read","ids","on"}`, `{"t":"saved","op":"delete",
"ids"}`, at most 300 ids each, `LibraryCommand`); ids that are all gone
answer `saved-gone`. Pages are saved on the TV, from Share; the phone adds
none. Guest answers `guest-library`.

**History.** The profile's whole history, in the store. The TV searches
title and address (case and diacritics ignored, `BrowserStore.historyPage`)
and sends 50 entries at a time, newest first, with Show Older Pages for
the next 50; the phone groups them by day in its own time zone. A tap
opens the page in the tab on screen; the row's menu has Open in New Tab,
Delete and Delete All from the row's site (`hist site` names an entry;
the TV takes the site and its subdomains, `HistorySite`). Select deletes
many. Clear offers the Last Hour, Today, Today and Yesterday (the TV's
calendar days, `HistoryClearRange`) and All History, each after a
question.

- History keeps one record per page, with its latest visit, so a range
  takes the pages last visited in it, whole. It also takes the video
  positions and subtitle delays saved in it; deleting entries or a site
  takes their pages' positions and delays. The tabs' Back lists stay.
- All History is the TV's own Clear History, as in the History panel: the
  visits, Continue Watching, the subtitle delays, Recently Closed, the
  tabs' saved Back lists and every per-site list (`clearHistory()`), so
  Websites is empty after it. The question says so.
- Clear History On Exit empties history when the app goes to the
  background; the server stops then too, and the page asks again when it
  reconnects.
- With 5,000 visits on the Mac (`HistoryLibraryTests`, 2026-11-10), the
  store answered the first page in 1.2 ms, the page at entry 4,900 in
  1.1 ms and a search's second page in 4.4 ms; the test asserts what keeps
  it fast (the database filters, sorts and pages), not a duration. From a
  phone's WebSocket on the Mac to the app in the tvOS 27.2 simulator with
  3,003 visits (load average 26 to 97), a page of 50 came back in 31 to
  38 ms, the page from entry 2,950 the same, a search's first page in 35
  to 45 ms, and a search that matches nothing in 4 to 6 ms: the time is
  in sending 50 entries, not in finding them.

**Websites.** Every site of Settings > General > Website Settings
(`WebsiteSettings.items()`, the TV's own model): per-site zoom, This
Site's choices, ad blocking off, cookie banners not answered, tracking
parameters kept, and the hidden elements and site CSS. Each row says what
the site set, with the site's own value where there is one
(`WebsiteSettingsIndex.Kind.value(in:)`: `Dark Pages On`, `Page Zoom
125%`). A site's page lists each setting with Reset, and Reset Site:

- Reset on one setting (`web` with `site` and `kind`,
  `WebsiteSettings.reset(site:kind:)`) puts the field of the site's own
  record back to Default, forgets the site's zoom, turns a per-site switch
  back on for the site (and for the parent site it may come from, as This
  Site's switch does), or removes the site's rules.
- Reset Site, and Select's Reset Sites for many, are Website Settings'
  Remove (`WebsiteSettings.reset(site:)`), after a question.
- The open tabs then take the sites' settings as after Settings > Website
  Settings (`applySiteSettings`, no reload). A site no longer listed
  answers `site-gone`.

The diagnostics log gets counts only, never an address, a title or a
site. The panel grew from 510 KB to 722 KB (160 to 210 KB gzipped) with
the Library, 131 KB (28 KB gzipped) of it React Aria's drag and drop.

**Drag by touch** was tried in the iPhone 17 Pro simulator's Safari (iOS
27.2, 2026-11-10, touches from `axe`): a long press on a favourite, then
a drag down two rows, moved it there and the TV's favourites followed; a
swipe on the list scrolled it and moved nothing. A menu's choice runs
250 ms after the tap (`afterTap`): iOS sends the tap's click after the
menu closes, to whatever is under the finger, and the edit dialog it
opened at once took it (its focus jumped to the Name field, or it closed
again). A real iPhone is still to try ([device
checklist](device-checklist.md) 43).

## Backup and Restore

Profiles > Back Up This Profile… and Restore… (owner, 2026-11-10; what a
file holds and how a restore applies it: [`storage.md`](storage.md#backup)).
Guest has neither, and the TV refuses both there (`guest-backup`). A
session locked to a profile's PIN gets `locked` for each, and so does any
phone while the profile waits for its PIN on the TV, as for bookmarks.

**Back Up.** The sheet asks `{"t":"backup","op":"info"}` and lists the
eight sections with what the TV counts in each and the bytes it would
take: Settings, Bookmarks & Favorites, Website Settings, Block Lists and
Add-ons on; Open Tabs, History and Video Positions & Subtitle Delays off.
It says the file is not encrypted, says that it holds the profile's
history while History is on, and names what never goes in a file. Back Up
sends `{"t":"backup","op":"make","id","sections"}`; the TV answers this
phone only with `{"t":"backup","op":"ready","id","name","bytes","parts",
"sections","left"}` and then `{"t":"backup","op":"part","id","seq",
"data","last"}`, 256 K characters each (a message to the phone has no
16 KB limit, but small parts keep each one short). The panel joins them
and offers Save File (a `download` link on a `blob:` address) and Share,
through the same `FileReady` as the bookmark export. `left` names the
add-ons and the count of the oldest history pages left out to stay under
24 MB.

**Restore.** Choose a Backup File… picks a `.json` file; one over 24 MB is
refused on the phone. It goes as the bookmark import's parts do
(`{"t":"restore","id","seq","data","last"}`, at most 12 KB of JSON each,
pausing 0.6 s after every 50), and the server puts them together
(`BookmarkUploads` with `BackupTransfer.uploads`: 24 MB, in order, 30 s
between parts, one file per session and two sessions at a time, beside
any bookmark file); a broken upload answers `{"t":"restore","op":"failed",
"id","code"}` (`restore-failed`, `restore-too-large`, `busy`). The TV reads
the file and answers `failed` with `restore-broken`, `restore-foreign` or
`restore-newer`, or with `{"t":"restore","op":"preview","id","file":
{"build","created","profile"},"sections":[{"id","file","here","merge",
"replace"}]}`: per section what the file holds, what the profile holds,
and the counts each mode would give. The sheet shows the file's profile and
date, Merge (chosen) and Replace, and each section with a switch (all on)
and the chosen mode's effect. Restore asks once ("The TV writes the chosen
sections into Kids and opens it again. Its private tabs close.") and sends
`{"t":"restore","op":"apply","id","sections","mode"}`; the TV restores,
shows "Restored from a backup", and answers `{"t":"restore","op":"done",
"id","mode","sections":[{"id","report"}]}`, which the sheet lists. A
preview waits ten minutes, one per session and two on the TV in all (the
newest), and goes when its session ends or the profile switches
(`restore-gone`, `PendingPreviews`): a decoded file is up to 24 MB, and a
phone that reconnected in a loop could otherwise leave one per session.
Userscripts and extensions restored, with their code or without it, then
wait for the TV's Restored Add-ons question, as any code install waits for
the install sheet, and only the TV's remote answers either: the phone
lists neither's buttons ([`privacy.md`](privacy.md#userscripts-and-extensions)).

Opening the same profile again is not a switch to another person: the
phone that restored stays unlocked, as every unlocked session does, where
a switch to a profile with a PIN locks them all.

The diagnostics log gets the sections and counts, never an address, a
title or a setting's value.

## Settings on the phone

Tabs > Library > Settings (owner, 2026-11-10; branch `feat/phone-settings`,
ROADMAP step 11, items 4 and 5): every setting the TV's Settings screen
has that a phone may change, with search, and the search engines.

**One description.** The TV sends the page everything it draws, in the
TV's language, so the panel holds no list of settings, titles or values.
`{"t":"set","op":"get"}` is answered to that phone only with
`{"t":"set","op":"get","sections":[{"id","title","items":[...]}],
"engines":{...}}`. Each item has `id`, `kind` (`switch`, `choice`,
`number` or `text`), `title` and `about` (the screen's row and the line
under it), `value` (a boolean for a switch, else a string), for a choice
or a number its `choices` (`[{"v","name"}]`, in order: `{"v":"2.2",
"name":"Fast"}`, `{"v":"125","name":"125%"}`), `hidden: true` when this
tvOS lacks it (Hover, Trusted Clicks, Global Privacy Control) and
`enabled: false` where the screen dims it (Search Suggestions for an
engine without them, Block All Cookies without the cookie policy, the
block lists while Block Ads & Trackers is off). The panel leaves hidden
items out. The sections are the TV's Settings pages that hold such settings,
in the TV's order (`SettingSection`, held to the pages by
`SettingsCatalogTests`): General, Ad Blocking (the page General opens:
Block Ads & Trackers and Block Malware & Phishing Sites, the one item
`BrowserSettings` does not store, since it reads and writes the choices of
its three block lists),
Search, Appearance, Reading, Read Aloud Voices (a choice per language the
TV has voices for, `readAloudVoice.<language>`, its value a voice's
identifier or `""` for Best Available; not in Guest), Tabs, Siri Remote,
Privacy, then one per kind of block list with a switch per list
(`blocklist.<list id>`). Reading has Read Aloud Speed (a number in
percent). Before
stage 2 of the design pass they were Search, Appearance, Reading,
Browsing, Ad Blocking, Siri Remote and Privacy; Browsing's settings are
now General's, and On Launch and When You Switch Tabs are Tabs'. About 24 KB with the
block lists of today's catalogs.

The description is built next to `BrowserSettings`
(`SettingsDescription.swift`) from BrowserCore's `SettingID`: a new
setting is one more case there and its row, and the switch over the ids
has no default, so the app does not build without the row.
`SettingsCatalogTests` reads `BrowserSettings.swift` and the Settings
screen's sources and fails on a stored key or a row that is neither a
`SettingID` nor left out with a reason (`SettingsCatalog.leftOutKeys`,
`leftOutRows`).

**Changing.** `{"t":"set","op":"set","id","value"}` changes one
setting at once. The TV holds the value to the item: a switch takes a
boolean, a choice or a number one of its `choices`, the Home Page a line
of at most 2,048 characters; anything else answers `setting-invalid`, an
id the description lacks (TV only, hidden, not one of Guest's)
`setting-gone`, a dimmed item `dimmed`. The value is written through the
property the Settings screen binds to (`settings.cursorSpeed = 2.2`), so
the same `didSet` and the browser's observers run: Block Ads recompiles
or drops the block lists, Block All Cookies sets the cookie policy,
Request Websites As reloads the agents, Pointer Mode switches smart focus,
Pointer Speed takes effect with the next move. A block list's switch goes
through `BlocklistLibrary.setEnabled`, as Settings > General > Ad Blocking's does,
and Block Malware & Phishing Sites through `BlocklistLibrary.setBlocksUnsafeSites`.

**Staying in step.** The state carries `settings`, a hash of the
description (FNV-1a over its JSON, sorted keys): any change on the TV, from
the screen, another phone or the Siri Remote's shortcuts (Dark Pages,
Pointer Mode), changes it and an open page asks again, as the Library's
pages do. It is absent while the profile is locked. The TV looks at the
state twice a second, so it keeps the number and makes it again only after
something it was made from changed (`KeptValue`, by Observation): making it
took an Apple TV 140 ms, and every page's animation stood still meanwhile
([bug](bugs/2027-01-02-phone-tick-rebuilds-settings.md)). What a description
reads must be observable, or call for the number another way, as the voices do
(`InstalledVoices`).

**Search Engines** is a row of Search that opens its own page: every
engine with its keyword, the default ticked, and in each row's menu Make
Default (`set` of `searchEngine`), Edit… (Change Keyword for a built-in
engine) and Delete for the user's own; Add Engine… (name, address with
`%s`, keyword) and a well-known engine with one press (YouTube, Wikipedia,
IMDb, Vimeo, until added). The description's `engines` is `{"list":[{"id",
"name","keyword","url","builtIn"}],"default","presets":[{"name","url",
"keyword"}],"max":20,"editable"}`. The TV checks every edit
(`SearchEngines` in BrowserCore, [`engine.md`](engine.md#search-engines-and-keywords))
and answers a refusal with `engine-<reason>`; Add answers `engine-added`.

**Behind a PIN.** Allowed Websites Only and Allowed Websites (Privacy,
2026-12-18, [`engine.md`](engine.md#allowed-websites)) carry
`"locked": true`. While the switch is on, a `set` that turns it off or
changes the list needs the owner profile's PIN, or the profile's own
while the owner has none, as on the TV; the item's note names whose. A phone without a grant for that profile
gets `{"t":"prof","op":"pin","id"}` instead of the change, and the panel
sends the change again once the PIN is right, the same round trip as a
profile edit ([Profiles on the phone](#profiles-on-the-phone)); the
change then answers `setting-saved`. The list travels as one line, the
sites separated by commas. Turning the switch on asks nothing.

**Stays on the TV** (`SettingsCatalog.leftOutRows`): the phone remote's
switch, This Network, Ask Before Opening Shared Links and the paired
phones; the profiles, their PINs, Ask at Launch, Lock After and Recently
Deleted with its Restore; agent
access; and the buttons that clear or reset (Clear Cookies & Website
Data, Clear Cache, Clear History, Clear History & Website Data, Clear Log), and Read
Aloud's Play Sample, which plays on the TV. Add-ons
and Website Settings have pages of their own.

**Who may.** Guest gets Guest's own Settings screen: Search Engine,
Request Websites As, Dark Pages and Reading, kept in memory; its engines
are the built-in ones and engine edits answer `guest-settings`. A session
locked to a profile's PIN gets `locked`, and so does every phone while the
profile waits for its PIN on the TV.

The diagnostics log gets the id of a changed setting and the count of
engines, never a value: a home page is an address.

## My Filters on the phone

Tabs > Library > My Filters (owner, 2026-11-10; branch `feat/my-filters`,
ROADMAP step 11, item 2): the active profile's own rules in a text box,
where typing and pasting are easy, and its lists added by address. The TV
keeps both and does everything that matters with them
([`engine.md`](engine.md#my-filters)).

**The rules.** A monospaced textarea with autocorrect, autocapitalize and
spellcheck off, lines kept as written, a line count and the size against
the TV's 30 KB, and Save. `{"t":"filters","op":"get"}` is answered to
that phone only with `{"t":"filters","op":"get","text","on","rules",
"status","max","maxLists","blocking","failure"?,"lists":[...]}`. `status`
is `ok` (this text is in use), `converting`, `failed`, `empty` or
`waiting` (saved, not converted yet: My Filters is off). `failure` has the
notice `code`, and for a rule the converter could not read its `line` (as
written, from 1), the `rule`, the converter's `reason` and how many
`more` lines failed; the page shows the line under the box. A message
carries at most 16 KB, so Save sends the text in parts, as a bookmark file
goes: `{"t":"filters","id","seq","data","last"}`, put together by the
server (`BookmarkUploads` with `FiltersCommand.uploads`, 30 KB, the same
limit as `MyFilters.maxTextBytes`; a test holds them equal). A text past
it answers `{"t":"filters","op":"failed","code":"filters-too-large"}`, a
part out of order or late `filters-failed`. A whole text answers
`filters-saved` (a `warn: false` notice), or `filters-too-large` when the
record would not fit the share; how the conversion went comes with the
next `get`. `{"t":"filters","op":"on","value":true|false}` is My Filters'
switch; it and the lists' switches are dimmed while Block Ads & Trackers
is off on the TV (`blocking`).

**Lists added by address.** Each with its switch, when the TV last
fetched it (`fetched`, seconds since 1970) or what stopped it
(`problem`), and Remove in its menu; Add a List by Address asks for the
address and a name. `{"t":"filters","op":"add","url","name"}` (512 and
60 characters at most) answers `list-added` or `list-<refusal>`
(`address`, also for an address that is not https, `credentials`, `name`,
`duplicate`, `full`, `gone`, BrowserCore's `CustomBlocklists.Refusal`; a
test holds the two lists together);
`{"t":"filters","op":"list","id","value"}` turns one on or off and
`{"t":"filters","op":"remove","id"}` removes it. The same lists are in the
Settings page's block lists, under Added by Address. A list with `trusted-`
scriptlets is asked about on the TV, never on the phone, and while that
question is open the phone's commands answer `busy`
([`engine.md`](engine.md#trusted-rules-from-a-list-added-by-address)).

**Trusted rules from the phone.** The phone is not the TV's owner, so its
My Filters are not the owner's own rules (until 2026-11-15 they were, and
their `trusted-` scriptlets ran with no question:
[bug](bugs/2026-11-15-phone-approves-own-addons.md)). A save from the
phone keeps every rule, but a `trusted-` rule the TV does not run already
waits (`MyFilters.received`, `waiting`): it is left out of what converts
(`textInUse`) and the TV asks "Allow Trusted Rules?" about My Filters, with
how many, only on the TV (`tvOnly.trustedRules.*`), with the phones'
commands answering `busy` meanwhile. Allow converts them with the rest;
Don't Allow removes them from My Filters. The answer covers the rules the
question named; one the phone saved after it opened waits for the next
question. `get` carries `waiting`, how many rules wait, while any do. A rule the TV allowed is not
asked about again, and one still waiting stays waiting through another save.
A backup restored from the phone holds its new `trusted-` rules the same
way (`RestoreContext.trustedRule`); a backup and iCloud carry only the
rules that run. My Filters typed on the TV are the owner's, as before.

**Quick add.** The This Site sheet's Add Rule for This Site opens My
Filters with `<site>##` on a new line at the end of the box, the cursor
after it. It is dimmed over a private tab, whose site the phone is not
told.

**Staying in step.** The state carries `filters`, a hash of what the page
shows (the text's digest, the switches, the status and failure, the
lists and their fetch times, Block Ads & Trackers, the profile): a save,
a conversion that ends or a list fetched changes it, and an open page
asks again. It is absent while the profile is locked; a locked session
gets `locked` for every `filters` command. Guest's rules live in Guest's
memory like the rest of its settings.

The diagnostics log gets counts and list ids, never a rule or an address.

## Add-ons on the phone

Library > Add-ons (owner, 2026-11-10; ROADMAP step 11, item 1; branch
`feat/phone-addons`) holds the active profile's userscripts, extensions,
site CSS and hidden elements: the work that needs typing, a link or a
file, which the Siri Remote makes close to impossible.

**Reading.** `{"t":"addons","op":"list"}` is answered to that phone only:
`scripts` (`id`, `name`, `version`, `on`, `priv`, `builtin`, `edited`,
`broken`, `bytes`, `from`, and `update` when the daily check found a newer
version), `extensions` (the same, with `options` and `popup` for the pages
it has) and `sites` (`site`, `css`, `hidden` with each rule's `id` and
selector `sel`). `from` is `{"k":"builtin"}`, `{"k":"address","v":<host>}`,
`{"k":"file","v":<name>}` or `{"k":"phone"}` (written on the phone). The
state's `library.addOns` is a number that changes with any of it
(`PhoneAddOns.revision`), so an open page asks again after a change on the
TV.

**Switches, Delete, Check for Updates.** `switch` with `kind` (`script`,
`ext`), `id` and `on` or `priv` turns an add-on on or off, or on or off in
private tabs. `delete` removes it with what it stored, after a question on
the phone; a built-in script answers `addon-builtin` (it can only be turned
off). `update` with a `request` id opens the TV's own sheet: for a
userscript Check for Updates at `@updateURL`, `@downloadURL` or its
address; for an extension the sheet for its address again, which shows the
version it finds against the installed one (extensions have no version
check of their own). An edited script asks on the phone first ("Replace
Your Edits?"), and the sheet says the edits are replaced. A script or
extension with no address answers `addon-no-update`. `page` with `options`
or `popup` opens that page in its panel on the TV (Open on the TV).

**Installing.** Nothing installs without the TV's install sheet, the one
review path. `install` with a pasted or typed address (a host gets
`https`) opens the sheet for it: an extension's for `.crx`, `.xpi` or
`.zip`, a userscript's for anything else. Choose a File… picks a
`.user.js`, `.crx`, `.xpi` or `.zip` from Files (no type filter, since iOS
does not know `.crx` or `.xpi`; the name decides); the phone sends `begin`
with the upload's id, `purpose: "file"`, the name and whether it is
base64, then the file in parts, `{"t":"addon","id","seq","data","last"}`,
as a restore's parts go (at most 12 KB of JSON each, pausing 0.6 s after
every 50). A userscript goes as text, anything else as base64. The server
puts the parts together (`BookmarkUploads` with `AddOnUploads.kind`, one
upload per session, two sessions at a time) and answers a broken one with
`{"t":"addon","op":"failed","id","code"}` (`addon-too-large`,
`addon-upload-failed`). The limit is the TV's own for an extension it
downloads, 32 MB (`ExtensionArchive.maxFileBytes`; 44.7 MB as base64,
about 75 s at the measured 0.6 MB a second), and once read, the archive
reader's own limits hold (64 MB unpacked, 4,000 files) and a userscript is
held to 5 MB. A file installs with no address: its record keeps the
file's name, and an extension from a file takes its id from its
manifest's name, so a newer file of the same extension installs over it.

The TV answers `{"t":"addons","op":"sheet","id","open":true}` when its
sheet is up, and `"open":false` (with `installed`, the name, when it
installed) when it closes. Meanwhile the page says the TV is waiting and
that only the TV's remote can confirm. A paired phone never approves code
(until 2026-11-15 the page listed the sheet's buttons and a tap pressed
Install: [bug](bugs/2026-11-15-phone-approves-own-addons.md)): the sheet's
Install, Save Changes, Cancel and Close
are `tvOnly.installSheet.*`, so the screen list leaves them out and agent
access refuses them, and while a sheet is up the screen list has no control
at all and every phone's commands
answer `busy` (`tvOnlyQuestion`, `PhoneRemote.perform`), as for "Install
Restored Add-ons?" (`tvOnly.restoredAddOns.*`), except those that only
read: the keepalive, agent access's `ui`, the add-ons' `list` and My
Filters' `get`. The phone asks for the list as soon as the TV's answer
changes it, which can be while the sheet is still closing. With a sheet up already
the answer is `addon-sheet-open`.

**The editor.** Edit Code asks for `{"t":"addons","op":"code","id"}`; the
TV sends the script's code in parts of 256 K characters. New Userscript
asks for `template`: a header with `@name New Userscript`, a
`@namespace` of its own (a name and namespace that match an installed
script's would make an update of it), `@version 1.0`, `@match` for the
site of the page on screen and its subdomains (`*://*.example.com/*`;
`example.com` as a placeholder over a private tab or the start page) and
`@grant none` (`UserscriptEdit.template`). The editor is a plain
`textarea`, monospace, with autocorrect, autocapitalize, spellcheck and
wrapping off, and a line count. Save uploads the code as a file goes
(`purpose: "save"` with `script`, or `"new"`). The TV reads the header
again (`UserscriptEdit.review`): code without a header or `@name` answers
`addon-no-header` or `addon-no-name`; any other save opens the sheet ("Save
Changes", with "Edited on the phone. Check it before you save: none of the
new code has run."), and the script runs its new code from the next load
once the TV's remote pressed it. Before 2026-11-15 an edit that kept the
script's permissions was saved at once, so a phone could run new code with
grants the owner had approved for other code. The review
still says what the edit widens: `@match`, `@include`, `@exclude`,
`@exclude-match`, `@noframes`, `@grant`, `@connect`, `@require`,
`@resource`, `@inject-into` or `@unwrap` that differ from the installed
code, for the log. Taking a pattern away counts too: an `@exclude` removed
widens where a script runs, and telling widening from narrowing would mean
knowing what each pattern covers. An edited script is marked `edited`
until an update or a new install replaces its code.

**Site CSS and hidden elements.** Each site with CSS or hidden elements
has a page: its CSS in a textarea (`css` with `site` and `css`; empty
removes it) and its hidden elements' selectors with Unhide (`unhide` with
`site` and `ids`) and Unhide All (`all: true`, after a question). CSS for
the TV's Site opens the page for the site on screen (dimmed over a private
tab, whose site the phone does not get). A site's hand-written rules
become one style sheet when it is saved from the phone
(`SiteStyleRules.setCSS`). The site rules keep their 3 KB share
([`storage.md`](storage.md#the-keep-suites-shares)), so one site's CSS holds
about 400 bytes; past that the TV answers `site-css-full` and keeps the
old sheet. CSS that loads an address (`url(`, `image-set(`, `image(`,
`src(`, `@import`, through escapes too) gets `site-css-loads` and the old
sheet stays: site CSS applies on every visit, private tabs included, so an
address there would tell its owner of each one
([`privacy.md`](privacy.md#what-a-page-can-see-of-hidden-elements)). A change applies at once to every open tab on that site and its
subdomains, private ones included (the saved rules apply there too): every
web view holds the rules as WebKit user style sheets and replaces them when
they change (`BrowserWebView.applyStyleSheets`), and WebKit restyles the
open pages.

**Who may.** Guest installs nothing and keeps no site rules: every command
answers `guest-addons`. A session locked to a profile's PIN gets `locked`
(`SessionLocks`), and so does every phone while the profile waits for its
PIN, as for the Library. The site rules a private tab keeps in memory are
never listed, and New Userscript never takes a private tab's site.

The diagnostics log gets outcomes only ("A phone deleted a userscript",
which permissions an edit changed, whether a sheet installed), never an
address, a file's name or a site.
## Subtitles from the phone

Roadmap step 11, item 3 (owner, 2026-11-10). Media > Add Subtitles…
picks a subtitle file in Files (`.srt`, `.vtt`, `.ass`, `.ssa`) and sends
it to the video in the TV's native player, which shows it at once as its
own track ([`engine.md`](engine.md#video), "A subtitle file from the
phone"). The card then shows the file's name, its cue count, a switch for
it, and the player's Subtitle Delay with the TV menu's steps: minus
(Earlier, 0.5 s), the delay (a tap is Reset) and plus (Later). Remove
takes the file out of the player and forgets it for that video.

- The phone sends the file's bytes, not its text: an old Windows-1254
  file read as text on the phone would lose its Turkish letters before
  the TV saw them. They go as base64 in parts of 8,700 bytes (about
  11.6 KB of base64, under the 16 KB a message holds), pausing as the
  bookmark import does: `{"t":"sub","id","seq","data","last"}`, the last
  part with `"name"`. The phone refuses a file over 2 MB before reading
  it. The server puts the parts together (`BookmarkUploads` with
  `SubtitleTransfer.uploads`: in order, within base64 of 2 MB, at most
  30 s between parts, two sessions at a time) and decodes the base64; a
  broken upload answers `{"t":"sub","op":"failed","id","code"}` once
  (`subtitles-failed`, `subtitles-too-large`, `busy`) and never reaches
  the app.
- The TV answers `{"t":"sub","op":"added","id","cues","name"}`, or
  `failed` with `subtitles-unreadable` (not SubRip, WebVTT or SubStation
  in an encoding it reads, or no cue in it), `subtitles-too-large` (over
  2 MB once decoded) or `subtitles-no-player` (the video plays in the
  site's own player; the TV also shows a toast suggesting Play Video, and
  the card says so under the button). The phone gives up after 20 s
  without an answer.
- The state's `media.subtitle` is `{"name","cues","on","delay"}` while
  the player has a file from the phone; over a private tab without its
  name, since a film's file names the film. A change on the TV (its
  Subtitles or Subtitle Delay menu) reaches the phone with the next state.
- `{"t":"sub","op":"delay","step":"earlier"|"later"|"reset"}` moves the
  player's delay, which applies to every track it has (`subtitles-gone`
  without one); `{"t":"sub","op":"show","on"}` shows the phone's file or
  turns subtitles off, and `{"t":"sub","op":"remove"}` removes it (both
  `subtitles-gone` without one).
- Guest's tabs are private, so a file sent there lives in memory only,
  like the delay. A session locked to a profile's PIN gets none of it
  (`locked`, `SessionLocks`), and nor does any phone while the profile
  waits for its PIN on the TV.

The diagnostics log gets the format, encoding and cue count, never the
file's name. `SubtitleRemoteTests` covers the messages, the locks and the
limit; `e2e-secure.mts` sends a UTF-8 and a Windows-1254 file to the
simulator's player and reads the line back off its screen
(`e2e-subtitles.mts`).

## Play Stream Address

C22 of the comparison. Media > Play Stream Address takes an address
pasted on the phone, a video file, an HLS playlist or a DASH manifest
(`.mpd`, [on demand only](engine.md#video)), and plays it in the TV's
native player. Its button stays off until the field holds an http
or https address. The TV checks it again as it checks a shared link
(`SharedLink.url`: http or https, a host, no spaces, at most 2,048
characters); anything else never reaches the app, and the phone hears
`stream-invalid`. The message is `{"t":"media","op":"play","url":…}`.

The player asks for the address as the page on screen would ask for a
`<video src>` with it: the page's address as the Referer (its origin
alone for another site), its cookies only for its own site, and Check
Video Streams' loader when that is on (`playStreamAddress`, then
`startNativePlayback`). So a stream that needs the page's Referer plays,
and the phone cannot make the TV send one site's cookies to another. The
player shows the address's own file name and host, not the page's title
and site, and Continue Watching does not list it, since no page holds it
([bug](bugs/2026-12-24-sent-stream-named-after-the-page.md)). Nothing else
of it is the page's either (`PlaybackOrigin` in BrowserCore): the speed is
remembered for the address's own site, its position is found again whatever
page is on the TV, and an address that fails ends in the alert, without
loading the page again for another one
([bug](bugs/2027-01-02-dead-sent-address-plays-the-pages-film.md)). It
opens only with nothing covering the browser and no player open; the
phone hears `busy` otherwise.

Two designs were compared ([C22](roadmap/candidates/c22-say-why-video-site.md)):
a card in Media, chosen, and a second button on Type's Open card.

## Send to Phone

Roadmap step 11, item 6 (owner, 2026-11-10): the TV's page opened,
copied or shared on the phone.

**From the TV.** The toolbar's Share menu has Send to Phone (Share is
dimmed on the start page). It sends the link under the pointer when the pointer is on
one (in smart focus, the ring's element), else the page on screen, to every
connected phone whose session may see the active profile
(`RemoteServer.sendToPhones`; a session locked to a PIN gets nothing):
`{"t":"sent","url","title","private"}`. The link is found by the link
menu's rules ([`remote-controls.md`](remote-controls.md#link-actions),
`LinkActions`): an `<a href>` or `<area href>` around the element under
the pointer or the highlighted one, out of shadow roots, in the main frame,
a same-origin frame or, since 2026-11-16, a frame from another origin,
asked in that frame (before, the page went there, and with the highlight
in such a frame the main frame's last highlighted link could go). In smart
focus with no highlight on screen the page goes. The link menu's Share…
opens Share for the link, and its Send to Phone sends the link the same way. Only an `http` or `https` address with a host, at
most 8 KB, goes (`SentPage`); anything else gets the toast "Only web pages
can be sent to a phone". The toast names the phone ("Sent to iPhone ·
Safari") or the count, and Share's row says the same before it is
pressed: "To iPhone · Safari", "To 2 phones" or "No phone connected"
(`PhoneRemote.connectedPhoneNames`, 2026-11-15). With no phone connected it opens the Phone Remote
screen, whose code pairs one (DESIGN.md: an action that cannot happen
offers the way; Guest, which pairs no phone, gets "No phone is
connected."); with every session waiting for the profile's PIN, the toast
says to type it on the phone first. The code's other way in is Settings >
Phone Remote > Pair a Phone, which turns the remote on first.

- In a private tab it works too: pressing the button is the owner's own
  choice. The message is marked `private`, and the diagnostics log says
  "Sent the page to 2 phones" for any tab, never the address.
- The phone shows "Sent from the TV" at the top: the title, the site,
  Open on This Phone, Copy and, where the browser has it, Share. This
  phone > Sent to This Phone keeps the last 10 (`tvremote.sentToPhone` in
  the page's own storage), never one from a private tab.

**From the phone.** This Site (aA) starts with the TV's page: Open on
This Phone, Copy and Share. Over a private tab the state has no address,
so the sheet says to use Send to Phone in the TV's Share menu instead.

What works where, by the page the panel runs in:

| | The TV's own page (Home, `http://<tv>:<port>`) | The public loader (Shared, HTTPS) |
| --- | --- | --- |
| Open on This Phone | a link to a new tab | the same |
| Copy | `navigator.clipboard` is missing (not a secure context): a selected field and `execCommand('copy')`, which iOS Safari runs within a tap; where that fails, the address shows selected for the phone's own Copy | `navigator.clipboard.writeText` |
| Share | absent (`navigator.share` needs a secure context) | the share sheet |

The e2e harness's WKWebView treats `127.0.0.1` and `localhost` as secure
contexts, so it checks the clipboard path; the HTTP fallbacks and the
Home Screen copy need a real iPhone ([device checklist](device-checklist.md)
57).

## Diagnostics on the phone

Roadmap step 11, item 7 (owner, 2026-11-10). Tabs > Library >
Diagnostics shows the TV's diagnostics log
([`storage.md`](storage.md#diagnostics-log)): the build the TV runs
(Settings > About's), the line count, Reload, Save as File, and Clear Log
after a question (Settings > Advanced has Clear Log too; Guest gets
`guest-diagnostics`). Then Unexpected Ends, newest first, with time and
build: the crash marker's lines ("Previous run ended unexpectedly while
in front", with the build of the run that ended), web content process
ends and memory warnings (with the build of the launch before them).
Then the whole log, newest first, 200 lines at a time, with a search (on
the phone, case and accents ignored) and a filter by kind: launches, page
failures, web content process ends, video, block lists, phone remote,
memory and other (`DiagnosticsReader.kind`).

**The wire.** `{"t":"diag","op":"get","id"}` is answered to that phone
only with `{"t":"diag","op":"ready","id","build","parts","lines"}` and
then `{"t":"diag","op":"part","id","seq","data","last"}`, 64 K characters
each, of one JSON text: `{"entries":[{"l","k","u","b"}]}`, the line, its
kind, `u` for an unexpected end and `b` its build, oldest first. Save as
File joins the lines into `tv-diagnostics-<date>.txt` and hands it to the
same `FileReady` as the bookmark export (a `download` link on a `blob:`
address, Share where the browser can share files). The log is at most
256 KB, so a few parts.

**What a phone may see.** The log is device-wide, and a page line names
scheme, host and path in any profile. Since this change, a line that
names an address carries the place of the profile that wrote it,
`[profile 2]` after the category (`DiagnosticsLog.line(_:_:at:profile:)`;
the log names profiles by place, never by name). Before the log leaves
the TV, `DiagnosticsReader` replaces each address a phone may not see:

- another profile's line: "(another profile)";
- a line that tells the site without an address (`DiagnosticsReader.tellsSite`:
  SponsorBlock's, those about the YouTube app, and those about a userscript or
  an extension) carries the tag too, and the whole message is replaced, since
  a skip's times name the video
  ([bug](bugs/2026-12-24-log-tells-another-profiles-video.md)) and an add-on's
  name often names its site
  ([bug](bugs/2027-01-02-log-names-another-profiles-add-ons.md));
- a line from before the tags: shown when no profile has a PIN, else
  "(address hidden)";
- Guest: every address, its own lines' included;
- a private tab's page is "(private tab)" already;
- a session locked to a PIN gets `locked`, as every phone does while the
  profile waits for its PIN on the TV.

An address is a URL, a host name (two labels or more, the last of
letters) or an IPv4 address; the reader is generous, so a file name such
as `sample.user.js` is hidden too where it need not be. Deleting a profile
moves the places after it up, so the log says "Deleted profile 3 (now)",
and the reader follows the viewer's place back through each such line.
`DiagnosticsReaderTests` holds all of this.

## This Site on the phone

The sheet the status pill's aA opens (the Page tab before the React
panel), titled Website Settings as the TV's panel is since stage 5 (This
Site before), shows the page on screen: its site, Zoom Out, the zoom
level (a tap sets it back to Default) and Zoom In, Fit to Width, Set as Home
Page (as Settings > Search > Set Current Page as Home Page; dimmed over a private
tab), This Site's
choices in This Site's order (Block Ads and Trackers, Third-Party
Requests, Dark Pages, Request As; Page: Pointer Mode, Pop-ups, Autoplay; Reading: Minimum Font Size,
Text Size, Bolder Text, Hide Sticky Bars; Privacy & Security: Answer
Cookie Banners, Remove Tracking Parameters, JavaScript), Clear Site Data
and Reset This Site (owner, 2026-11-07; the reading rows since
2026-11-08). A reading choice changes the page on screen without a
reload, as This Site's do. The TV sends the allowed values of the two
numbers (Minimum Font Size, Text Size) in each setting's `choices`, so the
panel holds no list of them; a command with a number the TV does not offer
is refused (`dimmed`). Pointer Mode offers Smart Focus, Pointer and Clicks
Only (the wire values `smartFocus`, `pointer` and `clicksOnly`; `pointer` was
`cursor` before 2026-11-16), the page menu's three, and its Default names
what Settings > Siri Remote > Pointer Mode, or a parent site, gives; it applies to the page on screen at once
(2026-11-14; Cursor and Scroll before).
Third-Party Requests offers Block and Block, Allow Video (`block`,
`video`), and its Default names a parent site's choice or Allow
(2026-12-18); the site's allowed hosts are set on the TV, where the page's
blocked hosts are listed ([`engine.md`](engine.md#third-party-requests)).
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

Back, Menu, Home and Select sit under the trackpad and the screen list;
holding Back opens Tab History, and holding Media's play/pause raises the
toolbar with the media playing.

- **Back** over a page does what the Siri Remote's does up to the tab's
  first page: stops Hide an Element, puts an enlarged video back, leaves
  Scroll or Drag mode, goes back. There it stops. The remote's Back would
  then close the tab, show the start page and at last let tvOS leave the
  app; the phone's never leaves the app (owner, 2026-11-07). On the start
  page it goes back to the page the start page covers, and does nothing on
  a new tab. On other screens it closes one level: an alert's Cancel (a
  page's `alert`, with only OK, closes with it), a
  pushed page (Settings' lists), a panel through its own dismiss (This
  Site still reloads the page for a change that needs it), else the screen
  on top. Over the native player it closes the player.
- **Held Back** (`history`) opens Tab History for the tab on screen, as
  the toolbar's Back held does; it closes a panel first, and over the
  native player answers `busy`. On a new tab or the start page, which have
  no history, it answers `no-page`. The TV then shows
  Tab History and the phone lists its rows (The screen list); the phone
  gets no history of its own.
- **Menu** is Play/Pause: it raises the toolbar over the page with focus on
  the address, the next press opens the sidebar beside it, and the next
  ends the cycle on the page (design stages 6a and 6b); on the start page
  it moves focus between the shelves and the address. While the toolbar
  or the sidebar has focus the phone lists its controls, and the phone's
  Back lowers it. It does not close This Site or Settings (the remote's Menu
  does); Back does.
- **Held Play/Pause** (`menuhold`, Media's play/pause held) raises the toolbar
  too; the toolbar is not presented, so the page's media plays on under it.
  Over the native player it answers `busy`.
- **Home** loads the home page, or shows the start page, as the old menu's
  Home did (the TV has no Home button since stage 6d); it closes a panel
  first.
- **Select** over a page is the remote's Select (a click at the pointer, or
  out of Scroll or Drag mode). On other screens it activates the focused
  control, as VoiceOver does.

Select and Back go through accessibility, not a made-up press. A `UIPress`
subclass sent to the focused item reached nothing: SwiftUI's focus items
are not responders (`UIKitFocusableViewResponderItem`), and the press went
up the hosting view's chain unhandled (simulator, 2026-11-07). VoiceOver's
escape (`accessibilityPerformEscape`) from the focused control up its
containers was not taken either, so Back chooses an alert's Cancel
(`SystemAlertPress.backAction`), pops a `UINavigationController`, or calls the
dismiss each `PanelContainer` registers (`PanelDismissals`).

## The screen list

On a screen without the pointer (the toolbar or the sidebar while it has
focus, the page menu, the start page, a panel, the tab grid, the search screen, a dialog) Pointer mode shows the screen's
controls instead of the trackpad, and a tap presses one (option A, owner,
2026-11-07). The TV reads the screen the way agent access does
(`AgentInspector.capture`) and sends `screen`: an `id` and sections, each
with the header above it (`SectionHeader` carries the header trait) and
controls with a label, a value, a hint (`h`: the line under a row's
title, its `accessibilityHint`, so the phone shows title and description
apart), a kind (`button`, `toggle`, `field`, `link`, `adjustable`) and
flags for focus, dimmed, selected and destructive (`x`). Rows read
top to bottom, each left to right; a header beside a row of taller
controls (as the old menu's TABS did) leads that row. A tap sends `ctl` with the list's
`id` and the control's place; a list the TV has replaced since answers
`screen-changed` and presses nothing. The press is `accessibilityActivate()`
on the element, as for agent access; focus does not move.

The list holds what is on screen and what is scrolled out of a scroll view
that is on screen: the start page's shelves below the fold, and the All Tabs
cards a lazy grid has made just outside the screen. A press and a card's
actions need no scrolling, and focus stays where it is. Anything else off
screen (a toolbar moved out of view) is left out
(`AgentSnapshot.Element.isReachable`). The walk finds an element's scroll views
through its `accessibilityContainer` chain (for SwiftUI a group, then
`HostingScrollView`). An element in a scroll view is read by the part of it in
view, so a card scrolled half under All Tabs' header is not read as beside the
header; one scrolled out goes with that scroll view's content, before what is
in view when it lies above or to the left, after when below or to the right
(`RemoteScreen.readingOrder`, tested). Only made views are listed: a lazy list
or grid (All Tabs, Settings' rows, Bookmarks, the sidebar) has no element for
a row it has not made, so the phone reaches those through the TV's own
scrolling or, for tabs, its Tabs list. All Tabs opens scrolled to the current
tab's card, so its card and held-menu rows are always listed
([bug](bugs/2026-11-14-held-menu-rows-missing.md)). The list stops at 200 rows
(`RemoteScreen.maxControls`).

A control that deletes or forgets something carries `x: true`, and the
phone shows it in red; one that only stops something, such as Turn Off,
does not (owner, 2026-11-08). SwiftUI's `role: .destructive` reaches no accessibility property,
so the app marks these itself: their accessibility identifier ends with
`.destructive` (`AgentSnapshot.destructiveSuffix`), next to the `tvOnly.`
prefix. A page cannot set an identifier. Give every new button that
deletes data the suffix. A system alert's destructive button gets it from
its action's style (below).

The app's alerts and lists to choose from (Delete Profile, Hide This
Element?, a page's `alert`, `confirm` and `prompt`, a page's `<select>`,
Sign In, Clear Cache and the rest) are tvOS's own alerts, which look and
behave exactly as Safari's (owner, 2026-11-12): `UIAlertController`, and
SwiftUI's `.alert` and `.confirmationDialog`, which present one on tvOS
(`PlatformAlertController`). The phone lists their buttons, and a tap
chooses the button's action through a private UIKit method,
`-[UIAlertController _dismissAnimated:triggeringAction:]`, the one a press
on the TV goes through: the alert closes, then the action's handler runs
(`SystemAlertTrigger` in BrowserRemote, `SystemAlertPress` in the app).
`accessibilityActivate`, which presses every other control, does nothing on
an alert's buttons, and UIKit has no public way to run an action
([bug](bugs/2026-11-10-phone-alert-buttons-do-nothing.md)). Measured in the
tvOS 27.2 simulator (2026-11-12): a page's `confirm` (OK, Cancel, Back,
Select), `alert` (OK, Back), `prompt` (the text typed on the TV's keyboard
reached the page), a `<select>`, a SwiftUI confirmation dialog (its
button's action ran and its binding turned false, so it opened again) and
Clear Cache. The method is reached by selector after two checks, that the
alert answers it and that it still takes a `BOOL` and an object; on a tvOS
where either fails nothing is called, the phone shows "Answer on the TV"
(notice `answer-on-tv`), and the diagnostics log names what was missing
once. `TVDialog` (`Browser/UI/TVDialog.swift`, with `DialogLayout` in
BrowserCore) is a SwiftUI alert of the app's own that the phone presses
without any private call; it was every dialog on 2026-11-12 and stays, unused,
as the fallback design for such a tvOS.

The list knows an alert's button by its title: each gets an identifier made
from it (`alert.change-keyword`; a destructive one ends with `.destructive`,
shown in red; `AgentSnapshot.identifyAlertButtons`), since the identifier a
SwiftUI alert's button sets never reaches UIKit's view. A tap on the alert's
text field opens the TV's keyboard. A `<select>`'s options are the page's
words, so the app marks that alert (`SystemAlertPress.markPageWords`) and
its options get no identifier: a phone does not list them while a private
tab is on screen; Cancel it does. The questions only the Siri Remote may
answer ("Allow a new phone?", "Allow Trusted Rules?") are SwiftUI views of
their own whose buttons' identifiers start with `tvOnly.`, so no phone
lists them; as system alerts they would lose that. `mise run lint:alerts`
(`scripts/lint/alerts.py`) fails on a system alert in a file with `tvOnly.`
identifiers, and on an alert action whose title is not the app's own words
(a localized string or a plain literal) in a function without
`markPageWords`.

The prefix is not the whole rule. While one of those questions or an
install sheet is up (`PhoneRemote.isAsking`), the TV sends the list with
no control at all, whatever the controls' identifiers say when they are
read, and never a list read before the question came up
(`RemoteScreen.sent`): on 2026-12-04 a phone's list once named the install
sheet's Install, Save Changes or Cancel
([bug](bugs/2026-12-04-phone-screen-list-shows-tv-only-sheet.md)). The
panel shows "Nothing to press on this screen" meanwhile. `mise run
lint:tv-only` (`scripts/lint/tv-only.py`) fails on a `tvOnly.` identifier
in a view `isAsking` does not see: one not marked `.tvOnlyQuestion()`, not
presented by `TVQuestions.present(…, tvOnly: true)` and not held in
`PhoneRemote`'s `approvalQuestions` or `sharePrompt`. A lone TV-only
control on a page the phones may list (Run Among the Page's Scripts on an
installed userscript) is listed in `scripts/lint/tv-only.allow` with the
reason.

A phone cannot hold Select, so what holding it offers is listed as rows. A
control with accessibility custom actions (an All Tabs card: Close Tab, Close
Other Tabs, Add Bookmark; a Tab History page: Open in New Tab) gets one row
for each action right under it, named for the action, with the control's label
as the hint line. The app declares the actions next to the held menu, in the
same order (`AgentSnapshot.Element.actions`, read from
`accessibilityCustomActions`; `RemoteScreen.Listing.actions`), and a tap runs
the action's handler (`AgentInspector.perform(customAction:of:)`). The system's menus (All Tabs' More) cannot be pressed by the phone at all (activating
them does nothing), so their items are actions on the control too. The rows go
through the same private-tab checks as the control, so a private card gives the
phone nothing. Checked on 2026-11-14 in the tvOS 27.2 simulator: the quick e2e's
`held menu` section presses a listed Close Tab on the phone and the tab closes.
Agent access (`wb ui`) shows the actions on the element's line.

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
- never a field's value or hint: a field is listed by its label, or as
  "Text field";
- never a private tab's title, address, host or site, on any screen, nor
  those of any page in its history (Tab History's rows are the browser's
  own controls, so they would otherwise be listed over a private tab): an
  element whose label, value or hint contains one is left out (the tab grid and
  the sidebar list private tabs while a normal tab is on screen);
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
buttons over a page and This Site keep working, and nothing else in the
app depends on it. App Review would see the selectors; the app is not on
the App Store.

## Agent access

Test agents on the Apple TV used to read the screen from screenshots and
move focus by counting arrow presses, which was slow and once flipped the
owner's settings with a press too many. Agent access lets a script read the
screen as text and press a control by its accessibility identifier, over
this channel. `scripts/remote/wb.mts` is the client
([`testing.md`](testing.md#reading-the-screen-as-text)).

It is on only for a launch with both `-WBPhoneRemoteSecret <secret>` and
`-WBAgentAccess YES`, and only for the session opened with that secret.
`-WBPhoneRemoteSecret` makes the secret the credential of an unlisted test
phone for that launch, never stored; such a launch reads and writes no
stored pairing (its code is random, or `-WBPhoneRemoteCode <secret>`, and
the phones it pairs are listed until it ends). Without the flag the server
treats `ui`, `press` and `key` as unknown commands and logs "agent command
without agent access"; a phone that scanned the code never has it. The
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
over the page (raises the toolbar, then the sidebar); `key menu` closes the topmost panel, all of
it, not one level. Arrows and Select have no public way in; `press` or
pyatv covers them.

## The TV's certificate

The secure transport's certificate is made on the TV
(`RemoteCertificates`, `SelfSignedCertificate`): an ECDSA P-256 key made in
the app's own Keychain, and a self-signed X.509 v3 certificate written in
DER by a small encoder, with no extensions, the common name "Web Browser
phone remote" and 13 days of validity. A browser pins a certificate by
hash only if it is ECDSA P-256 and valid for at most 14 days (15 failed on
2026-11-08); names are not checked.

The Network framework takes a `SecIdentity`, and tvOS has no public call
that pairs a private key and a certificate in memory (`SecIdentityCreate`
is macOS only, and `SecPKCS12Import` would need a PKCS #12 encoder). The
Keychain pairs them: the key is made in it (`SecKeyCreateRandomKey`,
permanent), the certificate is added beside it, and a `kSecClassIdentity`
query by their shared label returns the identity. Every item is "after
first unlock, this device only". The list of certificates (label, start,
hash) is a generic password item beside them, and so are the hashes of
the last eight certificates (`certificate-history`): a phone may still pin
one the TV retired, and the proof is refused for any other. The tests check the DER
with `SecCertificateCreateWithData` and the signature with CryptoKit; the
Keychain part runs in the simulator (`e2e-secure.mts`).

Rotation (`CertificateSchedule`): each certificate's `notBefore` is a day
before its first use, for a phone whose clock is behind, and it is in use
for 10 days, which leaves 2 days of validity for a TV that was off when
it was due. The next certificate is made as soon as the current one is in
use, and the TV sends both hashes in every hello (and in the code), so a
phone that connects at least every 10 days never scans again. The server
checks the schedule at start and every 10 minutes; a new next certificate
is announced to the open sessions, and a switch restarts the listener on
the same port, and the phones reconnect with the hash they were given. A
phone that has not connected for 10 to 20 days may need to scan again.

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

Who can reach the ports: anything on the same network while the remote is
on and the app is in front.

**Shared** (the public loader over WebTransport) is safe against anyone on
the network: the phone accepts only the certificate whose hash the code
carried, so a man in the middle cannot finish the TLS handshake, the
loader's code comes from an HTTPS origin the network cannot change, a
session opens only with a proof made with the secret over the pinned
hashes, and the phone opens it only when the TV proves the same secret
back. It trusts the host of the public loader, whoever can change the
repository's copy of it, and every page on the loader's origin: any of
them could read the secrets. The service worker keeps a copy, so a change
reaches a phone on its next visit after it, not later. The design note
[`design/2026-11-16-loader-transport-security.md`](design/2026-11-16-loader-transport-security.md)
compares the ways this was secured. **Home** (the TV's own copy over HTTP) is safe
against eavesdroppers only; the rows below apply to both unless they say
otherwise.

| Threat | Defence |
| --- | --- |
| Another member of the household's paired phone controls a profile with a PIN while its owner uses it on the TV | every session to a profile with a PIN starts locked and gets nothing of it until that phone types the PIN (`SessionLocks`), also while the TV has the profile open with its PIN (owner, 2026-12-17: two PINs, not one); switching, Lock After and sleep lock again |
| Someone guessing the typed code | 2.75 × 10^10 codes, the per-address lockout and a TV-wide budget of failed pairings: at most about 120 guesses in a code's five-minute life, and a right guess still waits for Allow on the TV ([The typed code](#the-typed-code)). Since C59 (2026-12-18) a typed code lives up to five minutes, not about three, and two can pair for 2 of every 3 minutes; the budget, not the code's life, caps the guesses an hour. |
| A recording of a typed-code pairing on the TV's own page | The code can be guessed offline from the token, but the credential went sealed to the page's X25519 key and the session closed right after. |
| A shared link to the page | It holds no secret, or at most a used or expired transfer secret ([Add to Home Screen](#add-to-home-screen)). |
| Someone on the network without the code or a credential | No known token, no session: a WebSocket that closes with 4401 before any message, or no secure session (4401). Five failed pairings from an address, over either transport, lock it out until they refill (5 a minute). Without the key nothing they send opens. |
| A web page the user visits elsewhere (CSRF) | It cannot read the token. A WebSocket from its origin fails the Origin check (403), and so does a WebTransport session from any origin but the public loader's; `Sec-Fetch-Site: cross-site` or `same-site` is refused; no GET acts and nothing else is accepted, so links and forms do nothing. There is no CORS, so no other origin can read an answer. |
| A man in the middle (Shared) | The phone pins the TV's certificate by hash: a wrong one fails the handshake, and the TV never sees a request (`e2e-secure.mts`). The certificate's hash is not a secret, and neither is the token on its own. |
| The token, seen on a Home-mode WebSocket | It names the phone's secret and opens nothing: the secure transport wants a proof made with the secret for a fresh challenge (`SecureAuth`; 4401), and on the WebSocket nothing opens without the key. |
| A crafted link to the public loader (an attacker's address and certificate hash) | The address must be on the local network, so a host on the internet is refused. A link to another TV than the one the page uses asks first; a link to the held TV's address on another port is that TV and keeps its credential. While a TV that proved the key sent the hashes in the last ten days, a link changes none of them; older ones take at most four from the link. A fake TV that answers gets a proof naming its own certificate, which the real TV refuses (4409), and its panel does not run: only the panel the loader was built with does. |
| A fake TV: a host that holds a certificate the page pinned, from a link, but not the pairing's secret | Its hello cannot carry the TV's proof, so the loader opens nothing, stores none of its hashes and ends the session asking for a scan; before the proof it reads nothing else ([design note](design/2026-11-16-loader-transport-security.md#what-the-loader-reads-before-the-tv-proves-itself)). A paired page never enrols again, nor takes a credential it did not ask for. What is left: its refusal (4401, before any proof is possible) makes a page whose hashes came from a link forget the pairing, without trying the link's code; and a page that holds nothing pairs with whoever wrote the link it opens, as any first pairing does. Both need the owner to open the attacker's link. (`loader-fake-tv.test.mts`, `e2e-secure.mts`) |
| DNS rebinding (a site that points its name at the TV) | The Host header must be exactly one of the TV's own IPv4 addresses or its own `.local` names with the server's port (421 otherwise). Case and a final dot after the name are ignored; another `.local` name, a name that only ends with ours and a public name are refused. Accepting our own `.local` name keeps the protection: a page on the internet cannot make a phone send that Host to us, because it would have to answer for the name in mDNS on this LAN, which is the active LAN attacker already accepted below. |
| Replay of recorded traffic | Per-connection challenge and rising counter (above). |
| Eavesdropping on the Wi-Fi | Contents are encrypted and authenticated (secretbox on the WebSocket, TLS on the secure transport). Message sizes and timing are visible; the loader and the panel are the same for every TV anyway. |
| Floods | 8 TCP connections, 4 WebSockets; 4 QUIC connections, 4 secure sessions; 30 requests per address (3 a second refill); 240 messages per phone (120 a second refill); 8 KB headers, 16 KB messages; 10 s to send a request or the token. |
| A phone that should no longer have access | Remove it in Settings > Phone Remote: its credential is revoked, its sessions close with 4401, and both codes (QR and typed) are replaced, so a copy of a code it kept cannot enrol it again. The other phones stay paired. Forget All Phones revokes every credential and replaces both codes. |
| A lost or shared phone | Same as above. Its credential is in that origin's `localStorage`; the code's secret is not kept once the phone has enrolled. |
| The browser's mark, seen on the network or copied | It opens nothing: it travels in the clear on the TV's own page and no script can read it (`HttpOnly`). With it and a valid code, someone's pairing replaces that phone's entry while the phone is not connected; the code alone already pairs them. Cookies ignore the port, so the browser sends it to any server on the TV's name or address. (Pairing, step 8) |
| Someone who scanned or photographed the code (it was on screen) | The code enrols one phone, then a new one replaces it; a photo of a used code gets 4410. On screen the QR code rotates every minute and the old one pairs for 15 s more, so a photo of an idle screen works for at most 75 s. A photo of the typed code works for up to five minutes, but only to ask "Allow a new phone?" on the TV, with Deny first (C59). An unused code is replaced two minutes after the Phone Remote screen closes, and at every launch. A phone that did enrol is listed in Settings, where it can be removed. At most 8 phones are paired. |
| A paired phone reading what is on screen | Since round 2 the pairing reads the labels of the controls on screens without the pointer (the screen list) and can press any of them, Settings' too, as the Siri Remote can. It never gets a field's value, a private tab's title, address or site, or, while a private tab is on screen, a control without an identifier (`RemoteScreen.listing`). History and bookmarks show when those panels are open. |
| A paired phone and profiles | It drives whichever profile is active, as the Siri Remote does, and can switch to any profile, typing the PIN on the TV's pad when one is asked for: the same pad, attempt count and waits, so it guesses no faster than someone at the TV. It never learns whether a profile has a PIN until the TV shows the pad (both kinds of switch answer the same on the wire), never sees a digit, and gets nothing of a locked profile's pages; while one is locked it can only switch or type the PIN ([Profiles](#profiles)). Every key travels inside the sealed channel, so the PIN never crosses the network readable. |
| Agent requests (`ui`, `press`, `key`) from a paired phone | Refused: they need a launch with `-WBAgentAccess YES` and a test secret, which only a Mac that can launch the app on the TV (a paired Xcode device) can give. The next normal launch ends it. |
| Someone who learns an agent launch's secret | They can read every label on screen, private tabs included, and press any control, settings too. The secret is made per launch by `wb.mts`, kept in a mode 0600 file outside the repo, never printed or logged; it travels to the TV as a launch argument over the paired device connection. |

What the phone learns is in [`privacy.md`](privacy.md#phone-remote): never
a private tab, never what a field holds.

Out of scope: an attacker who already has a phone's credential, and
someone who scans or photographs the QR code and uses it before the
owner's phone does (the owner's phone then reads "already used", and the
stranger's phone is in the list to remove).

Accepted for a home LAN (the Home choice), with what limits them:

- **An active attacker on the LAN.** The loader comes over plain HTTP,
  and only what travels inside the WebSocket is encrypted. Someone
  who can put themselves between the phone and the TV when the phone opens
  the panel (ARP spoofing, answering mDNS for the TV's `.local` name before
  the TV does, a rogue access point with the home network's name) can
  serve a modified loader. That page runs in the TV's origin, so
  it can read the `s=` secret from the address or from `localStorage`,
  send it away, and then drive the browser like a paired phone. What
  limits it: the server runs only while Phone Remote is on and the app is
  in front, and the port is closed otherwise; pairing happens on demand,
  when the user opens the code; removing the phone (or Forget All Phones)
  revokes the credential, which ends access learned this way. Shared
  closes this gap.
- **The TV's address moving to another device.** The loader keeps the
  secret in `localStorage` for its origin, `http://<tv-name>.local:<port>`
  (or `http://<tv-ip>:<port>` while no name is known), where the port is
  the one the TV served the page on. A name follows the TV; an IP address
  does not. If the router later gives that address to
  another device that serves a page on the same port, a phone that opens
  the bookmarked or remembered panel address runs that device's page in
  the same origin, and the page can read the stored credential. Removing
  that phone on the TV recovers: the credential then opens nothing.
- **A TV with the same name or address in another home.** Each TV's own
  port (When the server runs) makes it another origin on the phone. Two
  such TVs still share one if they also drew the same base, about 1 in
  25000. A changed build that copies the home TV's name or address on
  purpose could listen on every port of the range and frame each until
  it lands on the home TV's origin, about 25000 tries; the credential it
  reads then works only from the owner's own network. Shared keeps every
  TV in one origin, so its form of this
  ([`2026-12-05-same-name-tvs-share-a-page.md`](bugs/2026-12-05-same-name-tvs-share-a-page.md))
  stays open until Shared's records match host and port, or a TV id.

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
a TV that has never answered it. The secure transport's QUIC listener is
another inbound listener on the local network; whether it raises the
prompt on its own, and whether it works before the prompt is answered, is
not measured: the simulator has no local network prompt. The app
advertises no Bonjour service, so it needs no `NSBonjourServices`.
