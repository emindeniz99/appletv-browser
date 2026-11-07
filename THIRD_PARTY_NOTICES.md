# Third-party notices

The app bundles tweetnacl-js for the phone remote's page (below) and ad
and tracker block lists that `scripts/blocklists/build.sh`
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
| Peter Lowe's ad and tracking server list | Peter Lowe, <https://pgl.yoyo.org/adservers/> | No licence stated |

The full texts:

- GNU GPL v3.0: <https://www.gnu.org/licenses/gpl-3.0.html>
- CC BY-SA 3.0: <https://creativecommons.org/licenses/by-sa/3.0/>

## Catalogs

The app bundles and fetches uBlock Origin's `assets.json` (part of uBlock
Origin, GPL-3.0, <https://github.com/gorhill/uBlock>) and AdGuard's Safari
`filters.json` (<https://filters.adtidy.org/extension/safari/filters.json>,
no licence stated). Each list a user turns on from them carries the licence
its authors give it.

## Build tool

AdGuard's SafariConverterLib (GPL-3.0,
<https://github.com/AdguardTeam/SafariConverterLib>) converts the lists at
build time. It runs on the build machine only; the app does not contain it.

## Phone remote

| Component | Authors | Licence |
| --- | --- | --- |
| tweetnacl-js 1.0.3, `nacl.js`, served to phones unmodified (`Packages/BrowserCore/Sources/BrowserRemote/Panel/nacl.js`) | Dmitry Chestnykh, Devi Mandiri and the TweetNaCl-js contributors, <https://github.com/dchest/tweetnacl-js> | The Unlicense (public domain); text next to the file as `nacl.LICENSE` |
| `SecretBox.swift`, a Swift port of TweetNaCl's `crypto_secretbox` | port of TweetNaCl 20140427 by Daniel J. Bernstein, Bernard van Gastel, Wesley Janssen, Tanja Lange, Peter Schwabe and Sjaak Smetsers, <https://tweetnacl.cr.yp.to> | TweetNaCl is public domain |

