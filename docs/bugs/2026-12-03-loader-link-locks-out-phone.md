# A crafted link can lock a paired phone out of its TV, or make it forget the pairing

Status: fixed (750fcda5)

Found on 2026-12-03 by the security review of everything since `603f6ef`
([audit](../audits/2026-12-03-review-since-1116.md), L1), low. Line
numbers are main `00282b28`. The public loader is off in every build
today (`Config/App.xcconfig:8`).

## Locked out for up to ten days

While the TV confirmed a phone's certificate hashes in the last ten days,
a link "may only narrow them" (`Packages/BrowserCore/Loader/src/pairing.ts:82-84`).
The TV shows the certificate in use; the phone holds that one and the
next.

Someone who saw the TV's code once (it carries both hashes) sends the
owner a loader link for the TV with the next hash alone. The page then
pins the next certificate only. The TV keeps showing the one in use until
its ten days end, so the connection fails, and the page says to scan the
code again. The scan changes nothing: the real code shares only the next
hash with what the page holds, so the page stays narrowed (checks 1 and 2
of [`link-rules.mts`](../research/2026-12-03-security-review-checks/link-rules.mts),
run). `loader-pairing.test.mts` tests the narrowing, and no test scans the
real code after it.

## Pairing forgotten

A record older than ten days takes the link's hashes, however many
(`loader.ts:189`, check 4). The TV takes a proof that names more than four
hashes for a wrong proof
(`Packages/BrowserCore/Sources/BrowserRemote/SecureAuth.swift:27`, `:81`)
and answers 4401 (`RemoteServer.swift:1288-1291`), the code that makes a
loader forget its pairing.

A link for the TV with five hashes, one of them the TV's (any device that
connects to the TV's port reads the certificate in use), makes the phone
connect to the real TV, send five hashes, and get 4401. The loader tries
the link's code, gets 4401 again and deletes the pairing
(`loader.ts:1037-1045`). The phone must pair again. Read from the code.

## Suggested fix (small)

- A fresh record keeps its hashes whatever the link names. Narrowing
  protects nothing the proof does not.
- The loader keeps at most `SecureAuth.maxPinned` hashes from a link.
- The TV answers 4409 to a proof with too many hashes: the pairing may be
  right, as for a foreign hash.
- A test scans the real code after each crafted link.

## The fix (2026-12-04)

The suggestion above, with M2's fix
([`2026-12-03-loader-trusts-unproven-tv.md`](2026-12-03-loader-trusts-unproven-tv.md))
underneath it:

- While a TV that proved the key sent the hashes in the last ten days
  (`provenAt`), a link changes none of them, neither narrows nor adds
  (`fromLink`). Narrowing protected nothing the proofs do not, and only
  a TV that proved itself sets `provenAt` now.
- A link gives at most four hashes (`MAX_PINNED`), a first pairing's too,
  and so does a hello.
- The TV reads a proof that names up to sixteen hashes, and a right one
  over more than four is a foreign certificate: 4409, and the loader
  keeps the pairing. Before, any count over four was a wrong proof, 4401.
- On 4401 the loader tries the code it kept from a scan only for a record
  whose hashes a TV that proved the key sent; otherwise it forgets the
  pairing and asks for a scan. So a five-hash link no longer ends in two
  refusals and a forgotten pairing.

Tests: `loader-pairing.test.mts` scans the real code after each crafted
link (the next hash alone, a foreign one, five hashes, another port) on a
fresh and on a stale record, and checks that the page ends pinned to the
TV with its credential. `SecureAuthTests.tooManyPins` checks the 4409.
Checks 1, 2 and 4 of
[`link-rules.mts`](../research/2026-12-03-security-review-checks/link-rules.mts)
after the fix: the real code brings both hashes back, and five become
four. Check 1 still narrows its record because the script's record says
`certsAt`, which counts as stale now.
