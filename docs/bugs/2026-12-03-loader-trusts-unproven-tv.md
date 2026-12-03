# The public loader takes certificates and a credential from a TV that proved nothing

Status: open

Found on 2026-12-03 by the security review of everything since `603f6ef`
([audit](../audits/2026-12-03-review-since-1116.md), M2), medium. Line
numbers are main `00282b28`.

**No build reaches it today:** `PHONE_REMOTE_LOADER_URL` is empty
(`Config/App.xcconfig:8`), so the public loader is off. It belongs with the
work that turns the loader on.

## What happens

Since `9025dd87` the phone proves to the TV that it holds the pairing's
key (`SecureAuth`). The TV proves nothing to the phone. The loader takes
whoever holds a pinned certificate for the TV
(`Packages/BrowserCore/Loader/src/loader.ts`):

- `:360-373`: a `hello` opens the session whether or not a challenge came
  first, and a `certs` message is taken at any time.
- `:369`: the hashes either message names are stored as the TV's, with
  `certsAt` now. `pairing.ts` calls that "when the TV last sent `certs`
  over a session it authenticated".
- `:981-986`: a `hello` with `enrol` makes the page ask to enrol, also
  when it holds this TV's credential.
- `:1006-1019`: the `enrolled` answer's secret replaces the stored one.

A pinned certificate proves the TV only while the pin came from the TV. A
record the TV confirmed more than ten days ago takes its hashes from the
link (`pairing.ts:80-87`), and so does every record made before
2026-11-16, which has no `certsAt`. The design note says the proof makes
that safe. The proof protects the TV. The phone still connects.

## The scenario

Someone on the same network gets the owner to open a loader link (a QR
code, a message) that names the TV's own host and the attacker's
certificate hash, and answers at the TV's address (ARP, or mDNS for the
`.local` name). The phone has not used the remote for ten days.

1. The loader pins the attacker's hash and connects to the attacker.
2. The fake TV sends `hello` with no challenge, with its own hashes. The
   loader stores them as confirmed now.
3. For the next ten days a scan of the real TV's code changes nothing: a
   fresh record keeps its hashes when the link shares none of them
   (`fromLink`; check 5 of
   [`link-rules.mts`](../research/2026-12-03-security-review-checks/link-rules.mts)).
   The page goes to the attacker, or reaches nothing.
4. With `enrol` and `enrolled` the fake TV replaces the phone's credential
   with a secret of its own. The pairing with the real TV is gone from the
   phone.
5. The fake TV sends the panel the loader pins (every TV sends the same
   bytes) and any state it likes: a PIN pad, a text prompt. A PIN typed on
   the phone's pad, or text typed for a sign-in prompt, goes to the
   attacker.

Without a stale record: a link that names the held TV's host with another
web port makes a second record and asks nothing (`pairing.ts:91-94`,
check 6), and that record is the one the page opens next.

## What is already accepted, and what is not

[`remote.md`](../remote.md#threat-model) and the
[design note](../design/2026-11-16-loader-transport-security.md) accept
that a fake TV "can still show a page that looks like a TV to a phone that
opens its link and agrees to pair". Neither says that the fake's hashes
then count as confirmed and shut out the real code, that it can replace
the credential, or that it needs no challenge. `loader-pairing.test.mts`
and `e2e-secure.mts` cover the relay (4409) and a foreign panel; neither
has a fake TV that answers `hello`.

Read from the code. Checks 3, 5 and 6 of `link-rules.mts` ran against
`pairing.ts`; no fake TV was run against the loader.

## Suggested fix (medium)

The TV proves the key too. `hello` carries an HMAC under the proof key
over a label, the session's challenge and the hashes it names. For a
pairing it holds as enrolled the loader opens the session, stores hashes
and takes `certs` only after that MAC verifies, and ignores `enrol` and
`enrolled` unless it is trying the code it kept for a 4401. A first
pairing keeps today's rule: whoever wrote the link knows its secret.
`SecureAuthTests` and `loader-pairing.test.mts` get the vector;
`e2e-secure.mts` gets a fake TV that answers `hello`.
