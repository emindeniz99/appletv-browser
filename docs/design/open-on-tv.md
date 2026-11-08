# Open on TV

Design, 2026-11-08, for the ROADMAP Later item "Open on TV" Shortcut.
Nothing here is built. The owner chose the approach on 2026-11-08: the
Shortcut opens the phone remote's page in Safari with the link in the
fragment, and the page, already paired, sends the link over its existing
channel (option A below). The Shortcut holds no secret. A Shortcut that
signs a request to the TV itself (option B) stays here as a later
alternative.

## What the user does

1. In any app, Share > Open on TV.
2. Safari comes to the front on the phone remote's page. The page says
   "Sending to TV", then "Opened on TV · example.com".
3. The TV opens the link in a new tab. The remote is on screen, ready to
   scroll the page.

Setup is one tap in the remote: This phone > Add Open on TV Shortcut
([Installing the Shortcut](#installing-the-shortcut)).

## Measured and sourced

Checked on 2026-11-08 in the iOS 27.2 simulator (runtime 24B8117, a
throwaway iPhone 17 device, deleted afterwards) and in that runtime's files.
`xcrun simctl openurl` stands in for the Shortcut's Open URLs: both hand an
address to the system, which picks the browser. The Shortcuts app itself
was not run.

| Question | Answer | Source |
| --- | --- | --- |
| Does a tab the system opens share `localStorage` with the tab that paired? | Yes. A new tab of the same origin read the value the first tab wrote. | simulator |
| Does each run open a new tab? | No, when the address differs only in the fragment from a tab already open: Safari brought that tab to the front and fired `hashchange`, with no reload, even from the background. An address with another path or query opened a new tab. | simulator; also a 2018 report, <https://developer.apple.com/forums/thread/105641> |
| Does the existing tab match after the loader cleared its fragment? | Yes. The tab showed `http://localhost:8765/` after `history.replaceState`; `…/#open=…` came back to it three times. Each run adds one history entry to that tab. | simulator |
| Can the page close its tab afterwards? | No. `window.close()` left `window.closed` false. Safari closes only windows a script opened. | simulator; <https://bugs.webkit.org/show_bug.cgi?id=224274> |
| Does the Home Screen copy share Safari's storage? | No, by design. | <https://bugs.webkit.org/show_bug.cgi?id=181849> |
| Which browser does Open URLs use? | The default browser for one link (MacStories, iOS 14; nothing newer found). No action forces Safari. | <https://www.macstories.net/stories/ios-and-ipados-14-the-macstories-review/21/> |
| Private Browsing | Not checked. On macOS an outside link goes to a private window when one is in front; iOS not documented. A private tab has none of the normal tabs' storage. | <https://mjtsai.com/blog/2023/12/11/opening-urls-in-private-safari-windows> |
| Storage that disappears | WebKit deletes a site's script-writable storage (`localStorage`, IndexedDB) after seven days of Safari use without user interaction on the site. Home Screen web apps keep their own count. | <https://webkit.org/blog/10218/full-third-party-cookie-blocking-and-more/> |
| Share sheet input | URLs, Safari web pages, text and more; Get URLs from Input finds links in text. | <https://support.apple.com/guide/shortcuts/apd7644168e1/ios>, <https://matthewcassinelli.com/actions/get-urls-from-input/> |
| Import Questions | An answer becomes a plain parameter of the recipient's copy; the field is cleared when that copy is shared. | <https://support.apple.com/guide/shortcuts/add-import-questions-to-shared-shortcuts-apdf330fd3a0/ios> |
| Encoding actions | Base64 Encode (line breaks None, every 64 or every 76 characters) and URL Encode. | runtime strings (`WorkflowKit.framework/en.lproj`) |

The seven-day rule affects the phone remote as it is today: a phone that
does not open the remote for a week of Safari use loses its pairing and
pairs again as a new phone, and the TV lists the old one until someone
removes it. [Pairing in place](#pairing-in-place) handles it for Open on
TV; `remote.md` should mention it.

## The address the Shortcut opens

```
<remote page>#open=<base64 of the link>
```

- `<remote page>` is the page the Shortcut was added from, exactly as the
  loader shows it after clearing its fragment: `http://<tv>.local:47801/`
  in Home, the public loader's address in Shared. The Shortcut keeps it as
  an Import Question answer ([Installing](#installing-the-shortcut)).
- The link goes in as Base64 of its UTF-8 text, from Base64 Encode with
  line breaks None. Plain URL Encode would need two things nobody has
  checked: which characters Shortcuts leaves unescaped (`&`, `#`, `+`, `%`),
  and `URLSearchParams` turns `+` into a space. Base64 avoids both.
- Nothing else goes in the fragment: no secret, no TV address, no version.
  A later format takes a new key.

## The loader

The loader owns the connection, so it sends the link; the panel only shows
the result. The code lives in `Packages/BrowserCore/Loader/src/loader.ts`
(others are editing it on 2026-11-08; this section is the brief for
whoever picks it up).

### Reading the fragment

- At start and on every `hashchange` (the measured case for every run
  after the first), read `open` from the raw fragment: the text after
  `open=` up to the next `&`. Do not use `URLSearchParams` for it.
- Decode Base64 in either alphabet (`+/` or `-_`, padding optional), then
  UTF-8 with a fatal `TextDecoder`. Accept the result only if
  `new URL(text)` parses with `http:` or `https:` and the text is at most
  2,048 characters. Anything else shows "This link can't be sent to the
  TV" and sends nothing.
- Clear the fragment at once with the existing `clearFragment()`, before
  connecting, so the address bar, a bookmark or a shared tab never holds
  the link. Safari has already made the history entry by the time the page
  runs; `replaceState` rewrites that entry, so Back shows the bare remote
  page.
- Pairing fields and `open` in one fragment: read the pairing first, then
  the link.
- On a `hashchange` that carries pairing fields (a QR code scanned while
  this tab is open, which Safari brings back to this tab the same way),
  read the pairing too. Today the loader reads pairing fields only at
  start.

### Keeping the link until it is sent

The link waits in a small record, `tvremote.v1.pendingOpen` in the page's
`localStorage`: `{ url, at }`. It lives in storage, not only in memory,
because pairing may happen in another tab ([Pairing in
place](#pairing-in-place)).

- It expires three minutes after `at`. An expired record is deleted
  unsent, so a tab left in the background cannot open a link on the TV
  hours later.
- A newer link replaces an older one that is still waiting; only the last
  share counts.
- The page that sends it deletes the record first, then sends, so two tabs
  cannot both send it.

### Sending

In `connectTo`'s `opened` hook, after a hello that is not an enrolment
(the phone is paired), take the pending record and send:

```json
{"t": "open", "text": "<link>", "newTab": true, "share": true}
```

Safari delivers the `hashchange` while the tab is still hidden, and the
loader drops its connection while the page is hidden. The link therefore
waits for the reconnect after the tab comes to the front, about one
backoff step.

`share: true` tells the TV the link came from Open on TV: the answer
notices below and the optional prompt apply to it alone, never to the Type
screen's Open.

### What the phone shows

The loader hands the state to the panel as `tvRemote.share` (`{ host,
status }` with an `onchange`, like `tvRemote.home`), and draws its own
screen when the panel is not running yet.

| Situation | The page shows |
| --- | --- |
| Link read, connecting | "Sending to TV · example.com" |
| Sent, waiting for the TV's answer | "Sending to TV" (or "Waiting for the TV" when the TV asks first) |
| `opened` | "Opened on TV · example.com", for four seconds, then the panel |
| `share-rejected` | "The TV didn't open it." |
| `share-timeout` | "Nobody answered on the TV." |
| `busy` | "The TV is busy. Try again." |
| No session within 8 s | "Can't reach the TV. Open Web Browser on the TV with Phone Remote on, and use the same Wi-Fi." with Try Again; the link keeps waiting until it expires |
| Not paired, or 4401 | [Pairing in place](#pairing-in-place) |
| 4403, 4410, 4429 | the loader's existing messages, and the link keeps waiting |
| Link expired unsent | "Not sent. Share it again." |

The page cannot go back to the app the user shared from: it cannot close
its tab, and the web has no call for it. iOS may show a back link to the
previous app at the top left; whether it names the app or Shortcuts is
not known (check on the iPhone). After "Opened on TV", the panel stays up
on purpose: the user can scroll the page that just opened.

Wrong network and a TV that is off look the same to the page (no
session), so one message covers both. A TV on another network with an
address that answers is not possible on the TV's own page (the `Host`
check) and fails the pinned certificate on the public one.

### Pairing in place

When the page has a link waiting and no pairing (or the TV answers 4401
and the loader forgets it), it shows the normal Not paired screen with one
more line, "Pair this phone and example.com goes to the TV", and keeps the
link:

- **Typed code** on the same page: the number to check, Allow on the TV
  with the Siri Remote, then the credential. The `opened` hook then sends
  the link. The page says "Paired and opened on TV".
- **QR code** with the Camera: the code's address differs from this tab's
  only in the fragment, so Safari is expected to bring this tab back
  (measured for links, not for the Camera). If it opens a new tab instead,
  that tab finds the stored link and sends it once it has enrolled. Either
  way the link goes once.
- The pairing made here lives in Safari's storage for this origin, the
  storage every later run of the Shortcut reads. A phone paired only in
  its Home Screen copy pairs again here and appears on the TV as a second
  phone, "iPhone · Safari".
- The public page takes a typed code only when it remembers the TV from an
  earlier pairing (`remote.md`, The typed code). Without that, it says to
  scan the code on the TV.
- If Safari is in Private Browsing, the tab has no pairing and loses any
  pairing made in it. When the page is not paired, the screen adds: "If
  Safari is in Private Browsing, switch to normal tabs and share again."

## The panel

`Packages/BrowserCore/PhonePanel` (also being edited on 2026-11-08):

- A sheet or banner for `tvRemote.share`, with the states in the table
  above. English and Turkish strings in `src/strings.ts`, and the new
  notice codes in `PanelStringsTests`.
- This phone > **Add Open on TV Shortcut** ([Installing](#installing-the-shortcut)).
- This phone shows which page the Shortcut should use: "Open on TV uses
  this page" with the address, and a note when the TV's This Network
  choice points at the other page.

## The TV

Everything here is in the app and BrowserCore, outside the loader and the
panel, and can be built now.

- `RemoteCommand` reads `share` on `open`. A share must be an `http` or
  `https` URL of at most 2,048 characters; the TV checks again and answers
  `share-invalid` otherwise (a phone's own check is not enough).
- A share opens in a new normal tab after the tab on screen, through the
  same `whenFree` path as Open in New Tab (`TabManager.newTab` makes a
  normal tab unless asked otherwise).
- The TV answers every share with a notice: `opened` (`warn: false`, a new
  done code), or `share-rejected`, `share-timeout`, `busy`,
  `share-invalid`. Today an `open` gets no answer when it works, so the
  phone could not say "Opened".
- The TV sends the Shortcut's iCloud link to the panel, from a build
  setting like the public loader's (`OPEN_ON_TV_SHORTCUT_URL`,
  `Info.plist` key `WBOpenOnTVShortcutURL`), in the hello or the bundle.
- Diagnostics log: one line per share with its outcome (opened, asked,
  accepted once, accepted for a day, rejected, removed, timed out, busy,
  invalid). Never the link, the host, the phone's name or its address.

### Optional: Ask before opening links from phones

A setting under Settings > Phone Remote, off by default. When it is on,
every share asks on the TV first.

What it protects against: a paired phone already controls the browser, so
the prompt adds no defence against the phone itself. It covers two other
cases. Someone else in the room shares a link while you watch. And a web
page can link to `<remote page>#open=<link>`: one tap on that link on a
paired phone sends the attacker's link to the TV (see [Threat
model](#threat-model)).

**The prompt** looks and behaves like "Allow a new phone?"
(`PhoneApprovalView`):

- Title "Open a link from <phone name>?", then the link's host in large
  type (from the TV's own parse of the URL, so a long subdomain cannot hide
  the real site), and the whole link on one line, cut in the middle.
- Four buttons, in this order: **Accept Once** (focus at the start),
  **Accept for a Day**, **Reject**, **Reject and Remove Phone** (last, red,
  identifier ending in `.destructive`). Menu rejects.
- Siri Remote only: identifiers start with `tvOnly.`, so no phone's screen
  list shows them and agent access refuses to press them. While it is open,
  phone commands other than the keepalive get `busy`, as with the phone
  approval.
- No answer within 30 seconds rejects, and the phone gets `share-timeout`.

Focus starts on Accept Once, unlike the phone approval, which starts on
Deny. The person who shared is usually the one holding the Siri Remote,
and a stray Select only opens one page in a new tab. If the owner prefers
Reject first, the change is one line.

| Answer | The TV | The phone gets |
| --- | --- | --- |
| Accept Once | opens the link | `opened` |
| Accept for a Day | opens it; that phone's shares open without asking for 24 hours | `opened` |
| Reject | nothing | `share-rejected` |
| Reject and Remove Phone | removes the phone as Settings' Remove does: its sessions close with 4401, the code is replaced | 4401; the loader forgets the pairing and says the TV removed this phone |
| no answer in 30 s | nothing | `share-timeout` |

**Several shares.** One prompt at a time. Up to three more shares wait in
order, TV-wide; a fifth gets `busy`. A waiting share gets its 30 seconds
when its prompt appears, and gives up with `share-timeout` after 60 seconds
in line. A second share of the same link from the same phone joins the one
already waiting. While "Allow a new phone?" is open, shares wait behind it.

**For a day.** The paired-phone record gets `sharesUntil` (a wall-clock
date, a few bytes of the defaults budget in [`storage.md`](../storage.md)).
The phone's row in Settings shows "Opens shared links without asking until
21:40", and the row's actions gain **Ask Again**, which clears it. Removing
the phone, Forget All Phones, or turning the setting off clears it too. A
share accepted this way shows the TV's usual small toast, "Opened from
<phone name>", so a page never appears with no sign of where it came from.

**TV asleep or the app in the background.** The server stops then
(`remote.md`, When the server runs), so the phone cannot connect and
shows "Can't reach the TV". Nothing waits on the TV, and the TV cannot be
woken or the app opened from a web page. Whether the server keeps running
under the tvOS screen saver, and where the prompt appears then, is not
known; check it on the Apple TV.

## Installing the Shortcut

The Shortcut is the same for everyone and holds no secret. The owner
builds it once in the Shortcuts app from the recipe below, shares it with
Copy iCloud Link, and puts that link in the build setting.

**Recipe** (about seven actions):

1. Receive URLs, Safari web pages and text from the Share Sheet; if there
   is no input, Get Clipboard.
2. Get URLs from Input; take the first item. If there is none, Show Alert
   "No web address to send." and Stop.
3. Base64 Encode, line breaks None.
4. Text: `<remote page>#open=<Base64 Encoded>`, where `<remote page>` is a
   Text action tied to an Import Question, "Paste the phone remote's
   address".
5. Open URLs.

**From the panel:** This phone > Add Open on TV Shortcut copies the page's
own address (`location.origin + location.pathname`, never with a
fragment) and opens the iCloud link in the same tap. Shortcuts shows Add
Shortcut with the question, the user pastes, and it is done. The address
is not a secret, so the sheet also shows it for typing. On the TV's own
HTTP page `navigator.clipboard` is missing (it needs a secure context), so
the panel copies with a selected text field and `document.execCommand('copy')`
inside the tap; if that fails, the user copies the shown address by hand.
Without a configured iCloud link, the sheet shows the recipe.

**A hosted `.shortcut` file** is possible later: a file signed once on the
Mac with `shortcuts sign --mode anyone` (Apple receives a copy to validate
it), shipped in the app and served by the TV or the public host. A signed
file cannot be changed per TV afterwards, so it would still ask the same
question. Not checked: whether iOS 27 imports a signed file from a Safari
download, and whether it needs the internet to do so.
<https://support.apple.com/guide/shortcuts-mac/apd455c82f02/mac>

### One Shortcut for both modes?

No; one Shortcut per page, and the right page is the one the phone is
paired on. Checked against [`remote.md`](../remote.md):

- Pairings live per origin. A phone paired from the Home page has its
  credential in `http://<tv>.local:47801`'s storage; one paired from the
  public page has it in the public origin's. Neither page can read the
  other's.
- The public page works with the TV in either mode once the phone has
  paired there: the TV runs the secure transport whenever the build names
  a public loader, not only in Shared (`PhoneRemote` builds the secure
  options from the loader URL alone).
- The Home page works in either mode too: the TV serves it over HTTP
  always. In Shared mode that is the unprotected page the owner switched
  away from.
- A public page cannot hand over to the Home page. Without a pairing of
  its own it does not know the TV's address, and with one it needs no
  hand-over. Sending it the address in the fragment adds a second format
  for no gain.

So the Shortcut keeps the address of the page it was added from. Switching
This Network means scanning the new code once (the phone pairs on the
other page) and adding the Shortcut again from there. A Home page whose
TV now uses Shared could say so before sending; that needs the TV's choice
in the hello (a new field), and is left for later.

The `.local` name keeps the Home address stable when the router changes
the TV's address. When the TV has no name that resolves, the code and the
Shortcut hold the IP address, and a new address means adding the Shortcut
again. If the TV moves to port 47802 or 47803 because 47801 is taken, the
same applies.

## Threat model

Open on TV adds no transport and no credential. The link travels inside
the phone remote's session, so it has the protection of the page it runs
on: sealed against eavesdroppers on the Home page, TLS pinned to the TV's
certificate on the public page ([`remote.md`](../remote.md#threat-model)).

| Threat | Defence |
| --- | --- |
| Someone on the network reading the link | Home: sealed in the WebSocket. Shared: TLS. Message sizes and timing show that something was sent. |
| A web page or message linking to `<remote page>#open=<link>` | A paired phone that taps it sends that link to the TV. The public loader's address is public, so the link is easy to make; the Home address needs the TV's name. The phone shows "Opened on TV" with the host, so the user sees it. The TV only opens a page in a new tab, as if someone typed it, and only `http` and `https`. Ask before opening links from phones stops it on the TV. Not built: a secret the Shortcut adds to the fragment so the page sends without asking only when it matches (open question 2). |
| A link left in history or a bookmark | The loader clears the fragment before connecting. |
| A tab in the background sending a link later | The waiting link expires after three minutes. |
| A shared Shortcut | It holds the page's address only. |
| Another app reading the clipboard during setup | It holds the page's address only. |
| Someone else's paired phone | Ask before opening links from phones; Reject and Remove Phone. |

## Effort

| Part | Where | Waits for |
| --- | --- | --- |
| `share` on `open`, URL check, the answer notices, the build setting and its delivery to the panel | TV, BrowserCore | nothing |
| Ask before opening links from phones: setting, prompt, queue, `sharesUntil`, the paired-phone row, log lines | TV | nothing |
| Reading `#open`, `hashchange`, the waiting link, sending, the screens, pairing in place | loader | the agents editing the loader |
| The result sheet, This phone's entry, strings | panel | the agents editing the panel |
| The Shortcut and its iCloud link | owner, Shortcuts app | the loader part, to test |
| Checks: Swift tests for the command and the queue; `e2e-secure.mts` loads the page with `#open=` and expects `opened`; on the iPhone, the Share sheet from Safari, YouTube and another app, Private Browsing, the back link, a QR scan while a link waits | tests, owner | everything above |

About two days for an agent: half a day for the loader, half for the panel,
a day for the TV with the optional prompt. The TV work and the Swift tests
can start now; `e2e-secure.mts` can send `{"t":"open","share":true}`
before the loader reads fragments.

## Rejected for now: B, a Shortcut that signs a request to the TV

The Shortcut would talk to the TV directly with Get Contents of URL,
without Safari. Recorded so the work is not repeated.

**What Shortcuts offers** (iOS 27.2 runtime files unless a link says
otherwise):

- Generate Hash: MD5, SHA1, SHA256 and SHA512 only (`WFHashType`). No
  HMAC, no encryption action, no random bytes; Random Number only.
- Get Contents of URL: GET, POST, PUT, PATCH and DELETE, headers, a JSON,
  Form or File body (<https://support.apple.com/guide/shortcuts/apd58d46713f/ios>).
- Plain `http://` works: `Shortcuts.app` and its
  `BackgroundShortcutRunner.xpc` both declare `NSAllowsArbitraryLoads`.
- `Shortcuts.app` declares no `NSLocalNetworkUsageDescription`. Whether
  iOS asks about the local network, and where the switch is, is not known
  (check on the iPhone).
- It cannot use the TV's certificate: no WebTransport, and URLSession's
  default trust rejects a self-signed certificate with no name. Installing
  it as a trusted root would trust it for every site, and it rotates every
  ten days. So B is plain HTTP, and anyone on the network sees the link.

**The scheme it would use:**

- Setup from the paired panel: the phone asks the TV for a Shortcut
  credential, the TV asks on screen (Siri Remote only), the panel copies
  `tvopen1 <host> <port> <id> <secret>` to the clipboard and opens the
  iCloud link, and the user pastes it into an Import Question. An unused
  credential expires after ten minutes.
- Keys from the 43-character secret `S`, as text:
  `Ki = SHA256(S|"in")`, `Ko = SHA256(S|"out")`.
- A tag as nested hashes, because SHA-256 of a secret followed by a
  message can be extended by anyone who saw one tag:
  `tag = SHA256(Ko | "|" | SHA256(Ki | "|" | msg))`. The outer hash covers
  a fixed 129-character input, so an extension never matches what the TV
  computes.
- Challenge, not a clock: `GET /shortcut/v1/hello?id=` returns a one-time
  challenge (30 s) and the TV's This Network choice, tagged, so a forged
  "Home" cannot trick the Shortcut. `POST /shortcut/v1/open` sends
  `open|<id>|<challenge>|<SHA256(title)>|<url>` and its tag. The POST must
  be `application/json` with no `Origin` or `Sec-Fetch-Site`, so a browser
  cannot send one without a preflight the TV refuses.
- On the TV: credentials in the Keychain, listed next to the paired phones
  (name, created, last used, last private IPv4 address), removable one by
  one, at most 8; failures count toward the existing lockout; the same
  prompt as above, with the request held open until the answer (under the
  30 s timeout).

**Why not now:** the link crosses the network in clear on every network,
which breaks Home's promise against eavesdroppers and Shared's against
everyone. Shortcuts has no encryption action. B needs a new endpoint, a
credential list and a setup flow, against A's use of the existing session.
In its favour: no Safari, it is instant, and it works without a pairing in
Safari. A mixed plan (B in Home, A in Shared) would build both.

## Open questions for the owner

1. Ask before opening links from phones: off by default, as proposed?
2. A web page can make a paired phone send a link (Threat model). Is the
   optional prompt enough, or should the page ask "Send example.com to the
   TV?" when the link did not come from the Shortcut? Telling them apart
   needs a secret that the Shortcut adds to the fragment, which the page
   and the Shortcut get at setup. It would sit in an address that only the
   Shortcut opens, never in a link a person sees or shares.
3. Focus on Accept Once in the prompt, or Reject first like the phone
   approval?
4. A link shared while a private tab is on screen: a new normal tab (as
   proposed, like Open in New Tab today) or a new private tab?
5. Open in a new tab every time, or offer "replace the tab on screen" as a
   second Shortcut?
6. Who checks on the iPhone: the Share sheet from Safari, YouTube and one
   more app; Private Browsing; the back link; a QR scan while a link waits;
   a default browser other than Safari.
