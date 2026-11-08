# Paired phones, one at a time

Paired phones, one at a time (branch `feat/remote-devices`, owner's
request of 2026-11-08: "list the devices; I don't want to forget all of
them at once"; [`remote.md`](../../remote.md#paired-phones), `e210fa0`):
- Loader protocol v2: the code's secret only enrols a phone, which gets
  a credential of its own and connects with it from then on, over
  either transport. v1 loaders are refused; v1 codes and pairings
  stored on a phone still enrol. A token the TV does not know gets a
  WebSocket closed with 4401, so a removed phone forgets its pairing.
  At most 8 phones (4429 past that).
- Settings > Phone Remote lists the phones (the name the phone sends,
  such as "iPhone · Safari", Connected or last seen, the transport, when
  paired); Remove asks first and revokes that phone only, and replaces
  the code; Forget All Phones revokes them all. Credentials in the
  Keychain, the list in a 2 KB share of the defaults budget (the
  settings room went from 16 to 14 KB).
- 116 BrowserRemote tests (839 in the package); the new UI test pairs
  two phones, removes one and checks the TV still accepts the other;
  `scripts/remote/e2e.mts` 60/60 and `e2e-secure.mts` 18/18 in the
  simulator (enrolment over the WebSocket and WebTransport); the
  Release build for tvOS builds. Not checked on the Apple TV, nor the
  removal of a phone that uses the secure transport end to end (the
  package tests cover the WebSocket; the secure session shares the
  revoke path).
