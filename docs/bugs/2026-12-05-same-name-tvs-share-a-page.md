# Two TVs with the same name in different homes share one phone page

Status: open

Found on 2026-12-05 while writing
[`design/2026-12-05-public-loader-and-the-pin.md`](../design/2026-12-05-public-loader-and-the-pin.md).
Read from the code (`loader.ts`, `pairing.ts`); not run on two TVs.

## What happens

In Home mode the QR code opens the TV's own page at
`http://<name>:47801/`, where the name is the TV's `.local` name, or its
IPv4 address when no name resolves (`remote.md`, The TV's `.local` name).
The phone's browser keys storage by origin: scheme, host and port. Two
Apple TVs in different homes with the same name, or the same private
address, on the default port, therefore give the phone one origin and one
`localStorage`. Room names such as Living Room repeat across homes, and
addresses such as 192.168.1.20 repeat even more often.

Say the phone is paired with the TV at home, `living-room.local`, and its
owner scans a TV with the same name at a friend's place.

- **With the official app on the other TV**, the phone loses its home
  pairing. The page opens with the home TV's record in storage, and
  `heldFor` matches records by host alone, so the link counts as the same
  TV: no "Pair with another TV?" question. `fromLink` keeps the home
  credential and holds the new code beside it. The home credential's token
  goes to the other TV, which answers 4401; the loader then enrols with the
  code (`refused` in `loader.ts`) and saves the new credential over the
  home one. Back home, the home TV refuses that credential with 4401, the
  page forgets it and asks for a scan, and the TV keeps a stale row in
  Paired Phones. The token alone opens nothing on the home TV: Home mode
  seals every message with the key, and the secure transport needs the
  proof.
- **With a changed build on the other TV**, its page runs in the same
  origin and reads `tvremote.v1.pairings`, home credential included.
  Whoever holds it can drive the home TV from the home network until the
  phone is removed there.

This differs from the accepted Home-mode risk
([`2026-11-16-home-mode-mdns-spoof.md`](2026-11-16-home-mode-mdns-spoof.md)):
that one needs an attacker on the owner's network. This one needs only a
TV with the same name or address that the phone visits elsewhere.

Shared (off) keeps every TV in the public loader's one origin by design,
and the pin, or later the sandboxed frame, guards that. It keys records
the same way, though: a record proven in the last ten days keeps the home
TV's certificate hashes, so the phone cannot connect to the other TV at
all until they are older (`fromLink`, `isFresh`).

## Fixes to choose from (not decided)

1. **A port per TV.** The TV picks a random port once (say from 49152 to
   65535), keeps it, and serves its page there. Different ports make
   different origins, which fixes both bullets above. A collision then
   needs the same name and the same port. The cost: every phone pairs once
   more, and a TV whose port is taken moves to another port, which is a
   new origin and one more pairing.
2. **A TV identity in the record.** The link carries a TV id (random, kept
   on the TV), and `heldFor` matches host and id, so a same-named TV counts
   as another TV and gets its own record. This fixes the lost pairing, not
   the changed build: the page is still one origin.
3. **Accept it**, and say in `remote.md` that Home is for the owner's own
   network.

The agent's pick is 1: it is the only one that also closes the changed
build's path, and the app is pre-release, so one more pairing costs
little.
