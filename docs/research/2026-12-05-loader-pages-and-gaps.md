# The loader on GitHub Pages, and what option F leaves open

Date: 2026-12-05. Status: research for the owner; nothing deployed,
uploaded or created. It builds on
[2026-12-05-loader-hosting-decision.md](2026-12-05-loader-hosting-decision.md)
(Cloudflare Workers, content-named folders, the TV's own check) and asks
what changes when the panel moves into a sandboxed frame (option F in the
[design note](../design/2026-11-16-loader-transport-security.md#s6-what-code-may-run-in-the-loaders-origin))
and the loader is published once per protocol under `/v1/`, `/v2/`. The
read-only checks behind the measured lines are in
[probe.sh](2026-12-05-loader-pages-and-gaps/probe.sh). Every source was
read on 2026-12-05.

## Answers in brief

1. **GitHub Pages works only with an origin of its own:** a custom domain on
   the appletv-browser project site, or the user site of an account that
   publishes nothing else. The owner's `<user>.github.io` origin cannot
   hold the loader. Pages sends no headers you choose, so the loader gets
   no `frame-ancestors`, no `Clear-Site-Data` and no cache control.
   Cloudflare Workers static assets gives all three on a hostname of its
   own, free, and stays the better host.
2. **No header or browser feature isolates storage by path.** The Service
   Worker spec says it outright: the path "is not considered a hard
   security boundary, as only origins are". Suborigins never shipped; CSP
   `sandbox` makes the page lose its own storage too. A shared github.io
   origin cannot be made safe. A per-phone non-extractable key (option D)
   stops a same-origin page from copying the credential, not from using it
   while it runs.
3. **Option F closes S6 and keeps the origin rule.** Seven gaps remain, the
   worst first: a withdrawn loader keeps running from the phone's service
   worker cache; "one deploy per protocol" does not fit a loader that also
   holds UI text and pairing logic; the sandboxed frame breaks several panel
   features on iOS until measured; the bridge has its own traps; a TV whose
   link the user opened can still phish; Chrome's local network prompt and
   WebKit's coming one; and on Pages, clickjacking of the "Pair with another
   TV?" step.
4. **Recommendation:** Cloudflare Workers static assets, option F, one
   immutable folder per loader release under a protocol prefix, a
   self-retiring service worker in the very first published loader, and
   the device measurements listed at the end before anything is published.

## 1. GitHub Pages in depth

### Origins

| Site | URL | Origin | Shares storage with |
| --- | --- | --- | --- |
| User or organisation site | `https://<owner>.github.io/` | `https://<owner>.github.io` | every project site of that account |
| Project site | `https://<owner>.github.io/<repo>/` | `https://<owner>.github.io` | the user site and every other project site of that account |
| Project site with its own custom domain | `https://loader.example/` | `https://loader.example` | nothing, if the domain serves only this site |
| Project site when the user site has a custom domain | `https://<user-site-domain>/<repo>/` | the user site's domain | everything under that domain |

GitHub's own words: user sites live at `<owner>.github.io` and project
sites at `<owner>.github.io/<repositoryname>`
([About Pages](https://docs.github.com/en/pages/getting-started-with-github-pages/about-github-pages)).
A custom domain on the user site "will be used for all project sites owned
by the same account", and a repository can override it with its own
([custom domains](https://docs.github.com/en/pages/configuring-a-custom-domain-for-your-github-pages-site/about-custom-domains-and-github-pages)).
So the loader must never sit under the user site's custom domain either.

A project site with its own domain leaves the shared origin: the github.io
path answers with a redirect. Measured on two well-known project sites:
`https://jekyll.github.io/jekyll/` and `https://twbs.github.io/bootstrap/`
answered `301` to their domains. Those redirects went to `http://`, because
those owners never turned on Enforce HTTPS; the loader's site needs it on.

### A custom domain on the project site

- **Origin.** Its own. This is the GitHub variant that needs no second
  account and keeps the deploy in this repository.
- **HTTPS.** GitHub requests a Let's Encrypt certificate after a DNS check;
  "Enforce HTTPS" redirects HTTP to HTTPS
  ([HTTPS](https://docs.github.com/en/pages/getting-started-with-github-pages/securing-your-github-pages-site-with-https)).
  GitHub sends no `Strict-Transport-Security` header (measured on
  `pages.github.com` and `octocat.github.io`), and `github.io` itself is not
  on the HSTS preload list (hstspreload.org answered `unknown`). A domain
  under a preloaded TLD (`.dev`, `.app`, `.page`) is HTTPS-only in browsers
  without any header. The QR code uses `https://`, so this matters only for
  someone who types the address.
- **Takeover.** If Pages is turned off, or the domain is removed from the
  repository, while DNS still points at GitHub, "someone else" can host a
  site on it; GitHub tells you to verify the domain, which "stops other
  GitHub users from taking over your custom domain" and covers its
  immediate subdomains. Wildcard records stay at "immediate risk of domain
  takeovers, even if you verify the domain"
  ([verifying](https://docs.github.com/en/pages/configuring-a-custom-domain-for-your-github-pages-site/verifying-your-custom-domain-for-github-pages)).
  Verification does nothing against the other two ways to lose the
  origin: the registration lapses, or someone with the registrar or DNS
  account points the name elsewhere and gets a certificate there.
- **Rename.** Renaming the repository redirects everything "with the
  exception of project site URLs", and GitHub recommends a custom domain
  for that reason
  ([renaming](https://docs.github.com/en/repositories/creating-and-managing-repositories/renaming-a-repository)).
  With a custom domain the loader's address survives a rename.

### A dedicated organisation's user site

`https://<org>.github.io` holds only the loader as long as no other
repository of the organisation turns Pages on. An owner can forbid members
from publishing Pages sites
([organisation setting](https://docs.github.com/en/organizations/managing-organization-settings/managing-the-publication-of-github-pages-sites-for-your-organization));
the page does not say whether that binds owners. A deleted organisation's
name becomes available to anyone after 90 days
([deleting](https://docs.github.com/en/organizations/managing-organization-settings/deleting-an-organization-account)),
and a renamed account's old name at once
([username changes](https://docs.github.com/en/account-and-profile/concepts/username-changes)).
The owner declined a second account, so this variant stays out.

### Deploying from this repository to another repository's site

`actions/deploy-pages` needs `pages: write` and `id-token: write`, and
GitHub's deployment API says "the artifact belongs to the repository"
([deploy-pages](https://github.com/actions/deploy-pages),
[REST: create a Pages deployment](https://docs.github.com/en/rest/pages/pages#create-a-github-pages-deployment)).
A workflow in appletv-browser therefore cannot publish another repository's
site with its own token. Two least-privilege routes remain:

- the site repository runs its own deploy workflow, and appletv-browser
  starts it with a fine-grained token limited to that one repository's
  Actions (write), stored in an environment that needs the owner's approval;
- or appletv-browser pushes built files to the site repository's publishing
  branch with a token limited to that repository's Contents (write).

Both put a long-lived token in this repository. The custom-domain project
site needs none: the workflow deploys its own repository's site with the
OIDC token GitHub mints per job. GitHub recommends a protection rule so
that only the default branch can deploy to the `github-pages` environment
([publishing source](https://docs.github.com/en/pages/getting-started-with-github-pages/configuring-a-publishing-source-for-your-github-pages-site)).

### Attestations

`actions/attest-build-provenance` can attest the loader files or the Pages
artifact in the same job that deploys. For a public repository the record
goes to Sigstore's public-good instance and an "immutable transparency log
that is publicly readable"; GitHub adds that attestations "are not a
guarantee that an artifact is secure"
([attestations](https://docs.github.com/en/actions/concepts/security/artifact-attestations)).
An attestation tells you which workflow built a file. Neither the browser
nor GitHub Pages checks it, so it supports the TV's check and a monitor
job; it never stops a phone from running a changed page.

### Headers: none of your own

GitHub Pages documents no way to set response headers, and the responses
carry only GitHub's (measured, both sites above): `cache-control:
max-age=600`, `access-control-allow-origin: *`, `etag`, `server:
GitHub.com`; no CSP, no `X-Frame-Options`, no COOP, no HSTS. For the
loader that means:

- **CSP only through `<meta>`.** The loader already does this. CSP3 lists
  `frame-ancestors`, `sandbox` and `report-uri` as unsupported in a
  `<meta>` element ([CSP3 §3.3](https://w3c.github.io/webappsec-csp/)).
- **Any site can frame the loader.** See gap 7 below.
- **No `Clear-Site-Data`**, so no server-side way to wipe a phone's copy.
- **No `Service-Worker-Allowed`**, so a worker's scope can never exceed the
  folder its script sits in. With `/vN/` folders this is what you want.
- **No COOP or COEP.** The loader needs neither: it uses no
  `SharedArrayBuffer` and opens no popup it must keep a handle on.
- **`access-control-allow-origin: *`** lets any site read the loader's
  bytes. They hold no secret, so this costs nothing.

### Caching, limits, terms

- `max-age=600` on every file: a fix or a yank reaches a browser's HTTP
  cache within 10 minutes. The loader's worker fetches the page with
  `cache: 'no-cache'`, which revalidates against GitHub's `etag` anyway.
- Published site at most 1 GB; a soft limit of 100 GB of traffic a month;
  10 builds an hour, which "does not apply" to a custom Actions workflow;
  deployments time out after 10 minutes; rate limits answer `429`
  ([limits](https://docs.github.com/en/pages/getting-started-with-github-pages/github-pages-limits)).
  The loader is 64,433 bytes (24,601 gzipped). With the worker's
  revalidation answered by `304`, 100 GB covers about four million first
  loads a month; a large audience can reach it.
- Terms: Pages "is not intended for or allowed to be used as a free
  web-hosting service" for commerce or SaaS, and sites "shouldn't be used
  for sensitive transactions like sending passwords or credit card
  numbers" (same page). The loader sends no credential to GitHub, but it
  is a page whose job is to hold credentials; whether that fits the
  sentence is GitHub's call.
- GitHub logs and stores each visitor's IP address "for security
  purposes" ([About Pages](https://docs.github.com/en/pages/getting-started-with-github-pages/about-github-pages)).
  The fragment, which holds every secret, never reaches the server.

### Availability and account loss

GitHub may suspend or terminate access "with or without cause, with or
without notice", and does not warrant that the service "will be available
at any particular time"
([Terms](https://docs.github.com/en/site-policy/github-terms/github-terms-of-service),
M.3 and O). Cloudflare's Self-Serve Subscription Agreement says the same
("with or without notice for any reason") and accepts no liability for free
services ([terms](https://www.cloudflare.com/terms/), 8 and 2.6). Neither
offers an SLA on these plans. With either host, an outage or a suspension
takes Shared down; the TV's check dims it and Home mode keeps working.
The name risk differs:

| Event | GitHub, custom domain on the project site | GitHub, organisation site | Cloudflare `workers.dev` |
| --- | --- | --- | --- |
| Account suspended | site gone; DNS still points at GitHub (verify the domain) | site gone; name held | site gone |
| Account or organisation deleted | domain free to point elsewhere; a lapsed registration goes to the next buyer | name free after 90 days | not documented |
| Repository or Worker renamed | address unchanged (custom domain) | project path changes, no redirect | origin changes |
| Account subdomain changed | n/a | n/a | origin changes |

### Cloudflare Workers static assets on the same points

| Point | GitHub Pages (custom domain, project site) | Cloudflare Workers static assets |
| --- | --- | --- |
| Origin | the domain | `<worker>.<account>.workers.dev`, on the Public Suffix List |
| Second account | no | no (the owner has one) |
| Domain to renew | yes | no |
| HTTPS-only without a header | only on a preloaded TLD | yes: `.dev` is preloaded (measured) |
| Response headers | none of your own | `_headers`, up to 100 rules ([headers](https://developers.cloudflare.com/workers/static-assets/headers/)) |
| Default caching | `max-age=600` | `public, max-age=0, must-revalidate` (same page) |
| Deploy credential | per-job OIDC, no stored secret | an API token (or a wrangler login on the Mac) |
| Who can change the bytes | repository writers, workflows, GitHub, registrar, DNS | the account, its tokens, Cloudflare |
| Other hostnames serving the files | the github.io path redirects | version and alias preview URLs unless `preview_urls = false` ([previews](https://developers.cloudflare.com/workers/configuration/previews/)) |
| Limits | 1 GB, 100 GB a month soft, `429` under load | 20,000 files free, 25 MiB a file ([limits](https://developers.cloudflare.com/workers/platform/limits/)); asset requests "free and unlimited" ([billing](https://developers.cloudflare.com/workers/static-assets/billing-and-limitations/)) |
| Attestation | same workflow as the deploy | a separate step with the token in between |

One Cloudflare trap: turning `workers.dev` off in the dashboard while
wrangler's config still has it on brings it back at the next deploy
([workers.dev](https://developers.cloudflare.com/workers/configuration/routing/workers-dev/)).

### Verdict on GitHub Pages

Usable in one form: the appletv-browser project site with a verified custom
domain on a preloaded TLD, registered for several years with auto-renew,
and never the user site's custom domain. It wins on deploy credentials (no
stored token) and loses on headers, caching control and the domain upkeep.
The owner's existing `<user>.github.io` origin is ruled out, and the next
section shows nothing can rescue it.

## 2. Isolating storage by path

| Mechanism | What it does | Does it split one origin by path? |
| --- | --- | --- |
| Suborigins | A 2017 proposal for a header that put a page in a named sub-origin. The editor's draft last changed on 18 May 2017 and says "provided for discussion only" ([draft](https://w3c.github.io/webappsec-suborigins/)). MDN's compatibility data has no `Suborigin` entry (measured: 404). | It would have; no browser ships it. |
| Storage partitioning | Keys third-party storage by the top-level site as well as the origin. | No. A first-party page at `/repo-a/` and one at `/repo-b/` have the same key. |
| Storage Buckets API | Named buckets inside one storage shelf; `open(name)` takes only a name ([spec](https://wicg.github.io/storage-buckets/)). Chrome 122 and later, no Safari (compat data). | No. Any script of the origin opens any bucket by name. |
| CHIPS (partitioned cookies) | Cookies keyed by top-level site. The loader keeps nothing in cookies, and RFC 6265 says "the Path attribute cannot be relied upon for security" ([RFC 6265 §4.1.2.4](https://www.rfc-editor.org/rfc/rfc6265#section-4.1.2.4)). | No. |
| `Clear-Site-Data` | A response header that wipes the origin's cookies, storage or cache. Safari 17 and later ([compat data](https://github.com/mdn/browser-compat-data/blob/main/http/headers/Clear-Site-Data.json)). | No. It deletes the whole origin's data. Useful as a last-resort wipe, which GitHub Pages cannot send. |
| COOP | Separates a page from popups and openers of other origins. | No; storage is unaffected. |
| COEP | Requires subresources to opt in to being embedded. | No. |
| `Origin-Agent-Cluster` | Asks for an origin-keyed agent cluster, a process hint. Safari 27.3 ([compat data](https://github.com/mdn/browser-compat-data/blob/main/http/headers/Origin-Agent-Cluster.json)). | No; the cluster is the origin, never a path. |
| CSP `sandbox` on the top-level page | Gives the page an opaque origin: `localStorage` throws. Not allowed in `<meta>` (CSP3 §3.3). | It isolates by removing storage. On the loader it would delete the loader's own pairings; on the other project sites it would need headers GitHub does not let you send. |
| Service worker scope | A worker controls only pages under its scope. The spec: "the path restriction is not considered a hard security boundary, as only origins are. Sites are encouraged to use different origins" ([Service Workers §6.5](https://w3c.github.io/ServiceWorker/)). | No. |

**Conclusion.** The origin is the boundary for `localStorage`, IndexedDB,
the Cache API and service worker registrations. Any project site on
`<user>.github.io` can read whatever the loader stores there. No header,
present or proposed, changes that, and GitHub Pages sends no header you
pick anyway.

**Option D against a same-origin page.** A per-phone key made with
`extractable: false` and kept in IndexedDB cannot be exported, but any
script of the origin can load the same `CryptoKey` and sign with it. A
hostile page on the origin then:

- cannot copy the key, so a stolen credential no longer works from another
  device or a non-browser client later;
- can still sign every challenge while it runs, and can relay challenges
  from its own server for as long as the phone keeps the page open on the
  TV's network;
- can delete or replace the stored key, which costs the user a new pairing;
- can still read anything else in storage (the Open on TV keys, the
  pending link, and with F the per-TV panel state).

D narrows a compromise from "the credential, forever" to "the TV, while the
page is open". It is worth having against a compromised host. It does not
make a shared origin safe.

## 3. Option F: completeness review

### What F changes

The loader keeps the transport, the credential and storage. The TV's panel
runs in `<iframe sandbox="allow-scripts …">` with an opaque origin, gets
only its own TV's messages through `postMessage`, and asks the loader to
store its state per TV. A fake TV's panel then runs, but reads no other
TV's credential. That removes the pin's reason to exist: the loader stops
changing with every panel build (27 commits changed it between 2026-11-08
and 2026-12-04, per the decision note).

What F does not change: whoever serves the loader's origin can still read
every credential, so the origin rule, the honest host and the TV's own
check all stay. The M2 proof stays essential, because the panel's bytes
are no longer checked: only a TV that proves the key reaches the panel at
all.

### Browser rules for reaching a LAN address

- **Chrome's Local Network Access.** A public HTTPS page reaching a private
  address or a `.local` name needs the `local-network` permission;
  `transport.ready` resolves only after the user allows it and rejects with
  a `WebTransportError` if they refuse. Chrome's guide says to start the
  first such connection from a user gesture, not on page load
  ([Chrome guide](https://developer.chrome.com/docs/modern-web-guidance/guides/security/local-network-access)).
  The intent to ship the WebTransport part targets Chrome 147 on desktop and
  Android, not Android WebView (blink-dev, 2026-02-19,
  [thread](https://groups.google.com/a/chromium.org/g/blink-dev/c/OuQArRDHoBg)).
  The project measured the denial on Chrome 157
  ([2026-11-08-webtransport-remote.md](2026-11-08-webtransport-remote.md)).
  The loader connects as soon as it opens, so on Chrome the prompt comes
  without a tap; whether Chrome then shows it, shows it quietly or refuses
  is unmeasured. The connection stays in the top-level loader under F, so
  the frame needs no `allow="local-network"`.
- **Safari.** WebTransport shipped in Safari 26.4 on 2026-03-24
  ([release notes](https://developer.apple.com/documentation/safari-release-notes/safari-26_4-release-notes)),
  and `serverCertificateHashes` with it (WebKit bug
  [300057](https://bugs.webkit.org/show_bug.cgi?id=300057); caniuse lists
  Safari and iOS 26.4 onward,
  [caniuse](https://caniuse.com/mdn-api_webtransport_webtransport_options_servercertificatehashes_parameter)).
  The owner's iPhone on 27.2 opened a pinned session with no prompt.
- **WebKit is building Local Network Access.** The check algorithm and a
  permission stub landed on 2026-09-11 under the meta bug "Implement Local
  Network Access" ([319907](https://bugs.webkit.org/show_bug.cgi?id=319907),
  [250607](https://bugs.webkit.org/show_bug.cgi?id=250607)), and WebKit's
  permissions-policy code on `main` knows `local-network` and
  `loopback-network` (measured in `PermissionsPolicy.cpp`). A future Safari
  may prompt for, or refuse, what works without a prompt today. Nothing
  public says when.
- **iOS Local Network privacy.** It does not apply: "Traffic originating
  from WKWebView, SFSafariViewController, and Safari doesn't require local
  network access"
  ([TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)).
  The same note defines a local network by a broadcast-capable interface,
  "not cellular (WWAN) or VPN".
- **iCloud Private Relay.** It covers "web browsing in Safari, DNS
  resolution queries, and insecure http app traffic"
  ([Apple](https://developer.apple.com/support/prepare-your-network-for-icloud-private-relay/)).
  Apple's WWDC21 session says connections "over the local network or to
  private domain names will be unaffected" for apps
  ([WWDC21 10096](https://developer.apple.com/videos/play/wwdc2021/10096/));
  no Apple page says the same for Safari reaching a private IP. Measure it.
- **VPNs.** A full-tunnel VPN on the phone can route private addresses into
  the tunnel, and the TV becomes unreachable. Measure with one common VPN.
- **Shared networks.** Hotel and office Wi-Fi often stop clients from
  reaching each other (client isolation). Shared mode exists for those
  networks, and on one that isolates clients the phone never reaches the TV,
  whatever the loader does. Not measured, and no primary source was found;
  it decides how useful Shared is.

### The sandboxed frame on iOS Safari

What the HTML and Secure Contexts specs settle:

- **A sandboxed `srcdoc` frame is a secure context.** HTML decides by the
  environment's top-level creation URL, the loader's `https:` page
  ([HTML, secure contexts](https://html.spec.whatwg.org/multipage/webappapis.html#secure-context)),
  and `about:srcdoc` counts as potentially trustworthy
  ([Secure Contexts §3.2](https://w3c.github.io/webappsec-secure-contexts/)).
  `navigator.share` and `navigator.clipboard` exist there; permissions
  policy and user activation decide whether they work.
- **Storage.** Without `allow-same-origin` the frame's origin is opaque, so
  `localStorage` throws and IndexedDB and the Cache API refuse. It never
  sees the parent's storage.
- **Navigation.** Without `allow-top-navigation*` it cannot navigate or
  replace the loader. It can navigate itself (a plain link does), and the
  sandbox flags stay on the frame.
- **CSP.** A `srcdoc` document inherits the loader's policy through its
  policy container (CSP3 §4.2), so the panel inherits `connect-src 'self'
  https: ws:` and could `fetch` any HTTPS host. A `<meta>` CSP inside the
  `srcdoc` can only narrow it further.

What the panel uses today, and what it needs in a frame (from
`PhonePanel/src`, read 2026-12-05):

| Panel feature | Code | In the frame | Status |
| --- | --- | --- | --- |
| Pointer speed, Send to Phone list, banner state | `localStorage` in `App.tsx`, `motion.ts`, `SendToPhone.tsx` | throws | move to the bridge |
| Add to Home Screen, Send to Phone, files | `navigator.share` in `Sheets.tsx`, `SendToPhone.tsx`, `Files.tsx` | needs `allow="web-share"` | WebKit's source knows the `web-share` token (measured); MDN's data says Safari does not support it in `allow`. Measure. |
| Copy link | `navigator.clipboard.writeText` in `Share.tsx` | WebKit has no `clipboard-write` policy token (measured); a tap may be enough | measure |
| Save a file from the TV | `<a download>` in `Files.tsx` | needs `allow-downloads` (Safari 17 and later, compat data) | measure with a `blob:` made inside the opaque frame |
| Open a link, the fallback | `window.open(…, 'noopener')` | needs `allow-popups`; add `allow-popups-to-escape-sandbox` so the new tab works normally | supported since Safari 11.1 |
| Keyboard handling | `window.visualViewport` in `viewport.ts` | the frame sees its own viewport, not the keyboard's panning of the page | move to the loader, which sizes the frame |
| Safe areas | `env(safe-area-inset-*)` | not known whether an iframe gets the page's insets | measure; the loader can pass them in |
| Text input, focus, sheets | React Aria | focus and the keyboard inside an iframe on iOS have quirks | measure Type mode and PIN entry |
| Subtitle and add-on files | `<input type=file>` | no sandbox flag needed | measure the picker |
| Pointer moves | `send` per move | each move crosses `postMessage`; Chrome on Android may put the frame in another process ([Site Isolation](https://www.chromium.org/Home/chromium-security/site-isolation/)) | measure latency; batch per animation frame |

### Rules the bridge needs

1. **Check the sender.** Accept a message only when `event.source` is the
   frame's `contentWindow`. Its origin reads `"null"`, which every
   sandboxed frame on the web shares.
2. **Watch for the frame navigating itself.** The loader posts to an opaque
   origin with target `"*"`, so a panel that followed a link would hand the
   next document the TV's messages. Tear the frame down on any `load` after
   the first.
3. **Relay only the current session.** Nothing from another TV, no
   credential, no proof key, no Open on TV key. The transfer address for
   Add to Home Screen belongs to this TV and may go through.
4. **Bind panel state to the pairing.** Key it by the pairing record, not
   by host and port, and delete it when the TV forgets the phone (4401) or
   the pairing is replaced.
5. **Cap it.** WebKit gives an origin a few megabytes of `localStorage`. A
   panel that fills it would stop the loader saving a new credential. Cap
   each TV's share well below the quota, and write the pairings first.
6. **Narrow the frame's CSP.** `connect-src 'none'`, `form-action 'none'`
   and `img-src data: blob:` in the `srcdoc`. A hostile TV gains nothing it
   lacks already; a genuine panel with a bug loses an exfiltration path.
7. **Check that the frame loads at all.** The loader's CSP has
   `default-src 'none'` and no `frame-src`; whether that blocks an
   `about:srcdoc` frame in Safari and Chrome was not tested.
8. **Version the bridge.** The bridge becomes the contract between every
   published loader and every TV build. The panel must work with the
   oldest loader still published.

### The service worker

Each `/vN/` folder gets its own registration with scope `/vN/`; the spec
allows many registrations per origin when the scopes differ. The browser
checks the script for updates on navigations and treats a registration as
stale after 86,400 seconds; `updateViaCache` starts as `imports`
([Service Workers](https://w3c.github.io/ServiceWorker/)).

- **What a hostile host can do through it.** Nothing beyond what the hostile
  page itself does: the page reads storage on its first load. The worker
  adds persistence: it can keep serving its own page from the cache. When
  the host is clean again, the next navigation fetches the clean `sw.js`
  and installs it, after one more load served by the old worker.
- **What a withdrawn folder does today.** The spec's update rejects on a
  non-OK script response and leaves the registration in place. The
  loader's `sw.ts` stores the revalidated page only when it is OK and
  otherwise keeps serving the cached copy. A folder removed from the host
  therefore keeps running on every phone that opened it (gap 1).
- **Caches are per origin.** `sw.ts` deletes every cache whose name is not
  `tvremote-loader-v1` on activate. A later folder with another cache name
  would delete the older folders' offline copies.

### Phishing by a TV the user did not mean to pair

With F, a "TV" that proves the key from the link's code reaches the panel:
the attacker wrote the link and runs the server. Its panel can draw
anything inside the frame, including a copy of the real panel and a fake
"Not protected" banner, and it receives whatever the user types (Type mode
has password fields). The frame cannot draw outside its rectangle. The
loader can keep a strip above the frame that the panel cannot cover: the
TV's name from its proven hello, its address, and when this phone paired
with it, plus the existing "Pair with another TV?" question when the page
already holds a TV. Never grant `allow="fullscreen"`, so the frame cannot
cover the strip. A phone holding nothing still pairs with whoever wrote
the link, as in Home mode.

### Old versions, downgrades, data

- All `/vN/` folders share one origin and one storage. A hole in any
  published folder exposes every pairing on every phone, and an attacker
  can send anyone a link to the old folder (a downgrade). Removing the
  folder from the host does not reach phones that cached it (gap 1).
- The TV accepts any page of the origin; `LoaderOrigin.accepts` checks no
  path. An honest loader can send its own release in `auth`, so the TV
  refuses releases known to be bad. A hostile page would lie, so this
  only retires honest old pages.
- Every folder still published must read the storage format every newer
  folder writes. A new format takes a new key and leaves the old key
  readable, as the decision note says; with F the per-TV panel state needs
  the same rule.

### Names, accounts, logs, offline, a lost phone

- **Names.** Covered in section 1. Cloudflare does not document whether a
  freed Worker name or account subdomain can be claimed by another account.
- **Accounts.** Whoever can deploy can read every pairing. Require two-factor
  authentication on the GitHub account (repository writers) or the
  Cloudflare account and its token holders; keep the deploy behind an
  environment that needs the owner's approval.
- **Host logs.** Both hosts see the phone's IP address, user agent and path.
  The fragment never leaves the phone, and the loader sends
  `<meta name="referrer" content="no-referrer">`.
- **Offline.** The worker serves the loader with no internet; the session
  itself needs only the LAN. F does not change this.
- **A lost phone.** Remove it on the TV: the credential stops working on
  either transport. With D the key would still sit on the phone, unusable
  after removal.

### Gaps, worst first

1. **A withdrawn folder keeps running from the cache.** `sw.ts` serves the
   cached page when the network answers 404, and the registration survives
   a missing `sw.js`. The first published loader must carry the way out,
   because a published folder cannot be changed later: on a 404 or 410 for
   its own page, delete the cache entry, unregister, and show that this
   version was withdrawn. On Cloudflare, `Clear-Site-Data: "cache"` on a
   yanked folder adds a second lever; GitHub Pages has none.
2. **"Deployed once per protocol version" does not fit the loader.** The
   loader also carries its own screens in 12 languages, the typed code,
   Add to Home Screen, Open on TV and the pairing rules. A typo fix or a
   new language means new bytes. Name folders per loader release under the
   protocol (`/v2/`, then `/v2.1/`), keep each one immutable, and let the
   TV's QR code name the folder its build carries, as the decision note's
   content-named folders do. The TV's byte check then still works.
3. **The frame breaks panel features until measured.** Storage, keyboard
   handling and possibly safe areas need loader-side replacements; share,
   clipboard and downloads depend on WebKit behaviour that the
   compatibility data and WebKit's source disagree about (table above).
4. **The bridge's own traps.** Sender checks, self-navigation, quota,
   per-pairing state, the inherited `connect-src`, whether `default-src
   'none'` lets the frame load (rules above).
5. **Phishing by a TV whose link the user opened.** F leaves it; a
   loader-owned identity strip makes it visible.
6. **Local network permission.** Chrome on Android and desktop asks since
   Chrome 147 and wants the first connection from a tap; WebKit is building
   the same check. The loader should connect from a tap when the
   permission state is `prompt`, and say why when it is refused.
7. **Framing on a host without headers.** On GitHub Pages any site can
   frame the loader with a crafted link in the fragment and lure a tap on
   "Pair with another TV?". Two fixes: `frame-ancestors 'none'` in a header
   (Cloudflare), and on any host the loader refusing to run when
   `window.top !== window.self`. The second costs a line and works
   everywhere.
8. **Small ones.** The worker's cache cleanup crosses folders; `github.io`
   has no HSTS; preview URLs on Cloudflare serve the same files under
   other origins (turn them off).

## 4. Recommendation

**Host: Cloudflare Workers static assets** on one hostname that serves only
the loader, `preview_urls = false`, deployed from tags behind the owner's
approval, as in the decision note. It is the only free option here that
gives the loader an origin of its own, `frame-ancestors`,
`Clear-Site-Data` and an HTTPS-only name with no domain to renew. Choose
GitHub Pages only as the custom-domain project site (section 1), and then
add the in-page framing check and accept the missing headers.

**Design:**

1. Option F as described, with the eight bridge rules.
2. Folders `/v2/`, `/v2.1/`… per loader release, immutable, append-only;
   the TV names its own and checks its bytes daily (decision note).
3. The first published loader carries the self-retiring worker (gap 1),
   the framing check (gap 7), the identity strip (gap 5) and a connect
   button when Chrome's permission is `prompt` (gap 6).
4. `_headers`: `Content-Security-Policy: frame-ancestors 'none'`,
   `X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer`; a
   yanked folder answers 404 with `Clear-Site-Data: "cache"`.
5. Option D later, against a compromised host or account, not against a
   shared origin.

**Residual risks, stated:** the host and the Cloudflare account can serve
any page and read every pairing on the next visit (the TV catches a change
served to everyone, not one served to a single phone); a hole in any
published folder exposes the whole origin until phones revisit; a TV whose
link the user opened can phish; and client isolation can make Shared
useless on the networks it exists for.

**Measure on a real iPhone (Safari, iOS 27) and an Android phone (Chrome)
before committing:**

| Test | Pass |
| --- | --- |
| Sandboxed `srcdoc` frame loads under the loader's CSP | the panel runs; no CSP error |
| `localStorage` in the frame | throws; the bridge stores and reloads pointer speed |
| `navigator.share` from the frame, with and without `allow="web-share"` | the share sheet opens; Add to Home Screen appears for the transfer address |
| `clipboard.writeText` from a tap in the frame | the text is on the clipboard |
| `<a download>` of a `blob:` made in the frame, with `allow-downloads` | the file saves |
| `window.open` with `allow-popups-to-escape-sandbox` | a normal tab opens |
| Type mode and the PIN pad in the frame | the keyboard opens, the field stays visible, focus moves as today |
| Safe areas in the frame | the panel clears the notch and the home indicator |
| Pointer latency through the bridge | under one frame (16 ms) added at the 95th percentile, Safari and Chrome |
| A frame that navigates itself | the loader tears it down and relays nothing more |
| A withdrawn folder (404) after a visit | the page unregisters its worker and says the version was withdrawn |
| Chrome on Android, first connection | record the prompt; connecting from a tap works; refusal shows a reason |
| Private Relay on, and a common full-tunnel VPN on | the session opens, or the failure is recorded |
| A network with client isolation | record the failure the user sees |
| Framing by another origin | the loader refuses to run |

## Not verified

- Every row of the table above: nothing was run on a phone.
- Whether Safari honours `allow="web-share"` in an iframe: WebKit's source
  and MDN's data disagree.
- Whether `default-src 'none'` without `frame-src` blocks an `about:srcdoc`
  frame.
- How Chrome treats a WebTransport connection to a LAN address started
  without a tap while the permission is `prompt`.
- Whether Private Relay leaves Safari's traffic to a private address alone.
- What Cloudflare does with a freed Worker name or account subdomain, and
  what GitHub does with a deleted personal account's name.
- How browsers treat a registration whose `sw.js` answers 404, beyond the
  spec text.

## Sources

Read on 2026-12-05. GitHub:
[About Pages](https://docs.github.com/en/pages/getting-started-with-github-pages/about-github-pages),
[Pages limits](https://docs.github.com/en/pages/getting-started-with-github-pages/github-pages-limits),
[custom domains](https://docs.github.com/en/pages/configuring-a-custom-domain-for-your-github-pages-site/about-custom-domains-and-github-pages),
[verifying a domain](https://docs.github.com/en/pages/configuring-a-custom-domain-for-your-github-pages-site/verifying-your-custom-domain-for-github-pages),
[HTTPS](https://docs.github.com/en/pages/getting-started-with-github-pages/securing-your-github-pages-site-with-https),
[publishing source](https://docs.github.com/en/pages/getting-started-with-github-pages/configuring-a-publishing-source-for-your-github-pages-site),
[organisation Pages setting](https://docs.github.com/en/organizations/managing-organization-settings/managing-the-publication-of-github-pages-sites-for-your-organization),
[renaming a repository](https://docs.github.com/en/repositories/creating-and-managing-repositories/renaming-a-repository),
[username changes](https://docs.github.com/en/account-and-profile/concepts/username-changes),
[deleting an organisation](https://docs.github.com/en/organizations/managing-organization-settings/deleting-an-organization-account),
[Pages deployment API](https://docs.github.com/en/rest/pages/pages#create-a-github-pages-deployment),
[actions/deploy-pages](https://github.com/actions/deploy-pages),
[artifact attestations](https://docs.github.com/en/actions/concepts/security/artifact-attestations),
[Terms of Service](https://docs.github.com/en/site-policy/github-terms/github-terms-of-service).
Cloudflare:
[static assets billing](https://developers.cloudflare.com/workers/static-assets/billing-and-limitations/),
[headers](https://developers.cloudflare.com/workers/static-assets/headers/),
[limits](https://developers.cloudflare.com/workers/platform/limits/),
[workers.dev](https://developers.cloudflare.com/workers/configuration/routing/workers-dev/),
[preview URLs](https://developers.cloudflare.com/workers/configuration/previews/),
[Self-Serve Subscription Agreement](https://www.cloudflare.com/terms/).
Specifications:
[Service Workers](https://w3c.github.io/ServiceWorker/),
[CSP Level 3](https://w3c.github.io/webappsec-csp/),
[Secure Contexts](https://w3c.github.io/webappsec-secure-contexts/),
[HTML, secure contexts](https://html.spec.whatwg.org/multipage/webappapis.html#secure-context),
[Suborigins draft](https://w3c.github.io/webappsec-suborigins/),
[Storage Buckets](https://wicg.github.io/storage-buckets/),
[RFC 6265](https://www.rfc-editor.org/rfc/rfc6265).
Browsers:
[Chrome, Local Network Access](https://developer.chrome.com/docs/modern-web-guidance/guides/security/local-network-access),
[Intent to Ship, LNA for WebTransport](https://groups.google.com/a/chromium.org/g/blink-dev/c/OuQArRDHoBg),
[Chromium Site Isolation](https://www.chromium.org/Home/chromium-security/site-isolation/),
[Safari 26.4 release notes](https://developer.apple.com/documentation/safari-release-notes/safari-26_4-release-notes),
WebKit bugs [300057](https://bugs.webkit.org/show_bug.cgi?id=300057),
[319907](https://bugs.webkit.org/show_bug.cgi?id=319907),
[250607](https://bugs.webkit.org/show_bug.cgi?id=250607),
[WebKit PermissionsPolicy.cpp](https://github.com/WebKit/WebKit/blob/4992004dcd9c4cf19f04d9a7e23571c042116512/Source/WebCore/html/PermissionsPolicy.cpp)
(main at `4992004d`),
[MDN browser-compat-data](https://github.com/mdn/browser-compat-data),
[caniuse, serverCertificateHashes](https://caniuse.com/mdn-api_webtransport_webtransport_options_servercertificatehashes_parameter).
Apple:
[TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy),
[Private Relay for networks](https://developer.apple.com/support/prepare-your-network-for-icloud-private-relay/),
[WWDC21 10096](https://developer.apple.com/videos/play/wwdc2021/10096/).
HSTS: [hstspreload.org API](https://hstspreload.org/).
The repository at `fa56a4e3`: `Packages/BrowserCore/Loader/src/loader.ts`,
`sw.ts`, `site/index.html`, `Sources/BrowserRemote/RemoteLoader.swift`,
`PhonePanel/src`.
