# Apple TV Browser: Immutable Loader Hosting Research & Claude Code Handoff

- **Repository:** `emindeniz99/appletv-browser` (https://github.com/emindeniz99/appletv-browser)
- **Historical discussion:** 2026-11-15
- **Handoff prepared:** 2026-12-05
- **Status:** Research and provisional architecture; production implementation and final acceptance are not established.
- **Audience:** Claude Code / engineering agents working in the repository.

## 0. Instructions for Claude Code

Read this document as project context, not as an instruction to blindly implement a predetermined design. Preserve the user's actual requirements, inspect the current repository, and distinguish verified behavior from architectural assumptions. Do not assume that the historical recommendation was accepted, deployed, or tested. Do not upload immutable artifacts to mainnet or modify production code until the security and compatibility questions are resolved and the user authorizes the action.

Start by identifying the actual loader, service worker, Apple TV connection flow, dependencies, storage, authentication and build pipeline. Search existing documentation and prior commits for relevant decisions. Prefer the smallest auditable solution that satisfies the requirements. Never introduce credentials or secrets into permanently public storage.

## 1. Executive summary

The question was how to host the small browser-side bootstrap of Apple TV Browser without depending on the developer's GitHub account, a mutable web deployment, a personally managed domain, or recurring hosting payments.

The historical leading candidate was **Arweave mainnet, uploaded via ArDrive Turbo, accessed through an ar.io gateway**, with an immutable manifest containing the loader and its service worker. **IPFS with a fixed directory CID, multiple independent pins, and preferably verified retrieval** was the secondary candidate / possible mirror.

The original goal included users being able to trust the published code rather than trusting the developer to keep serving the same code. That is stricter than simple immutable storage. A normal web browser executing HTML from a conventional HTTPS gateway still trusts that gateway to deliver the expected bootstrap. A content-addressed URL, sandbox subdomain, or HTTPS connection does not independently verify the first executable response.

The major unresolved decisions were therefore:

1. Is an honest HTTPS gateway an acceptable trust assumption, or must first-load integrity be verified independently?
2. Can the loader's own service worker register and function on the chosen gateway's actual origin?
3. Can current mobile Safari and Chrome connect to the Apple TV using the existing transport and permissions?
4. How are credentials and browser state isolated across content IDs, gateway domains and releases?
5. Is IPFS merely an optional mirror or a required fallback?

## 2. Original requirements and project context

### User-stated requirements from 2026-11-15

- One-time upload of immutable HTML/JavaScript, approximately 20–50 KB (around 50 KB was the user's estimate).
- The loader should run in ordinary mobile Safari and Chrome through HTTPS; users should not need to install an IPFS daemon, wallet, extension or specialized browser for the normal flow.
- Ideally free to publish; no recurring payment or personal domain renewal for the immutable entry point.
- A user should not have to rely indefinitely on the developer's GitHub account or the developer's ability to modify a GitHub Pages deployment.
- The loader loads additional JavaScript and CSS, uses a service worker, and obtains HTML/JS/CSS from the Apple TV. The actual protocol and trust boundary must be recovered from the repository, not guessed.
- Origin/subdomain isolation matters, particularly for localStorage and credentials.
- Investigate IPFS, Arweave and alternative immutable hosting models, including long-term cost and practical availability.

### Scope boundaries

This is about hosting the **web loader/bootstrap**, not decentralizing the tvOS app itself, storing users' browsing history publicly, or replacing its local networking implementation. The historical project is a Webby-based tvOS browser; the November 7 research about native tvOS browser alternatives is separate from this decision. Do not confuse native app storage with mobile controller/browser-origin storage.

No domain renewal means no domain controlled and paid for by the project owner. Public gateway domains still depend on third parties maintaining DNS, TLS and gateway infrastructure. Zero recurring cost for storage is not an absolute guarantee of free or eternal HTTP access.

## 3. Separate the properties we care about

| Property | Definition | Does it imply the others? |
|---|---|---|
| Immutability | A published identifier continues to identify the original artifact, not a replaceable version | No |
| Persistence | Some network participants continue storing the artifact | No |
| Availability | A user can retrieve it at a particular time and location | No |
| Integrity | Retrieved bytes are verified against an independently trusted expectation | No |
| Authenticity | The expected release belongs to the intended publisher | No |
| Origin isolation | The browser separates unrelated applications' storage and execution privileges | No |
| Stable origin | Browser storage and service worker registration survive intended navigation/update paths | No |
| Maintainability | Security issues can be addressed by shipping a new release | No |

In particular, immutable storage is not identical to immutable HTTP delivery. An identifier only helps if the retrieval/verification layer enforces its meaning.

## 4. Historical alternatives and decision matrix

| Option | Immutable reference | Persistence model | Ordinary HTTPS | Main drawback | Historical position |
|---|---|---|---|---|---|
| Arweave + Turbo + ar.io | Fixed transaction/data item ID and manifest | One-time storage funding; protocol aims at long-term retention | Yes, gateway | First-load gateway trust, origin changes, gateway availability | Leading candidate |
| IPFS + own node | Fixed CID | Node must retain/pin data | Yes, via gateway | Maintenance and node availability | Alternative |
| IPFS + Pinata / Filebase / 4EVERLAND | Fixed CID | Third-party pinning and provider policy | Yes | Free-tier/pinning policies may change | Possible mirror |
| IPFS + inbrowser.link / Helia | Fixed CID; verified retrieval of IPFS blocks | Separate pinning still required | Browser-based gateway | Verifier bootstrap trust and SW compatibility | Important security candidate |
| GitHub Pages | Mutable deployment URL | GitHub account/service | Yes | Publisher can change or remove content | Not preferred for canonical immutable loader |
| GitHub commit-pinned source | Commit reference | Repository availability | Source retrieval possible | Not a general-purpose executable web hosting/origin solution | Not equivalent to desired host |

The last row is an explanatory distinction, not a claim that this exact option was rejected by the user. Provider names in the historical shortlist do not imply that their free plans are currently available; verify at implementation time.

### Additional alternatives to consider only if needed

These are follow-up engineering options, not decisions recovered from the prior conversation:

- Filecoin-backed IPFS storage: storage deals and retrieval arrangements have their own lifetimes and costs. Not automatically equivalent to permanent, free browser hosting.
- ArNS / IPNS / DNSLink: useful mutable naming and discovery mechanisms, but not suitable as the sole immutable trust anchor. They can be optional convenience links.
- Native trust anchor in the Apple TV application: a shipped public signing key or expected hash can verify payloads where the trusted native component actually controls verification and delivery. It does not automatically authenticate HTML already executing in a separate mobile browser.
- Independently obtained and locally verified artifact: stronger initial integrity but a worse mainstream mobile UX. Evaluate only if the gateway trust assumption is unacceptable.

## 5. IPFS research

IPFS content identifiers (CIDs) bind content to a multihash and codec. A fixed CID cannot legitimately resolve to a different DAG. A CID does not say who hosts the data, who authored it, or whether any provider still has the blocks. For a multi-file application, use a directory CID, not separately navigated file CIDs with unrelated origins.

### Persistence and redundancy

A provider must retain the relevant DAG blocks. Pinning prevents a participating node from garbage-collecting them; remote pinning providers do not guarantee that their free services or accounts remain active forever. Multiple independent pins reduce single-provider failure but are not a proof of indefinite retention. Verify retrieval through independent paths, not just the uploading provider.

Historical provider shortlist: Pinata, Filebase, 4EVERLAND. No provider plan was purchased or confirmed in the recovered record. Additional providers may be evaluated if required.

### Gateway modes

- Path gateway: `https://<gateway>/ipfs/<CID>/index.html`. Multiple unrelated apps can share the same origin. Avoid as the default for an executable credential-bearing app unless effective isolation is proven.
- Subdomain gateway: `https://<CIDv1-base32>.ipfs.<gateway>/index.html`. Each root CID receives a separate host, allowing browser same-origin protections. Verify real redirects, cookie boundaries and effective service worker scope.
- Trustless gateway: delivers verifiable blocks/CAR data to a verifier. An ordinary browser does not automatically validate the CID against rendered HTML from an ordinary gateway.

### inbrowser.link / Helia

The IPFS `service-worker-gateway` project uses Helia and `@helia/verified-fetch` in a service worker, supports browser-compatible transports and can fall back to trustless HTTP gateways. It uses subdomain origins. This was a notable candidate because content verification occurs in the client, rather than trusting ordinary rendered gateway responses.

Open issues:

- The verifier itself is initially obtained from a web origin; its first-load trust is not eliminated by later block verification.
- Verify whether it installs a gateway service worker on the same origin/scope as the application. The app's own `sw.js` could replace a registration at the same scope, or a more specific worker could change routing. Multiple registrations can coexist at different scopes, but the most specific matching scope controls a document. Test actual behavior, not theoretical compatibility.
- Confirm whether the application's own service worker script can be served, registered and updated correctly through the gateway's implementation.
- Verify Safari/Chrome transport support, fallback behavior, navigation, permissions, and gateway worker persistence. Do not assume WebTransport is required if an alternative transport works.
- IPFS announced changes to its sponsored gateway model in August 2026. Do not assume historical `ipfs.io` or `dweb.link` behavior; check redirects and availability at runtime.

## 6. Arweave research

Arweave is designed around permanent data storage financed at upload time. Turbo is an upload/bundling service, not the permanent storage protocol itself. ar.io gateways are the HTTP access layer. These are distinct dependencies.

```mermaid
flowchart LR
    B[Audited build] --> T[Turbo uploader]
    T --> A[Arweave mainnet]
    A --> G[ar.io gateway]
    G --> M[Mobile browser]
    B -. optional mirror .-> I[IPFS directory CID]
    I -. alternative retrieval .-> M
    M <--> TV[Apple TV local application]
```

A successful Turbo upload response is not by itself proof that the data has reached the desired durable confirmation state. Check data item/bundle indexing, mainnet settlement/confirmation and independent retrieval. Do not mistake the temporary testnet sandbox for permanent mainnet storage.

### Historical free-upload findings

- Historical research: 105 KiB per item, 10 MiB total free allowance (address/IP-related limits).
- Official ar.io upload docs consulted for this handoff still advertise uploads under 105 KiB. Turbo SDK examples also describe a free unauthenticated path under 100 KiB. These are not identical thresholds; a conservative engineering target is to keep every uploaded item below 100 KiB and verify the live quota.
- The 10 MiB claim appears in an ArDrive project README, but do not interpret it as a perpetual guaranteed quota or assume its reset/identity rules.
- The expected loader is small enough to plausibly fit. Measure the final **actual uploaded bytes** of each HTML, JS, CSS, service worker and manifest; do not assume compressed transfer size qualifies.
- If the free offer changes, the architecture could still satisfy the no-recurring-storage-payment requirement via a small one-time payment, but only if the user agrees.

### Suggested manifest layout

This is illustrative, not a claim about actual repository file names or an existing deployment. Prefer relative URLs and keep the files in a single application namespace.

```text
index.html
sw.js
[other immutable assets, if needed]
```

Upload the individual data items, then publish a manifest linking paths to their respective IDs. Example (placeholders intentionally invalid):

```json
{
  "manifest": "arweave/paths",
  "version": "0.1.0",
  "index": { "path": "index.html" },
  "paths": {
    "index.html": { "id": "<INDEX_ITEM_ID>" },
    "sw.js": { "id": "<SW_ITEM_ID>" }
  }
}
```

Use the fixed manifest ID as the release entry point. Confirm supported manifest schema, Content-Type tags, correct resolution of `./sw.js`, canonical redirect behavior, final origin, headers and service worker scope. A manifest transaction ID is not simply the SHA-256 hash of the HTML file. Record independent file hashes as well.

### ar.io browser sandboxing: 256-bit ID preservation

This was a specific security discussion. Current official sandboxing docs describe the following transformation:

```ts
const expectedTxSandbox = (id: string): string => {
  return toB32(fromB64Url(id));
};
```

A canonical 43-character unpadded Base64URL ID represents 32 bytes (256 bits). Encoding the same bytes as unpadded Base32 produces 52 characters, which fits a DNS label. This preserves all 256 input bits. The encoding is deterministic and reversible; it is not a truncating hash. The current official example has a 52-character sandbox label.

The historical discussion contrasted a purported older 12-character/60-bit sandbox implementation with the full-length implementation. The original commit/version evidence for the old implementation was not recovered; **do not treat that legacy behavior or its timeline as independently verified**. If necessary, inspect pinned ar-io-node source and git history.

The current documented URL pattern redirects `https://<gateway>/<ID>` to a transaction-derived subdomain, with the ID still in the path. Confirm the deployed gateway behavior for manifest child paths. A full-length sandbox label prevents the encoding itself from introducing a truncation collision; it does not make the gateway honest. Verify that unrelated IDs cannot be served under the trusted application's origin and that cookies cannot be shared unexpectedly through a parent domain.

### Updates and origin migration

A new immutable manifest ID may yield a new subdomain and browser origin. Moving between gateways changes the hostname and therefore the origin too, even with the same ID. localStorage, IndexedDB, Cache Storage, service workers and origin-scoped permissions should be expected not to carry over automatically. Test migration and re-pairing instead of silently transferring tokens.

## 7. Threat model and verification requirements

| Threat | Why immutability alone does not help | Mitigation / decision |
|---|---|---|
| Developer or GitHub account changes a mutable deployment | Mutable entry point can point to arbitrary code | Publish fixed IDs plus release digest; acquire the expected ID independently |
| Compromised HTTPS gateway serves modified HTML/JS | Browser validates TLS, not transaction/CID semantics | Explicit gateway trust assumption, or trusted independent first-load verifier |
| Malicious neighboring content on shared origin | Storage/worker isolation can fail | Use per-ID subdomain; test alternate paths, cookies and SW scope |
| Malicious service worker or stale compromised cache | Worker can intercept later requests | Audit worker lifecycle, scopes and recovery; never execute unverified remote updates under a trusted origin |
| Additional JS/CSS/HTML from Apple TV is tampered with | The immutable bootstrap may load mutable code | Inspect authenticated transport and pairing; verify executable assets if required by threat model |
| Provider disappears or blocks retrieval | Immutability does not imply reachability | Independent gateways and optional IPFS mirror; document manual fallback |
| Attack on release discovery or mutable update pointer | Correct storage of the wrong release is still wrong | Authenticated release announcement; fixed IDs, optional signed manifests |
| Permanent publication of secrets or vulnerable code | Immutable data is not normally erasable | No secrets, pre-release review, new IDs for fixes, recovery path |

### The first-load problem

Do not describe a SHA-256 hash embedded in the HTML as independent verification of that same HTML. An attacker able to replace the HTML can replace the expected digest and verification logic as well. Similarly, SRI on dependent scripts is useful only when the parent document is trusted and the browser actually enforces it. A signed manifest only provides authenticity if the verifier and expected public key originate from a trusted source.

For ar.io, explore Wayfinder/client-side verification if useful. A trusted client may verify fetched data using appropriate signed/proof material or a pre-established digest; simply using multiple gateways or comparing responses does not prove publisher authenticity. Verify what the selected verification mode actually checks and whether it supports bundled data items and manifests. The verifier must execute before untrusted application bytes.

For the ordinary-mobile-browser flow, explicitly present the choice between a pragmatic trusted HTTPS bootstrap and an independently anchored verifier. Do not market the former as completely trustless. Independent verification of first-load bytes under a standard browser navigation is not provided by an immutable-looking URL alone.

### Browser and local network security

- Service workers require a secure context and same-origin script/scope. Check JS MIME types, redirects, registration path and `Service-Worker-Allowed` if broader scope is needed.
- `localStorage` belongs to the document origin; the service worker uses other storage mechanisms such as Cache Storage or IndexedDB. Never rely on path-based storage isolation.
- Prefer relative paths so manifest/CID directories remain portable. Confirm gateway-specific URL semantics.
- Inspect actual Apple TV transport: HTTP, HTTPS, WebSocket, WSS, WebRTC or another mechanism. Do not assume which one is used. HTTPS-to-local-HTTP mixed content, cross-origin rules, local network permission prompts and WebSocket Origin enforcement can affect the flow.
- CORS is not an authentication mechanism. Do not solve compatibility by disabling security controls, accepting arbitrary origins or exposing credentials. Inspect pairing, replay prevention and local-server authentication.
- Treat TV-provided executable HTML/JS/CSS as part of the trusted computing base; consider exact release compatibility and integrity requirements.
- Inspect CSP, Referrer-Policy, cookie use and external dependencies. Gateway response headers may not be configurable by an uploaded file. A meta CSP has limitations compared with an HTTP response header.

## 8. Provisional architecture and release metadata

**Historical recommendation, not final decision:** Arweave/Turbo/ar.io primary; IPFS optional backup. If the first-load verification requirement is strict, re-evaluate this recommendation against the real in-browser IPFS verifier and any native trust anchor. Do not add fallback code purely because a mirror exists; the fallback may need to be an independently published link if the original loader is inaccessible.

Suggested release record, stored in the repository and distributed through a trusted channel. This is a schema sketch only:

```json
{
  "release": "<version>",
  "sourceCommit": "<git-sha>",
  "arweaveManifestId": "<manifest-id>",
  "ipfsDirectoryCid": null,
  "files": {
    "index.html": { "sha256": "<hex>", "sizeBytes": 0 },
    "sw.js": { "sha256": "<hex>", "sizeBytes": 0 }
  }
}
```

Keep build dependencies locked, generate reproducible builds where practical, hash exact output bytes, store the release record, publish through independent channels and verify downloads. No automatic publication or mainnet deployment is implied. If release signing is selected, document key distribution, rotation, revocation and recovery separately.

## 9. Claude Code implementation/research checklist

### Phase A: Repository audit (read-only)

- [ ] Locate loader source, build artifacts, SW, connection/pairing protocol and current hosting configuration.
- [ ] Trace all dynamic code loading and outbound requests, especially TV-supplied assets.
- [ ] Identify current origin assumptions, storage keys, credentials, cookies, caches and update strategy.
- [ ] Check existing documentation and git history for later decisions that supersede this report.
- [ ] Measure uncompressed artifact sizes and identify external dependencies.
- [ ] Produce a short findings report with exact file paths and line references.

### Phase B: Candidate prototypes (no mainnet publishing without approval)

- [ ] Build a minimal test loader and worker for a mock or local gateway; avoid secrets.
- [ ] Test an Arweave manifest on a temporary/test environment, explicitly noting any differences from mainnet.
- [ ] Build an IPFS directory CID and verify it using a local node or approved test pins.
- [ ] Test inbrowser.link/Helia gateway worker interaction and independent block verification.
- [ ] Compare candidate gateway origins, response headers, redirect chains and worker registrations.
- [ ] Inspect live uploader quotas and costs; confirm confirmation semantics and independent retrieval.

### Phase C: Acceptance tests on real devices

| Test | Pass criterion |
|---|---|
| iOS Safari first visit | Correct loader executes, worker installs, pairing and TV resources work without unsupported security bypass |
| Mobile Chrome first visit | Same functional result on target iOS/Android devices as applicable |
| Worker lifecycle | Reload, activation, cache recovery and subsequent navigations work without scope conflicts |
| Manifest navigation | Child scripts and styles load on the intended origin with correct MIME types |
| Origin isolation | Unrelated ID cannot access the app's origin-scoped storage or SW registration |
| Tampered data | Document exactly what is rejected and at which trusted layer; fail closed where verification is required |
| Gateway unavailable | Document viable independent recovery link, re-pairing/storage consequences and user UX |
| New release ID | Predictable version change, storage migration/re-pairing and recovery behavior |
| Local TV access | Actual protocol works with modern browser security/permission rules |
| Permanent publication review | No secrets or personal/user-specific data in the immutable artifact |

### Phase D: Decision gate

Present the user with evidence comparing Arweave primary, IPFS primary and any hybrid approach. Explicitly call out residual bootstrap trust, real-device test results, ongoing costs, failure scenarios and complexity. Obtain approval before uploading permanent production artifacts. Keep the solution simple unless measured requirements justify additional infrastructure.

## 10. Sources and provenance

Historical context was recovered from the November 15, 2026 ChatGPT conversation and the preceding recap. Only a summarized record, not a complete verbatim transcript, was available. The user's requirements are recoverable; a final architecture acceptance, upload IDs, test results and deployment status are not. Some historical implementation details (notably the old 12-character sandbox) lack original source evidence. The repository itself was not inspected in preparing this handoff. The additional threat model and checklist are new engineering analysis, not historical user decisions.

Selected primary documentation rechecked on 2026-12-05:

1. IPFS content addressing: https://docs.ipfs.tech/concepts/content-addressing/
2. IPFS persistence and pinning: https://docs.ipfs.tech/concepts/persistence/
3. IPFS gateway modes: https://docs.ipfs.tech/concepts/ipfs-gateway/
4. IPFS service worker gateway source: https://github.com/ipfs/service-worker-gateway
5. IPFS browser research: https://github.com/ipfs/in-web-browsers
6. Browser gateway: https://inbrowser.link/
7. Helia: https://helia.io/
8. IPFS sponsored gateway changes: https://blog.ipfs.tech/2026-08-beyond-sponsored-gateways/
9. Arweave: https://arweave.org/
10. ar.io upload guide: https://docs.ar.io/build/upload/
11. Turbo bundling: https://docs.ar.io/build/upload/bundling-services
12. Turbo SDK and free-upload examples: https://github.com/ardriveapp/turbo-sdk
13. ArDrive project mentioning address/IP allowance: https://github.com/ardriveapp/turbo-zora-uploader
14. ar.io manifest format: https://docs.ar.io/build/upload/manifests
15. ar.io sandboxing and full Base32 encoding: https://docs.ar.io/build/advanced/sandboxing/
16. Gateway source: https://github.com/ar-io/ar-io-node
17. Upload and verification: https://docs.ar.io/build/upload/upload-and-verify/
18. ar.io verification model: https://docs.ar.io/learn/verification
19. Wayfinder: https://docs.ar.io/learn/wayfinder/
20. MDN ServiceWorker registration and same-origin constraints: https://developer.mozilla.org/en-US/docs/Web/API/ServiceWorkerContainer/register
21. MDN SW scope header: https://developer.mozilla.org/en-US/docs/Web/HTTP/Reference/Headers/Service-Worker-Allowed
22. MDN SW registration lifecycle: https://developer.mozilla.org/en-US/docs/Web/API/ServiceWorkerRegistration
23. MDN secure contexts: https://developer.mozilla.org/en-US/docs/Web/Security/Defenses/Secure_Contexts

Do not treat provider pricing, free-tier thresholds, live gateway behavior or browser support as timeless. Recheck at implementation time. No active device tests, provider account checks or production deployments were performed for this handoff.
