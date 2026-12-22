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
| Online Malicious URL Blocklist (malware-filter's URLhaus list, online hosts) | Ming Di Leom, <https://gitlab.com/malware-filter/urlhaus-filter>, from abuse.ch's URLhaus data (CC0 1.0) | Creative Commons Zero v1.0 Universal and MIT License |
| Phishing URL Blocklist (malware-filter's phishing list) | Ming Di Leom, <https://gitlab.com/malware-filter/phishing-filter>, from OpenPhish, IPThreat and PhishTank data | Creative Commons Attribution-ShareAlike 4.0 International |

The full texts:

- GNU GPL v3.0: <https://www.gnu.org/licenses/gpl-3.0.html>
- CC BY-SA 3.0: <https://creativecommons.org/licenses/by-sa/3.0/>
- CC BY 3.0: <https://creativecommons.org/licenses/by/3.0/>
- CC BY-SA 4.0: <https://creativecommons.org/licenses/by-sa/4.0/>
- CC0 1.0: <https://creativecommons.org/publicdomain/zero/1.0/>
- MIT: <https://opensource.org/license/mit>

## Catalogs

The app bundles and fetches uBlock Origin's `assets.json` (part of uBlock
Origin, GPL-3.0, <https://github.com/gorhill/uBlock>) and AdGuard's Safari
`filters.json` (<https://filters.adtidy.org/extension/safari/filters.json>,
no licence stated). Each list a user turns on from them carries the licence
its authors give it.

## Code in the app

The app contains these, each under its own licence. Three are GPL-3.0, so
the app as built is a GPL-3.0 work: it is fine on your own TV, but
handing the app to anyone else (TestFlight, the App Store, a shared build)
would require offering its whole source under the GPL.

| Component | Where | Licence |
| --- | --- | --- |
| SafariConverterLib v4.3.4 (`ContentBlockerConverter`, `FilterEngine`), AdGuard, <https://github.com/AdguardTeam/SafariConverterLib> | `Vendor/SafariConverterLib` (licence next to it) | GNU General Public License v3.0 |
| AdGuard Scriptlets 3.0.1, <https://github.com/AdguardTeam/Scriptlets> | `Browser/Resources/AdGuard/scriptlets` (licence next to it) | GNU General Public License v3.0 |
| AdGuard Extended CSS 2.3.0, <https://github.com/AdguardTeam/ExtendedCss> | `Browser/Resources/AdGuard/extended-css` (licence next to it) | GNU General Public License v3.0 |
| DuckDuckGo autoconsent 18.23.0 (`autoconsent.playwright.js` and `compact-rules.json`), Duck Duck Go, Inc., <https://github.com/duckduckgo/autoconsent> | `Browser/Resources/Autoconsent` (licence next to it), with one local change to `autoconsent.playwright.js`, listed in the folder's README | Mozilla Public License 2.0 |
| Mozilla Readability 0.6.0 (`Readability.js` and `Readability-readerable.js`), Arc90 Inc and Mozilla, <https://github.com/mozilla/readability> | `Browser/Resources/Readability` (licence next to it), unchanged | Apache License 2.0 ([text](#apache-license-20)) |
| ClearURLs rules (`data.min.json`) at `c10b137`, Kevin Röbert and the ClearURLs contributors, <https://gitlab.com/ClearURLs/rules> | `Browser/Resources/ClearURLs` (licence next to it), unchanged | GNU Lesser General Public License v3.0 |
| AdGuard Popup Blocker 2.5.117 (`popupblocker.user.js`), AdGuard, <https://github.com/AdguardTeam/PopupBlocker> | `Browser/Resources/Userscripts` (licence next to it as `popupblocker.LICENSE`), unchanged | GNU Lesser General Public License v3.0 |
| BrownBear's userscript runtime at `052389f` (parts of `brownbear-runtime.js`, rewritten), the BrownBear contributors, <https://github.com/DudeAint/brownbear> | `Packages/BrowserCore/Sources/BrowserCore/UserscriptRuntime.swift` | MIT |
| PDF.js 6.5.438 (`pdfjs-dist`: `build/pdf.min.mjs`, `build/pdf.worker.min.mjs`, `cmaps/`, `standard_fonts/`, `wasm/`, `iccs/`), Mozilla and the PDF.js contributors, <https://github.com/mozilla/pdf.js>; the PDF reader's engine, installed from `Vendor/pdfjs/bun.lock` and copied in at build time | `PDFjs.bundle` in the app (licences next to the files: `LICENSE`, `cmaps/LICENSE`, `iccs/LICENSE`, `wasm/LICENSE_*`, `standard_fonts/LICENSE_*`), unchanged | Apache License 2.0 ([text](#apache-license-20)); inside it, OpenJPEG (BSD 2-Clause), PDFium's JBIG2 decoder and the Foxit fonts from PDFium (BSD 3-Clause), qcms (MIT), the Adobe CMaps (BSD 3-Clause), the CMYK profile (CC0 1.0) and the Liberation Sans fonts (Red Hat's Liberation Font Software licence: GNU GPL v2 with its font exceptions, full text in `standard_fonts/LICENSE_LIBERATION`, shipped unmodified), which PDF.js loads only for a file that names Helvetica or Arial without embedding it |
| PunycodeSwift 3.0.0, Gumob, <https://github.com/futamura/PunycodeSwift> | SwiftPM | MIT ([text](#punycodeswift)) |
| swift-psl 1.1.219, Andrey Meshkov, <https://github.com/ameshkov/swift-psl> | SwiftPM | MIT ([text](#swift-psl)); its data is the Public Suffix List, Mozilla Public License 2.0 (<https://publicsuffix.org/>) |
| tweetnacl-js 1.0.3 (`nacl.js`), Dmitry Chestnykh, Devi Mandiri and the TweetNaCl-js contributors, <https://github.com/dchest/tweetnacl-js>; the phone remote serves it to phones | `Packages/BrowserCore/Sources/BrowserRemote/Panel` (licence next to it as `nacl.LICENSE`), unchanged | The Unlicense (public domain) |
| React and React DOM 19.3.1 with scheduler 0.28.0 and use-sync-external-store 1.7.0, Meta Platforms, Inc. and affiliates, <https://github.com/facebook/react>; bundled into the phone remote's panel | `Packages/BrowserCore/Sources/BrowserRemote/Panel/app.js`, built from `Packages/BrowserCore/PhonePanel` | MIT ([text](#react-react-dom-scheduler-use-sync-external-store)) |
| React Aria Components 1.23.0 with react-aria 3.54.0, react-stately 3.52.0 and @internationalized/string 3.2.10, Adobe, <https://github.com/adobe/react-spectrum>; bundled into the panel | the same `app.js` | Apache License 2.0 ([text](#apache-license-20)) |
| Lucide icons, lucide-react 1.92.0, Lucide Icons and Contributors, <https://github.com/lucide-icons/lucide>; the icons it took from Feather (chevron-left among them) are Cole Bemis's, <https://github.com/feathericons/feather>; bundled into the panel | the same `app.js` | ISC; the Feather icons MIT ([text](#lucide-and-feather)) |
| clsx 2.1.1, Luke Edwards, <https://github.com/lukeed/clsx>; bundled into the panel through React Aria | the same `app.js` | MIT ([text](#clsx)) |
| TweetNaCl 20140427's `crypto_secretbox`, ported to Swift for the phone remote, Daniel J. Bernstein, Bernard van Gastel, Wesley Janssen, Tanja Lange, Peter Schwabe and Sjaak Smetsers, <https://tweetnacl.cr.yp.to> | `Packages/BrowserCore/Sources/BrowserRemote/SecretBox.swift` | Public domain |
| The HPACK Huffman code (RFC 7541, Appendix B) and the QPACK static table (RFC 9204, Appendix A), the IETF Trust and the RFCs' authors, generated from the RFC text by `scripts/remote/qpack-tables.py` | `Packages/BrowserCore/Sources/BrowserRemote/WebTransport/QPACKTables.swift` | Revised BSD License, as the IETF Trust's Legal Provisions give code components of IETF documents ([text](#rfc-7541-and-rfc-9204-tables)) |
| The WebKit API the browser calls, restated as Swift protocols from WebKit's open-source headers (`Source/WebKit/UIProcess/API/Cocoa/*.h` and the private headers beside them, <https://github.com/WebKit/WebKit>), Apple Inc. | `Browser/Engine/WebKitBridge.swift` | BSD 2-Clause, as those headers state ([text](#webkit-headers)) |

The panel's packages are the ones `scripts/remote/loader.mts` finds in the
bundle it builds; it fails when one of them is missing from this file, and
names each in a banner at the top of `app.js`.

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

## Licence texts

Each component's copyright notice and licence, as its own licence file at the version above gives them.

### React, React DOM, scheduler, use-sync-external-store

The four packages carry the same `LICENSE` file:

```text
MIT License

Copyright (c) Meta Platforms, Inc. and affiliates.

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

### Apache License 2.0

React Aria Components, react-aria, react-stately and @internationalized/string (each `LICENSE`: Copyright 2019 Adobe), PDF.js (Mozilla and the PDF.js contributors; `LICENSE` in `PDFjs.bundle`) and Mozilla Readability (Copyright (c) 2010 Arc90 Inc; `Browser/Resources/Readability/LICENSE.md`) are under this licence. None of them ships a `NOTICE` file. The terms:

```text
                                 Apache License
                           Version 2.0, January 2004
                        http://www.apache.org/licenses/

   TERMS AND CONDITIONS FOR USE, REPRODUCTION, AND DISTRIBUTION

   1. Definitions.

      "License" shall mean the terms and conditions for use, reproduction,
      and distribution as defined by Sections 1 through 9 of this document.

      "Licensor" shall mean the copyright owner or entity authorized by
      the copyright owner that is granting the License.

      "Legal Entity" shall mean the union of the acting entity and all
      other entities that control, are controlled by, or are under common
      control with that entity. For the purposes of this definition,
      "control" means (i) the power, direct or indirect, to cause the
      direction or management of such entity, whether by contract or
      otherwise, or (ii) ownership of fifty percent (50%) or more of the
      outstanding shares, or (iii) beneficial ownership of such entity.

      "You" (or "Your") shall mean an individual or Legal Entity
      exercising permissions granted by this License.

      "Source" form shall mean the preferred form for making modifications,
      including but not limited to software source code, documentation
      source, and configuration files.

      "Object" form shall mean any form resulting from mechanical
      transformation or translation of a Source form, including but
      not limited to compiled object code, generated documentation,
      and conversions to other media types.

      "Work" shall mean the work of authorship, whether in Source or
      Object form, made available under the License, as indicated by a
      copyright notice that is included in or attached to the work
      (an example is provided in the Appendix below).

      "Derivative Works" shall mean any work, whether in Source or Object
      form, that is based on (or derived from) the Work and for which the
      editorial revisions, annotations, elaborations, or other modifications
      represent, as a whole, an original work of authorship. For the purposes
      of this License, Derivative Works shall not include works that remain
      separable from, or merely link (or bind by name) to the interfaces of,
      the Work and Derivative Works thereof.

      "Contribution" shall mean any work of authorship, including
      the original version of the Work and any modifications or additions
      to that Work or Derivative Works thereof, that is intentionally
      submitted to Licensor for inclusion in the Work by the copyright owner
      or by an individual or Legal Entity authorized to submit on behalf of
      the copyright owner. For the purposes of this definition, "submitted"
      means any form of electronic, verbal, or written communication sent
      to the Licensor or its representatives, including but not limited to
      communication on electronic mailing lists, source code control systems,
      and issue tracking systems that are managed by, or on behalf of, the
      Licensor for the purpose of discussing and improving the Work, but
      excluding communication that is conspicuously marked or otherwise
      designated in writing by the copyright owner as "Not a Contribution."

      "Contributor" shall mean Licensor and any individual or Legal Entity
      on behalf of whom a Contribution has been received by Licensor and
      subsequently incorporated within the Work.

   2. Grant of Copyright License. Subject to the terms and conditions of
      this License, each Contributor hereby grants to You a perpetual,
      worldwide, non-exclusive, no-charge, royalty-free, irrevocable
      copyright license to reproduce, prepare Derivative Works of,
      publicly display, publicly perform, sublicense, and distribute the
      Work and such Derivative Works in Source or Object form.

   3. Grant of Patent License. Subject to the terms and conditions of
      this License, each Contributor hereby grants to You a perpetual,
      worldwide, non-exclusive, no-charge, royalty-free, irrevocable
      (except as stated in this section) patent license to make, have made,
      use, offer to sell, sell, import, and otherwise transfer the Work,
      where such license applies only to those patent claims licensable
      by such Contributor that are necessarily infringed by their
      Contribution(s) alone or by combination of their Contribution(s)
      with the Work to which such Contribution(s) was submitted. If You
      institute patent litigation against any entity (including a
      cross-claim or counterclaim in a lawsuit) alleging that the Work
      or a Contribution incorporated within the Work constitutes direct
      or contributory patent infringement, then any patent licenses
      granted to You under this License for that Work shall terminate
      as of the date such litigation is filed.

   4. Redistribution. You may reproduce and distribute copies of the
      Work or Derivative Works thereof in any medium, with or without
      modifications, and in Source or Object form, provided that You
      meet the following conditions:

      (a) You must give any other recipients of the Work or
          Derivative Works a copy of this License; and

      (b) You must cause any modified files to carry prominent notices
          stating that You changed the files; and

      (c) You must retain, in the Source form of any Derivative Works
          that You distribute, all copyright, patent, trademark, and
          attribution notices from the Source form of the Work,
          excluding those notices that do not pertain to any part of
          the Derivative Works; and

      (d) If the Work includes a "NOTICE" text file as part of its
          distribution, then any Derivative Works that You distribute must
          include a readable copy of the attribution notices contained
          within such NOTICE file, excluding those notices that do not
          pertain to any part of the Derivative Works, in at least one
          of the following places: within a NOTICE text file distributed
          as part of the Derivative Works; within the Source form or
          documentation, if provided along with the Derivative Works; or,
          within a display generated by the Derivative Works, if and
          wherever such third-party notices normally appear. The contents
          of the NOTICE file are for informational purposes only and
          do not modify the License. You may add Your own attribution
          notices within Derivative Works that You distribute, alongside
          or as an addendum to the NOTICE text from the Work, provided
          that such additional attribution notices cannot be construed
          as modifying the License.

      You may add Your own copyright statement to Your modifications and
      may provide additional or different license terms and conditions
      for use, reproduction, or distribution of Your modifications, or
      for any such Derivative Works as a whole, provided Your use,
      reproduction, and distribution of the Work otherwise complies with
      the conditions stated in this License.

   5. Submission of Contributions. Unless You explicitly state otherwise,
      any Contribution intentionally submitted for inclusion in the Work
      by You to the Licensor shall be under the terms and conditions of
      this License, without any additional terms or conditions.
      Notwithstanding the above, nothing herein shall supersede or modify
      the terms of any separate license agreement you may have executed
      with Licensor regarding such Contributions.

   6. Trademarks. This License does not grant permission to use the trade
      names, trademarks, service marks, or product names of the Licensor,
      except as required for reasonable and customary use in describing the
      origin of the Work and reproducing the content of the NOTICE file.

   7. Disclaimer of Warranty. Unless required by applicable law or
      agreed to in writing, Licensor provides the Work (and each
      Contributor provides its Contributions) on an "AS IS" BASIS,
      WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or
      implied, including, without limitation, any warranties or conditions
      of TITLE, NON-INFRINGEMENT, MERCHANTABILITY, or FITNESS FOR A
      PARTICULAR PURPOSE. You are solely responsible for determining the
      appropriateness of using or redistributing the Work and assume any
      risks associated with Your exercise of permissions under this License.

   8. Limitation of Liability. In no event and under no legal theory,
      whether in tort (including negligence), contract, or otherwise,
      unless required by applicable law (such as deliberate and grossly
      negligent acts) or agreed to in writing, shall any Contributor be
      liable to You for damages, including any direct, indirect, special,
      incidental, or consequential damages of any character arising as a
      result of this License or out of the use or inability to use the
      Work (including but not limited to damages for loss of goodwill,
      work stoppage, computer failure or malfunction, or any and all
      other commercial damages or losses), even if such Contributor
      has been advised of the possibility of such damages.

   9. Accepting Warranty or Additional Liability. While redistributing
      the Work or Derivative Works thereof, You may choose to offer,
      and charge a fee for, acceptance of support, warranty, indemnity,
      or other liability obligations and/or rights consistent with this
      License. However, in accepting such obligations, You may act only
      on Your own behalf and on Your sole responsibility, not on behalf
      of any other Contributor, and only if You agree to indemnify,
      defend, and hold each Contributor harmless for any liability
      incurred by, or claims asserted against, such Contributor by reason
      of your accepting any such warranty or additional liability.

   END OF TERMS AND CONDITIONS
```

### Lucide and Feather

lucide-react's `LICENSE`, which also carries Feather's licence for the icons Lucide took from it:

```text
ISC License

Copyright (c) 2026 Lucide Icons and Contributors

Permission to use, copy, modify, and/or distribute this software for any
purpose with or without fee is hereby granted, provided that the above
copyright notice and this permission notice appear in all copies.

THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.

---

The following Lucide icons are derived from the Feather project:

airplay, alert-circle, alert-octagon, alert-triangle, aperture, arrow-down-circle, arrow-down-left, arrow-down-right, arrow-down, arrow-left-circle, arrow-left, arrow-right-circle, arrow-right, arrow-up-circle, arrow-up-left, arrow-up-right, arrow-up, at-sign, calendar, cast, check, chevron-down, chevron-left, chevron-right, chevron-up, chevrons-down, chevrons-left, chevrons-right, chevrons-up, circle, clipboard, clock, code, columns, command, compass, corner-down-left, corner-down-right, corner-left-down, corner-left-up, corner-right-down, corner-right-up, corner-up-left, corner-up-right, crosshair, database, divide-circle, divide-square, dollar-sign, download, external-link, feather, frown, hash, headphones, help-circle, info, italic, key, layout, life-buoy, link-2, link, loader, lock, log-in, log-out, maximize, meh, minimize, minimize-2, minus-circle, minus-square, minus, monitor, moon, more-horizontal, more-vertical, move, music, navigation-2, navigation, octagon, pause-circle, percent, plus-circle, plus-square, plus, power, radio, rss, search, server, share, shopping-bag, sidebar, smartphone, smile, square, table-2, tablet, target, terminal, trash-2, trash, triangle, tv, type, upload, x-circle, x-octagon, x-square, x, zoom-in, zoom-out

The MIT License (MIT) (for the icons listed above)

Copyright (c) 2013-present Cole Bemis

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

### clsx

```text
MIT License

Copyright (c) Luke Edwards <luke.edwards05@gmail.com> (lukeed.com)

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
```

### PunycodeSwift

```text
MIT License

Copyright (c) 2018 Gumob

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

### swift-psl

```text
Copyright 2025 Andrey Meshkov

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
```

### RFC 7541 and RFC 9204 tables

Code components taken from IETF documents are licensed under the Revised BSD License (the IETF Trust's Legal Provisions Relating to IETF Documents, section 4, <https://trustee.ietf.org/license-info>). `QPACKTables.swift` carries the same notice in its header.

```text
Copyright (c) 2015 IETF Trust and the persons identified as the
document authors (RFC 7541). All rights reserved.
Copyright (c) 2022 IETF Trust and the persons identified as the
document authors (RFC 9204). All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

- Redistributions of source code must retain the above copyright
  notice, this list of conditions and the following disclaimer.

- Redistributions in binary form must reproduce the above copyright
  notice, this list of conditions and the following disclaimer in the
  documentation and/or other materials provided with the distribution.

- Neither the name of Internet Society, IETF or IETF Trust, nor the
  names of specific contributors, may be used to endorse or promote
  products derived from this software without specific prior written
  permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### WebKit headers

`WebKitBridge.swift` restates declarations from WebKit's headers, which carry this licence (the years differ from header to header; this is `WKWebView.h`'s):

```text
Copyright (C) 2014-2021 Apple Inc. All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions
are met:
1. Redistributions of source code must retain the above copyright
   notice, this list of conditions and the following disclaimer.
2. Redistributions in binary form must reproduce the above copyright
   notice, this list of conditions and the following disclaimer in the
   documentation and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY APPLE INC. AND ITS CONTRIBUTORS ``AS IS''
AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO,
THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR
PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL APPLE INC. OR ITS CONTRIBUTORS
BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF
THE POSSIBILITY OF SUCH DAMAGE.
```

## Words matched on pages

`Packages/BrowserCore/Sources/BrowserCore/PageWords/` holds, per language,
the short labels the app compares with a page: a player's Skip Intro, Skip
Recap, Skip Ad and Next Episode buttons, its Play, Pause and Close labels,
and a few more. No code is copied. Each label is what the named product
shows on screen, and each file's `sources` entry says which one gave it
([`docs/research/2026-12-03-page-words-per-language.md`](docs/research/2026-12-03-page-words-per-language.md)).

| Source | Authors | Licence |
| --- | --- | --- |
| Jellyfin web's string files | The Jellyfin contributors, <https://github.com/jellyfin/jellyfin-web> | GNU General Public License v2.0 |
| Chromium's string files | The Chromium Authors, <https://chromium.googlesource.com/chromium/src> | BSD 3-Clause |
| Shaka Player's locales | Google and the Shaka Player contributors, <https://github.com/shaka-project/shaka-player> | Apache License 2.0 |
| Video.js's language files | Brightcove and the Video.js contributors, <https://github.com/videojs/video.js> | Apache License 2.0 |
| Units for seconds | Unicode CLDR, through Foundation | Unicode License v3 |

Eleven labels come from Jellyfin alone; the note lists them.

## Fetched on request, not shipped

AdGuard Extra (<https://github.com/AdguardTeam/AdGuardExtra>) has no
licence in its repository or its script, so the app does not contain it.
Settings > General > Userscripts lists it, and installing it fetches it from
`userscripts.adtidy.org`; it then stays on the TV like any script the user
installs. Extensions the user installs, such as Dark Reader (MIT), are
fetched the same way and keep their own licences.

Skip Sponsored Segments asks SponsorBlock's server for the segments of a
YouTube video while it plays. Uses SponsorBlock data licensed under
CC BY-NC-SA 4.0 from <https://sponsor.ajay.app/>
(<https://creativecommons.org/licenses/by-nc-sa/4.0/>). The app ships none
of the data and none of SponsorBlock's code: the extension is GPL-3.0 and
the server AGPL-3.0, and the app's lookup is written from the API's
documentation.

## Build tool

The block list builder (`scripts/blocklists`) runs the same vendored
SafariConverterLib on the build machine.
