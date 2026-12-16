# Audit: AdGuard Scriptlets 2.6.0 to 3.0.0, a read ahead, 2026-12-16

Read on 2026-12-16, before 3.0.0 passes the seven-day rule, so that the
move can be made when it does. **Not taken yet.** 3.0.0 was published on
2026-12-10 15:09:07 UTC and can come in from 2026-12-17 15:09:07 UTC;
3.0.1 (2026-12-11 11:39:50 UTC) from 2026-12-18 11:39:50 UTC.

The app uses one file of the package, `dist/scriptlets.corelibs.json`,
through `ScriptletLibrary` (`AdvancedRules.swift`): it reads `version` and
each entry's `names` and `scriptlet`, leaves out the entries in
`ScriptletLibrary.excluded`, and calls a function as
`(function)(source, args)`. The questions: does that format or call
change in the major version; does any new or changed scriptlet send,
load or evaluate something; and what has to change in the app.

| What | Revision | Read | Verdict |
| --- | --- | --- | --- |
| `dist/scriptlets.corelibs.json` | 2.6.0 to 3.0.0 | the structure, whole; the 13 new and 6 changed scriptlets searched for network calls, `eval`, element and storage writes, and every hit read in context | Pass, with `cxense` left out |
| Release notes | `v3.0.0` (`5210ad9`), `v3.0.1` (`c2a53d4`) | all | The major version is for `engines.node >=22.23.5`, which the app does not use |
| Source, `src/` | `v2.6.0` to `v3.0.0` | not read | Still to read before the move, as the 2.6.0 audit did |

Verdict: **safe to take with one change in the app**: add `cxense` to
`ScriptletLibrary.excluded`. Without it, a list rule calling `cxense`
would make the TV fetch from `api.cxense.com` and from other hosts.

## How it was fetched

From the npm registry into a scratch folder on the external disk, as
[`Browser/Resources/AdGuard/README.md`](../../Browser/Resources/AdGuard/README.md)
says. Nothing in the packages ran: a Python script of ours (`-I`) split
the JSON into one file per scriptlet and compared them.

| Package | Tarball SHA-256 | `dist.integrity` (matched) | `scriptlets.corelibs.json`, SHA-256 |
| --- | --- | --- | --- |
| 3.0.0 | `991be2a742cadc1aa58598054f6229455ea92c14dcb4a5039a57168588a95bf5` | `sha512-eKLROqQArDS/xBR6FdN1A4d2tioSovf/jOzNHga/XVlxbGUWCrHwBnpa8NVEqyeDXzOOswu4/hXQY6BmdXVvUg==` | `2991800b3a25b2263b26a3185c4c9533d4fd0fcbefcc23cf6920bcb98c99c7c3` |
| 3.0.1 | | `sha512-ZvOEuqAFGZP2ajcTUHxpO52apmG1VNebb43Qp0eYXukw0jnbCe8fK61cf/LEY0gqLZkjruCIut1RRRIAQiMmew==` | the same 114 functions as 3.0.0; only `version` differs |
| 2.6.0, fetched again | `c602c8bfe58df4b96b2c2d3d740e66446d0969a932584712e16daac62aba43fc` | as in the 2.6.0 audit | `3dd0edf5…fb27`, the file we ship |

- Published by "GitHub Actions" through npm's trusted publishing, as
  2.6.0 was. `package/LICENSE` is the same file (GPL-3.0).

## The format and the call

Unchanged. The top level still has `version` and `scriptlets`; each entry
still has only `names` and `scriptlet`. No name was removed or renamed,
so every rule that ran under 2.6.0 finds its function. 101 entries become
114.

## What changed in the file

**Changed (6):** `googlesyndication-adsbygoogle` (more of AdSense's and
the H5 games API mocked; sets `data-ad-status` and `data-load-complete`;
its hidden iframe is made as before), `prebid` (mocks `pbjs.rp`),
`set-cookie`, `set-cookie-reload`, `set-local-storage-item`,
`set-session-storage-item` (more predefined values, negative integers,
quoted values, integers kept as written). None of the six gained a
network call or `eval`; the cookie and storage writes are the ones they
already made, with more allowed values.

**New (13):** mocks of analytics, A/B-testing and ad libraries, so pages
that call them keep working when the real script is blocked:
`adobe-analytics`, `adobe-tags`, `adobe-target`, `adobe-visitor`,
`chartbeat`, `cxense`, `jad`, `kameleoon`, `optimizely`,
`piano-analytics`, `sensors-analytics`, `vwo`, `wurfl`.

- **`cxense` contacts hosts by itself.** It calls `fetch` for
  `https://api.cxense.com/public/widget/data`, for the site search
  requests the page makes, and for images of the recommended pages, which
  it shows through object URLs. The requests omit credentials and the
  referrer and refuse redirects, but they are still requests the page
  would not otherwise make while `cxense.com` is blocked. AdGuard's own
  notes say so ("They send these requests themselves"). Same case as
  `google-ima3-dai`: leave it out.
- `adobe-visitor`, and `adobe-tags`, which includes it, set the
  `AMCV_<orgId>` cookie with a dummy id, and `adobeujs-optin`, on the
  site's own domain. The id is a constant, not a tracking id.
- `adobe-analytics` and `adobe-tags` follow a link's `href` when the page
  passes `trackLink` a link and no callback: a navigation the page asked
  for, to its own link.
- `kameleoon` and `optimizely` poll with `setInterval` to show the page
  hidden by an anti-flicker snippet.
- No other new scriptlet has `fetch`, `XMLHttpRequest`, `sendBeacon`,
  `WebSocket`, `EventSource`, a script or iframe element, `eval` or
  `Function`.

## To take it

1. Copy `package/dist/scriptlets.corelibs.json` (3.0.0, or 3.0.1 from
   2026-12-18 11:39:50 UTC) and update the README table and
   `docs/SOURCES.md`.
2. Add `cxense` to `ScriptletLibrary.excluded`, with a test over the
   shipped file that no included scriptlet calls `fetch`,
   `XMLHttpRequest`, `sendBeacon` or `WebSocket`, so the next new
   scriptlet that does is caught by the tests rather than by a read.
3. Read the source diff `v2.6.0..v3.0.0` behind the 19 functions, as the
   2.6.0 audit did, and add it here.
4. Run the converter and blocking test sets and the blocklist build.
