# C59: a typed pairing code a new user can finish typing

Area: Phone remote. From the new-user walkthrough
([`research/2026-12-17-new-user-walkthrough.md`](../../research/2026-12-17-new-user-walkthrough.md),
finding 4); no row in the comparison's candidates table.

Done on 2026-12-18 ([`2026-12-18-typed-pairing-code.md`](../done/2026-12-18-typed-pairing-code.md)).

**What tripped.** With no camera, the walkthrough paired with the typed
code. Reading the code on the TV, opening the TV's address in the
phone's Safari and typing the code took a little over a minute, and the
phone answered "That code is not right or no longer valid". The code
rotates every minute and the old one pairs for 15 s more
([`remote.md`](../../remote.md#the-one-time-code)); the TV shows no
countdown. The second try, typed within seconds, worked.

Two more things on the Pair a Phone screen made it harder:

- "Or type EBS-465V" does not say where to type it. The phone's page
  says "Or type the code shown under it on the TV", but you only get
  there by opening the grey address on the TV, and nothing on the TV says
  to open it on the phone.
- The address itself changed while the screen was open, from the IP
  address to the TV's `.local` name, a few seconds in.

**Why the rotation can relax for the typed code.** The one-minute
rotation is there so a photo of an idle screen stops working (owner,
2026-11-08). A typed code never pairs on its own: the TV asks "Allow a
new phone?" with a number, Deny first. A photo of the code still needs
someone at the TV to press Allow, the same protection the QR code
lacks.

**Options.**

- Keep the typed code for 3 minutes, or until it is used, while the QR
  code keeps rotating every minute.
- Rotate as now, but stop rotating while a phone holds the "Not paired"
  page open on the TV's address.
- A line on the TV: "No camera? Open <address> on your phone and type
  this code."

Effort S. Risk low for the line; the lifetime change touches
`CodeSchedule` and its tests, and the guessing budget in
[`remote.md`](../../remote.md#the-typed-code) would need its numbers redone.

## How long a new user needs

The walkthrough's agent took a little over a minute from reading the code
on the TV to sending it from the phone: open Safari, type the TV's
address, wait for the page, type seven characters. A person doing it for
the first time is slower at the address (`http://<name>.local:<port>`, about
30 characters with a colon and a port). Reading the code again at the field
takes about 20 to 30 s to type and send.

Under the old schedule a code paired for 15 to 75 s after it was read (the
rest of its minute plus the grace), depending on when in its minute it
was read. Reading times spread evenly over the minute:

| Needs after reading | Old: fails | New: fails |
| --- | --- | --- |
| 30 s (reads it again at the field) | 25% | 0 |
| 70 s (reads it once, first) | 92% | 0 |
| 150 s | always | 17% |

New: at least 120 s after any reading, up to 300 s
(`CodeScheduleTests` checks the 120 s at every second of a rotation).

## Approaches compared

| | A: own secret, longer schedule | B: longer grace for the typed form | C: no rotation while a page waits | D: the line only |
| --- | --- | --- | --- | --- |
| Window after reading | 120 to 300 s | 60 to 120 s at most, as the next rotation drops the old grace | open-ended | 15 to 75 s |
| QR code's 1-minute rule | kept | kept | broken: anyone on the network keeps a page open and freezes it | kept |
| Codes that pair at once | 2 typed (2 of every 3 min) and 2 QR | 3 or more typed, unless the grace stays under a minute | 1 | 2 |
| What it needs | a second secret in `RemoteKeys`, its own holders and schedule | a list of grace codes, each with two end times | a new unauthenticated "page open" signal from the loader | a string |
| Display | the typed code stays still for 3 min | changes every minute under the reader | still | changes every minute |

Chosen: **A, with D's line** ("No camera? Open http://<host>:<port> in
your phone's browser and type the code."). B fails the 70 s user whenever
the grace stays below the rotation, and above it the number of open codes
grows with each rotation. C hands a lever over the QR code's rotation to
anyone who can load a page. D alone leaves the timing as it was.
Runner-up: B with a 60 s grace, if a second secret is judged too much.

What changed for security ([`remote.md`](../../remote.md#the-typed-code),
Threat model): a typed code pairs for up to 5 minutes, not about 3, so the
TV-wide budget allows 120 guesses in its life instead of 80 (about 4.4 ×
10^-9 against 3 × 10^-9 per code), and a photo of it works for 5 minutes.
It stays single-use, the attempt limits are the same, and a right code
still only asks "Allow a new phone?" on the TV, Deny first. The QR code
keeps its minute.

Not changed: the address under the code still moves from the IP address
to the `.local` name when the name resolves; both reach the TV.
