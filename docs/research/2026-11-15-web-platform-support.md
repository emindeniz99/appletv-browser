# Web platform support: the app's web view against iOS 27.2 Safari

Measured on 2026-11-15 in the simulators, for the owner's question whether
tvOS's WebKit is current and what it supports. Summary first; the measured
tables follow, as the measuring agent wrote them.

- Same engine: tvOS 27.2's WebKit is 8625.2.8.13.1, iOS 27.2's 8625.2.8.10.7,
  the same release branch as Safari 27.2. CSS, HTML, JavaScript and
  WebAssembly match (Workers, module workers, SharedWorker, WebAssembly SIMD,
  threads, GC and tail calls, WebGL 2, Web Audio, IndexedDB, Intl.Segmenter,
  FairPlay, native HLS with HEVC and Dolby Vision). The JIT is on in both
  simulators; whether the Apple TV grants it is checked on the device.
- Missing in the app's web view, present in iOS Safari: service workers
  (WKWebView exposes them only for app-bound domains), ManagedMediaSource
  (so no MSE player such as dash.js or Shaka can run in a page), WebCodecs,
  WebRTC and getUserMedia, Payment Request, Web Share, speech recognition,
  the Picture-in-Picture API, VP9, AV1 and WebM in `canPlayType`, and
  WebGPU (off by default; the Apple TV has none even with it on).
- Present in the app only: the Fullscreen API, the Battery API,
  `globalPrivacyControl`.
- Scores: html5test.co 484 of 588 (iOS Safari 542); MDN's BCD collector
  v10.21.2, 21,237 tests: 12,003 supported (56.5 percent) against 13,119
  (61.8 percent); 14 pass only in the app, 1,130 only in iOS Safari, nearly
  all Web API interfaces.
- The app's user agent says `Version/18.0` on a Mac, while the engine is
  Safari 27.2's: a stale version that sites may read as an old browser
  (follow-up in the roadmap).


Measured 2026-11-15 on one Mac under load (load average 25 to 840 during the session, 25 to 45 for the final runs).
tvOS: Browser app (Debug, main at d95280fd) on pool simulator WB-Pool-tv2, tvOS 27.2, WebKit 8625.2.8.13.1.
iOS: Safari on a new iPhone 17 Pro simulator, iOS 27.2, WebKit 8625.2.8.10.7 (deleted afterwards).
Page: `the measurement folder outside the repository: site/index.html`, served by `server.mts` (http://127.0.0.1:8461, https on 9461).
Raw results: `out/*.json`. A "yes" row means the API exists and, where a test is listed, the test passed; rows are mostly
presence plus a small functional check, not conformance. Details per row are in `out/tvos-normal.json` and `out/ios-safari-b.json`.

User agents: the app sends a desktop Safari string (`Macintosh ... Version/18.0 Safari/605.1.15`, platform `MacIntel`,
`maxTouchPoints` 5, 1920x1080 at 2x). iOS Safari sends `iPhone; CPU iPhone OS 18_7 ... Version/27.2 Mobile/15E148` (frozen
OS version). Only the WebKit branch is the same; the app's string hides the real version.

## Speed and JIT

Fixed loops, 3 runs each, best shown. An interpreter-only JavaScriptCore (no JIT) runs a loop like this at roughly
10 to 50 ns per iteration; both are about 0.5 ns, so the JIT is on in both (JS: tiering visible, the first run is slower than the next).
WebAssembly at 0.3 ns per iteration is compiled code, not the interpreter.

| Test | tvOS app | iOS Safari |
|---|---|---|
| JS loop, 1e7 iterations (xor/add) | 5 ms (0.50 ns/iter) | 5 ms (0.46 to 0.51 ns/iter) |
| JS loop, first run vs best (sized to ~0.5 s) | 0.54 vs 0.50 ns/iter (first run in the early, loaded run: 0.88 vs 0.56) | 0.53 to 0.66 vs 0.46 to 0.51 ns/iter (early loaded run: 1.03 vs 0.49) |
| 1M object allocations, 2nd run | 16 to 17 ms | 22 ms |
| Sort 300k numbers | 40 to 41 ms | 40 to 42 ms |
| Wasm loop `sum i*i`, 1e8 iterations | 32 to 34 ms (0.31 to 0.32 ns/iter) | 32 to 34 ms (0.32 to 0.33 ns/iter) |

The two are the same within noise. Caveat: these are Mac host CPU speeds. A simulator says nothing about the Apple TV's
chip, or whether the real tvOS grants the web content process JIT; that needs the page run on the device.

## Feature table (my page)

| Feature | tvOS app | iOS Safari | Note |
|---|---|---|---|
| Workers: Web Worker (blob + file) | yes | yes |  |
| Workers: module worker (import + top-level await) | yes | yes |  |
| Workers: SharedWorker | yes | yes | Both work. |
| Workers: Service Worker (register + activate) | no | yes | tvOS: `navigator.serviceWorker` is undefined in normal and private tabs. A WKWebView only gets service workers for app-bound domains; the app does not use them. |
| Workers: worker-side capabilities (OffscreenCanvas, OPFS sync handle, etc.) | yes | yes | Details in `out/*.json`. In the worker, tvOS has no VideoDecoder and no `navigator.gpu`; iOS has both objects. |
| WebAssembly: compile + run | yes | yes |  |
| WebAssembly: SIMD (v128) | yes | yes |  |
| WebAssembly: threads/atomics instructions | yes | yes |  |
| WebAssembly: bulk memory | yes | yes |  |
| WebAssembly: exception handling (legacy) | yes | yes |  |
| WebAssembly: reference types | yes | yes |  |
| WebAssembly: tail calls | yes | yes |  |
| WebAssembly: GC types | yes | yes |  |
| WebAssembly: memory64 | no | no |  |
| WebAssembly: relaxed SIMD | no | no |  |
| WebAssembly: extended const | yes | yes |  |
| WebAssembly: multi-value | yes | yes |  |
| WebAssembly: JS-PI (WebAssembly.Suspending/promising) | yes | yes |  |
| WebAssembly: Exception/Tag JS API | yes | yes |  |
| WebAssembly: streaming compile | yes | yes |  |
| Threads: SharedArrayBuffer + crossOriginIsolated | no | no |  |
| Threads: shared WebAssembly.Memory | error | error |  |
| Threads: Atomics.wait / waitAsync | yes | yes |  |
| Threads: wasm threads end to end (shared memory in a worker, atomic add) | no | no |  |
| Canvas: OffscreenCanvas (2d, convertToBlob, transferControlToOffscreen) | yes | yes |  |
| Canvas: OffscreenCanvas WebGL in main thread | yes | yes |  |
| Graphics: WebGL 1 | yes | yes |  |
| Graphics: WebGL 2 | yes | yes |  |
| Graphics: WebGL extensions (float, half-float, anisotropic, compressed, instancing) | yes | yes |  |
| Graphics: WebGPU (navigator.gpu + adapter) | no | no | iOS: `navigator.gpu` exists but `requestAdapter()` returns null in the simulator (no adapter). tvOS: `navigator.gpu` undefined (default; not toggled here). |
| Graphics: Canvas 2D extras (ImageBitmap, createImageBitmap, filter, roundRect, Path2D) | yes | yes |  |
| Audio: Web Audio (AudioContext, OfflineAudioContext render) | yes | yes |  |
| Audio: AudioWorklet | yes | yes |  |
| Media: MediaSource (MSE) | no | no | Neither has `MediaSource` (iPhone Safari only has ManagedMediaSource). Players that need MSE cannot run on tvOS. |
| Media: ManagedMediaSource | no | yes | iPhone Safari has it; the tvOS build has neither MSE API. |
| Media: native HLS + codecs via canPlayType | yes | yes | tvOS says no to VP9, AV1 and WebM; iOS Safari says yes. Native HLS, H.264, HEVC, Dolby Vision, EC-3 are the same. |
| Media: MediaCapabilities decodingInfo | yes | yes | `type: media-source` queries: tvOS reports nothing supported (no MSE); iOS supports H.264/HEVC/VP9, not AV1 (simulator, no hardware decoder). |
| Media: Encrypted Media Extensions (FairPlay, Widevine, PlayReady, ClearKey) | yes | yes | FairPlay key systems resolve on both (only the request is tested, no licence). tvOS also has the legacy `WebKitMediaKeys`. |
| Media: WebCodecs (VideoDecoder/VideoEncoder/AudioDecoder) | no | yes | Absent on tvOS (VideoDecoder, VideoEncoder, AudioDecoder, ImageDecoder). |
| Media: WebRTC (RTCPeerConnection, data channel) | no | yes | Absent on tvOS: no RTCPeerConnection or getUserMedia (`navigator.mediaDevices` undefined). |
| Media: Picture-in-Picture | no | no | Neither. iPhone Safari has `requestPictureInPicture` but the simulator reports it disabled; tvOS has no PiP API at all. |
| Media: Fullscreen API | yes | yes | tvOS has the standard Fullscreen API; iPhone Safari only has `video.webkitEnterFullscreen`. |
| Media: Media Session / Wake Lock / Remote Playback / Screen Orientation | yes | yes |  |
| Storage: IndexedDB (open, put, get) | yes | yes |  |
| Storage: Cache API | yes | yes |  |
| Storage: localStorage / sessionStorage | yes | yes |  |
| Storage: StorageManager estimate / persist | yes | yes | Quota tvOS 2.58 GB normal tab (1.05 GB private tab), iOS 41 GB (simulator, depends on free disk). |
| Storage: Origin Private File System (getDirectory, createWritable) | yes | yes | tvOS private tab: `getDirectory()` throws UnknownError (ephemeral store). Normal tab: works. |
| Storage: File System Access pickers (showOpenFilePicker etc.) | no | no |  |
| Network: WebSocket (echo) | yes | yes |  |
| Network: WebTransport | yes | yes |  |
| Network: fetch response streaming (body.getReader) | yes | yes |  |
| Network: fetch request streaming (ReadableStream body, duplex) | no | no | Neither: "ReadableStream uploading is not supported". |
| Network: Fetch extras (AbortSignal.timeout, keepalive, priority, sendBeacon, EventSource) | yes | yes |  |
| Streams: Compression Streams (gzip/deflate/deflate-raw/zstd roundtrip) | yes | yes | gzip, deflate, deflate-raw, brotli on both; zstd on neither. |
| JS: Intl.Segmenter | yes | yes |  |
| JS: Intl extras (DurationFormat, Locale.getTextInfo, ListFormat, RelativeTimeFormat) | yes | yes |  |
| JS: modern language features (Temporal, Iterator helpers, Set methods, import maps, etc.) | yes | yes |  |
| CSS: container queries (container-type) | yes | yes |  |
| CSS: :has() | yes | yes |  |
| CSS: nesting | yes | yes |  |
| CSS: view transitions (same-document startViewTransition) | yes | yes |  |
| CSS: view transitions (cross-document @view-transition / pageswap) | yes | yes |  |
| CSS: anchor positioning (anchor-name, position-anchor, anchor()) | yes | yes |  |
| CSS: scroll-driven animations (animation-timeline: scroll()) | yes | yes |  |
| CSS: @property (CSS.registerProperty) | yes | yes |  |
| CSS: @layer | yes | yes |  |
| CSS: @scope | yes | yes |  |
| CSS: @starting-style | yes | yes |  |
| CSS: subgrid | yes | yes |  |
| CSS: color-mix(), oklch(), light-dark() | yes | yes |  |
| CSS: relative color syntax (from) | yes | yes |  |
| CSS: text-wrap: balance / pretty | yes | yes |  |
| CSS: field-sizing / interpolate-size | no | no | Neither (field-sizing or interpolate-size missing in this WebKit). |
| CSS: sibling-index() / if() / contrast-color() | yes | yes |  |
| CSS: Popover API (popover attribute, showPopover) | yes | yes |  |
| CSS: <dialog> + closedby / requestClose | yes | yes |  |
| CSS: backdrop-filter | yes | yes |  |
| CSS: HDR media queries (dynamic-range: high) | no | no | Neither in the simulators (no HDR display). |
| CSS: wide gamut (color-gamut: p3) | yes | yes |  |
| CSS: hover: hover / pointer: fine | no | no | Neither: tvOS reports `pointer: coarse`, `maxTouchPoints` 5 (the app mimics touch). |
| CSS: CSS Highlight API (CSS.highlights) | yes | yes |  |
| CSS: Navigation API (window.navigation) | yes | yes |  |
| Speech: speechSynthesis (voices, speak) | yes | no | The iOS simulator has 0 voices; the tvOS simulator has 68. Not a real difference. |
| Speech: recognition (SpeechRecognition / webkitSpeechRecognition) | no | yes | tvOS: neither name exists. |
| Device: Web Share | no | yes | tvOS: no `navigator.share`. |
| Device: Clipboard (async clipboard, ClipboardItem) | yes | yes |  |
| Device: Notifications | no | no | Neither. |
| Device: Push API (PushManager) | no | no | Neither (same reason). |
| Device: WebAuthn / passkeys | yes | yes | tvOS exposes `PublicKeyCredential` but with almost no capabilities (relatedOrigins only); iOS reports the full set (passkeys, PRF, hybrid, conditional UI). |
| Device: Payment Request / Apple Pay | no | yes | Absent on tvOS. iOS has both (Apple Pay needs HTTPS here). |
| Device: Geolocation (presence only; not prompted) | yes | yes |  |
| Device: getUserMedia / enumerateDevices (presence + device list; not prompted) | no | yes | tvOS: `navigator.mediaDevices` undefined. |
| Device: Gamepad API | yes | yes |  |
| Device: Web Bluetooth / WebUSB / WebHID / Web Serial / WebNFC | no | no |  |
| Device: WebXR | no | no |  |
| Device: sensors (DeviceOrientation/Motion, Vibration, Battery, Screen Wake Lock, Ambient light) | yes | yes |  |
| Platform: observers & misc (Intersection/Resize/Mutation/Performance observers, Web Locks, requestIdleCallback, scheduler, ViewTransition) | yes | yes |  |
| Platform: input & pointer (Pointer Events, Touch Events, maxTouchPoints, Pointer Lock, Keyboard Lock) | yes | yes |  |
| **Threads, cross-origin isolated page** (COOP same-origin + COEP require-corp) | | | |
| Workers: worker-side capabilities (OffscreenCanvas, OPFS sync handle, etc.) (isolated) | yes | yes | tvOS: {"OffscreenCanvas":"function","oc2d":tr… / iOS: {"OffscreenCanvas":"function","oc2d":tr… |
| Threads: SharedArrayBuffer + crossOriginIsolated (isolated) | yes | yes | SAB=function crossOriginIsolated=true secureContext=true |
| Threads: shared WebAssembly.Memory (isolated) | yes | yes | buffer is SAB |
| Threads: Atomics.wait / waitAsync (isolated) | yes | yes | Atomics.wait=function waitAsync=function |
| Threads: wasm threads end to end (shared memory in a worker, atomic add) (isolated) | yes | yes | counter=1000 |

Not listed because neither differs: WebGL 1 and 2 (both "Apple GPU", max texture 8192, 31/26 extensions; the simulator's GPU, not the TV's),
Web Audio and AudioWorklet, OffscreenCanvas (2d, WebGL, convertToBlob), IndexedDB, Cache API, localStorage, WebSocket,
WebTransport (API present on both; only presence tested), fetch response streaming (incremental on both), Intl.Segmenter,
all the CSS rows marked yes on both, Gamepad API (present, 0 pads), Geolocation (present, not prompted), clipboard,
Web Bluetooth/USB/HID/Serial/NFC (all absent on both), WebXR (absent on both), Temporal (absent on both),
WebAssembly feature set (identical, see below).

WebAssembly validation of tiny modules: compile and run, SIMD, threads/atomics, bulk memory, legacy exception handling,
reference types, tail calls, GC, extended const, multi-value, JS-PI, Exception/Tag JS API, streaming compile: yes on both.
Memory64 and relaxed SIMD: no on both. Threads with a cross-origin-isolated page: yes on both (SharedArrayBuffer, shared memory,
a worker doing atomic adds: counter 1000). Without isolation headers `SharedArrayBuffer` is undefined on both.

## html5test (three sites, all run over HTTPS in the app; Safari through a local HTTPS mirror)

The app's page text was read with `-WBPageProbe` (page navigates to a local grab page that stores `document.body.innerText`).
iOS Safari has no such hook, so I served each site through a local reverse proxy (HTTPS, a self-signed root added to the test simulator only)
that stores the page text. The mirror's score matched the real site: html5test.co in Safari showed 542 in a screenshot of the real site and 542 in the mirror.

| Site | tvOS app | iOS Safari | Last updated |
|---|---|---|---|
| https://html5test.co | 484 / 588 | 542 / 588 | engine v9, last commit 2025-07-24 (niutech fork), still receives Chrome 156 detection, so the engine detects current browsers, but tests were not updated since July 2025 |
| https://html5test.com | 449 / 555 | 506 / 555 | tests from 2016 (page says "not updated since 2016") |
| https://html5test.opensuse.org | 459 / 571 | 518 / 571 | tests copied 2016/2019 (Last-Modified 2019-03-13) |

The most up to date is html5test.co. Items that differ (same on all three sites unless noted; "Y" yes, "N" no):

| Item | tvOS app | iOS Safari |
|---|---|---|
| input type=week | N | Y |
| Full screen support | Y | N |
| WebRTC 1.0, ObjectRTC API, Data channel | N | Y |
| Access the webcam, Screen Capture, Enumerate devices | N | Y |
| Web Payments | N | Y |
| WebM with VP8, VP9, Opus; Ogg Vorbis | N | Y |
| Service Workers | N | Y |
| WebGPU (html5test.co and opensuse only) | N | Y (API exists) |
| Speech Recognition (all three) | N | not listed (iOS has only the webkit-prefixed name) |
| "Attributes" and "Events" in Forms (html5test.co and .com; names are ambiguous in the text) | Y | N |

Items that fail on both are not listed (tvOS: 54/41/45 items marked No on .co/.com/opensuse, iOS 42/30/31).
html5test says nothing about the web features newer than mid 2025, so use it for the old baseline only.

## MDN BCD collector (https://collector.openwebdocs.org, v10.21.2, maintained, last commit 2026-11-13)

It generates 21,237 feature-detection tests (Window, Worker, SharedWorker, ServiceWorker and WebAssembly scopes) from the same data MDN's
compatibility tables use. I ran all of them, once per browser, from a local mirror of its test page (the same page, harness
and tests proxied from the site, plus COOP/COEP headers as the real site sends). The mirror's `/api/results` call is caught locally,
so nothing was uploaded to the collector or to its GitHub results repository. Result rows came from the harness' own results JSON.
The real site over HTTPS was not run in Safari or the app; the mirror runs on `http://127.0.0.1`, which is a secure context for the API gates, but I did not
compare against a run from the real site, so treat the totals as slightly provisional.

| Scope | Tests | tvOS app true | iOS Safari true | only iOS | only tvOS |
|---|---|---|---|---|---|
| Window | 17096 | 10273 (60.1%) | 10822 (63.3%) | 562 | 13 |
| Dedicated worker | 3213 | 1381 (43.0%) | 1609 (50.1%) | 229 | 1 |
| Shared worker | 404 | 333 (82.4%) | 333 (82.4%) | 0 | 0 |
| Service worker | 502 | 0 | 339 (67.5%) | 339 | 0 |
| WebAssembly | 22 | 16 | 16 | 0 | 0 |
| Total | 21237 | 12003 (56.5%) | 13119 (61.8%) | 1130 | 14 |

By category (all scopes; true / false / null, null = detection not possible):

| Category | tvOS true / false / null | iOS true / false / null |
|---|---|---|
| api | 7238 / 6477 / 200 | 8310 / 4881 / 724 |
| css.properties | 2728 / 1893 / 1 | 2731 / 1890 / 1 |
| css.selectors | 118 / 69 / 4 | 119 / 68 / 4 |
| css.at-rules | 31 / 12 / 114 | 31 / 12 / 114 |
| css.types | 147 / 27 / 0 | 147 / 27 / 0 |
| html.elements | 514 / 36 / 39 | 517 / 33 / 39 |
| javascript.* | identical (builtins 801 / 306 / 4) | identical |
| mathml, svg | identical (30, 63 true) | identical |
| webassembly | 127 / 47 / 0 | 164 / 10 / 0 |

CSS, HTML, JavaScript, SVG, MathML and WebAssembly (Window scope) are the same on both except 3 CSS properties (`dynamic-range-limit`),
`:picture-in-picture`, `<input type=week>`, `<input capture>` and `<video disablepictureinpicture>` (iOS only). The `webassembly` category
gap is service-worker scope only. The difference is the Web API surface.

Web interfaces (Window scope, 1172 interfaces tested: tvOS 654, iOS 726) present on iOS Safari and absent in the app (73):
service workers (ServiceWorker, ServiceWorkerContainer, ServiceWorkerRegistration), the whole WebRTC family (RTCPeerConnection, RTCDataChannel, RTCRtp*,
RTCIce*, RTCDtlsTransport, RTCSctpTransport, RTCCertificate, RTCDTMFSender, RTCEncoded*Frame, RTCRtpScriptTransform and friends), WebGPU (GPU*, WGSL*),
WebCodecs (VideoDecoder, VideoEncoder, VideoFrame, EncodedVideoChunk), media devices (MediaDevices, MediaDeviceInfo, InputDeviceInfo),
Payment Request (PaymentRequest, PaymentResponse, PaymentAddress, MerchantValidationEvent, ...), DigitalCredential,
ManagedMediaSource, ManagedSourceBuffer, BufferedChangeEvent, SourceBufferList, MediaSourceHandle, Picture-in-Picture events/window,
SpeechRecognitionErrorEvent.
Present in the app and absent on iOS: `BatteryManager` (`navigator.getBattery`), the Fullscreen API (`Element.requestFullscreen`,
`Document.exitFullscreen`, `fullscreenEnabled`, the events), `navigator.globalPrivacyControl` (present on tvOS; whether the app turns it on was not checked).
Full lists of the 1130 and 14 differing tests: `bcd-ios-only.txt`, `bcd-tvos-only.txt`.

## webassembly.org/features (detection column "Your browser", 51 features)

Run over HTTPS in the app (real site, `-WBPageProbe`) and in Safari through the HTTPS mirror with the same COOP/COEP headers the real site
sends. Both: 17 Full Support, 4 No Support (Memory64, Multiple Memories, Relaxed SIMD, Type Reflection for JS API), 30 Unknown (no detector).
Identical rows on both. Without the isolation headers Threads shows No Support, so the first mirror run (no headers) differed by one row; fixed.

## Differences and likely reasons

- Service workers: absent in the app. WKWebView exposes `navigator.serviceWorker` only for app-bound domains, which a general browser cannot use. Safari has them.
- Media Source: neither iPhone Safari (only ManagedMediaSource) nor the app has `MediaSource`; the app has neither. This is the biggest practical gap: sites whose players need MSE/MMS fall back to native `<video>`/HLS or fail. The app also answers no to VP9, AV1 and WebM in `canPlayType` (likely the tvOS build lacks them; not investigated).
- WebRTC, getUserMedia, WebCodecs, Payment Request, Web Share, WebGPU, SpeechRecognition, Picture-in-Picture API: all missing from tvOS's WebKit build (build-time flags or features that are off for tvOS), not settings the app could flip, except WebGPU (a runtime setting, off by default; previously found to have no `navigator.gpu` even on).
- Fullscreen API: a tvOS build has it; iPhone Safari has only the video-specific one.
- Battery API: only tvOS exposes `BatteryManager` here.
- The tvOS WebAuthn object exists with almost no capabilities (relatedOrigins only).
- Private tabs: OPFS fails in the app's private tab (ephemeral data store), quota 1.05 GB instead of 2.58 GB.
- Speech synthesis voices: the iOS simulator has none; not a real difference.
- Nothing differs in CSS, HTML, JavaScript or WebAssembly language features: same WebKit branch (8625.2.8.13.1 vs 8625.2.8.10.7).

## Reliability

The Mac was heavily loaded for the first hour (load average above 800 at times, other agents' builds and simulators; free disk 25 GB, below the 40 GB rule,
memory level 38%). Presence checks do not depend on load. What did: three timeouts early on iOS (a 6 s service-worker wait in the isolated run, a 8 s WebAuthn wait in the first run, which passed on the rerun) and the first collector run on iOS, which took about 18 minutes. Speed numbers are from the quieter runs (load 25 to 45); the early loaded run's ns/iter was within 2x of them, so the conclusion (JIT on) holds either way. Not every run was repeated.
All numbers are the simulator on the Mac's CPU/GPU, not an Apple TV.

## Other tools used

HTTP server `server.mts` (bun), mirrors `mirror.mts`, a self-signed TLS cert for the mirrors (trusted only inside the deleted test simulator; the key was deleted afterwards),
probe script `probe.sh`, parsers `h5diff.py`, `wasmdiff.py`, `bcddiff.py`.
