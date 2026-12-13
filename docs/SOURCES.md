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
| [soitswxlfee/Webby](https://github.com/soitswxlfee/Webby) (`jleybourne/Webby` until its owner renamed the account; the `upstream` remote and our links use the new address, and `jleybourne` was still unregistered on 2026-12-13) | MIT | **Base.** We merge its updates after review. Its copyright notice stays in `LICENSE`. |
| alan-maldonado/appletv-nebula-browser (deleted or made private between 2026-12-04 and 2026-12-08, still gone on 2026-12-13; the commit we read, `0185dba`, is still in [jacknjill1689's copy](https://github.com/jacknjill1689/appletv-nebula-browser/tree/0185dba)) | none | Ideas and behaviour only: WKWebView engine, video player, favorites grid, themes, and settings (Set Current Page as Home Page, a cache clear, the "about this setting" line, Text Size from 50%, and its Full Screen Player switch, which became When You Start a Video). |
| [jvanakker/tvOSBrowser](https://github.com/jvanakker/tvOSBrowser) | none | The WKWebView line Nebula grew from. |
| [jacknjill1689/appletv-nebula-browser](https://github.com/jacknjill1689/appletv-nebula-browser) | none | A public Nebula fork with video playback changes. We don't install its prebuilt builds. Ideas only, from branch `contrib/06-clicks-and-watched-live` (`d4b63bc`, `70b407a`): a window after a click on a link must go where the link goes, and a refused one leaves the link to open (`PopupGuard`, [`engine.md`](engine.md#pop-ups-and-tab-unders)). Its page-world script and its prompt per window were not taken. |
| [sonalder-darlene/sofa-tv-browser](https://github.com/sonalder-darlene/sofa-tv-browser) | GPL-3.0 | Android TV browser with its own 4K player and a console pad layout. Ideas only, no code: a pop-under riding on a press on a picture link is refused because the window does not go where the pressed link goes (`63e7fff`; `PopupGuard`, [`engine.md`](engine.md#pop-ups-and-tab-unders)). Also looked at for remembered player choices and "says why". |
| [stormychel/AeroTV](https://github.com/stormychel/AeroTV) | none | A Swift port of the 2021 UIWebView tvOSBrowser; it keeps Menu in the app without swizzling by subclassing `GCEventViewController`. |
| [steventroughtonsmith/tvOSBrowser](https://github.com/steventroughtonsmith/tvOSBrowser) | none | The original 2015 project. |
| [eugenezimin/AppleTVBrowser](https://github.com/eugenezimin/AppleTVBrowser) | MIT for its own changes; the tvOSBrowser code under it has none | Ideas, rewritten in Swift: compiled lists named by a digest of their JSON, looked up before compiling, old names removed, unfinished compiles swept at launch (`BrowserContentBlocker.m`), and building lists with a pinned `ConverterTool` (`update-content-blockers.sh`). |
| [AdguardTeam/SafariConverterLib](https://github.com/AdguardTeam/SafariConverterLib) | GPL-3.0 | **Vendored** at `175c4b8` (v4.3.2) in [`Vendor/SafariConverterLib`](../Vendor/SafariConverterLib/README.md): its `ContentBlockerConverter` and `FilterEngine` sources, unchanged, without the `GenerateVersion` build plugin (a hand-written file holds the versions it would generate). The app converts block lists on the TV with it and looks up the advanced rules with its engine; `scripts/blocklists` runs the same code at build time. Audit: [`docs/audits/2026-11-07-safariconverterlib.md`](audits/2026-11-07-safariconverterlib.md). Update with `scripts/vendor/update-safariconverter.sh [<tag-or-commit>]`. Its `SimpleRegex` (`1cfdcaf`) also gave the `||` and `^` translations that `BrowserCore/DeclarativeNetRequest.swift` uses for extensions' `urlFilter`s, the regular expressions Apple recommends at webkit.org/blog/4062; that file is written for DNR's syntax and names the source in its header. v4.3.2's `CssInjectionContentValidator` (`175c4b8`) is ported to Python in a research probe, `research/2026-11-21-ready-made-blockers-probe/css_scan.py`, which names it in its header; nothing of it ships. |
| [ClearURLs/rules](https://gitlab.com/ClearURLs/rules) | LGPL-3.0 | `data.min.json` at `7c30a16` (2026-11-21), unchanged, in [`Browser/Resources/ClearURLs`](../Browser/Resources/ClearURLs/README.md): the tracking parameters taken out of addresses (`TrackingParameters` in BrowserCore follows ClearURLs' own cleaning). |
| [mozilla/pdf.js](https://github.com/mozilla/pdf.js) | Apache-2.0 (its decoders and fonts under their own licences, [`THIRD_PARTY_NOTICES.md`](../THIRD_PARTY_NOTICES.md)) | **Installed at build time** from the npm package `pdfjs-dist` 6.5.438, pinned with npm's integrity hash in [`Vendor/pdfjs/bun.lock`](../Vendor/pdfjs/README.md), and copied unchanged into the app by `mise run pdfjs`: the PDF reader's engine, run in its own web view ([`engine.md`](engine.md#pdfs)). Chosen over EmbedPDF and mupdf.js in [`research/2026-11-15-pdf-engines.md`](research/2026-11-15-pdf-engines.md). Dependabot proposes each new release seven days after it is out. The reader's page (`Browser/Resources/PDFViewer`) is our own and uses only PDF.js's core API, not its viewer. |
| [futamura/PunycodeSwift](https://github.com/futamura/PunycodeSwift) (was `gumob/PunycodeSwift`). The manifests name the old address on purpose: swift-psl pins it there at exactly 3.0.0, every Xcode or SwiftPM resolve writes swift-psl's address into the resolved files, and the pin is by commit, so a repository put up under the old name could only fail the build, not run in it (2026-12-04). The same pin keeps us on 3.0.0 ([audit](audits/2026-12-04-punycodeswift-5.0.0.md)) | MIT | SwiftPM dependency of the vendored converter, exactly 3.0.0 (`30a462b`). |
| [ameshkov/swift-psl](https://github.com/ameshkov/swift-psl) | MIT; its data is the Public Suffix List, MPL-2.0 | SwiftPM dependency, exactly 1.1.212 (`59ceb4b`, list of 2026-11-29): the converter's, and BrowserCore's registrable domains (`MediaRequest.site(of:)`). |
| [AdguardTeam/Scriptlets](https://github.com/AdguardTeam/Scriptlets) | GPL-3.0 | `scriptlets.corelibs.json` from the npm package `@adguard/scriptlets` 2.6.0, unchanged, in [`Browser/Resources/AdGuard`](../Browser/Resources/AdGuard/README.md): the scriptlets the lists' advanced rules call, injected per page. `google-ima3-dai` is left out. |
| [AdguardTeam/ExtendedCss](https://github.com/AdguardTeam/ExtendedCss) | GPL-3.0 | `extended-css.min.js` from the npm package `@adguard/extended-css` 2.3.0, unchanged, same folder: the lists' extended CSS selectors. |
| [duckduckgo/autoconsent](https://github.com/duckduckgo/autoconsent) | MPL-2.0 | `dist/autoconsent.playwright.js` and `rules/compact-rules.json` from the npm package `@duckduckgo/autoconsent` 18.15.0, in [`Browser/Resources/Autoconsent`](../Browser/Resources/Autoconsent/README.md): Answer Cookie Banners. One local change: what it hides goes to the app as messages, not into the page as `style` elements (the folder's README). `CookieBannerRules` (BrowserCore) is a Swift port of its `filterCompactRules`. |
| [mozilla/readability](https://github.com/mozilla/readability) | Apache-2.0 | `Readability.js` and `Readability-readerable.js` from the npm package `@mozilla/readability` 0.6.0, unchanged, in [`Browser/Resources/Readability`](../Browser/Resources/Readability/README.md): Reader. Not read line by line (owner's rule of 2026-11-15 for a library this widely used); searched for network calls and `eval`, none. |
| [AdguardTeam/PopupBlocker](https://github.com/AdguardTeam/PopupBlocker) | LGPL-3.0 | **Vendored**: the userscript of release `v2.5.117` (commit `482cefe`), unchanged, in [`Browser/Resources/Userscripts`](../Browser/Resources/Userscripts/README.md), SHA-256 `892ebe70…2a82870`; the file at `userscripts.adtidy.org/release/popup-blocker/2.5/` was byte for byte the same on 2026-11-07. A built-in userscript, off by default. Read for its grants, network calls and `eval` (the README there). |
| [AdguardTeam/AdGuardExtra](https://github.com/AdguardTeam/AdGuardExtra) | none (the repository holds only a README; no tags or releases) | **Not shipped.** Listed in Settings > General > Userscripts and fetched from `https://userscripts.adtidy.org/release/adguard-extra/1.0/adguard-extra.user.js` on install. Reviewed 1.1.41 (SHA-256 `28ed470a…d9b69e7`, 923,929 bytes, Last-Modified 2026-11-19, fetched 2026-12-04; [audit](audits/2026-12-04-adguard-extra-1.1.41.md)), after 1.1.38 (`5e7ac821…6efe1d`, 575,311 bytes, 2026-11-07). Most of its own code is javascript-obfuscator output, read through a static decode of its string tables. It grants `unsafeWindow` and `GM_xmlhttpRequest` (`@connect gql.twitch.tv`), matches every site but runs site code only on the 188 hosts it lists, patches page globals (`fetch`, `XMLHttpRequest`, `JSON.parse`, `Function` and others), and has no `eval` or code built from strings. Since 1.1.41 it bundles tinyShield 4.0.4 (MPL-2.0), which wraps six built-ins on the 15,581 domains of its MIT host list. The install sheet says whether a fetched file is the reviewed one. |
| [darkreader/darkreader](https://github.com/darkreader/darkreader) | MIT | **Not shipped.** The extension the host was proved with: the Chrome MV2 release zip of `v4.9.135` (commit `dbf2a10`, `darkreader-chrome.zip`, SHA-256 `13b081f8…0921f3`), unchanged, installed from the test server in the simulator and on the TV. Its background uses `storage`, `tabs.query`/`sendMessage`, `alarms`, `runtime` messages and a cross-origin `fetch`; `browserAction`, `commands` and `contextMenus` do nothing here; `tabs.executeScript` fails with `lastError`. |
| [dchest/tweetnacl-js](https://github.com/dchest/tweetnacl-js) | Unlicense (public domain) | **Vendored** for the phone remote's page: `nacl.js` of the npm release 1.0.3 (git `5bf1ff5`), unmodified, in `Packages/BrowserCore/Sources/BrowserRemote/Panel/`. The tarball matched the registry's `sha512-6rt+RN7aOi1nGMyC4Xa5DdYiukl2UWCbcJft7YhxReBGQD7OAM8Pbxw6YMo4r2diNEA8FEmu32YOn9rhaiE5yw==`; the file's SHA-256 is `2555523ab79e980c7aec94aaf6c80e3c120fba04e9c4a95ab9faa7878602380e` (`RemoteServerTests` checks its size). Read on 2026-11-07: the Salsa20 core, the stream, Poly1305, secretbox, SHA-512, the high-level wrappers and the PRNG hookup (`crypto.getRandomValues`); no network, `eval` or DOM access. Audited by Cure53 in 2017. [`remote.md`](remote.md#crypto-choice) says why this and not ChaCha20-Poly1305. |
| [TweetNaCl](https://tweetnacl.cr.yp.to) 20140427 | public domain | `crypto_secretbox` ported to Swift (`BrowserRemote/SecretBox.swift`), checked against NaCl's test vector and boxes from the vendored `nacl.js`. |
| [RFC 7541](https://www.rfc-editor.org/rfc/rfc7541) Appendix B, [RFC 9204](https://www.rfc-editor.org/rfc/rfc9204) Appendix A | IETF Trust Legal Provisions (code components under the Revised BSD License) | The HPACK Huffman code and the QPACK static table, generated from the RFC text into `BrowserRemote/WebTransport/QPACKTables.swift` by `scripts/remote/qpack-tables.py` for the phone remote's secure transport; `QPACKTests` checks entries and RFC 7541's example C.4.1. The HTTP/3 and WebTransport code around them is our own, from the prototype of 2026-11-08 ([`research/2026-11-08-webtransport-remote.md`](research/2026-11-08-webtransport-remote.md)). The generated file carries the IETF Trust's notice, and [`THIRD_PARTY_NOTICES.md`](../THIRD_PARTY_NOTICES.md#rfc-7541-and-rfc-9204-tables) its text. |
| [WebKit/WebKit](https://github.com/WebKit/WebKit) | BSD 2-Clause (the API headers) | Declarations only: `Browser/Engine/WebKitBridge.swift` restates the classes, selectors and signatures the browser calls from WebKit's API headers (`Source/WebKit/UIProcess/API/Cocoa/`, the public ones as the iOS SDK ships them), since the tvOS SDK has none. No WebKit code is copied; the headers' licence is in [`THIRD_PARTY_NOTICES.md`](../THIRD_PARTY_NOTICES.md#webkit-headers). |
| [shaka-project/shaka-player](https://github.com/shaka-project/shaka-player), [videojs/video.js](https://github.com/videojs/video.js), [chromium/chromium](https://github.com/chromium/chromium), [jellyfin/jellyfin-web](https://github.com/jellyfin/jellyfin-web), [d4ruerk1/ChromeStore-Skippy](https://github.com/d4ruerk1/ChromeStore-Skippy), [Dixeet/auto-skip-for-netflix-prime-canal](https://github.com/Dixeet/auto-skip-for-netflix-prime-canal) | Apache-2.0, Apache-2.0, BSD-3-Clause, GPL-2.0, Apache-2.0, MIT | Labels only, no code: the localized Skip Ad, Play, Pause and Close of the players, Chromium's Skip Ad, Jellyfin's skip button, and the two extensions' skip lists as a second source, in `BrowserCore/PageWords/<lang>.json`. Each label's source and the commits read are in [`research/2026-12-03-page-words-per-language.md`](research/2026-12-03-page-words-per-language.md). |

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

Two of these state no licence: Peter Lowe's list and AdGuard's Safari
catalog. Neither is in this repository, so the source can be public:
`Browser/Resources/Blocklists/` is git-ignored, and
`scripts/blocklists/build.sh` fetches and converts every list on the
machine that builds the app (the build fails when they are missing). A
built app is different. It bundles the converted rules of every list above
and both catalogs, so a build handed to anyone else (TestFlight, the App
Store, a shared build) would distribute the two with no stated licence.
That needs a decision first: leave them out of the bundled set (the app
can still fetch them when the user turns them on), get their authors'
permission, or bundle no lists and fetch them at first launch.

## Also looked at

Checked on 2026-11-07 from GitHub alone (nothing cloned or run), after a
survey named them, and in the comparison of 2026-11-08
([`research/2026-11-08-comparison.md`](research/2026-11-08-comparison.md)),
which read the code of each (nothing built or run) and added the rows from
TV Bro down. None is a source yet; a row moves up when we take something
from it. The comparison's candidates (C1 to C57) say what each could give.

| Repository | License | What it is | Worth a look |
| --- | --- | --- | --- |
| [johncapfull/tvbro](https://github.com/johncapfull/tvbro) | none | jvanakker's 2026 tvOSBrowser plus one commit (`2cfd08e`, hover polled every 0.5 s) | Nothing: the Liquid Glass top bar and tab overview are jvanakker's (`8ee0ad9`, `97e9693`). |
| [never88gone/HSBTVBrowser](https://github.com/never88gone/HSBTVBrowser) | closed source | Docs for a TestFlight browser ("Tanghulu"); no code | Ideas only: a native click mode for CAPTCHAs, a script manager, a drag mode. We don't install its builds. |
| [Moballo-LLC/tvOS-Browser](https://github.com/Moballo-LLC/tvOS-Browser) | none | The old UIWebView browser | Nothing: UIWebView is gone. Its forks [DsafLove](https://github.com/DsafLove/tvos-browser), [MichelLopez](https://github.com/MichelLopez/tvOS-Browser), [hypery2k](https://github.com/hypery2k/tvOS-Browser) and [kasimok](https://github.com/kasimok/tvOS-Browser), and the copy [npwski/tvOSBrowser](https://github.com/npwski/tvOSBrowser), add nothing. |
| [roto31/TV-Safari](https://github.com/roto31/TV-Safari) | MIT | A file manager with a browser shell and no web engine; jailbreak-style helpers | Nothing. |
| [bilipp/Lume](https://github.com/bilipp/Lume), [l984-451/Rivulet](https://github.com/l984-451/Rivulet) | AGPL-3.0; PolyForm Noncommercial | Video players (IPTV; Plex and Jellyfin), not browsers | Nothing for a browser. |
| [LizardByte/Sunshine](https://github.com/LizardByte/Sunshine), [moonlight-stream/moonlight-ios](https://github.com/moonlight-stream/moonlight-ios) | GPL-3.0 | Game and desktop streaming | A different product: streaming a desktop browser to the TV. |
| [truefedex/tv-bro](https://github.com/truefedex/tv-bro) | BSD-3-Clause since `4b60cd0` (2026-12-12); its name, icon and app ids are under its `TRADEMARKS.md`, so a fork needs its own. Until then a custom BSD-style licence ([`LICENSE.md`](https://github.com/truefedex/tv-bro/blob/ddffb8c231ff5dea382310148e3970e3a78bbd9c/LICENSE.md)) asked a modified build to say in an About window that it uses TV Bro's sources | Android TV browser (WebView or GeckoView), the most active open one | Pointer auto-hide, hold-to-accumulate seeking, subtitles from page players, frame-rate matching, bookmark HTML import and export, home-screen channels. Code from its master at or after `4b60cd0` may be copied with its notice. |
| [mozilla-mobile/firefox-tv](https://github.com/mozilla-mobile/firefox-tv) | MPL-2.0 | Firefox for Fire TV, archived 2021 | Voice skip and seek for page video, the pointer off under a screen reader. |
| [jacknjill1689/appletv-nebula-browser](https://github.com/jacknjill1689/appletv-nebula-browser) branches `contrib/01..05` | none | Nebula playback hardening | Suspending page media under the native player, a live hand-back, trusted clicks from a synthesized `UITouch` (unverified). |
| [merttmugras0-dotcom/appletv-nebula-browser](https://github.com/merttmugras0-dotcom/appletv-nebula-browser) | none | Nebula plus an unsigned-IPA workflow | Nothing. |
| [fdm96/Orbrisa](https://github.com/fdm96/Orbrisa) | none | New WKWebView browser from jvanakker's line (2026-11-05): link navigation, a video prompt and stream chooser, Reader and RSS, web apps, VLC fallback, Top Shelf | Ideas only. |
| [just-better-code/tvOSofaBrowse](https://github.com/just-better-code/tvOSofaBrowse) | none | WKWebView browser from jvanakker's line with a uBlock Origin engine port | A page-blocked interstitial, a per-site third-party mode, a crash-reload budget, idle-tab release. |
| [never88gone/HSBRemoteBrowserTV](https://github.com/never88gone/HSBRemoteBrowserTV) | none ("Proprietary") | Tanghulu's iOS and watchOS companion, open source | TLS pairing with a pre-shared key; translation on the iPhone. |
| [leehao178/tvOSBrowser](https://github.com/leehao178/tvOSBrowser), [blvckheart0/tvOSBrowser](https://github.com/blvckheart0/tvOSBrowser), [tydebeer/tvOSBrowser](https://github.com/tydebeer/tvOSBrowser), [hxhlb/tvOSBrowser](https://github.com/hxhlb/tvOSBrowser) | none | jvanakker forks with their own code (of 65 pushed in 2026) | An air mouse from the phone, a Gamepad API bridge, dictation clean-up, a `CGPDFDocument` PDF viewer. |
| [m-salehi-v/mrowser](https://github.com/m-salehi-v/mrowser) | MIT | Android TV browser that hands streams to its player | Subtitle delay nudge (copy with notice). Taken as the idea only, no code: the 0.5 s step and 30 s limit of `SubtitleSyncController.kt` in `SubtitleDelay` (2026-11-09). The error screen for an error status with nothing to show (2026-12-05): from `PageError.kt` (commits `879ddb7`, `5ea3c69`, `8fb7c84`) the empty-page check after load, its two looks a second apart, and `Content-Length: 0` decided without looking, adapted in `HTTPErrorPage` (the look's script is new: it asks for a box and counts background images). |
| [NoMercyLabs/Arrowz-Browser](https://github.com/NoMercyLabs/Arrowz-Browser) | MIT | Android TV browser that picks focus or pointer per page | The rules for a link mode (copy with notice). |
| [crash101g/tvcouchbrowser](https://github.com/crash101g/tvcouchbrowser), [halgurdh/tv-akhi](https://github.com/halgurdh/tv-akhi), [mlm-games/browkorf-tv](https://github.com/mlm-games/browkorf-tv), [wishissue/WishyBrowser](https://github.com/wishissue/WishyBrowser) | MIT; TV Bro's; TV Bro's; GPL-3.0 | Smaller Android TV browsers | A "Send to TV" Shortcut, pressing a site's own Skip Intro button, a bookmark lock. |
| [dennisek-lab/tvOSBrowser](https://github.com/dennisek-lab/tvOSBrowser) | none | jvanakker fork, 235 commits (2026-11-08 to 11-21) | YouTube in 1080p through a `MediaSource` stand-in and byte-range HLS, whisper.cpp subtitles, encrypted DNS ([research/2026-12-04-tracked-sources.md](research/2026-12-04-tracked-sources.md#new-projects)). Its prebuilt `whisper.xcframework` is not to be taken. |
| [vlad-chibisov/AirSurf](https://github.com/vlad-chibisov/AirSurf) | MIT (its layout follows jvanakker's unlicensed code; check file by file) | New browser, 2026-11-17 | A `MediaSource` stand-in for hls.js players; page subtitles in the system menu; a chooser of the page's videos. |
| [timi2506/tvOS-Browser](https://github.com/timi2506/tvOS-Browser), [z3b3n/Navegador-TVOS](https://github.com/z3b3n/Navegador-TVOS), [Leo9481/tvOSBrowser-Swift](https://github.com/Leo9481/tvOSBrowser-Swift) | none | New browsers, 2026-11 | A Bluetooth mouse; web apps without browser chrome; adblock-rust built for tvOS. |
| [akkanferhan/pano](https://github.com/akkanferhan/pano) | MIT | New browser, 2026-11-05 | OpenSubtitles search with the user's key. |
| [Joshlucpoll/luna-atv](https://github.com/Joshlucpoll/luna-atv) | none | Amazon Luna's TV web app in tvOS's private `WKWebView`, 2026-12-07 | WebRTC for pages through a native bridge (its library is a 2.1 GB prebuilt framework, not to be taken); a W3C gamepad from GameController; the Siri Remote read through its physical input profile ([research/2026-12-08-tracked-sources.md](research/2026-12-08-tracked-sources.md#joshlucpollluna-atv-new-no-licence)). |
| [irchriscott/tvOSBrowser](https://github.com/irchriscott/tvOSBrowser), [shishiv30/tvOSBrowser](https://github.com/shishiv30/tvOSBrowser), [blue0rabbit/appletv-casiopea](https://github.com/blue0rabbit/appletv-casiopea) | none | jvanakker and Nebula forks with real changes after 2026-11-08 | A Quality menu in the native player; a Gamepad API bridge; a POST endpoint a Shortcut can call. |

## Watching for new commits

New commits in these repositories can carry fixes and features worth taking
(for example tvbro's `2cfd08e`, a pointer hover fix, which we checked and did
not need). The table records the newest commit when last checked and the
commit we last read through; anything between the two is unread. The
browser rows were checked on 2026-11-08 for the comparison
([`research/2026-11-08-comparison.md`](research/2026-11-08-comparison.md));
the library and list rows on 2026-11-07. Every row was checked again on
2026-12-04 ([`research/2026-12-04-tracked-sources.md`](research/2026-12-04-tracked-sources.md)),
which also added the rows from dennisek-lab down. The browser rows and
wBlock were checked on 2026-12-08
([`research/2026-12-08-tracked-sources.md`](research/2026-12-08-tracked-sources.md)),
which added luna-atv, and again on 2026-12-13
([`research/2026-12-13-tracked-sources.md`](research/2026-12-13-tracked-sources.md));
the library and list rows are left to the dependency checks.

| Repository | Branch | Head when checked | Read through |
| --- | --- | --- | --- |
| soitswxlfee/Webby (was jleybourne) | main | `994fc15` (2026-10-30), same on 2026-12-13 | `994fc15` (our base, `fcbffaa` in our history after the rewrite that removed the author's team and key IDs; nothing newer) |
| alan-maldonado/appletv-nebula-browser | main | gone on 2026-12-08 and 2026-12-13 (404); `0185dba` (2026-11-03) was the head on 2026-12-04 and is in jacknjill1689's copy | `0185dba` (settings 2026-11-07, every area 2026-11-08; file headers cite this commit) |
| jvanakker/tvOSBrowser | master | `628526f` (2026-12-10, merging PR #75) | `628526f`: the patch of `442e8e4`, React-safe text entry (2026-12-13); before it `9b90e0e` (2026-11-08, the code; its forks pushed since compared with it on 2026-12-04, 2026-12-08 and 2026-12-13) |
| jacknjill1689/appletv-nebula-browser | main and `contrib/01..06` | `de98faa` (2026-11-18, README only); branch heads `68289e6`, `acd390d`, `0dc3092`, `5641a82`, `546e071`, `6bc4540` (`contrib/06`, 2026-11-19); same on 2026-12-13, now the root of Nebula's fork network | every branch commit, 2026-12-04 |
| merttmugras0-dotcom/appletv-nebula-browser | main | `adfb6a5` (2026-11-06), same on 2026-12-13 | `adfb6a5` (a workflow only) |
| stormychel/AeroTV | master | `be43dfc` (2026-02-04), same on 2026-12-13 | `be43dfc`, every Swift file (2026-11-08) |
| eugenezimin/AppleTVBrowser | master | `1e4fb82` (2026-10-21), same on 2026-12-13 | `1e4fb82` (all 10 of Eugene's commits read 2026-11-07; the rest 2026-11-08) |
| johncapfull/tvbro | jay | `2cfd08e` (2026-05-16), same on 2026-12-13 | `2cfd08e` |
| fdm96/Orbrisa | main | `cd0efa3` (2026-11-06), same on 2026-12-13 | `cd0efa3` |
| just-better-code/tvOSofaBrowse | master | `753a5f5` (2026-12-12, v2.22.11) | `753a5f5`: the messages, file lists, changelog and history entries of the 8 commits after `c6d7bc6` (2026-12-13); `c6d7bc6` the same way (2026-12-08); before it, the 8 commits after `70f74eb` (2026-12-04), the VLC code not read line by line |
| never88gone/HSBTVBrowser | main | `06798dd` (2026-10-01), same on 2026-12-13 | `06798dd` (docs only; the app is closed) |
| never88gone/HSBRemoteBrowserTV | main | `c30561a` (2026-12-13) | `c30561a`: titles and file lists of the 3 commits after `e634cdb`, desktop and language-model features (2026-12-13); before it titles and the connection patch of `7af5f6a` (2026-12-08) |
| leehao178/tvOSBrowser | master | `3f5e7f7` (2026-11-07), same on 2026-12-13 | `3f5e7f7` |
| truefedex/tv-bro (Android TV Bro) | master | `56f86b6` (2026-12-12, v3.2.1) | `56f86b6`: the 32 commits after `4cc2040`, messages and file lists, and the patches of `e0a6bcc` and `4b60cd0` (2026-12-13); before it the feature commits of the 81 after `ddffb8c` (2026-12-04); its D-pad pointer is the model for ours |
| m-salehi-v/mrowser | main | `1639d3a` (2026-11-14), same on 2026-12-13 (only its weekly block-list branches moved) | `1639d3a`: the feature commits of the 85 after `dcfdcb6` (2026-12-04) |
| NoMercyLabs/Arrowz-Browser | master | `7767c75` (2026-09-12), same on 2026-12-13 | `7767c75`, README and focus rules |
| sonalder-darlene/sofa-tv-browser | main; `app-links` | `29549f2` (2026-12-07, 1.3.2), same on 2026-12-13; `app-links` at `618d0d0` (2026-12-13, one commit ahead of main) | `29549f2`: the five feature commits of the 10 after `37a9ea8`, messages and file lists (2026-12-08); `618d0d0`, message and file list (2026-12-13) |
| AdguardTeam/SafariConverterLib | master | `175c4b8` (2026-11-19, v4.3.2), same on 2026-12-04 | `175c4b8`: every line of `ContentBlockerConverter`, `FilterEngine` and the build plugin at `1cfdcaf`, then the whole diff to `175c4b8` ([audit](audits/2026-11-07-safariconverterlib.md#v432-2026-11-21)). To move: `scripts/vendor/update-safariconverter.sh`, read its diff, add to the audit. |
| futamura/PunycodeSwift (was gumob) | main | `810da54` (5.0.0, 2026-11-23), 80 commits after `30a462b` | `30a462b`, all of it (audit above); then every line to `810da54` ([audit](audits/2026-12-04-punycodeswift-5.0.0.md), 2026-12-04). The pin stays at 3.0.0: swift-psl's manifest asks for exactly 3.0.0 (at the `gumob` address), and SwiftPM cannot resolve 4.x or 5.x beside it. Move when swift-psl does, with the steps at the end of that audit. |
| ameshkov/swift-psl | master | `37d6a76` (v1.1.217, 2026-12-08) | `c370fb7`, the code; the data files rebuilt from the Public Suffix List and compared (audit above). The 25 commits since change only the data files (2026-12-08). Pinned at `efc24b5` (v1.1.209) on 2026-12-04, after checking that the 17 commits from `c370fb7` change only the three resource files; at `59ceb4b` (v1.1.212) on 2026-12-08, whose three commits from `efc24b5` change only `common.bin` and `version.txt` ([note](research/2026-12-08-dependencies.md#swift-psl-11209-to-11212)). A newer release only changes the data: move the exact pin in both `Package.swift` files and resolve again. A resolve writes `gumob/PunycodeSwift` into the `Package.resolved` files, because swift-psl's own manifest names that address; since `9cc25ddc` the converter's manifest names it too, so the files stay as they are and `lint:package-urls` checks that they agree. |
| AdguardTeam/Scriptlets | npm `@adguard/scriptlets` | 2.6.0 (2026-11-13) | 2.6.0 (`v2.6.0`, `9e2bdc7`): 2.5.1 for network calls and `eval` (audit above), then every line of the source diff to 2.6.0 and of the 35 scriptlets that changed in the shipped file ([`audits/2026-12-04-scriptlets-2.6.0.md`](audits/2026-12-04-scriptlets-2.6.0.md), 2026-12-04). To move: the steps in [`Browser/Resources/AdGuard/README.md`](../Browser/Resources/AdGuard/README.md). |
| AdguardTeam/ExtendedCss | npm `@adguard/extended-css` | 2.3.0 (2026-10-15), same on 2026-12-04 | 2.3.0, the bundle for network calls and `eval` (audit above) |
| duckduckgo/autoconsent | npm `@duckduckgo/autoconsent` | 18.20.0 (2026-12-08; a release most days) | 18.13.0 (2026-11-27): the diff of the bundle and its sources from 17.2.0, the bundle rebuilt from them, the rule set's diff and the changelog ([audit](audits/2026-12-04-autoconsent-18.13.0.md)); the changelog to 18.18.0 (2026-12-04). 18.15.0 (2026-12-01): the bundle's diff from 18.13.0, the bundle rebuilt, the rule set compared ([audit](audits/2026-12-08-autoconsent-18.15.0.md), 2026-12-08). To move: the steps in [`Browser/Resources/Autoconsent/README.md`](../Browser/Resources/Autoconsent/README.md). |
| mozilla/readability | npm `@mozilla/readability` | 0.6.0 (2025-03-03), same on 2026-12-04 | 0.6.0, searched for network calls and `eval` (none). To move: the steps in [`Browser/Resources/Readability/README.md`](../Browser/Resources/Readability/README.md). |
| ClearURLs/rules | master | `7c30a16` (2026-11-21) | `7c30a16`, data only: from `c080ff4` the one rule change is Reddit's `urlPattern`, which now also matches `click.redditmail.com` so its existing redirection applies; the rest of the 3 commits is CI and build tools (2026-12-04) |
| AdguardTeam/PopupBlocker | master | `v2.5.117` (2026-07-06), the latest stable on 2026-12-04; betas to `v2.5.119-beta.1` | `v2.5.117`, the userscript (see its README in the app); the betas' commit titles (2026-12-04). To move: the steps there. |
| DudeAint/brownbear | main | `052389f`, same on 2026-12-04 (a `nightly` tag at the same commit) | `brownbear-runtime.js` at `052389f`, the parts `UserscriptRuntime` adapts (request bodies, the style-sheet fallback, `onurlchange`, resource URLs, batch values, clean references). Nothing else in the repository was read. |
| AdGuard Extra | `userscripts.adtidy.org` | 1.1.41 (Last-Modified 2026-11-19, 923,929 bytes) | 1.1.41: the whole diff from 1.1.38 after a static decode, the new tinyShield code against its npm package, and every place that could reach outside the page ([audit](audits/2026-12-04-adguard-extra-1.1.41.md), 2026-12-04). To move: fetch the new file, decode and read it with the audit's scripts, update `CuratedUserscript.reviewedSHA256` and `reviewedVersion`. |
| darkreader/darkreader | main | `v4.9.136` (2026-12-03) | the `v4.9.135` release zip's manifest and the `chrome.*` calls of its background and content scripts |
| dchest/tweetnacl-js | master | `e6141a2` (2025-08-15, README); npm 1.0.3 (`5bf1ff5`) still the latest release | 1.0.3's `nacl.js`, the parts the panel uses (above); the 16 commits after it are README and a test fix (2026-12-04). To move: replace the file from the npm tarball after checking its integrity, read the diff, run `mise run vectors` (its output must match `interop-vectors.json`) and the BrowserRemote tests. |
| uBlockOrigin/uAssets | master | `d7e656b` (2026-12-04) | lists only, no code |
| dennisek-lab/tvOSBrowser | main | `97257b7` (2026-11-21; 235 commits on jvanakker), same on 2026-12-13 | `97257b7`: titles, README, the YouTube HD bridge, DNS relay and translator (2026-12-04) |
| vlad-chibisov/AirSurf | main | `dd8ae93` (2026-12-09, 1.0.2) | `dd8ae93`: message, file list, the player's reconnect and the phone typing server (2026-12-13); before it `8d4a423`: README, runtime files, the page agent's bridge, the subtitle injector header (2026-12-04) |
| timi2506/tvOS-Browser | main | `e4c08c3` (2026-11-15), same on 2026-12-13 | `e4c08c3`: README, AirDrop, input, file server and controller code (2026-12-04) |
| z3b3n/Navegador-TVOS | main | `01d2010` (2026-11-21), same on 2026-12-13 | `01d2010`: README and file tree only |
| Leo9481/tvOSBrowser-Swift | swift | `c2071f4` (2026-12-02), same on 2026-12-13 | `c2071f4`: README and file tree only |
| akkanferhan/pano | main | `6caf6bd` (2026-11-06), same on 2026-12-13 | `6caf6bd`: README only |
| irchriscott/tvOSBrowser | master | `e346963` (2026-11-14; 6 commits on jvanakker), same on 2026-12-13 | `e346963` (2026-12-04) |
| shishiv30/tvOSBrowser | master | `d06b5dc` (2026-12-05; 7 commits on jvanakker), same on 2026-12-13 | `d06b5dc`: the input patch of `9896141` and the feature notes (2026-12-08) |
| blue0rabbit/appletv-casiopea | main | `d67b3c7` (2026-11-26; 5 commits on Nebula), same on 2026-12-13 | `d67b3c7` (2026-12-04) |
| halgurdh/tv-akhi | master | `6754a5b` (2026-12-10) | `6754a5b`, an Android App Link for its own site (2026-12-13); before it `fd58b13`, the 6 commits since 2026-11-08 |
| wishissue/WishyBrowser | main | `5e7671a`, same on 2026-12-13 | `5e7671a` (README and icons since 2026-11-08) |
| 0xCUB3/wBlock | main | `7739729` (2026-12-13); release 4.0.1 (2026-12-11), after 4.0.0 (2026-12-05), the first with `wbe` | the release notes of 4.0.1 and the titles of the 102 commits after `bde0ffa`; the messages and file lists of 15 fixes, and the patches of `47ca2b0`, `975e1e8`, `828244c` and `3920898` (2026-12-13). Before it the release notes of 4.0.0, the titles of the 43 commits after `d8b81ef`, and the messages and file lists of `b9d3f01`, `c565690`, `71a14b2`, `b655c90`, `0c4243b` (2026-12-08; the roadmap's Ongoing watch on `wbe`) |
| Joshlucpoll/luna-atv | main | `d67de3f` (2026-12-07), same on 2026-12-13 | `d67de3f`: README, titles, the message and file list of `b48383e` (2026-12-08) |

To see what is new since the commit we read through:

```bash
gh api repos/<owner>/<repo>/compare/<read-through>...<branch> \
  --jq '.commits[] | .sha[0:7] + " " + .commit.committer.date[0:10] + " " + (.commit.message | split("\n")[0])'
```

Read each new commit, note what is worth taking, then move "Read through"
forward. This is a manual step for now; it can become a scheduled job later.
