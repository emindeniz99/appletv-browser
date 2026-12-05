# Plain http inside an https stream

Date: 2026-12-05. Question from the owner: Check Video Streams refuses a
plain `http:` address in an `https` playlist, and a few old sites break.
Should the native player play those addresses, with no Referer and no
cookie on the http requests?

Answer: no browser plays them over http. They upgrade the address to
https and, if that fails, the video does not play. The loader now does the
same. Playing them over http cannot keep the Referer off the segments,
because AVFoundation adds the asset's Referer to each one. For a stream
whose http host has no https, the way out is Play Without Checking on Can't
Play This Video, for that one press ([engine.md](../engine.md), Video,
"Check Video Streams").

## What browsers do

- **The W3C rule.** Mixed Content Level 2 lets three kinds of request be
  upgraded: images, and requests whose destination is audio or video
  ([§3.1](https://w3c.github.io/webappsec-mixed-content/#category-upgradeable)).
  [§4.1](https://w3c.github.io/webappsec-mixed-content/#upgrade-algorithm)
  changes only the scheme, to https. It leaves a host that is an IP address
  alone, and that request is then blocked. A request that cannot be upgraded
  is blocked ([§4.4](https://w3c.github.io/webappsec-mixed-content/#should-block-fetch)).
  The spec never falls back to http.
- **Safari and WebKit.** Safari 18 upgrades all images and media to https
  ([WebKit blog, Safari 18 beta](https://webkit.org/blog/15443/news-from-wwdc24-webkit-in-safari-18-beta/);
  [bug 268823](https://bugs.webkit.org/show_bug.cgi?id=268823)). In
  August 2025 WebKit removed Level 1, so upgrade-or-block can no longer be
  turned off ([bug 297093](https://bugs.webkit.org/show_bug.cgi?id=297093)).
  Which Safari release shipped that is not confirmed.
  [`MixedContentChecker.cpp`](https://github.com/WebKit/WebKit/blob/844a4cc292c9c97a722f370049581a22baab8fce/Source/WebCore/loader/MixedContentChecker.cpp#L93-L176)
  upgrades only audio, image and video.
- **Safari's own HLS.** WebKit gives AVFoundation's requests to its own
  loader: it sets `AVURLAssetUseClientURLLoadingExclusively` and sets the
  resource loader's URL session to WebKit's own
  ([`MediaPlayerPrivateAVFoundationObjC.mm`](https://github.com/WebKit/WebKit/blob/844a4cc292c9c97a722f370049581a22baab8fce/Source/WebCore/platform/graphics/avfoundation/objc/MediaPlayerPrivateAVFoundationObjC.mm#L914-L915),
  [L1027](https://github.com/WebKit/WebKit/blob/844a4cc292c9c97a722f370049581a22baab8fce/Source/WebCore/platform/graphics/avfoundation/objc/MediaPlayerPrivateAVFoundationObjC.mm#L1027)).
  Each playlist, key and segment request then goes through the media load
  path, which upgrades it and blocks what stays insecure
  ([`CachedResourceLoader.cpp`](https://github.com/WebKit/WebKit/blob/844a4cc292c9c97a722f370049581a22baab8fce/Source/WebCore/loader/cache/CachedResourceLoader.cpp#L1340-L1356)).
  Redirects are upgraded too. So in Safari an http segment inside an https
  stream is fetched over https, or not at all. Its Referer follows the
  page's policy; with the default policy, a request from https to http gets
  none
  ([`SecurityPolicy.cpp`](https://github.com/WebKit/WebKit/blob/844a4cc292c9c97a722f370049581a22baab8fce/Source/WebCore/page/SecurityPolicy.cpp#L124-L130)).
  The app cannot copy this: AVFoundation fetches a segment by itself after
  the loader's redirect (`PlaybackLoader`), and the client-loading key
  WebKit uses is not public.
- **Firefox 127** upgrades images, audio and video, and does not load them
  if https fails
  ([Mozilla Security blog](https://blog.mozilla.org/security/2024/06/05/firefox-will-upgrade-more-mixed-content-in-version-127/)).
- **Chrome** upgrades audio and video, with no http fallback
  ([blink-dev, Intent to Ship](https://groups.google.com/a/chromium.org/g/blink-dev/c/XI1otbsuvMw/m/X_65dN7qAgAJ)).
- **hls.js** on any of them loads with fetch or XHR. Those are blockable,
  so an http segment there is blocked outright
  ([MDN](https://developer.mozilla.org/en-US/docs/Web/Security/Defenses/Mixed_content)).
- **Apple's HLS authoring spec** says playlists and segments "SHOULD be
  delivered using TLS"
  ([§11](https://developer.apple.com/documentation/http-live-streaming/hls-authoring-specification-for-apple-devices)).
  It says nothing about mixing http and https in one stream.

## What playing them over http would cost here

- **The Referer goes with every segment.** The loader can strip the Referer
  and cookies from the playlists, keys and init sections it fetches itself.
  Segments are different. A loader can hand AVFoundation a segment only as
  a redirect, and AVFoundation then fetches it with the asset's
  `AVURLAssetHTTPHeaderFieldsKey` (the Referer), not with the redirect's
  own headers. This was measured on macOS 27.2
  ([`2026-12-04-playlist-file-addresses.md`](../bugs/2026-12-04-playlist-file-addresses.md)).
  It was measured on tvOS 27.2 in the simulator too (Measured below). Apple
  documents only that the redirect "supports redirects to HTTP URLs only"
  ([docs](https://developer.apple.com/documentation/avfoundation/avassetresourceloadingrequest/redirect)).
  The header key itself is not public; Apple staff on the forums call it
  unsupported ([thread 20421](https://developer.apple.com/forums/thread/20421)).
- **The asset's headers are fixed once it is made.** The player knows a
  stream mixes in http only after it reads a playlist, and by then the
  asset exists. Dropping the Referer from every stream would break hotlink
  protection, which checks segments on many film sites.
- **Cookies go in clear.** AVFoundation matches `AVURLAssetHTTPCookiesKey`
  to each host. On an http request it keeps off only the Secure cookies,
  so the page's other cookies for that host travel in clear (measured in
  the simulator on 2026-12-04).
- **ATS.** `Info.plist` sets both `NSAllowsArbitraryLoads` and
  `NSAllowsArbitraryLoadsInWebContent`. Apple says `NSAllowsArbitraryLoads`
  is ignored (NO is used) when `…InWebContent`, `…ForMedia` or
  `NSAllowsLocalNetworking` is present
  ([NSAllowsArbitraryLoads](https://developer.apple.com/documentation/bundleresources/information-property-list/nsapptransportsecurity/nsallowsarbitraryloads)).
  ATS also covers media that AVFoundation loads
  ([NSAllowsArbitraryLoadsForMedia](https://developer.apple.com/documentation/bundleresources/information-property-list/nsapptransportsecurity/nsallowsarbitraryloadsformedia)).
  If that is right, plain http to a named host fails in the native player
  either way. Nobody has measured it: the test server is an IP address and
  `localhost`, and ATS does not apply to either. That is a separate
  question for a real http site on the TV.

## What was built

`PlaylistRewrite.upgraded`: an https playlist's `http:` address becomes the
same address over https. Only the scheme changes, and port 80 becomes
https's own. This covers every kind of address: variant, rendition and
I-frame playlists, keys, `#EXT-X-MAP`, segments and parts. If the host is
an IP address the address is still refused, as browsers block it. A
certificate seldom names an IP address.

What changes for the viewer:

- A stream whose http host also serves https now plays, as in Safari.
  Before, it was refused.
- A stream whose http host has no https does not play, as in Safari. Can't
  Play This Video then offers Play Without Checking. That one press plays
  the stream as with the setting off, the Referer and cookies in clear
  included, and the viewer chooses it.
- The log says `Native player: a playlist named plain http addresses;
  loading them over https`, without the addresses.

Not changed: a redirect that an https segment's own server answers to an
http address is followed by AVFoundation, with the asset's Referer. The
loader never sees it, the same gap as before.

## Alternatives compared

| Way | Plays an old site whose http host has https | Plays one without https | Referer and cookies over http |
| --- | --- | --- | --- |
| Refuse (before) | no | no | never |
| Upgrade to https (built, what browsers do) | yes | no, unless Play Without Checking | never, unless Play Without Checking |
| Play over http, strip headers in the loader (the proposal) | yes, over http | yes | Referer on every segment, the page's non-Secure cookies too |
| Play over http, no Referer for the whole stream | yes, over http | yes | cookies only; breaks hotlink-protected segments on every site |
| Try https, fall back to http | yes | yes, over http | as the proposal, for the fallback |

Runner-up: the fallback. It needs the loader to probe each segment host
over https before it answers AVFoundation's redirect, and its http leg
still sends the Referer. If an old site that matters plays only over http,
the owner decides between that and Play Without Checking.

## Measured

Simulator, tvOS 27.2, 2026-12-05 (pool simulator, local test server, a
one-off run with a certificate for `localhost` and `127.0.0.1` added to the
simulator's keychain as a root, removed afterwards with `simctl keychain
reset`). Each page was opened on the HTTPS port and Play Video pressed:

- **The upgrade plays.** On `/playlist-schemes?kind=mixed-upgrade`, the
  https master names `http://localhost:<https port>/…` as its variant.
  That port speaks only TLS, so the variant loads only once upgraded. The
  loader fetched it over https, and AVFoundation then fetched the four
  segments from `localhost` itself (they carry `X-Playback-Session-Id`).
  The log said `a playlist named plain http addresses; loading them over
  https` and then `first picture after 287 ms, loaded through the browser`.
- **AVFoundation sends the asset's Referer to segments after the loader's
  redirect, on tvOS too.** Every segment request, on both kinds
  (`mixed-upgrade` and `stream-subtitles`), carried the page's full https
  address as Referer. That includes the segments on `localhost`, another
  origin than the page's `127.0.0.1`. So an http segment would carry it in
  clear. The cookies were matched per host: the page's two host-only
  cookies went with the segments on `127.0.0.1` and not with those on
  `localhost`.
- **`mixed`**, whose http variant names the IP address, is still refused.
  `PlaylistRewriteTests` covers it.

Not measured: a real site with an http segment host. The ATS question
above stays open, and only the TV or a real site can answer it.
