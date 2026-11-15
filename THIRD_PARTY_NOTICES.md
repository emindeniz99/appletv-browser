# Third-party notices

The app bundles ad and tracker block lists that `scripts/blocklists/build.sh`
converts from public filter lists, and it can fetch and use any other list
in uBlock Origin's and AdGuard's catalogs. The converted rules are derived
from those lists and keep their licences. The app's own code is under
`LICENSE`.

## Bundled filter lists

| List | Authors | Licence |
| --- | --- | --- |
| uBlock filters, uBlock filters – Quick fixes, – Unbreak, – Privacy, – Badware risks | Raymond Hill and the uBlock Origin contributors, <https://github.com/uBlockOrigin/uAssets> | GNU General Public License v3.0 |
| EasyList | The EasyList authors, <https://easylist.to/> | GNU General Public License v3.0, or Creative Commons Attribution-ShareAlike 3.0 Unported, at your choice |
| EasyPrivacy | The EasyList authors, <https://easylist.to/> | GNU General Public License v3.0, or Creative Commons Attribution-ShareAlike 3.0 Unported, at your choice |
| AdGuard Turkish filter | AdGuard, <https://github.com/AdguardTeam/AdguardFilters> | GNU General Public License v3.0 |
| AdGuard Base filter | AdGuard, <https://github.com/AdguardTeam/AdguardFilters> | GNU General Public License v3.0 |
| AdGuard Tracking Protection filter | AdGuard, <https://github.com/AdguardTeam/AdguardFilters> | GNU General Public License v3.0 |
| AdGuard Social Media filter | AdGuard, <https://github.com/AdguardTeam/AdguardFilters> | GNU General Public License v3.0 |
| AdGuard Mobile Ads filter | AdGuard, <https://github.com/AdguardTeam/AdguardFilters> | GNU General Public License v3.0 |
| AdGuard DNS filter | AdGuard, <https://github.com/AdguardTeam/AdGuardSDNSFilter> | GNU General Public License v3.0 |
| EasyList Cookie List | The EasyList authors, <https://easylist.to/> | Creative Commons Attribution 3.0 Unported (as its header states) |
| Peter Lowe's ad and tracking server list | Peter Lowe, <https://pgl.yoyo.org/adservers/> | No licence stated |

The full texts:

- GNU GPL v3.0: <https://www.gnu.org/licenses/gpl-3.0.html>
- CC BY-SA 3.0: <https://creativecommons.org/licenses/by-sa/3.0/>
- CC BY 3.0: <https://creativecommons.org/licenses/by/3.0/>

## Catalogs

The app bundles and fetches uBlock Origin's `assets.json` (part of uBlock
Origin, GPL-3.0, <https://github.com/gorhill/uBlock>) and AdGuard's Safari
`filters.json` (<https://filters.adtidy.org/extension/safari/filters.json>,
no licence stated). Each list a user turns on from them carries the licence
its authors give it.

## Code in the app

The app contains these, each under its own licence. Three are GPL-3.0, so
the app as built is a GPL-3.0 work: it is fine for the owner's own TV, but
handing the app to anyone else (TestFlight, the App Store, a shared build)
would require offering its whole source under the GPL.

| Component | Where | Licence |
| --- | --- | --- |
| SafariConverterLib v4.3.1 (`ContentBlockerConverter`, `FilterEngine`), AdGuard, <https://github.com/AdguardTeam/SafariConverterLib> | `Vendor/SafariConverterLib` (licence next to it) | GNU General Public License v3.0 |
| AdGuard Scriptlets 2.5.1, <https://github.com/AdguardTeam/Scriptlets> | `Browser/Resources/AdGuard/scriptlets` (licence next to it) | GNU General Public License v3.0 |
| AdGuard Extended CSS 2.3.0, <https://github.com/AdguardTeam/ExtendedCss> | `Browser/Resources/AdGuard/extended-css` (licence next to it) | GNU General Public License v3.0 |
| DuckDuckGo autoconsent 17.2.0 (`autoconsent.playwright.js` and `compact-rules.json`), Duck Duck Go, Inc., <https://github.com/duckduckgo/autoconsent> | `Browser/Resources/Autoconsent` (licence next to it), unchanged | Mozilla Public License 2.0 |
| Mozilla Readability 0.6.0 (`Readability.js` and `Readability-readerable.js`), Arc90 Inc and Mozilla, <https://github.com/mozilla/readability> | `Browser/Resources/Readability` (licence next to it), unchanged | Apache License 2.0 (<https://www.apache.org/licenses/LICENSE-2.0>) |
| ClearURLs rules (`data.min.json`) at `c080ff4`, Kevin Röbert and the ClearURLs contributors, <https://gitlab.com/ClearURLs/rules> | `Browser/Resources/ClearURLs` (licence next to it), unchanged | GNU Lesser General Public License v3.0 |
| AdGuard Popup Blocker 2.5.117 (`popupblocker.user.js`), AdGuard, <https://github.com/AdguardTeam/PopupBlocker> | `Browser/Resources/Userscripts` (licence next to it as `popupblocker.LICENSE`), unchanged | GNU Lesser General Public License v3.0 |
| BrownBear's userscript runtime at `052389f` (parts of `brownbear-runtime.js`, rewritten), the BrownBear contributors, <https://github.com/DudeAint/brownbear> | `Packages/BrowserCore/Sources/BrowserCore/UserscriptRuntime.swift` | MIT |
| PDF.js 6.5.438 (`pdfjs-dist`: `build/pdf.min.mjs`, `build/pdf.worker.min.mjs`, `cmaps/`, `standard_fonts/`, `wasm/`, `iccs/`), Mozilla and the PDF.js contributors, <https://github.com/mozilla/pdf.js>; the PDF reader's engine, installed from `Vendor/pdfjs/bun.lock` and copied in at build time | `PDFjs.bundle` in the app (licences next to the files: `LICENSE`, `cmaps/LICENSE`, `iccs/LICENSE`, `wasm/LICENSE_*`, `standard_fonts/LICENSE_*`), unchanged | Apache License 2.0 (<https://www.apache.org/licenses/LICENSE-2.0>); inside it, OpenJPEG (BSD 2-Clause), PDFium's JBIG2 decoder and the Foxit fonts from PDFium (BSD 3-Clause), qcms (MIT), the Adobe CMaps (BSD 3-Clause), the CMYK profile (CC0 1.0) and the Liberation Sans fonts (Red Hat's Liberation Font Software licence: GNU GPL v2 with its font exceptions, full text in `standard_fonts/LICENSE_LIBERATION`, shipped unmodified), which PDF.js loads only for a file that names Helvetica or Arial without embedding it |
| PunycodeSwift 3.0.0, Gumob, <https://github.com/gumob/PunycodeSwift> | SwiftPM | MIT |
| swift-psl 1.1.193, Andrey Meshkov, <https://github.com/ameshkov/swift-psl> | SwiftPM | MIT; its data is the Public Suffix List, Mozilla Public License 2.0 (<https://publicsuffix.org/>) |
| tweetnacl-js 1.0.3 (`nacl.js`), Dmitry Chestnykh, Devi Mandiri and the TweetNaCl-js contributors, <https://github.com/dchest/tweetnacl-js>; the phone remote serves it to phones | `Packages/BrowserCore/Sources/BrowserRemote/Panel` (licence next to it as `nacl.LICENSE`), unchanged | The Unlicense (public domain) |
| React and React DOM 19.3.1 with scheduler 0.28.0 and use-sync-external-store 1.7.0, Meta Platforms, Inc. and affiliates, <https://github.com/facebook/react>; bundled into the phone remote's panel | `Packages/BrowserCore/Sources/BrowserRemote/Panel/app.js`, built from `Packages/BrowserCore/PhonePanel` | MIT |
| React Aria Components 1.22.1 with react-aria 3.53.1, react-stately 3.51.0, @internationalized/number 3.6.9 and @internationalized/string 3.2.10, Adobe, <https://github.com/adobe/react-spectrum>; bundled into the panel | the same `app.js` | Apache License 2.0 (<https://www.apache.org/licenses/LICENSE-2.0>) |
| Lucide icons, lucide-react 1.66.0, Lucide Icons and Contributors, <https://github.com/lucide-icons/lucide>; the icons it took from Feather (chevron-left among them) are Cole Bemis's, <https://github.com/feathericons/feather>; bundled into the panel | the same `app.js` | ISC; the Feather icons MIT |
| clsx 2.1.1, Luke Edwards, <https://github.com/lukeed/clsx>; bundled into the panel through React Aria | the same `app.js` | MIT |
| TweetNaCl 20140427's `crypto_secretbox`, ported to Swift for the phone remote, Daniel J. Bernstein, Bernard van Gastel, Wesley Janssen, Tanja Lange, Peter Schwabe and Sjaak Smetsers, <https://tweetnacl.cr.yp.to> | `Packages/BrowserCore/Sources/BrowserRemote/SecretBox.swift` | Public domain |

### BrownBear licence

`UserscriptRuntime.swift` contains code adapted from BrownBear. Its licence,
as in the repository's `LICENSE` at `052389f`:

```text
MIT License

Copyright (c) 2026 BrownBear contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Fetched on request, not shipped

AdGuard Extra (<https://github.com/AdguardTeam/AdGuardExtra>) has no
licence in its repository or its script, so the app does not contain it.
Settings > General > Userscripts lists it, and installing it fetches it from
`userscripts.adtidy.org`; it then stays on the TV like any script the user
installs. Extensions the user installs, such as Dark Reader (MIT), are
fetched the same way and keep their own licences.

## Build tool

The block list builder (`scripts/blocklists`) runs the same vendored
SafariConverterLib on the build machine.
