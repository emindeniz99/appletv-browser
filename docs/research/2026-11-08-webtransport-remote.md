# A phone remote that does not trust the LAN: WebTransport with a pinned certificate

Research, 2026-11-08. The phone remote's panel arrives over plain HTTP from
the TV, so an attacker on the same network at pairing time could serve a
changed panel and read the pairing secret ([`remote.md`](../remote.md),
"Accepted for a home LAN"). This note records the approach that closes the
gap without an app, an installed certificate or a warning, and the
measurements behind it.

## The idea

- The panel is a static page on a public HTTPS origin, so its code is
  authentic.
- An HTTPS page cannot open `ws://` or `http://` to a LAN address (mixed
  content). WebTransport can: the page opens
  `new WebTransport("https://<tv-address>:<port>/…", { serverCertificateHashes: [...] })`.
- The TV makes its own short-lived certificate. The pairing QR carries the
  certificate's SHA-256 (in the URL fragment, which never leaves the phone).
  The browser accepts the TV's certificate only if its hash matches, so a
  man in the middle cannot complete the handshake.
- QUIC is in Network.framework on tvOS; the HTTP/3 and WebTransport framing
  is ours (Network.framework has a private WebTransport stack with no public
  API).

## Measured

A prototype server in Swift (Network.framework `NWListener` with
`NWProtocolQUIC`, ALPN `h3`; hand-written HTTP/3, QPACK static table and
WebTransport framing; no third-party code) on a Mac on the LAN; the page on
a Cloudflare quick-tunnel HTTPS origin.

| Client | Result |
| --- | --- |
| iPhone, Safari 27.2 | session in 72 ms; bidirectional stream echo in 29 ms; datagram echo in 14 ms; no warning, no prompt |
| WebKit 27.2 on macOS (WKWebView) | session in 15–24 ms; stream and datagram echo |
| Chrome 157 (headless) | works only with Local Network Access checks off: a public origin connecting to a local address is denied unless the user allows it |

Certificate rules, tested in WebKit and Chrome:

- A wrong hash fails the TLS handshake; no session.
- ECDSA P-256. Validity of exactly 14 days works, 15 days fails.
- Names are not checked: no SAN, an unrelated CN and no extensions all work.
- WebKit reports every failure as an empty `WebTransportError`
  (source `session`); only the server log tells why.

What the server must send (dropping one setting at a time):

- SETTINGS: `ENABLE_CONNECT_PROTOCOL (0x08) = 1`, `H3_DATAGRAM (0x33) = 1`,
  QPACK table capacity and blocked streams 0, and **both** WebTransport
  generations: `0x2b603742 = 1` (draft-02, the only one Chrome 157 offers)
  and `0xc671706a = 1` (draft-07, which WebKit needs). WebKit fails without
  `0x08` or with only the draft-02 or draft-17 setting.
- QUIC transport parameter `max_datagram_frame_size` for datagrams.
- `:status 200` on the extended CONNECT (`:protocol webtransport`); when the
  request carries `sec-webtransport-http3-draft02: 1`, answer with
  `sec-webtransport-http3-draft: draft02`.
- Client bidirectional streams start with `0x41` and the session ID;
  datagrams with the quarter stream ID.

## What the TV implementation needs

- Check `Origin` against the panel's origin; accept only that page.
- Rotate the certificate before 14 days and announce the next hash over the
  open, already authenticated session, so a paired phone never rescans.
- Reach the TV by its `.local` name or its address; the pin, not the name,
  is what secures the connection.
- Datagrams need tvOS 16; the identity import used (`kSecImportToMemoryOnly`)
  needs a check on tvOS.
- Check whether a QUIC listener on tvOS triggers the Local Network privacy
  prompt.

## Not verified

- The server on tvOS itself. Built the same day (`remote.md`): it runs in
  the tvOS 27.2 simulator, with the identity paired in the app's Keychain
  rather than imported from PKCS #12; not yet on the Apple TV.
- The page origin is part of the trust: the pin is only as good as the code
  that reads it.
