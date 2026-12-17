# Every page found the subtitle hook's readers replaced

Status: fixed (1bb99547)

Found on 2026-12-17 by an agent testing another branch:
`PageIsolationTests.testThePageFindsNoNameOfTheBrowsersStartScript` and
`testThePageFindsNoNameOfTheBrowsersStartScriptWithBlockingOn` failed. The
merge gate compiles the UI tests but runs none, so the change that broke
them reached main unnoticed.

## What a page saw

`/browser-names` (no video on the page) found four functions that are not
WebKit's own, beside the video shim's:

- `Response.prototype.text`
- `Response.prototype.arrayBuffer`
- the getter of `XMLHttpRequest.prototype.responseText`
- the getter of `XMLHttpRequest.prototype.response`

Reproduced on main (180099df) in the tvOS 27.2 simulator: in a run of
the whole `PageIsolationTests` class, those two cases failed, each naming
exactly these four. Three more failed in that run because another run's
test server took its port (`No test server answers`, fixed in
cca15f68); with this fix the whole class passed, 23 of 23.

The four come from `FetchedSubtitles.hook` (c6b68a9b, merged in
efdb7038 on 2026-12-16), which the video shim
installed at document start in every frame of every page. No commit after
efdb7038 touched the hook (`git log -S`), so the late-subtitles merge
(1184715a) is not the cause.

Why it matters: these are functions sites check. Bot detection,
anti-adblock and fingerprinting scripts read `Function.prototype.toString`
of the network functions to spot an extension or an automated browser,
and the source of these four names this browser once the repository is
public. A page cannot hide from such a check the way `/browser-names` does
it, with the `toString` of a frame it makes.

## The ways compared

| Way | What a page still learns | Subtitle files |
| --- | --- | --- |
| The hook in every frame (c6b68a9b) | the four readers on every page | every file the page reads |
| Listed beside the shim's functions in the test | the same; the test stops asking | the same |
| A `Proxy` around WebKit's reader | measured in JavaScriptCore (macOS 27.2 `jsc`): `toString` gives `function ProxyObject() { [native code] }` from any realm, where WebKit's gives `function text() { … }`, and a stack through it names the trap. It passes `/browser-names`' `[native code]` check while staying a tell | every file |
| `Function.prototype.toString` replaced | rejected for the shim's functions on 2026-12-01: a frame's `toString` still gives the source ([`2026-11-21-video-bridge-names-identify-browser.md`](2026-11-21-video-bridge-names-identify-browser.md)) | every file |
| **The hook installed once the frame has a video (chosen)** | nothing on a page or frame without a video; with one, the four readers from then on, as the shim's functions | files read once the frame's video exists |
| Installed when the native player opens | less still, but the player needs the files before it opens | only files read while it shows |

## The fix

1bb99547. The shim takes the hook at document start, so everything the hook calls
(`Reflect.apply`, `Object.defineProperty`, the string, regular expression
and promise methods, WebKit's `url`, `readyState` and `responseURL`
getters) is still WebKit's when it installs later. It installs it when the
video bridge, in the browser's world, says the frame has a video
(`FetchedSubtitles.whenVideo`): a video's `loadstart` at the document or in
a shadow root the bridge has swept, or a video found at
`DOMContentLoaded`, at `load` or after a click. The bridge tells the shim
with an event of the channel, which the shim stops. At install the hook
wraps the readers as they are then, so a page's own wrapper keeps running
under it.

What a page can still observe: in a frame with a video, from the moment it
has one, the four readers are not WebKit's (`toString` gives their source,
and a page that looks before and after sees them change). A frame without
a video sees nothing. The cost: a subtitle file the page reads before its
frame has a video is not offered.

Tests:

- `PageIsolationTests`: both `browserNames` cases now also assert that
  none of the four readers is replaced on a page without a video (they
  failed on main, as above), and
  `testTheNativePlayerLeavesNoTraceOnThePagesVideo` asserts that a page with
  a video finds exactly the shim's functions and the four readers.
- `FetchedSubtitlesTests`: the hook replaces nothing until installed, calls
  nothing the page replaced after document start, and keeps the page's own
  reader; `whenVideo` arms on a video's `loadstart`, in a swept shadow
  root and on a sweep that finds a video, and never for audio or no video.
- `PlaybackHardening`'s fetched and late subtitle cases still pass.
