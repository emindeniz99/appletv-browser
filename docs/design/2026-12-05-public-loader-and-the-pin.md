# The public loader stays off: the panel pin, and how to drop it

Date: 2026-12-05. Status: decided by the owner. Shared stays off; this note
keeps the reasoning for the day it is turned on. Nothing is deployed or
uploaded.

It builds on three notes and repeats none of their detail:

- [`2026-11-16-loader-transport-security.md`](2026-11-16-loader-transport-security.md):
  the threat model, and options A to G for what code may run in the
  loader's origin (S6). It chose A, the pin.
- [`research/2026-12-05-loader-hosting-decision.md`](../research/2026-12-05-loader-hosting-decision.md):
  where to host the loader.
- [`research/2026-12-05-loader-pages-and-gaps.md`](../research/2026-12-05-loader-pages-and-gaps.md):
  GitHub Pages, the gaps option F leaves, the bridge rules and the tests
  to run on phones.

## Decision (owner, 2026-12-05)

- **Shared stays off.** `PHONE_REMOTE_LOADER_URL` in `Config/App.xcconfig`
  stays empty. The choice stays dimmed in Settings, and every QR code opens
  the TV's own page (Home). No code changes: every build so far has shipped
  this way.
- **Nothing gets published** until the panel runs in a sandboxed frame and
  the plan at the end of this note has passed its tests on a real iPhone.
- The owner's aim for that day: publish the loader once, and let anyone
  pair it with their own Apple TV safely, without a new deploy for each
  release of the app.

## Where things stand

| | Home (in every build) | Shared (off) |
| --- | --- | --- |
| The page comes from | the TV, `http://<tv name or IPv4>:<port>/`, on a port each TV drew once and keeps | a public HTTPS host; none chosen |
| The page's origin | that TV's name or address and port | the host's |
| Transport | the TV's WebSocket, every message sealed with the pairing's key | WebTransport pinned to the TV's certificate; the phone and the TV both prove the key (S5, M2) |
| Which panel runs | whatever the TV sends: the TV served the page too | only the panel this loader was built with (the pin) |
| Tested | on the Apple TV with the owner's iPhone | simulator and Mac (`e2e-secure`); the owner saw it work between the Apple TV and an iPhone on 2026-11-08 ([`remote.md`](../remote.md)) |

## Three hashes, one of them the pin

Three different hashes appear in the loader. Only the third ties the
loader to the panel.

1. **The TV's certificate hashes** (`c=` in the link). WebTransport needs
   them because no phone trusts a certificate for a LAN address. Every
   design keeps them.
2. **The CSP's hashes** of the loader's own inline script and style. They
   change only when the loader changes. Every design keeps them.
3. **The panel pin**: `PANEL_SHA512` for the panel's three files and
   `TABLE_SHA512` for each language's table. `scripts/remote/loader.mts`
   writes them into the loader, so the loader runs no other panel. This is
   the hash in question.

## What the pin protects against

The proofs (S5, M2) already stop any host that lacks the key. The only TV
that reaches the panel step is one that proves the key from the QR code it
showed, which means a TV this phone scanned. The pin covers the case where
that TV is hostile: someone else's Apple TV in a hotel, a rental flat or a
friend's home, running a build of this app with a changed panel. The
repository is public and every user builds the app from source, so a
changed panel costs an attacker an afternoon.

Without the pin, today's loader runs that TV's panel as a `blob:` script
inside the loader's own origin. From there the script can:

1. **Read every pairing.** `tvremote.v1.pairings` holds the credential and
   the certificate hashes of every TV this phone ever paired with,
   including the owner's own TV at home. A credential drives its TV from
   anywhere that TV's ports answer.
2. **Stay on the phone.** `sw.js` answers each visit from its cache
   (`tvremote-loader-v1`) first and refreshes the cache in the background.
   The script can write its own page into that cache; the next visit runs
   it, and it can write itself back each time. It lasts until the user
   clears the site's data.
3. **Rewrite storage**: replace or delete pairings and the page's settings.
4. **Draw any screen** under the loader's address.

The hostile TV's QR code could open any web page without our loader. Only
our origin hands it items 1 and 2, the other TVs' credentials and a
lasting foothold, and those are what the pin guards. **So the pin cannot go
while the panel runs in the loader's origin.**

## What the pin costs

- **A deploy for every panel change.** The loader's bytes change whenever
  the panel or a language table changes. 27 commits changed
  `Loader/site/index.html` between 2026-11-08 and 2026-12-04.
- **Version skew.** A phone holding an older loader refuses a newer TV's
  panel, and says the page and the TV run different versions. A TV built
  from an older commit needs the loader of its own commit. One folder per
  release fixes the skew (decision note), but then each panel change adds a
  folder.

This is why "publish once" is out of reach with the pin.

## Dropping the pin: the panel in a sandboxed frame (option F)

The loader keeps the transport, the credentials and storage. The panel
runs in `<iframe sandbox="allow-scripts">` without `allow-same-origin`, so
its origin is opaque:

- `localStorage`, IndexedDB and the Cache API throw, it cannot register a
  service worker, and it cannot read the loader's page;
- it reaches the loader only through `postMessage`, and the loader passes
  its messages only to the TV of this session.

A hostile TV's panel then reaches nothing but its own TV. Items 1 to 3
above are out of its reach. The pin has no job left, and dropping it cuts
the tie between the loader and the panel: a new panel or a new language
table no longer changes a byte of the loader. The loader then changes only
with its own code: the transport, pairing, the bridge, and its own screens
and their twelve languages.

What stays at risk once the pin is gone, and the answer to each:

| Risk | Answer |
| --- | --- |
| The hostile panel draws a fake screen at our address, for example asking for a password | The loader draws a strip above the frame that the panel cannot cover: the TV's name from its proven hello, its address, when this phone paired with it. No `allow="fullscreen"`. "Pair with another TV?" still asks when the page holds another TV. |
| Every message the loader accepts from the frame | The bridge rules: check `event.source`, a short list of message types, nothing from another TV, no credential, a size cap per TV ([gaps note, Rules the bridge needs](../research/2026-12-05-loader-pages-and-gaps.md#rules-the-bridge-needs)). |
| The frame navigates itself to another page | The loader tears the frame down on any load after the first; the frame's own CSP narrows `connect-src` and `form-action`. |
| Links need `allow-popups` | A popup opens in its own tab with its own address bar, as any link does. |
| A TV the user never meant to pair | As in Home mode: the phone pairs with whoever wrote the link it opened. The strip shows which TV it is. |

**What the frame costs the panel.** Its storage moves to the loader
through the bridge (pointer speed, sent pages, the banner's state). The
keyboard, the safe areas, share, clipboard and downloads all need checking
inside a frame on iOS. The gaps note lists 15 tests for a real iPhone and
an Android phone. Home mode would run the panel in the same frame, so the
loader keeps one path for both modes.

## The other way: a signed panel (option D)

The loader could hold a public key instead of a hash and run any panel
signed with the matching private key. The loader would stay stable, and the
panel would keep its full features in the origin.

| | F: sandboxed frame, no pin | D: signed panel |
| --- | --- | --- |
| A hostile TV's panel | runs, sealed off from storage and cache | refused unless signed |
| A bug in an official panel | contained by the frame | runs in the origin, with items 1 to 3 open |
| An old official panel with a known hole | contained | any signed version runs (a downgrade) |
| New secret to guard | none | the signing key; a leak opens every phone's storage |
| Builds from `main` between releases | work | need a signature, or cannot use Shared |
| A changed build by a user | works, in the frame | needs its own loader and key |
| Panel features | storage, keyboard and share need the bridge | unchanged |

**Recommendation: F without a pin.** F limits the damage a panel can do;
D trusts whoever holds the key. D stays worth revisiting against a
compromised host or Cloudflare account, which F does not cover, and the
two combine.

## Home mode has a gap of its own

Found while writing this note:
[`docs/bugs/2026-12-05-same-name-tvs-share-a-page.md`](../bugs/2026-12-05-same-name-tvs-share-a-page.md).
The TV's own page lived at `http://<name or address>:47801` on every TV.
Room names like Living Room repeat across homes, and private addresses like
192.168.1.20 repeat more often. A phone that scanned a same-named TV in
another home opened the same origin as its own TV's page. With the official
app, the phone lost its home pairing. With a changed build, that TV's page
read the home TV's credential. Neither the pin nor F applies there,
because the TV serves the page itself. Fixed for Home: each TV now draws
its own port from 20000 to 44997 and keeps it, so same-named TVs are
different origins (the bug file's Decision). Shared keeps every TV in the
loader's one origin, so its form of the bug stays open: step 2 of the plan
below.

## The plan for the day Shared is turned on

1. **Frame the panel (F)**, with the bridge rules, the panel's storage in
   the loader, and the identity strip. Remove `PANEL_SHA512` and
   `TABLE_SHA512`; keep the certificate pins, both proofs, and the
   local-network-only rule for links. Version the bridge, since it becomes
   the contract between every published loader and every TV build.
2. **Key the loader's records by host and port, or by a TV id.** Today
   `heldFor`, `isAnotherTV` and `fromLink` in
   `Packages/BrowserCore/Loader/src/pairing.ts` match a record by host
   alone. In the one public origin, a same-named TV in another home then
   counts as the home TV: the phone loses its home pairing, or (with a
   record proven in the last ten days) cannot reach the other TV at all
   ([the bug](../bugs/2026-12-05-same-name-tvs-share-a-page.md)). Since
   each TV now has its own port, host and port tell two such TVs apart in
   all but about 1 in 25000 cases; a TV id in the link closes that too.
3. **Make the first published loader able to retire itself.** On a 404 or
   410 for its own page it deletes its cache, unregisters its worker and
   says this version was withdrawn ([gaps note, gap 1](../research/2026-12-05-loader-pages-and-gaps.md#gaps-worst-first)).
   It also refuses to run inside another site's frame.
4. **Host on Cloudflare Workers static assets**, on a hostname that serves
   nothing else, one folder per loader release, never rewritten. The TV
   names the folder of the loader it carries and turns Shared off when the
   published bytes differ ([decision note](../research/2026-12-05-loader-hosting-decision.md#decision)).
5. **Run the 15 phone tests** from the gaps note.
6. **Then** the owner picks the hostname (`*.workers.dev` or their own
   domain) and gives deploy access (`wrangler login`, or a token limited to
   Workers), and sets `PHONE_REMOTE_LOADER_URL`.

## Not verified

- Every claim about the sandboxed frame on iOS Safari: nothing has run on
  a phone.
- The hostile-panel steps above come from reading `loader.ts` and
  `sw.ts`; no test runs a hostile panel against the public copy, since the
  pin refuses it.
