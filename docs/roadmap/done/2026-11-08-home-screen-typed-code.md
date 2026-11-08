# Home Screen and a typed code

Home Screen and a typed code (branch `feat/remote-home-screen`, owner's
report of 2026-11-08: the Home Screen copy of the page opened "Not
paired"; [`remote.md`](../../remote.md#add-to-home-screen), `0f20359`):
- Add to Home Screen: a paired page asks the TV for a one-time transfer
  secret (ten minutes), which goes in its address only while the user
  adds the page; the Home Screen copy pairs with it as a phone of its
  own. The address never holds a phone's credential.
- A typed code: the QR code as seven characters under it; a phone that
  types it waits for "Allow a new phone?" on the TV with a number both
  show; Deny or 60 s refuse it. Guesses are held by the per-address
  lockout and a TV-wide budget (the math in remote.md). On the TV's own
  page the credential comes back sealed to an X25519 key of the page.
- 141 BrowserRemote tests (893 in the package): the short code, the
  typed-code request with Allow, Deny, the timeout and one at a time,
  the sealed credential, the TV-wide guess budget, and transfer secrets
  (once, expiry, only from a phone); loader source checks (no
  credential in the address, no manifest); UI tests for the typed code
  (the TV's question, focus on Deny, Allow pairs) and the paired-phone
  list; `scripts/remote/e2e.mts` 65/65 and `e2e-secure.mts` 30/30 in
  the simulator (Add to Home Screen with empty storage, the typed code
  with Allow and Deny); the Release build for tvOS builds. Not checked
  on an iPhone (what Add to Home Screen saves as the start address) or
  the Apple TV.
