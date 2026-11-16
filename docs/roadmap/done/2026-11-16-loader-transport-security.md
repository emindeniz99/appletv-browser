# The public loader's two transport findings fixed

The phone remote's public HTTPS loader stayed off because the pre-public
security scan left two HIGH findings on it (S5, S6) and one MEDIUM (M8).
Done on `fix/loader-transport`. The threat model and the comparison of
fixes: [`design/2026-11-16-loader-transport-security.md`](../../design/2026-11-16-loader-transport-security.md).
`PHONE_REMOTE_LOADER_URL` is still empty: hosting is the owner's choice.

- **S5, fixed.** The secure transport opened a session for the bearer
  token, which Home mode sends in the clear. Now the token only names the
  secret; the TV sends a one-time challenge and the phone answers with
  HMAC-SHA-256 under a key from its secret, over the challenge and the
  certificate hashes it pinned (`SecureAuth`). The token alone gets 4401;
  a right proof over a hash that is not the TV's gets 4409, which stops a
  fake TV relaying the challenge. The TV keeps the hashes of its last
  eight certificates (`certificate-history` in the Keychain).
- **S6, fixed.** The loader is built with the SHA-512 of the panel and
  runs no other on the secure transport. Links may only name a TV on the
  local network; a link cannot add a certificate hash to a known TV whose
  hashes are fresh; a link to a new TV while the page holds another asks
  "Pair with another TV?".
- **M8, open by choice.** Home mode's `.local` name can be answered by
  another device, as its IPv4 address can be taken with ARP; both are
  the LAN attacker Home accepts, and Shared closes it
  ([bug](../../bugs/2026-11-16-home-mode-mdns-spoof.md)).
- **Hosting requirement.** The loader needs an origin of its own: a
  GitHub Pages project site shares its origin, and so every pairing, with
  the owner's other project sites (`remote.md`, This Network).
- **Close second choices**, should the owner prefer them: per-phone key
  pairs (WebAuthn style) instead of the HMAC proof, which also limits a
  script in the loader's origin; and a signed panel instead of a pinned
  one, which would end the need to publish the loader with every panel
  change.

- **Found on the way:** a secure refusal sent after an earlier message
  never reached the loader, which retried instead; the TV now ends the
  stream half a second after the refusal
  ([bug](../../bugs/2026-11-16-secure-refusal-code-lost.md)).

Commits: `fde86c0` (design note), `9025dd8` (the fix and its tests),
`78b343d` (docs), `30740cf` (the refusal's timing), `6cd2f91` (its bug
file).

Not verified: the Apple TV and a real iPhone. The secure transport ran
between a tvOS 27.2 simulator and WKWebView on the Mac (`e2e-secure`).
