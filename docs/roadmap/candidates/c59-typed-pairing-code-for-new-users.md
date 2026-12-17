# C59: a typed pairing code a new user can finish typing

Area: Phone remote. From the new-user walkthrough
([`research/2026-12-17-new-user-walkthrough.md`](../../research/2026-12-17-new-user-walkthrough.md),
finding 4); no row in the comparison's candidates table.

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
