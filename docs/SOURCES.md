# Sources we track

This browser starts from Webby and keeps its full git history. The `upstream`
remote points at Webby; pushing to it is disabled.

Every repository below is public. We review new code line by line before we
take it. Code from a repository whose licence allows it may be copied as is or
adapted; a copied file notes its source path and commit in a header comment.
Code from a repository without a licence is never copied or adapted; such
repositories are sources of ideas and behaviour only, re-implemented from our
own understanding.

| Repository | License | How we use it |
| --- | --- | --- |
| [jleybourne/Webby](https://github.com/jleybourne/Webby) | MIT | **Base.** We merge its updates after review. Its copyright notice stays in `LICENSE`. |
| [alan-maldonado/appletv-nebula-browser](https://github.com/alan-maldonado/appletv-nebula-browser) | none | Ideas and behaviour only: WKWebView engine, video player, favorites grid, themes, and settings (Set Current Page as Home Page, a cache clear, the "about this setting" line, Text Size from 50%). |
| [jvanakker/tvOSBrowser](https://github.com/jvanakker/tvOSBrowser) | none | The WKWebView line Nebula grew from. |
| [jacknjill1689/appletv-nebula-browser](https://github.com/jacknjill1689/appletv-nebula-browser) | none | A public Nebula fork with video playback changes. We don't install its prebuilt builds. |
| [stormychel/AeroTV](https://github.com/stormychel/AeroTV) | none | A Swift port of tvOSBrowser; its remote-input handling avoids swizzling. |
| [steventroughtonsmith/tvOSBrowser](https://github.com/steventroughtonsmith/tvOSBrowser) | none | The original 2015 project. |
| [eugenezimin/AppleTVBrowser](https://github.com/eugenezimin/AppleTVBrowser) | MIT for its own changes; the tvOSBrowser code under it has none | Ideas, rewritten in Swift: compiled lists named by a digest of their JSON, looked up before compiling, old names removed, unfinished compiles swept at launch (`BrowserContentBlocker.m`), and building lists with a pinned `ConverterTool` (`update-content-blockers.sh`). |
| [AdguardTeam/SafariConverterLib](https://github.com/AdguardTeam/SafariConverterLib) | GPL-3.0 | **Vendored** at `1cfdcaf` (v4.3.1) in [`Vendor/SafariConverterLib`](../Vendor/SafariConverterLib/README.md): its `ContentBlockerConverter` and `FilterEngine` sources, unchanged, without the `GenerateVersion` build plugin (a hand-written file holds the versions it would generate). The app converts block lists on the TV with it and looks up the advanced rules with its engine; `scripts/blocklists` runs the same code at build time. Audit: [`docs/audits/2026-11-07-safariconverterlib.md`](audits/2026-11-07-safariconverterlib.md). Update with `scripts/vendor/update-safariconverter.sh [<tag-or-commit>]`. Its `SimpleRegex` (`1cfdcaf`) also gave the `||` and `^` translations that `BrowserCore/DeclarativeNetRequest.swift` uses for extensions' `urlFilter`s, the regular expressions Apple recommends at webkit.org/blog/4062; that file is written for DNR's syntax and names the source in its header. |
| [ClearURLs/rules](https://gitlab.com/ClearURLs/rules) | LGPL-3.0 | `data.min.json` at `c080ff4` (2026-11-03), unchanged, in [`Browser/Resources/ClearURLs`](../Browser/Resources/ClearURLs/README.md): the tracking parameters taken out of addresses (`TrackingParameters` in BrowserCore follows ClearURLs' own cleaning). |
| [gumob/PunycodeSwift](https://github.com/gumob/PunycodeSwift) | MIT | SwiftPM dependency of the vendored converter, exactly 3.0.0 (`30a462b`). |
| [ameshkov/swift-psl](https://github.com/ameshkov/swift-psl) | MIT; its data is the Public Suffix List, MPL-2.0 | SwiftPM dependency, exactly 1.1.193 (`c370fb7`, list of 2026-11-06): the converter's, and BrowserCore's registrable domains (`MediaRequest.site(of:)`). |
| [AdguardTeam/Scriptlets](https://github.com/AdguardTeam/Scriptlets) | GPL-3.0 | `scriptlets.corelibs.json` from the npm package `@adguard/scriptlets` 2.5.1, unchanged, in [`Browser/Resources/AdGuard`](../Browser/Resources/AdGuard/README.md): the scriptlets the lists' advanced rules call, injected per page. `google-ima3-dai` is left out. |
| [AdguardTeam/ExtendedCss](https://github.com/AdguardTeam/ExtendedCss) | GPL-3.0 | `extended-css.min.js` from the npm package `@adguard/extended-css` 2.3.0, unchanged, same folder: the lists' extended CSS selectors. |
| [duckduckgo/autoconsent](https://github.com/duckduckgo/autoconsent) | MPL-2.0 | `dist/autoconsent.playwright.js` and `rules/compact-rules.json` from the npm package `@duckduckgo/autoconsent` 17.2.0, unchanged, in [`Browser/Resources/Autoconsent`](../Browser/Resources/Autoconsent/README.md): Answer Cookie Banners. `CookieBannerRules` (BrowserCore) is a Swift port of its `filterCompactRules`. |
| [AdguardTeam/PopupBlocker](https://github.com/AdguardTeam/PopupBlocker) | LGPL-3.0 | **Vendored**: the userscript of release `v2.5.117` (commit `482cefe`), unchanged, in [`Browser/Resources/Userscripts`](../Browser/Resources/Userscripts/README.md), SHA-256 `892ebe70…2a82870`; the file at `userscripts.adtidy.org/release/popup-blocker/2.5/` was byte for byte the same on 2026-11-07. A built-in userscript, off by default. Read for its grants, network calls and `eval` (the README there). |
| [AdguardTeam/AdGuardExtra](https://github.com/AdguardTeam/AdGuardExtra) | none (the repository holds only a README; no tags or releases) | **Not shipped.** Listed in Settings > Userscripts and fetched from `https://userscripts.adtidy.org/release/adguard-extra/1.0/adguard-extra.user.js` on install. Reviewed 1.1.38 (SHA-256 `5e7ac821…6efe1d`, 575,311 bytes, fetched 2026-11-07): about 70% of it is javascript-obfuscator output, read through a static decode of its string tables. It grants `unsafeWindow` and `GM_xmlhttpRequest` (`@connect gql.twitch.tv`), runs only on the 58 hosts it lists, patches page globals (`fetch`, `XMLHttpRequest`, `JSON.parse` and others), and has no `eval` or `new Function`. The install sheet says whether a fetched file is the reviewed one. |
| [darkreader/darkreader](https://github.com/darkreader/darkreader) | MIT | **Not shipped.** The extension the host was proved with: the Chrome MV2 release zip of `v4.9.135` (commit `dbf2a10`, `darkreader-chrome.zip`, SHA-256 `13b081f8…0921f3`), unchanged, installed from the test server in the simulator and on the TV. Its background uses `storage`, `tabs.query`/`sendMessage`, `alarms`, `runtime` messages and a cross-origin `fetch`; `browserAction`, `commands` and `contextMenus` do nothing here; `tabs.executeScript` fails with `lastError`. |
| [dchest/tweetnacl-js](https://github.com/dchest/tweetnacl-js) | Unlicense (public domain) | **Vendored** for the phone remote's page: `nacl.js` of the npm release 1.0.3 (git `5bf1ff5`), unmodified, in `Packages/BrowserCore/Sources/BrowserRemote/Panel/`. The tarball matched the registry's `sha512-6rt+RN7aOi1nGMyC4Xa5DdYiukl2UWCbcJft7YhxReBGQD7OAM8Pbxw6YMo4r2diNEA8FEmu32YOn9rhaiE5yw==`; the file's SHA-256 is `2555523ab79e980c7aec94aaf6c80e3c120fba04e9c4a95ab9faa7878602380e` (`RemoteServerTests` checks its size). Read on 2026-11-07: the Salsa20 core, the stream, Poly1305, secretbox, SHA-512, the high-level wrappers and the PRNG hookup (`crypto.getRandomValues`); no network, `eval` or DOM access. Audited by Cure53 in 2017. [`remote.md`](remote.md#crypto-choice) says why this and not ChaCha20-Poly1305. |
| [TweetNaCl](https://tweetnacl.cr.yp.to) 20140427 | public domain | `crypto_secretbox` ported to Swift (`BrowserRemote/SecretBox.swift`), checked against NaCl's test vector and boxes from the vendored `nacl.js`. |
| [RFC 7541](https://www.rfc-editor.org/rfc/rfc7541) Appendix B, [RFC 9204](https://www.rfc-editor.org/rfc/rfc9204) Appendix A | IETF Trust Legal Provisions (code components under the Revised BSD License) | The HPACK Huffman code and the QPACK static table, generated from the RFC text into `BrowserRemote/WebTransport/QPACKTables.swift` by `scripts/remote/qpack-tables.py` for the phone remote's secure transport; `QPACKTests` checks entries and RFC 7541's example C.4.1. The HTTP/3 and WebTransport code around them is our own, from the prototype of 2026-11-08 ([`research/2026-11-08-webtransport-remote.md`](research/2026-11-08-webtransport-remote.md)). |

## Filter lists

The app bundles these, converted at build time, and the user can turn on
any other list in the two catalogs. Each list keeps its own licence;
[`THIRD_PARTY_NOTICES.md`](../THIRD_PARTY_NOTICES.md) has the notices.

| List | Address | Licence |
| --- | --- | --- |
| uBlock filters, with quick fixes, unbreak, privacy and badware risks | `https://ublockorigin.github.io/uAssets/filters/` (`filters.txt` and its `!#include` files, `quick-fixes.txt`, `unbreak.txt`, `privacy.txt`, `badware.txt`) | GPL-3.0 |
| EasyList | `https://easylist.to/easylist/easylist.txt` | GPL-3.0 or CC BY-SA 3.0 |
| EasyPrivacy | `https://easylist.to/easylist/easyprivacy.txt` | GPL-3.0 or CC BY-SA 3.0 |
| Peter Lowe's ad and tracking server list | `https://pgl.yoyo.org/adservers/serverlist.php?hostformat=adblockplus&showintro=1&mimetype=plaintext` | none stated |
| AdGuard Turkish filter | `https://filters.adtidy.org/extension/safari/filters/13_optimized.txt` | GPL-3.0 |
| AdGuard Base filter | `https://filters.adtidy.org/extension/safari/filters/2_optimized.txt` | GPL-3.0 |
| AdGuard Tracking Protection filter | `https://filters.adtidy.org/extension/safari/filters/3_optimized.txt` | GPL-3.0 |
| AdGuard Social Media filter | `https://filters.adtidy.org/extension/safari/filters/4_optimized.txt` | GPL-3.0 |
| AdGuard Mobile Ads filter | `https://filters.adtidy.org/extension/safari/filters/11_optimized.txt` | GPL-3.0 |
| EasyList Cookie List | `https://secure.fanboy.co.nz/fanboy-cookiemonster.txt` | CC BY 3.0 |
| AdGuard DNS filter (the "hosts" group, without the hosts other groups block) | `https://filters.adtidy.org/extension/safari/filters/15_optimized.txt` | GPL-3.0 |
| uBlock Origin's catalog | `https://raw.githubusercontent.com/gorhill/uBlock/master/assets/assets.json` | GPL-3.0 (uBlock Origin) |
| AdGuard's Safari catalog | `https://filters.adtidy.org/extension/safari/filters.json` | AdGuard's filter metadata, no licence stated |

Several of these have no license, so this repository stays private.

## Also looked at

Checked on 2026-11-07 from GitHub alone (nothing cloned or run), after a
survey named them. None is a source yet; a row moves up when we take
something from it.

| Repository | License | What it is | Worth a look |
| --- | --- | --- | --- |
| [johncapfull/tvbro](https://github.com/johncapfull/tvbro) | none | WKWebView browser (a tvOSBrowser fork) with Liquid Glass | Its focus-driven top bar and tab overview, as ideas. |
| [never88gone/HSBTVBrowser](https://github.com/never88gone/HSBTVBrowser) | closed source | Docs for a TestFlight browser ("Tanghulu"); no code | Ideas only: a native click mode for CAPTCHAs, a script manager, a drag mode. We don't install its builds. |
| [Moballo-LLC/tvOS-Browser](https://github.com/Moballo-LLC/tvOS-Browser) | none | The old UIWebView browser | Nothing: UIWebView is gone. Its forks [DsafLove](https://github.com/DsafLove/tvos-browser), [MichelLopez](https://github.com/MichelLopez/tvOS-Browser), [hypery2k](https://github.com/hypery2k/tvOS-Browser) and [kasimok](https://github.com/kasimok/tvOS-Browser), and the copy [npwski/tvOSBrowser](https://github.com/npwski/tvOSBrowser), add nothing. |
| [roto31/TV-Safari](https://github.com/roto31/TV-Safari) | MIT | A file manager with a browser shell and no web engine; jailbreak-style helpers | Nothing. |
| [bilipp/Lume](https://github.com/bilipp/Lume), [l984-451/Rivulet](https://github.com/l984-451/Rivulet) | AGPL-3.0; PolyForm Noncommercial | Video players (IPTV; Plex and Jellyfin), not browsers | Nothing for a browser. |
| [LizardByte/Sunshine](https://github.com/LizardByte/Sunshine), [moonlight-stream/moonlight-ios](https://github.com/moonlight-stream/moonlight-ios) | GPL-3.0 | Game and desktop streaming | A different product: streaming a desktop browser to the TV. |

## Watching for new commits

New commits in these repositories can carry fixes and features worth taking
(for example tvbro's `2cfd08e`, a pointer hover fix, which we checked and did
not need). The table records the newest commit on 2026-11-07 and the commit
we last read through; anything between the two is unread.

| Repository | Branch | Head on 2026-11-07 | Read through |
| --- | --- | --- | --- |
| jleybourne/Webby | main | `994fc15` (2026-10-30) | `994fc15` (our base; nothing newer) |
| alan-maldonado/appletv-nebula-browser | main | `0185dba` (2026-11-03) | `0185dba` (full review 2026-11-07; file headers cite this commit) |
| jvanakker/tvOSBrowser | master | `9b90e0e` (2026-03-08) | not read commit by commit |
| jacknjill1689/appletv-nebula-browser | main | `2f18d59` (2026-10-30) | not read commit by commit |
| stormychel/AeroTV | master | `be43dfc` (2026-02-04) | not read commit by commit |
| eugenezimin/AppleTVBrowser | master | `1e4fb82` (2026-10-21) | `1e4fb82` (all 10 of Eugene's commits read 2026-11-07) |
| johncapfull/tvbro | jay | `2cfd08e` (2026-05-16) | `2cfd08e` |
| truefedex/tv-bro (Android TV Bro) | master | `c9b109e` (2026-11-02) | not read; its D-pad pointer is the model for ours |
| AdguardTeam/SafariConverterLib | master | `1cfdcaf` (2026-10-15) | `1cfdcaf`, every line of `ContentBlockerConverter`, `FilterEngine` and the build plugin ([audit](audits/2026-11-07-safariconverterlib.md)). To move: `scripts/vendor/update-safariconverter.sh`, read its diff, add to the audit. |
| gumob/PunycodeSwift | master | `30a462b` (3.0.0) | `30a462b`, all of it (audit above) |
| ameshkov/swift-psl | master | `c370fb7` (v1.1.193, a release a day) | `c370fb7`, the code; the data files rebuilt from the Public Suffix List and compared (audit above). A newer release only changes the data: move the exact pin in both `Package.swift` files. |
| AdguardTeam/Scriptlets | npm `@adguard/scriptlets` | 2.5.1 (2026-08-25) | 2.5.1, every scriptlet for network calls and `eval` (audit above). To move: the steps in [`Browser/Resources/AdGuard/README.md`](../Browser/Resources/AdGuard/README.md). |
| AdguardTeam/ExtendedCss | npm `@adguard/extended-css` | 2.3.0 (2026-10-15) | 2.3.0, the bundle for network calls and `eval` (audit above) |
| duckduckgo/autoconsent | npm `@duckduckgo/autoconsent` | 18.1.0 (2026-11-07; a release most days) | 17.2.0 (2026-10-31), the bundle and the 93 snippets for network calls and `eval`. To move: the steps in [`Browser/Resources/Autoconsent/README.md`](../Browser/Resources/Autoconsent/README.md). |
| ClearURLs/rules | master | `c080ff4` (2026-11-03) | `c080ff4`, data only |
| AdguardTeam/PopupBlocker | master | `v2.5.117` (2026-07-06) | `v2.5.117`, the userscript (see its README in the app). To move: the steps there. |
| DudeAint/brownbear | main | `052389f` (2026-11-07; pre-alpha, 483 commits in its first 11 days) | `brownbear-runtime.js` at `052389f`, the parts `UserscriptRuntime` adapts (request bodies, the style-sheet fallback, `onurlchange`, resource URLs, batch values, clean references). Nothing else in the repository was read. |
| AdGuard Extra | `userscripts.adtidy.org` | 1.1.38 (Last-Modified 2026-09-03) | 1.1.38. To move: fetch the new file, decode and read it, update `CuratedUserscript.reviewedSHA256`. |
| darkreader/darkreader | main | `v4.9.135` (2026-11-06) | the release zip's manifest and the `chrome.*` calls of its background and content scripts |
| dchest/tweetnacl-js | master | `5bf1ff5` (npm 1.0.3, the latest release) | 1.0.3's `nacl.js`, the parts the panel uses (above). To move: replace the file from the npm tarball after checking its integrity, read the diff, run `mise run vectors` (its output must match `interop-vectors.json`) and the BrowserRemote tests. |
| uBlockOrigin/uAssets | master | `32e4fa4` (2026-11-07) | lists only, no code |

To see what is new since the commit we read through:

```bash
gh api repos/<owner>/<repo>/compare/<read-through>...<branch> \
  --jq '.commits[] | .sha[0:7] + " " + .commit.committer.date[0:10] + " " + (.commit.message | split("\n")[0])'
```

Read each new commit, note what is worth taking, then move "Read through"
forward. This is a manual step for now; it can become a scheduled job later.
