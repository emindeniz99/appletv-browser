# Where to host the public loader

Status: superseded the same day by
[2026-12-05-loader-hosting-decision.md](2026-12-05-loader-hosting-decision.md),
which drops the dedicated organisation and adds content-named folders and
the TV's own check of the public page.

Date: 2026-12-05. Question from the owner: where should the phone remote's
public loader live? It is the HTTPS page the QR code opens in Shared mode
([remote.md](../remote.md), This Network). The owner already runs other
GitHub Pages sites on their user account and asked about Cloudflare and
IPFS.

Answer: a GitHub Pages user site of a new organisation that serves
nothing else (`https://<org>.github.io/`), deployed from GitHub Actions
with an artifact attestation for each file, and with one folder per
release (`/<version>/`) that stays published. Cloudflare Workers or Pages
on their own subdomain is the close second and needs a second account and
an API token. IPFS does not work for this page today: the public gateways
now send browsers to a service worker gateway that would take the
loader's own service worker slot, they rate-limit everything else, and an
origin per CID costs every phone its pairings at each loader change. A
custom domain adds a renewal that, if it lapses, hands every phone's
pairings to whoever registers the name next.

Facts below were checked on 2026-12-05 against the linked pages, or
measured with `curl` from this Mac the same day where the text says so.
Nothing was deployed.

## What the host must give

From the loader's own docs and code:

- **An origin of its own.** The loader keeps every paired TV's credential
  in `localStorage` (`tvremote.v1.pairings`), and any page on the same
  origin can read it ([design note](../design/2026-11-16-loader-transport-security.md),
  "Hosting requirement that code cannot replace").
- **HTTPS that Safari accepts.** WebTransport needs a secure context. Any
  host with a publicly trusted certificate gives one; Safari 27.2 on an
  iPhone opened a pinned WebTransport session from an HTTPS page in 72 ms
  ([2026-11-08-webtransport-remote.md](2026-11-08-webtransport-remote.md)).
  The host sets no special header: the CSP sits in a `<meta>` tag.
- **One origin per TV build.** The TV accepts a WebTransport session only
  when its `Origin` is exactly the configured loader's origin
  (`LoaderOrigin`, [remote.md](../remote.md), The secure transport). The
  path is not checked, so several folders on one origin all pass.
- **Two static files.** `Packages/BrowserCore/Loader/site/index.html`
  (64 KB) and `sw.js` (812 bytes). Both are committed, and `lint:loader`
  fails when they differ from a fresh build, so a deploy can copy the
  files at a tag and build nothing. The TV's own copy
  (`BrowserRemote/Panel/loader.html`) holds the same bytes as `index.html`.

## Two problems every host shares

### Who can own the origin later

A phone keeps the credentials in the origin's storage until the user
clears them. If the owner gives up the name, its next owner serves a page
in that origin and reads every pairing on every phone that ever scanned a
Shared code. With a credential, a page can prove the key to the TV
whenever the phone is on the TV's network.

- GitHub: after an organisation is deleted, "the organization name will
  automatically become available for use on a new user or organization
  account" after 90 days, and a renamed account's old name is free at once
  ([deleting an organization](https://docs.github.com/en/organizations/managing-organization-settings/deleting-an-organization-account),
  [username changes](https://docs.github.com/en/account-and-profile/concepts/username-changes)).
  So: never rename or delete the organisation.
- A custom domain: a lapsed registration does the same. Auto-renew and a
  payment card on file are part of the setup.
- Cloudflare: whether a deleted `pages.dev` or `workers.dev` name can be
  claimed by another account was not checked.

### The loader and the TV build out of step

The panel pin already keeps a wrong panel from running. The open question
is which loader a TV build reaches. The TV bakes the address
(`PHONE_REMOTE_LOADER_URL`), and people build from source at any commit
([updates note](2026-11-15-updates-and-versioning.md)), so TVs in use run
many versions at once.

- **One address, always the latest loader.** A TV on an older release
  gets a loader pinned to a newer panel, and the loader says the versions
  differ and offers the TV's own page. Every panel change breaks Shared
  for every TV that has not updated yet.
- **One folder per release on one origin** (`https://<org>.github.io/0.3.0/`,
  with the TV baking its own version). Every release keeps working. The
  folders share one origin, so pairings carry over when a TV updates. The
  service worker's scope is its folder (`new URL("./", scope)` in
  `sw.js`), so folders do not fight over it. Costs: an older folder stays
  reachable, so a folder with a known hole must be removed from the site,
  and the storage format must stay readable by every folder still
  published, or move to a new key. A Home Screen copy made from
  `/0.3.0/` stays at 0.3.0 after the TV updates. A build from an
  unreleased commit carries the last release's version and fails the pin
  if the panel changed since.
- **One folder per panel pin** (`/p/<first 16 characters of PANEL_SHA512>/`,
  computed by `scripts/remote/loader.mts`). Any build whose panel matches
  a published one works, including builds between releases, and a
  loader-only fix reaches every TV with that panel. It needs the build to
  write the address into the app after the loader builds, where today the
  address is a static xcconfig value.

Idea, not designed: after the TV proves the key, its hello could name the
folder it was built for, and a loader in another folder of the same
origin could move the page there. Storage survives the move because the
origin does not change.

## The options

### 1. GitHub Pages, the user site of a dedicated organisation

- **Origin.** `https://<org>.github.io`. A user or organisation site
  "must be stored in a repository named `<owner>.github.io`", one per
  account ([about Pages](https://docs.github.com/en/pages/getting-started-with-github-pages/about-github-pages),
  [limits](https://docs.github.com/en/pages/getting-started-with-github-pages/github-pages-limits)).
  Every project site of that organisation would share the origin, so the
  organisation hosts nothing else. `github.io` is on the
  [Public Suffix List](https://publicsuffix.org/list/public_suffix_list.dat),
  so `<org>.github.io` is also a site of its own for cookies.
- **Who can change the bytes.** Owners and anyone with write access to the
  site repository (a workflow run or a Pages setting), and GitHub.
- **Tamper evidence.** See [below](#checking-the-served-bytes-on-any-host);
  on GitHub the attestation and the deploy come from the same workflow with
  no stored secret.
- **Cost.** Free: "If the account that owns the repository uses GitHub Free
  or GitHub Free for organizations, the repository must be public"
  ([creating a site](https://docs.github.com/en/pages/getting-started-with-github-pages/creating-a-github-pages-site)).
  Soft limit 100 GB of traffic a month; at 65 KB a visit that is about
  1.5 million visits.
- **Maintenance.** The deploy workflow must live in the `<org>.github.io`
  repository, since a deploy publishes the Pages site of the repository it
  runs in ([custom workflows](https://docs.github.com/en/pages/getting-started-with-github-pages/using-custom-workflows-with-github-pages)
  needs `pages: write` and `id-token: write` there). It checks out
  appletv-browser, copies `site/` from each release tag into
  `/<version>/`, attests and deploys. Triggers: a manual run after each
  release (`gh workflow run -R <org>/<org>.github.io deploy.yml`, which an
  agent can run), or a dispatch from the release workflow, which needs a
  fine-grained token for the site repository stored as a secret. A
  schedule alone does not hold: "In a public repository, scheduled
  workflows are automatically disabled when no repository activity has
  occurred in 60 days" ([events](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows)),
  and a Pages deploy makes no commit.
- **Caching.** Measured: `pages.github.com` answers `cache-control:
  max-age=600`. A new folder shows at once; a change to an existing path
  can take 10 minutes, then one more visit for the service worker.
- **Failure modes.** A GitHub Pages outage (Shared fails; the loader
  offers the TV's own page); the organisation's name lost (above). The
  Pages limits page says sensitive transactions "such as sending passwords
  or credit card numbers" should not go through Pages sites. The loader
  sends nothing to GitHub: its secrets stay in the phone and go to the TV.
- **Variant.** Move appletv-browser itself into the organisation and use
  its project site, `https://<org>.github.io/appletv-browser/`. The deploy
  then runs in the source repository. The origin is shared with any other
  repository of the organisation that turns Pages on, and the move changes
  the repository's address that TV builds check for updates (GitHub
  redirects it, until someone reuses the old name).

### 2. Cloudflare Workers static assets or Pages

- **Origin.** `https://<project>.pages.dev` or
  `https://<worker>.<account>.workers.dev`; both suffixes are on the
  Public Suffix List. Pages preview deploys get their own hostnames, so
  other origins, and do not share storage with production.
- **Who can change the bytes.** The Cloudflare account and anyone holding
  its API token. A deploy from GitHub Actions stores that token as a
  repository secret, or Cloudflare's Git integration builds the repository
  itself.
- **Cost.** Free. For Workers, "Requests to static assets are free and
  unlimited"
  ([billing](https://developers.cloudflare.com/workers/static-assets/billing-and-limitations/));
  Pages Free allows 500 builds a month and 20,000 files
  ([limits](https://developers.cloudflare.com/pages/platform/limits/)).
  Cloudflare's guide to moving from Pages to Workers keeps Pages supported
  and does not deprecate it
  ([migration guide](https://developers.cloudflare.com/workers/static-assets/migration-guides/migrate-from-pages/),
  updated 2026-11-30).
- **Tamper evidence.** The same file attestation works (it names the file,
  not the host), but the deploy and the attestation run as two steps with a
  token in between.
- **Custom domain.** It needs the domain's zone on Cloudflare. Zone features
  can rewrite HTML: Email Address Obfuscation is on at sign-up and
  "injects a small decode script" into pages that contain an address
  ([docs](https://developers.cloudflare.com/waf/tools/scrape-shield/email-address-obfuscation/)).
  The loader has no address in it, and its CSP would block an injected
  script anyway, but every such feature is one more party that can change
  the page.
- **Skew and failure modes.** Same as option 1. Cloudflare keeps earlier
  deployments for rollback.

### 3. IPFS

How an iPhone would open it: Safari has no `ipfs://`, so through an HTTP
gateway.

- **Path gateways** (`ipfs.io/ipfs/<cid>/`) put every CID in one origin.
  The IPFS docs say this "does not provide origin isolation and should not
  be used for hosting web apps"
  ([gateways](https://docs.ipfs.tech/concepts/ipfs-gateway/)). Any page on
  IPFS could read the pairings. Out.
- **Subdomain gateways** (`<cid>.ipfs.dweb.link`) give "each content root a
  unique origin" ([spec](https://specs.ipfs.tech/http-gateways/subdomain-gateway/)).
- **Public gateways today.** Cloudflare's `cloudflare-ipfs.com` and
  `cf-ipfs.com` stopped serving IPFS on 2024-08-14 and pointed users to
  `ipfs.io` and `dweb.link`
  ([Cloudflare, 2024-05-14](https://blog.cloudflare.com/cloudflares-public-ipfs-gateways-and-supporting-interplanetary-shipyard/)).
  Cloudflare still sells an IPFS gateway on your own hostname, DNSLink only
  below Enterprise, with usage-based billing priced in the dashboard
  ([docs](https://developers.cloudflare.com/web3/ipfs-gateway/)). The IPFS
  Foundation's gateways are "not intended to be part of your critical path
  or production infrastructure"
  ([public utilities](https://docs.ipfs.tech/concepts/public-utilities/)).
  Since May 2026 they send browsers to the service worker gateway at
  `inbrowser.link`
  ([Shipyard, 2026-05-11](https://ipshipyard-com.pages.dev/blog/2026-ipfs-gateways-redirect-inbrowser-link/)),
  and "Rate limiting has begun on ipfs.io and dweb.link"
  ([IPFS blog, 2026-08-25](https://blog.ipfs.tech/2026-08-beyond-sponsored-gateways/)),
  as the Shipyard team winds down. Measured with an iPhone user agent:
  `<cid>.ipfs.dweb.link` answered 429 with "This IPFS gateway is
  switching to a service worker gateway only"; `ipfs.io` and `dweb.link`
  path URLs answered 403 with a bot challenge;
  `<cid>.ipfs.inbrowser.link` answered 200 with the service worker
  bootstrap.
- **Does anything check the CID in the browser?** Yes:
  `inbrowser.link`'s service worker uses `@helia/verified-fetch` to "check
  every block against its CID" (the bootstrap page's own comment). The
  code that checks comes from `inbrowser.link` and its operator can change
  it, so the trust moves to the gateway's operator. It does not disappear.
  The gateway now fetches only "from providers a browser can reach
  directly", over WebTransport, and "content with no reachable provider
  fails to load" ([README](https://github.com/ipfs/service-worker-gateway)).
  A pinning service would have to be reachable that way; this note did not
  find one that says so.
- **The service worker clash.** The gateway's worker controls
  `<cid>.ipfs.inbrowser.link/`. The loader registers its own `sw.js` with
  scope `./`, which at the root of that origin is the same scope, so the
  loader would replace the gateway's worker. Not tested; read from both
  sources. Dropping the loader's worker would lose offline opening.
- **An origin per CID.** Each loader change is a new CID, so a new origin
  with empty storage: every phone pairs again, and Home Screen copies keep
  the old one. In return there is no skew: the build can compute the CID
  of its own `site/` and bake `https://<cid>.ipfs.inbrowser.link/`, and
  the TV's origin check then names exactly the bytes it was built with.
- **A stable name.** DNSLink (`_dnslink.<domain>` TXT record) served as
  `<domain-with-dashes>.ipns.<gateway>` keeps one origin, but whoever
  controls the DNS record changes the bytes, and a browser cannot check a
  DNS answer. An IPNS name is the hash of a public key and records are
  signed, but they expire (48 hours on the DHT) and need republishing
  ([IPNS record spec](https://specs.ipfs.tech/ipns/ipns-record/)). Both
  give up the immutability that was the reason to use IPFS.
- **Pinning, free tiers.** Pinata Free: 1 GB, 1 dedicated gateway, 10 GB
  of gateway traffic ([pricing](https://pinata.cloud/pricing)). Filebase
  Free: 5 GB, 10 GB of IPFS egress, 1 gateway, 1 IPNS name
  ([pricing](https://filebase.com/pricing/)). A dedicated gateway is a
  path gateway on the vendor's hostname, an ordinary mutable host with
  IPFS behind it.

### 4. Other hosts

- **Netlify** (`<site>.netlify.app`, on the PSL): Free is 300 credits; a
  production deploy costs 15 and a GB of traffic 20
  ([pricing](https://www.netlify.com/pricing/)). Works like option 2.
- **Vercel** (`<project>.vercel.app`, on the PSL): Hobby is free with
  100 GB of transfer; over a limit, "you will have to wait until 30 days
  have passed" ([Hobby](https://vercel.com/docs/plans/hobby)). Works like
  option 2.
- **Codeberg Pages** (`<user>.codeberg.page`, on the PSL): moved to a new
  backend (git-pages); the old server is closed to new users after abuse,
  and the docs call themselves a work in progress
  ([docs](https://docs.codeberg.org/codeberg-pages/)). It would mean a
  Codeberg account and a mirror of the build.
- **A custom domain** on GitHub Pages or Cloudflare: about US$10 a year for
  a `.com` ([cfdomainpricing.com](https://cfdomainpricing.com/), not
  checked against Cloudflare's own page). It gives a name that survives a
  change of host, and adds the registrar and the DNS account to the parties
  that can change the bytes, plus the lapse risk above.
- **Only the TV.** Shared needs the page in a secure context. The TV has no
  publicly trusted certificate for a LAN name, and getting one per TV takes
  Plex's `plex.direct` setup (a domain, wildcard DNS, a certificate per
  device), which is option E the design note already turned down. Asking
  the user to click through a certificate warning would accept the very
  interception Shared exists to stop.

## Side by side

| | Origin of its own | Who can change the bytes | Cost | Upkeep | Pairings after a loader change |
| --- | --- | --- | --- | --- | --- |
| GitHub Pages, organisation site | yes, if the organisation hosts nothing else | organisation members with write, GitHub | free | one workflow run per release | kept |
| Cloudflare Workers or Pages | yes | the account, its API token, Cloudflare | free | a second account and a token | kept |
| IPFS, subdomain gateway per CID | yes | the gateway (or its verifying code), the pin | free tiers; gateways best effort | pinning; gateway changes | lost |
| IPFS with DNSLink or IPNS | yes | DNS or the key holder, the gateway | as above, or Cloudflare's paid gateway | republishing, DNS | kept |
| Netlify, Vercel | yes | the account, its token, the host | free within credits or limits | a third account | kept |
| Custom domain | yes | as its host, plus registrar and DNS | about US$10 a year | renewal | kept |

## Checking the served bytes on any host

None of these hosts stops its operator from changing a page. What works on
every one of them is making a change visible:

1. **Same bytes as the tag.** The deployed file is the committed one, so
   anyone can compare `curl -s https://<org>.github.io/0.3.0/ | shasum -a 256`
   with `git show v0.3.0:Packages/BrowserCore/Loader/site/index.html | shasum -a 256`.
2. **An attestation.** `actions/attest` with `subject-path` on `index.html`
   and `sw.js` signs which workflow, repository and commit made them; for a
   public repository the record goes to Sigstore's public transparency log.
   A user checks a downloaded copy with
   `gh attestation verify index.html -R <org>/<org>.github.io`
   ([use attestations](https://docs.github.com/en/actions/how-tos/secure-your-work/use-artifact-attestations/use-artifact-attestations),
   [concepts](https://docs.github.com/en/actions/concepts/security/artifact-attestations)).
   It shows where a file came from, which GitHub says is "not a guarantee
   that an artifact is secure".
3. **A monitor.** A scheduled job in appletv-browser fetches each published
   folder and compares it with the tag. Scheduled jobs in this repository
   keep running while it gets commits.
4. **The TV as a monitor** (idea, not built). The TV holds the same bytes
   as its own folder. It could fetch its loader address over HTTPS, compare
   SHA-256 with its own copy, and dim Shared with a reason when they
   differ. A host could still serve the TV and the phone different bytes,
   so this catches a broad change, not a targeted one. It only works with
   folders per release or per pin; with one "latest" address the bytes
   differ after every release.

## Recommendation

GitHub Pages on a dedicated organisation's user site, with a folder per
release, attested, and the TV baking its own folder:
`PHONE_REMOTE_LOADER_URL = https:/$()/<org>.github.io/$(MARKETING_VERSION)/`.
It is the only option with no new account type, no stored deploy secret
and the same trust the code already has: whoever can change the
repository could change the loader anyway. Revisit with a panel-pin folder
if from-source builds between releases need Shared.

What the owner does:

1. Create the organisation on GitHub Free, with a name meant to last;
   require two-factor authentication for its members.
2. Create the public repository `<org>/<org>.github.io` and set Pages'
   source to GitHub Actions.
3. Give the session's GitHub access push rights to that repository.
4. Decide: a manual run per release, or a fine-grained token so the
   release workflow starts the deploy.
5. Commit to never renaming or deleting the organisation.

What an agent can do once those exist:

1. Write the deploy workflow in the site repository: check out
   appletv-browser, copy `site/` for every release tag (minus a deny list
   of yanked versions) into `/<version>/`, attest each file, deploy. Pin
   actions by SHA and run `zizmor`.
2. Set `PHONE_REMOTE_LOADER_URL` in `Config/App.xcconfig`, add the release
   step to `CONTRIBUTING.md`, and update [remote.md](../remote.md) ("Where
   the loader will be hosted is not decided yet").
3. Add the monitor job, and file the TV self-check and the same-origin
   folder hop as roadmap items.
4. Check Shared end to end on an iPhone against the published folder, which
   the design note still lists as not verified.

## Not verified

- Shared mode against any of these hosts on a real iPhone and Apple TV.
- The service worker clash on `inbrowser.link` (read, not run).
- Whether a pinning service serves content over WebTransport to browsers.
- Whether a deleted Cloudflare `pages.dev` or `workers.dev` name can be
  claimed by another account.
- Whether hotel or office networks block `github.io`, `pages.dev` or IPFS
  gateways more often than one another.
