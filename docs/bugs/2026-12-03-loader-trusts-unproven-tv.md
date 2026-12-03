# The public loader takes certificates and a credential from a TV that proved nothing

Status: fixed (750fcda5)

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

## The ways to fix it, compared (2026-12-04)

The same four questions as the
[design note](../design/2026-11-16-loader-transport-security.md#how-to-compare):
which attacker it stops and what it leaves, the cost at pairing, the code
it adds, and what Safari must do.

| Option | Security | Cost at pairing | Complexity | Safari |
| --- | --- | --- | --- | --- |
| **A. The TV proves the pairing's key in its hello** (the suggestion above): an HMAC under the proof key over its own label, the session's challenge, a nonce the phone sends with its proof, and the hashes it names. The loader opens, stores hashes and takes `certs` only after it checks, and reads nothing else before. | A host without the secret opens nothing, stores nothing and replaces nothing. Leaves: a refusal cannot be proved (a TV that removed the phone has nothing to prove with), and for a first pairing the proof shows only that the TV knows the link's code, which the link's author does. | None: one field each way | Small: one HMAC on each side, with the key both already hold | WebCrypto HMAC in a secure context, where the transport runs |
| **B. A TV identity key**: a long-term Ed25519 key on the TV, its public half in the QR code and in each record, signing the hello and every refusal. HomeKit's pair-verify and Cast's device authentication work this way. | All of A, and signed refusals: a fake TV could not make a page forget its pairing, and a phone could still tell the real TV after the TV removed it. | The QR code and the link grow by 43 characters | Larger: a key in the TV's keychain kept across launches, profiles and restores; a new link field and record field; signing on the TV, Ed25519 in the loader | Ed25519 in WebCrypto (Safari 17 and later) |
| **C. Stricter pins only**: no link ever changes an enrolled record's hashes; only the TV's `certs` do. | Stops a link adding a fake's hash to a record. A phone away for more than twenty days holds two expired hashes and must take the link's, so the fake still reaches it, and an unproven hello still opens. | A phone away for long could only pair anew | Small | Nothing new |
| **D. Leave it until the loader is hosted** | The scenario above stays, documented. | None | None | n/a |

The phone's nonce is not strictly needed: the challenge is fresh, and a
hello made for another session would have to be read through TLS. With
it, the TV's proof is fresh for the phone by construction, not by that
argument, for one field.

**Chosen: A**, with the rules for what the TV cannot prove:

- the loader reads only `challenge`, `hello` and `close` before the
  hello's MAC checks out (`PRE_PROOF`; the design note lists what each
  may do);
- a page that holds a credential never enrols again and takes no
  `enrolled` its session did not ask for;
- on 4401 it tries the code it kept from a scan only when a TV that
  proved the key sent its hashes in the last ten days. With hashes from a
  link the refusal may be the link's author, and the code theirs: the
  suggestion above allowed this retry, which let a fake TV swap a paired
  page to the attacker's code with one unproven 4401;
- 4403, 4410 and 4429 answer a code, never a credential, so a paired page
  keeps its pairing on them;
- a link that names the held TV's address on another port is that TV
  (`heldFor`): it keeps the credential and the hashes. Before, it made a
  second, empty record that the page opened next, so the fake TV that
  wrote the link could pair the page to itself without a question.

**Runner-up: B.** It is the stronger design and the one to revisit if a
fake refusal matters once the loader is hosted. What A leaves is a fake
TV's 4401 making a page whose hashes came from a link forget its pairing,
which costs the owner a scan. A stays the session's proof under B; B adds
a signature.

**The first pairing.** Before a credential exists the TV can prove only
the secret the page holds: the link's code. The real QR code's author is
the TV; a crafted link's is the attacker, who proves it as easily. So a
page that holds nothing still pairs with the TV its link names, as before
(the design note accepts this, "agrees to pair"). What changed is that a
page that holds the TV, on any port, is no longer such a page.

**Versioning.** No new protocol version. The proof gained `nonce` and the
hello gained `mac`. The TV refuses a proof without the nonce (4401) and the
loader refuses a hello without the MAC. The app is unreleased and no
public loader was published, so no phone runs a secure loader of another
build: the TV's own copy, the one in use, talks over the WebSocket, which
did not change, and is always the TV's build.

**A phone with a record from before.** Its credential works as it was. Its
`certsAt` is not read any more (the field is now `provenAt`), because a
host that proved nothing could have set it. The record counts as stale:
the next scan's hashes replace its own, and its next session must meet the
TV's proof before anything is stored. A public loader cached from before
(its service worker) would send a proof without the nonce, get 4401 and
forget its pairing; none was ever published.

## Tests

Each fails on `main` (`f3153c34`) and passes with the fix. For the fake
TV that was run, not assumed: `loader-fake-tv.test.mts` against `main`'s
`loader.ts` failed 8 of its 9 tests (the fresh-record control passed),
and the four e2e-secure scenarios against `main`'s built page in WebKit
(the same fake, run outside the suite) took the fake three times: the
page asked for the panel, stored the fake's hashes, and with `enrolled`
kept the fake's credential. The Swift tests and the new pairing tests
fail on `main` because what they call does not exist there.

- `scripts/remote/loader-fake-tv.test.mts` runs the real `loader.ts` under
  Bun against a fake TV (`fake-tv.mts`, `fake-tv-run.mts`). On `main` a
  hello without the proof, with a proof from another secret, or before
  any challenge made the loader ask for the panel; a fake hello with
  `enrol` and an `enrolled` replaced the credential (`enrol` was sent); a
  TV that knows the key could make a paired page enrol again; a 4401 on a
  record with hashes from a link made the loader connect again with the
  link's code; and a `certs` before the proof stored the fake's hashes.
  The two positive controls (a TV that proves the key opens; a 4401 from a
  TV whose hashes are proven tries the scanned code) show the harness sees
  a take.
- `e2e-secure.mts`, "a fake TV": the same fake injected into the built
  page in WebKit (`wk-page.swift --script`), with no proof, a wrong proof,
  and `enrol` plus `enrolled` on a paired page, and a positive control.
  Its probe now checks that the real TV's hello proves the key.
- `SecureAuthTests`: the TV's MAC over the same vector as
  `loader-pairing.test.mts` (computed with Node's crypto for both), the
  nonce required, a separate label.
- `loader-pairing.test.mts`: `isTVProof`, `heldFor`, and `PRE_PROOF`
  staying `challenge`, `hello`, `close`. `RemoteLoaderTests` checks that
  the loader consults `PRE_PROOF` and checks the MAC before it opens.

[`link-rules.mts`](../research/2026-12-03-security-review-checks/link-rules.mts)
after the fix: check 5 pins the TV's hashes. Its records say `certsAt`,
which is not read any more, so they count as stale: check 1 still narrows
such a record, while a record a TV proved keeps both hashes
(`loader-pairing.test.mts`). Check 6 still says another port asks nothing,
since that link is now the same TV (`heldFor`), which the script does not
call.
