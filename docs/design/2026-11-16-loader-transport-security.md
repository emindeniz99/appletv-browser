# The public loader and the secure transport: threat model and fixes

Written 2026-11-16, before the code, for the two HIGH findings the
pre-public security scan left on the phone remote's public HTTPS loader
(S5, S6) and one MEDIUM (M8). The public loader is off
(`PHONE_REMOTE_LOADER_URL` is empty), so none of them can be reached in a
build today. This note is the case for turning it on; where the loader is
hosted stays the owner's decision. How the remote works:
[`remote.md`](../remote.md).

## The findings

- **S5.** The secure transport (WebTransport, pinned to the TV's
  certificate) accepted the bearer token alone: `{"t":"auth","token"}`
  opened a session. Home mode sends the same token in the clear, as a
  WebSocket protocol name. Anyone who saw one Home-mode connection could
  open a secure session as that phone, from anywhere the TV's UDP port
  answers.
- **S6.** The public loader runs the JavaScript that the TV named in the
  URL fragment sends (`run(bundle)`), in the loader's origin, whose
  `localStorage` holds the credential of every TV that phone has paired
  with. Any address that answers WebTransport with a certificate whose hash
  the link names counts as a TV. A link
  `<loader>#v=2&a=<attacker host>&w=1&p=443&c=<attacker hash>&s=<any>` is
  enough: the loader stores it, connects, gets a hello and asks for the
  panel, and the attacker's script then reads every pairing. The attacker
  needs no access to the victim's network: a public host with a
  self-signed P-256 certificate works.
- **M8.** In Home mode the QR code names the TV by its `.local` name. A
  device on the LAN that answers mDNS for that name before the TV does
  serves its own page at the TV's origin, `http://<tv>.local:47801`, and
  reads that origin's credential.

A fourth path came up while reading the code: a rescan (`readPairing`)
kept an enrolled phone's credential but took the link's certificate hashes.
A crafted link naming the real TV's address with the attacker's hash, plus
an ARP or mDNS spoof to send the phone to the attacker, handed the attacker
the phone's token for that TV, which S5 then turned into a session.

## Who attacks, before and after

| Attacker | Before | After |
| --- | --- | --- |
| **On the LAN** (sees and can change traffic: Wi-Fi, ARP, mDNS) | Home: reads the token off the WebSocket (S5) and opens a secure session as the phone; serves a fake page at the TV's name (M8) or address and reads the credential. Shared: with a crafted link and a spoof, gets the token (above). | Home: unchanged, the accepted home-LAN risk (M8 stays open, below). The token from Home opens no secure session: a session needs a proof made with the key. Shared: a relay through a fake TV fails, because the proof names the certificates the phone pinned and the TV refuses one that is not its own. The attacker can still show a fake TV to a phone that opens their link (no credential, no proof it can use; the user could type into it). |
| **A page at the loader's origin** (a changed loader, a compromised host, or another page on the same origin) | Reads every pairing in `localStorage` and drives each TV from anywhere its port answers. | The same for a page that runs in the origin. Nothing in code can stop same-origin script. What changes: hosting must give the loader an origin of its own (below), and a stolen token alone no longer opens a session (it still has the credential next to it). |
| **A fake TV** (any host that answers WebTransport with a pinned self-signed certificate) | Runs its script in the loader's origin (S6): every TV's credential. Until 2026-12-04 (M2): its hello opened the session, its hashes were stored as the TV's for ten days, and it could replace the phone's credential. | Its panel is not run unless it is byte for byte the panel this loader was built with. Its address must be a `.local` name or a private, link-local, CGNAT or loopback IPv4 address, so a host on the internet is refused before any connection. A link that names a TV other than the one this page already uses asks first. Its hello must prove the pairing's key, so without the secret it opens nothing and stores nothing ([M2](#m2-the-tv-proves-the-key-too)). |

## How to compare

The same four questions for every option:

1. **Security:** which attacker it stops, and what it leaves.
2. **Cost at pairing:** extra steps, extra waiting, or new failure modes.
3. **Complexity:** new code on the TV and in the loader, new state, new
   things to deploy.
4. **Safari on iOS 27:** what it needs from the browser. The public loader
   is a secure context (HTTPS); the TV's own copy is plain HTTP, where
   `crypto.subtle` does not exist (`remote.md`, Crypto choice).

## S5: what proves the phone is paired

| Option | Security | Cost at pairing | Complexity | Safari |
| --- | --- | --- | --- | --- |
| **A. Per-transport tokens** (a second token, from another label, only for the secure transport) | Stops the Home-mode token from opening a secure session. Still a bearer secret: whatever endpoint the pinned hash picks gets it, so the crafted link above still leaks it. | None | Smallest: one label on each side | Nothing new |
| **B. A challenge that proves the key, bound to the pinned certificates** (the TV sends a random challenge; the phone answers HMAC-SHA-256 over it and the hashes it pinned, under a key derived from its secret) | No secret on the wire. A recorded proof fails on a new challenge; a wrong key fails; a fake TV that relays the real TV's challenge gets a proof naming its own certificate, which the TV refuses. This is the job WebAuthn's `clientDataJSON` does by naming the origin. | None. One more round trip inside the session (milliseconds on a LAN). | Small: an HMAC on each side, one message, and the TV remembering the hashes of its retired certificates (a phone may still pin one) | WebCrypto HMAC in a secure context (the only place the secure transport runs) |
| **C. A PAKE for pairing** (SRP as HomeKit's pair-setup does, or SPAKE2 / CPace) | Protects a low-entropy pairing secret from offline guessing. The QR code carries 32 random bytes, so there is nothing to protect; the typed code already sends its credential sealed to an X25519 key. Does not by itself prove the key in later sessions. | None | Large: no PAKE in WebCrypto or CryptoKit, so a JS library in the page that holds the key, and our own Swift side | A vendored library |
| **D. A device key pair per phone** (WebAuthn style: the phone makes a non-extractable P-256 or Ed25519 key, the TV keeps the public half, each session signs the challenge) | Best of the four: the TV keeps nothing that opens a session, and a script in the loader's origin can use the key but never copy it, so access ends when that page closes. | None | Medium to large: enrolment changes on both transports; the key lives in IndexedDB as a `CryptoKey`; Home mode has no WebCrypto on HTTP, so it would need tweetnacl's Ed25519 and its own path | ECDSA P-256 and Ed25519 in WebCrypto (Safari 17 and later); `CryptoKey` in IndexedDB |
| **E. Mutual TLS** (a client certificate per phone) | Strong | Installing a profile on every phone | Large | WebTransport cannot present a client certificate from script; not possible |

**How others do it.**

- **Apple's own pairing** (HomeKit, and the Apple TV's Companion protocol
  that the Remote app and pyatv use): pair-setup is SRP with a PIN shown on
  the TV, then long-term Ed25519 keys on both sides; every connection runs
  pair-verify, a Curve25519 exchange in which each side signs and proves
  its key. That is option C for the first pairing and D for every session.
- **Google Cast:** the sender checks that the receiver is a real Cast
  device with a challenge the device signs with a key whose certificate
  chains to Google's CA. That is a key-proving challenge, with a
  manufacturer CA instead of a pinned hash.
- **Kodi's web remote** (Chorus2): HTTP Basic credentials, by default over
  plain HTTP, sent on every request: a bearer secret in the clear, weaker
  than our Home mode.
- **Plex:** an account token (`X-Plex-Token`), a bearer, sent over HTTPS;
  each server gets a public certificate under its own `plex.direct` name.
- **Home Assistant:** OAuth-style access and refresh tokens, bearers, over
  the instance's own origin (HTTPS when the owner sets it up).

Bearer tokens over TLS (Plex, Home Assistant) are common, and safe as long
as TLS ends at the right server. Ours cannot rely on that alone: the
certificate the phone trusts comes from a link, and a link can be crafted.

**Chosen: B.** It closes S5 and the crafted-link path with no new step for
the user and one small primitive on each side, and every piece runs where
the secure transport runs. D is the close second: it adds protection
against a script in the loader's origin, which B does not, at the cost of a
new enrolment on both transports and a key store in IndexedDB. B does not
block D later: D replaces the HMAC with a signature over the same
challenge and certificate list.

The proof, as built:

- key: the first 32 bytes of SHA-512(`tvremote/v2/auth` ‖ secret), for the
  code's secret, a typed code's, a transfer secret or a phone's credential
  alike;
- message: `tvremote/v2/proof` and a newline, the 32-byte challenge, then
  the pinned hashes joined by commas;
- the TV accepts it once, within the 10 s it gives a session to
  authenticate, and only if every pinned hash is one of its own
  certificates, current or retired (it keeps the last eight hashes).

## S6: what code may run in the loader's origin

| Option | Security | Cost at pairing | Complexity | Safari |
| --- | --- | --- | --- | --- |
| **A. Pin the panel by hash** (the loader is built with the SHA-512 of the panel and runs no other) | A fake TV can send its bundle; it is not run. No downgrade: an older panel has another hash. | None. A public loader must be published again with every TV build that changes the panel; until then a Shared phone is told the versions differ and offered the TV's own page. | Small: one hash at build time, one comparison | SHA-512 through WebCrypto (HTTPS) or the TV's `nacl.js` (HTTP) |
| **B. Subresource Integrity** (`<script integrity>`) or a CSP hash for the panel's script | The same as A, enforced by the browser | Same as A | Smaller in code, but SRI is defined for fetched resources and the panel arrives as a message and becomes a `blob:` URL; whether Safari checks integrity on a `blob:` script is not something to rely on | Uncertain for `blob:`; A's own check is the same guarantee without it |
| **C. Serve the panel from the loader's origin** (the TV sends data only) | Same as A | Same skew in the other direction: an old panel against a new TV | Medium: two ways to get the panel (the TV's own copy still needs the TV's) | Nothing new |
| **D. A signed bundle** (the build signs the panel with an Ed25519 key; the loader checks the signature) | Any panel the key signed runs, so no version skew, but also every old one (downgrade), and the key on the build machine becomes the root of trust for every phone | None | Medium: key handling in the build, a signature check on both copies | Ed25519 in WebCrypto (Safari 17+); tweetnacl on HTTP |
| **E. One origin per TV** (Plex's `plex.direct` way: `<tv-id>.loader.example`, wildcard DNS and certificate) | A fake TV's code reaches only its own origin | None | High: a domain, wildcard DNS and TLS, and the TV's origin check per TV; GitHub Pages cannot do it | Nothing new |
| **F. A sandboxed frame for the panel** (opaque origin, `postMessage` bridge) | Code from a fake TV runs but cannot read storage | None | Medium: the bridge; the panel loses `localStorage` (pointer speed, sent pages, the banner's state) and needs `allow-popups` for links | `sandbox` and `srcdoc` work; storage throws in an opaque origin |
| **G. Per-TV records inside one origin** (one key per TV, or encrypted records) | Nothing against code in the origin: it reads every record and every key | None | Small | n/a |

**How others do it.** Google Cast receivers run web apps that Google
registered by app ID and that load from their own HTTPS origin, never code
the device sends. Apple's Remote app is a native app with no web code to
inject. Home Assistant and Kodi serve their UI from the device itself,
which is our Home mode: the device is the origin, so it cannot be "another"
device's code. Plex gives each server its own origin (E).

**Chosen: A, with three guards around it.**

- **The panel's hash.** `scripts/remote/loader.mts` builds the panel
  first and builds the loader with the SHA-512 of the bundle
  (`JSON.stringify([html, css, js])`, base64url). The loader runs the
  bundle only when its hash matches; otherwise it runs nothing, closes the
  connection and says why. `lint:loader` keeps the two in step.
- **Only addresses on the local network.** A link's `a` must be a `.local`
  name or an IPv4 address in 10/8, 172.16/12, 192.168/16, 169.254/16,
  100.64/10 (CGNAT, some shared networks) or 127/8. The TV writes nothing
  else. A host on the internet cannot pose as a TV.
- **Per-TV records that a link cannot rewrite.** A link that names a TV the
  page already holds, on any port, keeps that TV's credential. While a TV
  that proved the key sent its certificate hashes within the last ten days
  (the longest a confirmed pair stays in use, `CertificateSchedule`), the
  link changes none of them. Until 2026-12-04 it could narrow them, which
  locked a phone out (L1). Older records take the link's hashes, at most
  four (a TV not seen for weeks has new certificates), which the proofs make
  safe: a foreign hash makes the TV refuse, with 4409, and a host that
  answers at it cannot prove the key ([M2](#m2-the-tv-proves-the-key-too)).
- **A new TV asks first** when the page already uses a different one:
  "Pair with another TV?", with its address. The first pairing on a phone
  does not ask: there is nothing on the page to take, and a scan stays one
  step.

A and D are close. D removes the need to publish the loader with every
panel change; A has no signing key to protect and refuses old panels. For
a loader the owner publishes from the same repository as the TV build, A's
cost is one deploy step, so A wins; D is the one to revisit if the loader
and the TV ever ship on different schedules.

**Hosting requirement that code cannot replace.** The loader's origin must
hold nothing but the loader. A GitHub Pages project site
(`<user>.github.io/<repo>/`) shares its origin, and so its `localStorage`,
with every other project site of that user; any of them could read every
pairing. Use a custom domain, or a user or organisation site that serves
only the loader.

## M8: the `.local` name in Home mode

Still open, and left so on purpose. The two ways to name the TV in the
code each trust the LAN:

- the `.local` name (today): any device on the LAN can answer mDNS for it;
- the IPv4 address: any device on the LAN can claim it with ARP, and the
  address can move to another device after a DHCP renewal (already in the
  threat model).

Both are the active LAN attacker that Home mode accepts, and Shared is the
answer to it. Switching to the address would trade the spoof for the
DHCP risk and lose a pairing every time the router gives the TV a new
address. The threat model in `remote.md` now names mDNS next to ARP, and
[`bugs/2026-11-16-home-mode-mdns-spoof.md`](../bugs/2026-11-16-home-mode-mdns-spoof.md)
keeps the choice open for the owner.

## M2: the TV proves the key too

Added 2026-12-04 for the security review's M2 and L1
([`bugs/2026-12-03-loader-trusts-unproven-tv.md`](../bugs/2026-12-03-loader-trusts-unproven-tv.md),
[`bugs/2026-12-03-loader-link-locks-out-phone.md`](../bugs/2026-12-03-loader-link-locks-out-phone.md);
the options compared are in the first). S5's proof protects the TV. The
phone took whoever held a certificate it pinned, and a link can name any
certificate. Now the TV's hello carries an HMAC under the same proof key
over its own label, the session's challenge, a nonce the phone sent with
its proof and the hashes the hello names (`SecureAuth.helloMAC`,
`isTVProof` in `Loader/src/pairing.ts`). The loader opens the session,
and stores hashes as proven (`provenAt`), only after that MAC checks out.

For a first pairing the secret is the link's code, so the hello proves
only that the TV knows what the link says: whoever wrote the link does.
A page that holds nothing still pairs with the TV its link names, as
before, and a page that holds another TV asks first.

### What the loader reads before the TV proves itself

On the secure transport a message reaches the loader before the TV could
prove anything: the TLS end is whoever holds a pinned certificate. The
loader reads exactly these, and drops every other message unread
(`PRE_PROOF` in `Loader/src/pairing.ts`):

| Message | What it may do |
| --- | --- |
| `challenge` | Once per session: the loader answers with its proof (`proof`, with its nonce). A second one ends the session. Nothing is stored. |
| `hello` | Opens the session only when its MAC proves the key over this session's challenge and nonce; then its hashes are stored with `provenAt`, and a page that holds a code enrols. Without the proof the session ends, nothing is stored, and the page asks for a scan, as for 4409. A page that holds a credential ignores `enrol`, and takes an `enrolled` only when its session asked to enrol. |
| `close` (and the session's own close code) | 4409: the pairing stays, the page asks for a scan. 4403, 4410, 4429: they answer a code, so a page holding a code forgets it; a page holding a credential keeps its pairing and asks for a scan. 4401: the page forgets the pairing; it tries the code it kept from a scan only when a TV that proved the key sent its hashes in the last ten days, since with hashes from a link the refusal may be the link's author and the code theirs. |

`loader-fake-tv.test.mts` runs the real loader against a fake TV and sends,
before the proof, every message type the loader and the panel read (taken
from their sources) and one nobody does; it fails if any has an effect.
`loader-pairing.test.mts` fails if `PRE_PROOF` gains a member, and
`RemoteLoaderTests` if the loader stops consulting it before the hello's
check. Home mode needs none of this: every WebSocket message is sealed
under the pairing's key, so a hello that opens came from someone who holds
it, and the page itself came from the TV.

What a refusal can still do is the runner-up's ground (B in the bug file):
a fake TV can make a page whose hashes came from a link forget its
pairing, which costs a scan. Signed refusals would need a TV identity key.

## Not verified

The secure transport on the Apple TV and a real iPhone (the simulator and
WKWebView on the Mac carry `e2e-secure`); where the loader is hosted.
