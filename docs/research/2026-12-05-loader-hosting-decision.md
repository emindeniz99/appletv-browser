# Hosting the public loader: decision and plan

Date: 2026-12-05. Status: recommendation for the owner; nothing deployed,
nothing uploaded. It replaces the recommendation in
[2026-12-05-loader-hosting.md](2026-12-05-loader-hosting.md) and answers
the ChatGPT handoff of 2026-11-15, kept unchanged as input in
[2026-12-05-loader-hosting-decision/chatgpt-handoff-2026-11-15.md](2026-12-05-loader-hosting-decision/chatgpt-handoff-2026-11-15.md).
The read-only checks behind the measured facts are in
[probe.sh](2026-12-05-loader-hosting-decision/probe.sh) next to it.

## Decision

Host the loader as static files on **Cloudflare Workers static assets** in
the owner's existing Cloudflare account, on one hostname that serves
nothing else. Publish each released loader in a folder named after its own
SHA-256 and never rewrite a folder. The TV derives its folder from the
loader bytes it already carries, so the QR code names the exact bytes the
TV was built with. The TV fetches that folder over HTTPS and turns Shared
off, with a reason, when the bytes differ from its own copy.

This gives up one of the owner's wishes: the host and the owner's
Cloudflare account can still change what a phone runs. No free option
today removes that and also keeps the pairings in an origin of their own
(below). What the design adds is that every TV in use checks its own
loader, and anyone can check any folder against the git tag with `curl`
and `shasum`.

Five facts decide it:

1. **Every Arweave gateway tested serves any upload inside every sandbox
   origin.** On `arweave.net`, `ar-io.dev`, `turbo-gateway.com` and
   `ardrive.net`, `https://<our sandbox>.<gateway>/raw/<someone else's ID>`
   answered 200 with `text/html` and no CSP, and on three of them
   `/local/farcaster/frame/<ID>` did the same (measured 2026-12-05,
   `probe.sh`). An attacker uploads a page for free, sends a phone that
   link, and the page reads `tvremote.v1.pairings` from the loader's
   origin. The sandbox stops only `/<other ID>` at the top level, and the
   ar.io sandboxing docs mention no other endpoint
   ([docs](https://docs.ar.io/build/advanced/sandboxing/)).
2. **The IPFS service worker gateway is the only working public IPFS entry
   for browsers, and it cannot host this loader.** `ipfs.io` and
   `dweb.link` now rate-limit and send browsers to `inbrowser.link`
   ([IPFS blog, 2026-08-25](https://blog.ipfs.tech/2026-08-beyond-sponsored-gateways/));
   `<cid>.ipfs.dweb.link` answered 429, and `w3s.link` and
   `nftstorage.link` redirect to `dweb.link` (measured). `inbrowser.link`
   registers its own worker on each CID origin, which the loader's
   `register('sw.js')` at the root of that origin would replace (read from
   both sources, not run), and it fetches only "from providers a
   browser can reach directly" after its HTTP fallback "has been retired";
   Shipyard, which built it, ended its IPFS work in Q3 2026
   ([README](https://github.com/ipfs/service-worker-gateway)).
3. **The loader changes with nearly every panel change**, because it pins
   the panel and each language table by SHA-512. 27 commits changed
   `site/index.html` between 2026-11-08 and 2026-12-04; the four releases
   so far (v0.1.0 to v0.3.0, 2026-12-04 and 05) carry two different
   loaders. Any design that gives each loader its own origin costs every
   Shared phone a new pairing, a stale row on the TV (8 phones at most)
   and a new Home Screen copy each time.
4. **The owner's GitHub user site cannot hold it.** The owner already runs
   project sites at `<user>.github.io/<repo>/`, and they all share the
   origin `https://<user>.github.io` and its `localStorage`. GitHub Pages
   then needs a second account (the organisation the owner declined).
   Cloudflare gives a separate hostname per Worker in the account the
   owner has, and its static asset requests "are free and unlimited"
   ([billing](https://developers.cloudflare.com/workers/static-assets/billing-and-limitations/)).
5. **No browser lets a phone verify the first page it loads.** WebTransport
   needs a secure context, so the page must come from a public HTTPS
   origin; the TV cannot get a certificate a phone trusts for a LAN name
   ([remote.md](../remote.md), When the server runs). Whoever serves that
   origin serves the page and, at least daily, `sw.js` (the service worker
   update check, [Service Workers](https://www.w3.org/TR/service-workers/#soft-update)).
   Detection is the strongest guarantee available, and the TV is the
   party in a position to detect.

## What the loader is today

Measured in the repository on 2026-12-05 at `f18cd8c8`:

| Item | Fact |
| --- | --- |
| Files | `Packages/BrowserCore/Loader/site/index.html`, 64,433 bytes (24,601 gzipped at level 9), SHA-256 `8f9a9f14…a8a965e`; `sw.js`, 812 bytes, SHA-256 `af705255…eae210d`. Nothing else: the page has its script and style inline, and the panel (app.js 780 KB, app.css, one table) arrives from the TV inside the session. |
| Build | `mise run loader` (`scripts/remote/loader.mts`) builds the panel, hashes it, and writes the same `index.html` bytes to the TV's copy `BrowserRemote/Panel/loader.html`. `lint:loader` fails when the committed files differ from a fresh build. |
| Storage | `localStorage` of the loader's origin: `tvremote.v1.pairings` (one credential per TV), `tvremote.v1.tv` (last TV, no secret), the banner's and the network's last state. No cookies, no IndexedDB. |
| Service worker | `register('sw.js')`, relative to the page, so its scope is the page's folder. It caches only the page at `./` and serves it stale-while-revalidate: a changed page on the host reaches the phone on the next visit. |
| CSP | In a `<meta>` tag (`default-src 'none'`, inline script and style by hash, `blob:` for the panel, `connect-src 'self' https: ws:`). A meta CSP cannot carry `frame-ancestors`, so the public copy can be framed today; a host that sets headers can fix that. |
| Transport | WebTransport to `https://<tv>:<udp port>/tvremote/v1` with `serverCertificateHashes` from the QR code. Safari 27.2 on an iPhone opened it in 72 ms with no prompt; Chrome 157 denied a public origin's connection to a local address until Local Network Access allowed it ([2026-11-08-webtransport-remote.md](2026-11-08-webtransport-remote.md)). |
| What the TV checks | The CONNECT's `Origin` must equal the origin of `PHONE_REMOTE_LOADER_URL` exactly (`LoaderOrigin.accepts` in `RemoteLoader.swift`; the server keeps a set of origins, today one). It checks no path and no page bytes. Then the phone proves the pairing key over the session's challenge and the pinned certificate hashes, and the TV proves it back (S5 and M2 in the [design note](../design/2026-11-16-loader-transport-security.md)). |
| What the loader checks | It runs the panel only when its SHA-512 matches `PANEL_SHA512`, and a table only when it matches `TABLE_SHA512`. A link may name only a `.local` name or a private, link-local, CGNAT or loopback IPv4 address. |

What a hostile page in the loader's origin gets: every TV credential the
phone holds, readable and sendable anywhere. With them it can drive each
TV from the phone while the phone is on that TV's network (the TV accepts
the origin), and anyone holding a stolen credential on that network can
open a session from a non-browser client, which sends any `Origin` it
likes. That is the whole reason the origin must hold nothing but the
loader and the host must be honest.

`remote.md` still says the loader is "about 20 KB"; the language tables
took it to 64 KB. That line needs a fix in the implementation change.

## Where the handoff is outdated or wrong

- **Size.** It plans for 20 to 50 KB. The loader is 64,433 bytes and grows
  with each language (it was 20 KB before the tables). It still fits under
  ArDrive Turbo's free size ("Free uploads under 105 KiB",
  [ar.io upload docs](https://docs.ar.io/build/upload/)), with 37 KiB of room.
- **"The loader loads additional JavaScript and CSS".** It loads nothing
  from the host. The panel comes from the TV over the authenticated
  session, pinned by SHA-512, and runs as `blob:` URLs. The host serves two
  files.
- **The ar.io sandbox as origin isolation.** The 52-character Base32 label
  does keep all 256 bits (measured: 52 characters for a 43-character ID),
  and a foreign ID at the top level redirects to its own sandbox. The
  handoff stopped there. The same origin serves any other transaction
  under `/raw/` (all four gateways) and `/local/farcaster/frame/` (three),
  so the sandbox isolates a transaction from other sandboxes, not from
  uploads that someone links inside it. Its own test row, "Unrelated ID
  cannot access the app's origin-scoped storage", fails on every gateway
  tested.
- **`arweave.net` behaves differently from the ar.io docs.** It now answers
  as an AO/HyperBEAM node (`server: Cowboy`, `hashpath: ao:…`) and served a
  JSON manifest at the path origin `https://arweave.net/<id>/` without a
  redirect; it redirected an HTML transaction to its sandbox. Which
  gateway serves what, and how, changes under the ID.
- **The leading candidate.** Arweave with ar.io falls on fact 1. IPFS
  "with a fixed directory CID and multiple pins" falls on fact 2: pins do
  not help when no gateway a phone can use will serve them.
- **Persistence was weighed, origin churn was not.** The handoff names the
  origin change per new ID as something to test. With fact 3 it is the
  main cost: an origin per loader means a new pairing about once a release.
- **"Native trust anchor ... does not automatically authenticate HTML in
  the mobile browser."** True, and it missed what the TV can still do: it
  holds the same bytes as the public page, so it can check the public page
  (below).
- **The release record and signing.** A signed manifest needs a key the
  phone trusts, and the phone has none before the first load; the handoff
  says so itself. A content-named folder gives the same check with no key.

## Where our earlier note was wrong or incomplete

- It recommended a dedicated GitHub organisation. The owner declined a
  second account, and Cloudflare gives an origin of its own without one.
- It assumed a per-release folder named by version. A folder named by the
  loader's SHA-256 does better: the TV can derive it from its own bytes, no
  version and loader can drift apart, and releases that share a loader
  share a folder.
- It left the TV self-check as an idea. With content-named folders the
  check is a byte comparison the TV can make at no cost to the user, and
  it turns the TV into the trust anchor the handoff asked for.
- It listed IPFS as out for the service worker clash and rate limits but
  did not look at Arweave's gateways. Fact 1 is new.
- It measured the loader at 64 KB but `remote.md`'s 20 KB line stayed.

## The handoff's open questions, answered

| Question | Answer |
| --- | --- |
| First-load trust | No candidate removes it. A normal navigation runs whatever the origin's server sends, and the browser re-fetches `sw.js` from that server at least daily. A hash in the page cannot vouch for the page. The trust lands on the origin's operator: Cloudflare and the account for the recommendation, the gateway operator for Arweave or IPFS. |
| Can `sw.js` register on each origin? | Cloudflare, GitHub Pages, Vercel, Netlify: yes, plain static files with a JavaScript MIME type. Arweave via ar.io: the manifest path resolves `./sw.js` inside the sandbox, but the gateway sets the MIME type from the upload's tag (not tested with a worker; moot after fact 1). `inbrowser.link`: the loader's worker would take the gateway's scope `/` and break it (read from both sources, not run). |
| WebTransport and a secure context | Any HTTPS origin with a public certificate qualifies, so every hosted option passes. Chrome additionally asks for Local Network Access on a public origin reaching a LAN address, whatever the host. |
| Pairings across releases | Kept with one origin and many folders; lost with an origin per loader (Arweave sandbox, IPFS CID). |
| Pairings across gateways | Lost: each gateway hostname is another origin. A TV would need every gateway origin in its accepted set, and each phone pairs once per gateway. |
| Turbo free tier | "Free uploads under 105 KiB" (ar.io docs); the SDK examples say 100 KiB. The 64,433-byte loader fits either, and needs a locally generated wallet key, no account. Moot after fact 1. |
| ar.io gateways' terms | Operators run them independently; nothing tested promises a lifetime. Some resolvers answer `0.0.0.0` for their sandbox names: the resolver of the network this was measured from did so for `turbo-gateway.com` and, in an earlier run, `ar-io.dev` sandbox names, while 1.1.1.1 answered with real addresses. |
| Pinata, Filebase, 4EVERLAND | Pinata and Filebase free plans give a dedicated gateway on a path under the vendor's hostname (earlier note), which is a mutable origin of the account, so no gain over Cloudflare. 4EVERLAND's subdomain gateway served a CID directly and refused another CID under it (measured), so it is the one IPFS route that could work; its pricing page answered 404 and it states no commitment. |
| Cloudflare Pages and Workers | Free; static asset requests unlimited; per-hostname origins on `workers.dev` and `pages.dev` (both on the Public Suffix List); `_headers` can add response headers ([headers](https://developers.cloudflare.com/workers/static-assets/headers/)). Default `Cache-Control: public, max-age=0, must-revalidate`. |
| Vercel Hobby | Free, 100 GB transfer, a paused team waits 30 days and "doesn't resume on its own" ([fair use](https://vercel.com/docs/limits/fair-use-guidelines)); "You shall only use the Services under a Hobby plan for your personal or non-commercial use" ([terms](https://vercel.com/legal/terms), section 4). Works, with a third account and a usage clause the host interprets. |
| Netlify, Codeberg Pages, GitHub Pages | As in the earlier note: Netlify 300 credits a month; Codeberg Pages on a new backend that calls its docs a work in progress; GitHub Pages free for public repositories, but the origin is per account. |
| The August 2026 IPFS change | Confirmed: rate limiting "has begun on ipfs.io and dweb.link" and visitors are redirected to `inbrowser.link`; Cloudflare's public IPFS gateway closed on 2024-08-14. |

## Designs the handoff missed

### The TV as the trust anchor

The TV already ships the exact bytes of the public page
(`Panel/loader.html` equals `site/index.html`). So:

- **The QR code names the bytes.** The TV computes the folder from its own
  copy: `<base>/<first 22 characters of base64url SHA-256(loader.html)>/`
  (128 bits). The xcconfig keeps only the base. A TV on 0.3.0 opens the
  0.3.0 loader whatever has been published since, with no version string
  to keep in step.
- **The TV checks the host.** When Shared is chosen, and then once a day
  while the server runs, the TV fetches its folder's `index.html` and
  `sw.js` over HTTPS and compares SHA-256 with its own copies. On a
  mismatch, a 404 or a network failure, it dims Shared with the reason and
  the QR code opens its own page. A host that swaps the page for everyone
  is caught by every TV; a host that serves the TV one thing and phones
  another is not. With static assets and no Worker script, telling them
  apart takes a change to the account's configuration, which is the
  owner-account risk this design accepts and states.
- **The phone cannot check.** A hostile page would skip any check it ran
  on itself, and the TV cannot see which bytes the phone runs. This stays
  a residual risk, written down as such.

### Serving the loader from the TV over HTTPS

It would remove the public host. It needs a certificate a phone trusts for
the TV's name: a project domain with wildcard DNS and a certificate per TV
(Plex's `plex.direct`), which costs a renewal and a server issuing
certificates, or a certificate warning the user clicks through, which
accepts the interception Shared exists to stop. Home mode already serves
the loader from the TV over HTTP; Shared exists because that page is not a
secure context and cannot use WebTransport. Rejected, as in option E of
the design note.

### An immutable release with a mutable pointer

ArNS, IPNS and DNSLink give a stable name over immutable content. Whoever
holds the name's key or DNS changes what phones run, so the pointer is the
trust root again, and ArNS costs tokens. With the TV deriving its URL from
its own bytes, no pointer is needed at all.

### An origin per loader, and moving pairings

With an origin per loader, a phone could carry its pairing forward: the
old page, still accepted by the TV, asks for a transfer secret (the
protocol has one for Add to Home Screen) and opens the new origin with it
in the fragment. That needs the TV to accept the previous origin for a
while and a "move" path through both loaders, and Home Screen copies still
stay behind. It answers a cost that the one-origin design does not have.

## Options side by side

"Owner-proof" means the owner's account cannot change what a phone runs
under the URL a TV build names.

| Option | Origin holds only the loader | Who can change the bytes | Check against git | iPhone Safari works | Pairings after a loader change | Lasts without upkeep | Cost | Owner-proof |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **Cloudflare Workers, content-named folders, TV self-check** | yes | the account, a deploy token, Cloudflare; every TV checks its folder | `curl` + `shasum` | yes (same as any HTTPS origin) | kept | while the account and the worker's name exist | free | no; untargeted changes are caught |
| Cloudflare Pages, same layout | yes | same | same | yes | kept | same; supported, with a Pages-to-Workers migration guide | free | no, same |
| GitHub Pages, owner's user site | no: shared with the owner's project sites | the account, GitHub | same | yes | kept | while the account exists | free | no |
| GitHub Pages, dedicated organisation | yes | members with write, GitHub | same | yes | kept | while the organisation exists | free | no |
| Vercel Hobby | yes | the account, a token, Vercel | same | yes | kept | 30-day pause over limits; non-commercial clause | free | no |
| Netlify | yes | the account, a token, Netlify | same | yes | kept | credits | free within 300 credits | no |
| Arweave, ar.io sandbox | **no: `/raw/<any ID>` in the same origin** | the gateway | ID binds the bytes | not tested | lost | data yes; each gateway's service unknown | free under 100 KiB | yes, but isolation fails |
| IPFS via `inbrowser.link` | yes per CID | the gateway's worker code | CID from source | breaks the loader's worker | lost | providers must be browser-reachable; maintainers changed | free pins, small | yes, gateway trusted |
| IPFS, other subdomain gateways | yes per CID (4EVERLAND tested) | the gateway | CID from source | not tested | lost | best effort, rate limits | free pins | yes, gateway trusted |
| The TV over HTTPS | yes | the TV | n/a | only with a trusted certificate | kept | needs a domain and issuer | renewal | n/a |
| Custom domain on any host | yes | as the host, plus registrar and DNS | same | yes | kept | until a renewal lapses | about US$10 a year | no |

## Recommendation in full

1. **Host:** one Worker with static assets only (no script, so no billing
   and no code that varies responses), named for the loader, with
   `preview_urls` and version URLs off so no other hostname serves it. Its
   origin is `https://<worker>.<account subdomain>.workers.dev`.
2. **Layout:** `/<folder>/index.html` and `/<folder>/sw.js` for each
   released loader; `/` answers 404. Folders are append-only: the deploy
   rebuilds the whole set from git tags each time, checks each folder's
   name against its bytes, and drops a folder only when the repository's
   yank list names it.
3. **Headers** (`_headers`): `Content-Security-Policy: frame-ancestors
   'none'`, `X-Content-Type-Options: nosniff`, `Referrer-Policy:
   no-referrer`. The meta CSP stays as it is.
4. **The TV:** the base URL in `Config/App.xcconfig`; the folder from its
   own loader bytes; the accepted `Origin` unchanged; the self-check above.
5. **The folder hop.** A bookmark or Home Screen copy keeps the folder it
   was opened from, and after a TV update that folder's loader refuses the
   new panel. So the TV's hello, which the loader reads only after the TV
   proved the key, names the TV's folder, and a loader in another folder
   moves the page there (`location.replace('../<folder>/')`, nothing secret
   in the address). Storage survives because the origin stays. No loader
   is published yet, so the first published one can carry this.
6. **Builds between releases:** their loader is not published, so the
   self-check finds a 404 and Shared says the phone page for this build is
   not published, pointing at Home mode or a release. A test copy still
   uses `-WBRemoteLoaderURL`.

Rules the owner keeps: never rename or delete the Worker or change the
account's `workers.dev` subdomain, since either moves the origin and every
TV's baked URL; whether Cloudflare hands a freed name to another account
was not checked.

## Implementation plan

Phase 0, the owner (before any code lands):

1. Pick the Worker's name and confirm the account's `workers.dev`
   subdomain is one to keep.
2. Choose how deploys run: (a) GitHub Actions with a Cloudflare API token
   scoped to Workers Scripts edit on this account, stored as a secret of a
   GitHub environment that requires the owner's approval per run; or (b)
   an agent runs `wrangler deploy` on this Mac after the owner logs
   wrangler in. (a) costs one click per release; (b) one login per
   session.
3. Approve the first publish after reading its diff. Nothing is permanent
   here, but a published folder is what phones will run.

Phase 1, an agent (one branch, no deploy):

1. `scripts/remote/loader.mts`: also write `Panel/loader-sw.js` (or its
   SHA-256) for the TV's check, and print the folder name.
2. `scripts/remote/publish-loader.mts`: assemble `out/loader-site/` from
   the release tags (`git show <tag>:…/site/…`), skip the yank list, check
   names against bytes, write `_headers` and `wrangler.jsonc`. A test
   fails when a folder's name and bytes disagree or a published folder
   disappears without a yank entry.
3. Loader and TV: the hello's folder name and the hop (above), with a
   `loader-fake-tv` case proving an unproven hello cannot move the page.
4. Swift: `LoaderFolder` (base plus hash of the bundled loader),
   `PHONE_REMOTE_LOADER_URL` becomes the base, and the self-check in
   `PhoneRemote` with its reason string in every language. Tests for the
   derivation and for each failure (mismatch, 404, offline).
5. Docs: `remote.md` (where it is hosted, the 64 KB size, the self-check),
   the design note's hosting paragraph, `CONTRIBUTING.md` (the release
   step), and this note's status.

Phase 2, deploy (after the owner's approval):

1. Deploy, then `curl` each folder and compare with the tag.
2. A scheduled job in this repository does the same comparison daily and
   opens an issue on a mismatch. It keeps running while the repository
   gets commits.

## Acceptance tests on real devices

| Test | Pass |
| --- | --- |
| iPhone Safari, iOS 27, first scan in Shared | The folder loads, `sw.js` registers with the folder as scope, the phone enrols, the panel runs. |
| Same phone, airplane mode, reopen | The page opens from the worker's cache and says the TV is unreachable. |
| Chrome on iPhone | Same as Safari (WebKit). |
| Chrome on Android | Pairs after the Local Network Access prompt; record what the prompt says. |
| TV update with a new loader | A scan opens the new folder and the phone keeps its pairing (no new row on the TV); a bookmark of the old folder hops to the new one after the TV's proof. |
| TV on an older release | Its folder still loads and pairs while a newer one is published. |
| Self-check, tampered folder | Serve a changed byte under a test Worker with `-WBRemoteLoaderURL`: the TV dims Shared with the reason and the QR code opens the TV's page. |
| Self-check, unpublished build | A build from an unreleased commit shows the not-published reason. |
| Framing | A page on another origin cannot frame the loader (`frame-ancestors`). |
| Home Screen copy | Added from a folder, it pairs on its own; after a TV update to a new loader it hops to the new folder and stays in the standalone window. |

## Failure and recovery

- **Cloudflare outage or account loss.** TVs' self-checks fail, Shared dims,
  Home mode works. Recovery: a new host is a new origin, so a release with
  the new base and one scan per phone.
- **A folder turns out to have a hole.** Add it to the yank list and
  deploy; TVs on that build see a 404, dim Shared and tell the user to
  update. Older folders share the origin, so a hole in any published
  folder exposes the pairings of every phone; yank promptly.
- **The owner's account or token is abused.** An untargeted change trips
  every TV's check and the daily job; a targeted one does not. Rotating
  the token and redeploying from tags restores the bytes; phones that ran
  the bad page should be removed on the TV and paired again.
- **A storage format change.** Every published folder reads
  `tvremote.v1.pairings`, so a new format takes a new key and leaves the
  old one readable.

## Revisit when

- An ar.io gateway refuses `/raw/` and other ID endpoints on sandbox
  hostnames (then Arweave gives an owner-proof origin per loader, at the
  cost of a scan per loader change).
- A browser ships a way to pin a top-level document's hash, such as the
  proposals for web application integrity and transparency.
- `inbrowser.link` lets a site keep its own worker, and publishes a
  provider path that a pinning service supports.
- The loader stops changing with each panel change (a signed bundle,
  option D in the design note), which makes an origin per loader cheap.

## Not verified

- Shared against any public host on a real iPhone and Apple TV.
- The loader's `sw.js` on an Arweave or IPFS gateway (not uploaded).
- Whether a deleted Worker's or a renamed account subdomain's name can be
  claimed by another Cloudflare account.
- 4EVERLAND's free plan and terms (its pricing page answered 404).
- Whether a Home Screen copy without a manifest stays in its standalone
  window when it moves to a sibling folder, and keeps its storage
  (expected, since storage is per origin).

## Sources

Measured on 2026-12-05 with `probe.sh` (GET requests only) and in the
repository at `f18cd8c8`. Documents read the same day:
[ar.io sandboxing](https://docs.ar.io/build/advanced/sandboxing/),
[ar.io upload](https://docs.ar.io/build/upload/),
[IPFS: beyond sponsored gateways](https://blog.ipfs.tech/2026-08-beyond-sponsored-gateways/),
[service-worker-gateway README](https://github.com/ipfs/service-worker-gateway),
[Workers static assets billing](https://developers.cloudflare.com/workers/static-assets/billing-and-limitations/),
[Workers static assets headers](https://developers.cloudflare.com/workers/static-assets/headers/),
[workers.dev routing](https://developers.cloudflare.com/workers/configuration/routing/workers-dev/),
[Vercel Hobby](https://vercel.com/docs/plans/hobby),
[Vercel fair use](https://vercel.com/docs/limits/fair-use-guidelines),
[Vercel terms](https://vercel.com/legal/terms),
[Public Suffix List](https://publicsuffix.org/list/public_suffix_list.dat),
[Service Workers, soft update](https://www.w3.org/TR/service-workers/#soft-update).
The earlier note's sources cover GitHub Pages, Cloudflare Pages, Netlify,
Codeberg and the IPFS public utilities.
