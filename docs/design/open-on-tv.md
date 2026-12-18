# Open on TV

Design, 2026-11-08, for the ROADMAP Later item "Open on TV" Shortcut. The
owner chose the approach on 2026-11-08: the Shortcut opens the phone
remote's page in Safari with the link in the fragment, and the page,
already paired, sends the link over its existing channel (option A below).
The Shortcut holds no TV credential. It carries a key the page made at
setup, so the page sends only links that come from the Shortcut (owner,
2026-11-08). A Shortcut that signs a request to the TV itself (option B)
stays here as a later alternative.

Status: built. The TV's part came with `feat/open-on-tv` ([The TV](#the-tv)),
the loader's and the panel's with `feat/open-on-tv-phone`. Left: the owner
makes the Shortcut and names its iCloud link in the build, and checks it on
the iPhone ([Effort](#effort)).

## What the user does

1. In any app, Share > Open on TV.
2. Safari comes to the front on the phone remote's page. The page says
   "Sending to TV", then "Opened on TV · example.com".
3. The TV opens the link in a new tab. The remote is on screen, ready to
   scroll the page.

Setup is one tap in the remote: This phone > Add Open on TV Shortcut
([Installing the Shortcut](#installing-the-shortcut)).

## Measured and sourced

Checked on 2026-11-08 in the iOS 27.2 simulator (runtime 24B8117, two
throwaway iPhone 17 devices, each deleted afterwards) and in that
runtime's files. `xcrun simctl openurl` stands in for the Shortcut's Open
URLs: both hand an address to the system, which picks the browser. The
Shortcuts app itself was not run.

| Question | Answer | Source |
| --- | --- | --- |
| Does a tab the system opens share `localStorage` with the tab that paired? | Yes. A new tab of the same origin read the value the first tab wrote. | simulator |
| Does each run open a new tab? | No, when the address differs only in the fragment from a tab already open: Safari brought that tab to the front and fired `hashchange`, with no reload, even from the background. An address with another path or query opened a new tab. | simulator; also a 2018 report, <https://developer.apple.com/forums/thread/105641> |
| Does the existing tab match after the loader cleared its fragment? | Yes. The tab showed `http://localhost:8765/` after `history.replaceState`; `…/#open=…` came back to it three times. Each run adds one entry to that tab's Back list. | simulator |
| Does Safari's history keep the fragment? | Yes. `History.db` held each address as it arrived, `…/#open=aGVsbG8&k=<key>` included, next to the cleared one `replaceState` added. The key's bytes were in `SafariTabs.db` too, while its open tabs showed the cleared addresses. | simulator, `Library/Safari` of the device |
| Can the page close its tab afterwards? | No. `window.close()` left `window.closed` false. Safari closes only windows a script opened. | simulator; <https://bugs.webkit.org/show_bug.cgi?id=224274> |
| Does the Home Screen copy share Safari's storage? | No, by design. | <https://bugs.webkit.org/show_bug.cgi?id=181849> |
| Which browser does Open URLs use? | The default browser for one link (MacStories, iOS 14; nothing newer found). No action forces Safari. | <https://www.macstories.net/stories/ios-and-ipados-14-the-macstories-review/21/> |
| Private Browsing | Not checked. On macOS an outside link goes to a private window when one is in front; iOS not documented. A private tab has none of the normal tabs' storage. | <https://mjtsai.com/blog/2023/12/11/opening-urls-in-private-safari-windows> |
| Storage that may disappear | WebKit's rule for script-writable storage: about 30 days of Safari use without a tap in WebKit's source, 7 on its page; not observed here. The pairing comes back with a scan; the Shortcut keys do not ([`2026-11-08-safari-drops-pairing.md`](../bugs/2026-11-08-safari-drops-pairing.md)). | see docs/bugs/2026-11-08-safari-drops-pairing.md |
| Share sheet input | URLs, Safari web pages, text and more; Get URLs from Input finds links in text. | <https://support.apple.com/guide/shortcuts/apd7644168e1/ios>, <https://matthewcassinelli.com/actions/get-urls-from-input/> |
| Import Questions | An answer becomes a plain parameter of the recipient's copy; the field is cleared when that copy is shared. | <https://support.apple.com/guide/shortcuts/add-import-questions-to-shared-shortcuts-apdf330fd3a0/ios> |
| Actions the Shortcut needs | Base64 Encode (line breaks None, every 64 or every 76 characters), URL Encode, Format Date with an ISO 8601 style and Include ISO 8601 Time. | runtime strings (`WorkflowKit.framework/en.lproj`, `ActionKit.framework/en.lproj`) |

## The address the Shortcut opens

```
<remote page>#k=<key>&t=<time>&open=<base64 of the link>
```

- `<remote page>` is the page the Shortcut was added from, exactly as the
  loader shows it after clearing its fragment: `http://<tv>.local:<port>/`
  in Home, the public loader's address in Shared.
- `k` is the key this browser's copy of the page made when the Shortcut
  was added (43 characters, base64url of 32 random bytes). The Shortcut
  holds `<remote page>#k=<key>` as one Import Question answer.
- `t` is the time the Shortcut ran, from Format Date in ISO 8601 with the
  time (`2026-11-08T21:40:05+03:00`). The page accepts it for two minutes,
  so an address replayed from Safari's history later sends nothing.
- `open` is Base64 of the link's UTF-8 text, from Base64 Encode with line
  breaks None. Plain URL Encode would need two things nobody has checked:
  which characters Shortcuts leaves unescaped (`&`, `#`, `+`, `%`), and
  `URLSearchParams` turns `+` into a space. Base64 avoids both.
- The TV's address, a pairing or a TV credential never go in it.

## The loader

The loader owns the connection, so it sends the link; the panel only shows
the result. The code lives in `Packages/BrowserCore/Loader/src/loader.ts`;
this section is the brief for whoever picks it up.

### Reading the fragment

1. At start and on every `hashchange` (the measured case for every run
   after the first), split the raw fragment on `&` into `name=value`
   pairs. Do not use `URLSearchParams`: it turns the `+` of `t` and of
   Base64 into spaces.
2. If there is an `open`, clear the fragment at once with the existing
   `clearFragment()`, before any check. Safari has already written the
   address into its history ([Measured](#measured-and-sourced)); clearing
   keeps it out of the address bar, a bookmark and a shared tab, and
   `replaceState` rewrites the tab's own Back entry.
3. Check, in this order, and stop at the first refusal (nothing is sent,
   nothing waits):

   | Check | Refusal shown |
   | --- | --- |
   | This browser holds at least one key (`tvremote.v1.shareKeys`) | "Open on TV isn't set up in this browser. In the remote: This phone > Add Open on TV Shortcut." |
   | `k` equals one of them, compared in constant time (XOR over every character of equal-length strings; `crypto.subtle` is missing on the TV's HTTP page) | "This link didn't come from your Shortcut. Nothing was sent." |
   | `Date.parse(t)` is at most 2 minutes ago and at most 30 s ahead | "This link is old. Nothing was sent. Share it again." |
   | `open` decodes (Base64 in either alphabet, padding optional, then UTF-8 with a fatal `TextDecoder`) to text of at most 2,048 characters that `new URL()` parses with `http:` or `https:` | "This link can't be sent to the TV." |

4. On a `hashchange` that carries pairing fields (a QR code scanned while
   this tab is open, which Safari brings back to this tab the same way),
   read the pairing too. Today the loader reads pairing fields only at
   start.

### Keeping the link until it is sent

A link that passed the checks waits in `tvremote.v1.pendingOpen` in the
page's `localStorage`: `{ url, at }`. It lives in storage, not only in
memory, because pairing may happen in another tab ([Pairing in
place](#pairing-in-place)).

- It expires three minutes after `at`. An expired record is deleted
  unsent, so a tab left in the background cannot open a link on the TV
  hours later.
- A newer link replaces an older one that is still waiting.
- The page that sends it deletes the record first, then sends, so two tabs
  cannot both send it.

### Sending

In `connectTo`'s `opened` hook, after a hello that is not an enrolment
(the phone is paired), take the pending record and send:

```json
{"t": "open", "text": "<link>", "newTab": true, "share": true}
```

`newTab` comes from This phone's choice "Shared links open in: A New Tab /
The Tab on Screen" (`tvremote.v1.shareTarget`, per browser, A New Tab by
default; owner, 2026-11-08). `share: true` marks a link from Open on TV:
the TV's answer notices and its optional prompt apply to it alone, never
to the Type screen's Open.

Safari delivers the `hashchange` while the tab is still hidden, and the
loader drops its connection while the page is hidden. The link therefore
waits for the reconnect after the tab comes to the front, about one
backoff step.

### What the phone shows

The loader hands the state to the panel as `tvRemote.share` (`{ host,
status }` with an `onchange`, like `tvRemote.home`), and draws its own
screen when the panel is not running yet.

| Situation | The page shows |
| --- | --- |
| Link accepted, connecting | "Sending to TV · example.com" |
| Sent, waiting for the TV's answer | "Sending to TV" |
| `opened` | "Opened on TV · example.com", for four seconds, then the panel |
| `share-rejected` | "The TV didn't open it." |
| `share-timeout` | "Nobody answered on the TV." |
| `share-invalid` | "This link can't be sent to the TV." |
| `busy` | "The TV is busy. Try again." |
| No session within 8 s | "Can't reach the TV. Open Web Browser on the TV with Phone Remote on, and use the same Wi-Fi." with Try Again; the link keeps waiting until it expires |
| Not paired, or 4401 | [Pairing in place](#pairing-in-place) |
| 4403, 4410, 4429 | the loader's existing messages, and the link keeps waiting |
| Link expired unsent | "Not sent. Share it again." |
| A refusal from the checks | the table above |

The page cannot go back to the app the user shared from: it cannot close
its tab, and the web has no call for it. iOS may show a back link to the
previous app at the top left; whether it names the app or Shortcuts is
not known. After "Opened on TV", the panel stays up on purpose: the user
can scroll the page that just opened.

Wrong network and a TV that is off look the same to the page (no
session), so one message covers both. A TV on another network with an
address that answers is not possible on the TV's own page (the `Host`
check) and fails the pinned certificate on the public one.

### Pairing in place

When a link passed the checks and the page has no pairing (or the TV
answers 4401 and the loader forgets it), the page shows the normal Not
paired screen with one more line, "Pair this phone and example.com goes to
the TV", and keeps the link (owner, 2026-11-08):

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

The keys live next to the pairing in the same storage, and forgetting a
pairing (4401) keeps them. So pairing in place covers a phone the TV
removed. Lost storage (Private Browsing, cleared website data, another
browser, Safari's rule for script-written storage) loses the keys with the pairing: the page then
refuses with "isn't set up in this browser", because a link it cannot
check could have come from any web page. Setup is then pair, then Add Open
on TV Shortcut again, then delete the old Shortcut on the phone.

## The panel

`Packages/BrowserCore/PhonePanel/src/Share.tsx`:

- A banner at the top for `tvRemote.share` (`#share`, its status in
  `data-status`), with the lines in the tables above; it shows on the lock
  screen too, and closes with its ×. English and Turkish strings in
  `src/strings.ts`, and the notice codes (`opened`, `share-rejected`,
  `share-timeout`, `share-invalid`) in `PanelStringsTests`' list.
- This phone > **Add Open on TV Shortcut** ([Installing](#installing-the-shortcut)).
- This phone > **Replace the Tab on Screen**, a switch, off by default:
  on, shared links load in the tab on screen instead of a new tab
  (`tvremote.v1.shareTarget`, per browser).
- This phone > **Forget Shortcut Keys**, after a question: deletes this
  browser's keys, so every Shortcut added from it stops working here.

### A phone locked to a profile's PIN

With profiles, a phone session to a profile with a PIN starts locked
([`remote.md`](../remote.md#profiles)), and the TV answers every command
from it but a PIN key with `locked`, a share included. So the loader sends
nothing until the session's state says it is not locked
(`phoneLocked`). Until then the link waits (its three minutes still run),
and the lock screen shows the banner "Unlock this phone to send
example.com to the TV". Typing the PIN on the phone unlocks the session;
its next state sends the link. If the TV locks the session again between
the state and the send, its `locked` answer puts the link back to wait. A
link that waited too long says "Not sent. Share it again." Nothing about
the link reaches the TV before the PIN is typed.

## The TV

Built on `feat/open-on-tv`. Code: `RemoteCommand` (`share`, `SharedLink`)
and `ShareQueue` in BrowserRemote, `PairedPhone.sharesUntil` in
BrowserCore, `PhoneRemote` and `SharePromptView` in the app.

- `{"t":"open","share":true,…}` reads as a share (`RemoteCommand.share`),
  with the phone it came from. The TV takes only an `http` or `https`
  address with a host, at most 2,048 characters, and no spaces; the server
  answers anything else with `share-invalid` (a phone's own check is not
  enough).
- **Where it opens.** `newTab` true: a new tab after the tab on screen, of
  the same kind: a private tab on screen gets a new private tab (owner,
  2026-11-08), anything else a normal one. `newTab` false: the tab on
  screen, private or not; with no tab, a new normal tab. Through the same
  `whenFree` path as the Type screen's Open, so the native player answers
  `busy`.
- **Answers.** Every share gets one notice: `opened` (`warn: false`, a new
  done code), `share-rejected`, `share-timeout`, `share-invalid` or
  `busy`. Today an `open` gets no answer when it works, so the phone could
  not say "Opened".
- A share that opens without a prompt shows the TV's toast "Opened a link
  from <phone name>", so a page never appears with no sign of where it
  came from.
- Diagnostics log: one line per share with its outcome (opened, asked,
  accepted once, accepted for a day, rejected, removed, timed out, busy).
  Never the link, the host, the phone's name or its address.
- The Shortcut's iCloud link comes from a build setting like the public
  loader's (`OPEN_ON_TV_SHORTCUT_URL` in `Config/App.xcconfig`,
  `Info.plist` key `WBOpenOnTVShortcutURL`, or `-WBOpenOnTVShortcutURL` for
  a launch) and reaches the panel in the bundle (`shortcut`), only when it
  is an `https` address (`ShortcutLink`).

### Ask Before Opening Shared Links

Settings > Phone Remote > **Ask Before Opening Shared Links**, off by
default (owner, 2026-11-08). When it is on, every share asks on the TV
first.

A paired phone already controls the browser, so the prompt adds no defence
against the phone itself. It is for someone else in the room sharing a
link while you watch, and a check of last resort if a page ever got a link
through (Threat model).

**The prompt** (`SharePromptView`) looks and behaves like "Allow a new
phone?" (`PhoneApprovalView`):

- Title "Open a link from <phone name>?", then the link's host in large
  type (the TV's own parse of the URL, so a long subdomain cannot hide the
  real site), and the whole link on one line, cut in the middle.
- Four buttons, in this order: **Accept Once** (focus at the start; owner,
  2026-11-08), **Accept for a Day**, **Reject**, **Reject and Remove Phone**
  (last, red, identifier ending in `.destructive`). Menu rejects.
- Siri Remote only: identifiers start with `tvOnly.`, so no phone's screen
  list shows them and agent access refuses to press them. While it is open,
  phone commands other than the keepalive and shares get `busy`, as with
  the phone approval.
- No answer within 30 seconds (`ShareQueue.answerTime`) rejects, and the
  phone gets `share-timeout`.
- A test launch answers by itself: `-WBPhoneRemoteAutoShare
  once,day,reject,remove`, one answer per prompt, five seconds after it
  opens, like `-WBPhoneRemoteAutoApprove`.

| Answer | The TV | The phone gets |
| --- | --- | --- |
| Accept Once | opens the link | `opened` |
| Accept for a Day | opens it; that phone's shares open without asking for 24 hours | `opened` |
| Reject | nothing | `share-rejected` |
| Reject and Remove Phone | removes the phone as Settings' Remove does: its sessions close with 4401, the code is replaced, its other waiting shares are dropped | 4401; the loader forgets the pairing and says the TV removed this phone |
| no answer in 30 s | nothing | `share-timeout` |

**Several shares.** One prompt at a time. Up to three more shares wait in
order, TV-wide (`ShareQueue.capacity` 4); another gets `busy`. A waiting
share gets its 30 seconds when its prompt appears, and gives up with
`share-timeout` after 60 seconds in line (`ShareQueue.waitLimit`). A second
share of the same link from the same phone joins the one already waiting
and gets the same answer. While "Allow a new phone?" is open, shares wait
behind it. A share that would open without a question (the setting off,
or Accept for a Day) gets `busy` while the TV asks one, because opening it
would close the question.

**For a day.** The paired-phone record gets `sharesUntil` (key `u`, whole
seconds, about 14 bytes of the defaults budget in
[`storage.md`](../storage.md)). The phone's row in Settings shows "Opens
shared links without asking until 21:40", and pressing the row offers
**Ask Again**, which clears it. Removing the phone, Forget All Phones and
turning the setting off clear it too.

**TV asleep or the app in the background.** The server stops then
(`remote.md`, When the server runs), so the phone cannot connect and shows
"Can't reach the TV". Nothing waits on the TV, and a web page cannot wake
the TV or open the app. Whether the server keeps running under the tvOS
screen saver, and where the prompt appears then, is not known; check it on
the Apple TV.

## Installing the Shortcut

The Shortcut is the same for everyone and holds no secret until a phone
answers its Import Question. The owner builds it once in the Shortcuts app
from the recipe below, shares it with Copy iCloud Link, and puts that link
in the build setting.

**Recipe** (about nine actions):

1. Receive URLs, Safari web pages and text from the Share Sheet; if there
   is no input, Get Clipboard.
2. Get URLs from Input; take the first item. If there is none, Show Alert
   "No web address to send." and Stop.
3. Base64 Encode, line breaks None.
4. Current Date, then Format Date: ISO 8601, Include ISO 8601 Time.
5. Text `<setup>&t=<Formatted Date>&open=<Base64 Encoded>`, where
   `<setup>` is a Text action tied to an Import Question, "Paste the setup
   text from the phone remote".
6. Open URLs.

**From the panel:** This phone > Add Open on TV Shortcut

1. makes a key: 32 bytes from `crypto.getRandomValues` (it works on the
   TV's HTTP page too), base64url;
2. adds it to `tvremote.v1.shareKeys` (at most four, newest first; a fifth
   drops the oldest), so a second device's Shortcut does not break the
   first's;
3. copies the setup text `<remote page>#k=<key>` and opens the iCloud link,
   both in the same tap. Shortcuts shows Add Shortcut with the question,
   the user pastes, and it is done.

The setup text holds the key, so the sheet does not show it. On the TV's
own HTTP page `navigator.clipboard` is missing (it needs a secure
context), so the panel copies through a selected text field and
`document.execCommand('copy')` inside the tap. Only if that fails does the
sheet show the text, in a field, with "Paste this only into the Shortcut".
Without a configured iCloud link, the sheet shows the recipe.

Shortcuts syncs through iCloud, so the Shortcut, key included, reaches the
owner's other devices. Their Safari holds no matching key: there it says
"isn't set up in this browser" until that device adds its own.

**A hosted `.shortcut` file** is possible later: a file signed once on the
Mac with `shortcuts sign --mode anyone` (Apple receives a copy to validate
it), shipped in the app and served by the TV or the public host. A signed
file cannot be changed per phone afterwards, so it would still ask the same
question. Not checked: whether iOS 27 imports a signed file from a Safari
download, and whether it needs the internet to do so.
<https://support.apple.com/guide/shortcuts-mac/apd455c82f02/mac>

### One Shortcut for both modes?

No; one Shortcut per page, and the right page is the one the phone is
paired on. Checked against [`remote.md`](../remote.md):

- Pairings and keys live per origin. A phone paired from the Home page has
  them in `http://<tv>.local:<port>`'s storage; one paired from the public
  page has them in the public origin's. Neither page can read the other's.
- The public page works with the TV in either mode once the phone has
  paired there: the TV runs the secure transport whenever the build names
  a public loader, not only in Shared (`PhoneRemote` builds the secure
  options from the loader URL alone).
- The Home page works in either mode too: the TV serves it over HTTP
  always. In Shared mode that is the unprotected page the owner switched
  away from.
- A public page cannot hand over to the Home page. Without a pairing of
  its own it does not know the TV's address, and with one it needs no
  hand-over.

So the Shortcut keeps the address of the page it was added from. Switching
This Network means scanning the new code once (the phone pairs on the
other page) and adding the Shortcut again from there.

The `.local` name keeps the Home address stable when the router changes
the TV's address. When the TV has no name that resolves, the code and the
Shortcut hold the IP address, and a new address means adding the Shortcut
again. If the TV moves to the next port of its range because its own is
taken, the same applies. Builds before the TV drew its own port served
the page on 47801, so a Shortcut added then holds that address: after the
update, scan the new code and add the Shortcut again
([`remote.md`](../remote.md#when-the-server-runs)).

## Threat model

Open on TV adds no transport and no TV credential. The link travels inside
the phone remote's session, so it has the protection of the page it runs
on: sealed against eavesdroppers on the Home page, TLS pinned to the TV's
certificate on the public page ([`remote.md`](../remote.md#threat-model)).

| Threat | Defence |
| --- | --- |
| Someone on the network reading the link | Home: sealed in the WebSocket. Shared: TLS. Message sizes and timing show that something was sent. |
| A web page or message linking to `<remote page>#open=<link>` | Refused on the phone without the right `k`. The public loader's address is public, so such a link is easy to make; the key is what stops it. |
| An address replayed from Safari's history or its suggestions | Refused when `t` is more than two minutes old. |
| The key itself | It lets a page skip the phone's refusal and nothing more: it opens no session and is not a TV credential. It is in Safari's history (measured) and in Safari's synced history if that is on, in the Shortcut and its iCloud copy, and on the clipboard during setup (Universal Clipboard reaches the owner's nearby devices). Clearing Safari's history removes the history copies; Forget Shortcut Keys ends it. |
| What was shared | Safari's history keeps each `open` value, the link in Base64, even when the user shared from a private tab. |
| A link left in the address bar or a bookmark | The loader clears the fragment before connecting. |
| A tab in the background sending a link later | The waiting link expires after three minutes. |
| A shared Shortcut | Shortcuts clears an Import Question's answer when the Shortcut is shared. |
| Someone else's paired phone | Ask Before Opening Shared Links; Reject and Remove Phone. |

The owner's rule "no credential in an address" is about links a person
can see, share or bookmark. The key sits in an address only the Shortcut
opens and the page clears at once, but Safari's history keeps it, as
measured; it is weaker than a credential, and the time check makes the
history copy useless for replay.

## Effort

| Part | Where | Status |
| --- | --- | --- |
| `share` on `open`, URL check, the answer notices, private-tab handling, Ask Before Opening Shared Links with its prompt, queue and `sharesUntil`, the paired-phone row, log lines, Swift tests | TV, BrowserCore | built on `feat/open-on-tv` |
| The Shortcut's iCloud link setting and its delivery to the panel | TV | built on `feat/open-on-tv-phone` |
| Reading `#k`, `#t`, `#open`, `hashchange`, the waiting link, sending, the PIN lock, pairing in place | loader | built on `feat/open-on-tv-phone` |
| The banner, This phone's three entries, the Shortcut sheet, strings, `PanelStringsTests` | panel | built on `feat/open-on-tv-phone` |
| The Shortcut and its iCloud link in `OPEN_ON_TV_SHORTCUT_URL` | owner, Shortcuts app | to do |
| `e2e-secure.mts`: a link opens in a new tab and the fragment is gone (quick tier too); a link without the key, with another key, with an old time, or not an address sends nothing; The Tab on Screen; Forget Shortcut Keys; a link shared while the phone is locked waits on the lock screen and opens once after the PIN | tests | built |
| On the iPhone: the Share sheet from Safari, YouTube and another app, Private Browsing, the back link, a QR scan while a link waits, a default browser other than Safari, the clipboard on the TV's HTTP page | owner | after the build |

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
  iOS asks about the local network, and where the switch is, is not known.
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

## Decisions (owner, 2026-11-08)

1. Ask Before Opening Shared Links is off by default.
2. A web page must not be able to make a paired phone send a link: the
   Shortcut carries a key the page made, and the page refuses `#open`
   without it. The TV is not involved in the key.
3. The prompt's focus starts on Accept Once.
4. A link shared while a private tab is on screen opens in a new private
   tab.
5. A new tab by default; This phone offers The Tab on Screen instead.
6. The owner runs the iPhone checks after the build.
