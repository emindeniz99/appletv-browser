# Phone remote

Phone remote (branch `feat/phone-remote`; design and threat
model in [`remote.md`](../../remote.md)). A server on the Network framework,
on only while Settings > Phone Remote is on and the app is in front; a QR
code with the pairing secret in its fragment; every message sealed with
`nacl.secretbox` (tweetnacl-js 1.0.3 in the panel, a Swift port of
TweetNaCl's secretbox on the TV, checked against NaCl's vector and boxes
from the vendored `nacl.js`). Exact Host, own Origin only, no GET that
acts, per-connection challenge and counter against replays, rate limits,
Forget Paired Phones. The panel: trackpad (frame-batched moves that keep
their fraction, tap, double tap, two-finger scroll), Type box, the TV's
text prompt, tabs, favorites, Now Playing. Private tabs and field values
are never sent. 46 Swift tests; `scripts/remote/e2e.mts` passed 26/26 in
the simulator and 26/26 on the Apple TV (2026-11-07), and a Mac browser
paired over the LAN. tvOS showed its local-network prompt once; inbound
connections worked before it was answered ([`remote.md`](../../remote.md#local-network-access)).
