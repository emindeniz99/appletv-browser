# Phone remote that does not trust the network

Phone remote that does not trust the network (branch
`feat/remote-webtransport`, owner's architecture of 2026-11-08;
[`remote.md`](../../remote.md)):
- One loader page (`loader.html`, 9.6 KB, protocol v1, built from
  TypeScript by `mise run loader`), the same bytes on the TV and in the
  public copy (`Packages/BrowserCore/Loader/site`, with a service worker
  so it opens offline). It reads the pairing from the code, connects,
  asks the TV for the panel and runs it; the panel gets one transport
  object and no longer reaches the phone over plain HTTP.
- The secure transport on the TV: WebTransport over HTTP/3 on Network
  framework's QUIC, with our own HTTP/3, QPACK and WebTransport framing
  (from the prototype), an Origin check against the public loader,
  limits on connections, sessions, streams and sizes, and the pairing
  token as the first message.
- The TV's certificate: ECDSA P-256, 13 days, written in DER on the TV,
  its identity paired in the app's Keychain; replaced every 10 days, the
  next hash announced before it is used.
- This Network (Settings > Phone Remote, and the Phone Remote screen):
  Home (private network), the default, opens the TV's own page; Shared or
  public network opens the public page. English and Turkish.
- 104 BrowserRemote tests (824 in the package); `scripts/remote/e2e.mts`
  55/55 and the new `scripts/remote/e2e-secure.mts` 15/15 in the
  simulator (public copy over WebTransport, wrong hash, wrong origin,
  wrong secret, the TV's own copy over the WebSocket, offline); the new
  UI test for This Network and the menu and Settings UI tests pass; the
  Release build for tvOS builds.
- On the Apple TV: the owner saw the secure phone remote work between
  their Apple TV and their iPhone on 2026-11-08.
- Remains: host the public loader (GitHub Pages of this repository is
  the likely place) and set `PHONE_REMOTE_LOADER_URL`; the local
  network prompt for the QUIC listener on a TV that never answered it.
  The panel rewrite in React is done (below, the phone remote in React).
