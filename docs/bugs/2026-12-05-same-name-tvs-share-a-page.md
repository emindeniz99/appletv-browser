# Two TVs with the same name in different homes share one phone page

Status: fixed (71c6c72d)

Found on 2026-12-05 while writing
[`design/2026-12-05-public-loader-and-the-pin.md`](../design/2026-12-05-public-loader-and-the-pin.md).
Read from the code (`loader.ts`, `pairing.ts`); not run on two TVs.

## What happens

Before the fix, in Home mode the QR code opened the TV's own page at
`http://<name>:47801/` on every TV, where the name is the TV's `.local` name, or its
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

## Decision

Coordinator, approved by the owner on 2026-12-05: **a port per TV**,
fixed for Home in 71c6c72d. Shared's form of the bug moved to the plan for
the day Shared is turned on
([`design/2026-12-05-public-loader-and-the-pin.md`](../design/2026-12-05-public-loader-and-the-pin.md),
step 2).

At the server's first start each TV draws a base from 20000 to 44997 and
keeps it in the Keychain, as the item "port" beside "phones", with the
same service and accessibility, so it lives and dies with the pairings it
serves. The TV listens on the base, the base + 1 or the base + 2, the
first one free, over TCP and UDP, as it did on 47801 to 47803. Different
ports make different origins on the phone, which fixes both bullets
above. `RemotePorts.choose` in BrowserRemote decides each launch, in this
order:

1. A launch base (`-WBRemotePortBase`, never in a distribution build)
   wins and stores nothing.
2. A test launch (`-WBPhoneRemoteSecret`) keeps 47801 to 47803 and stores
   nothing. Such a launch reads and writes no stored pairing already, and
   `wb -- launch --device`, `e2e -- --device` and `install.sh --agent`
   look for the app there.
3. Otherwise the stored base.
4. With none stored, a new base, drawn and stored. A TV updated from a
   build that used 47801 forgets every phone once, first: their
   credentials sit in the shared 47801 origin on every paired phone, where
   a same-named TV can still read them, and the phones must scan again
   anyway, because the new port is a new origin with empty storage. The
   app forgets the phones before it stores the base, so a kill between
   the two cannot leave old credentials alive behind a stored base.

Why the range:

- Below 49152 to 65535, where Darwin picks the source ports of outgoing
  connections. A busy outgoing socket must not push the TV off its port,
  since a new port is a new origin and every phone would pair again. The
  first draft of this file proposed that range; this is why it moved.
- Above the Apple TV's own service ports (3689, 5000, 7000, 7100) and
  every port the Fetch standard blocks (the highest is 10080).
- Clear of the old 47801 to 47803 and of every test range: the pool's
  bases from 47811, and 48000 to 48992 derived from a simulator's UDID.

`RemotePortsTests` holds every port of the range to those rules, and
checks that a stored base is reused, that an updated TV forgets its
phones once and a fresh one forgets nothing, and that a launch base or a
test launch stores and forgets nothing.

What users see: phones paired before this release scan the TV's code
once more, and the Open on TV Shortcut, which keeps the TV's address with
its port, must be added again.

### Rejected

- **A TV id in the record.** It fixes the lost pairing, but a changed
  build on the other TV still reads the home credential: the page is
  still one origin.
- **A random mDNS host name per TV.** It needs `dns_sd` host records on
  tvOS, kept in step with every address change, and the IPv4 fallback
  would still differ only by port.
- **Accepting it.** Room names and private addresses repeat across homes
  too often, and the changed-build path hands over a credential.

### What is left

- Two same-named TVs, or two with the same address, still share an
  origin when they also drew the same base: about 1 in 25000.
- A changed build that copies the home TV's name or address on purpose
  can listen on every port of the range and frame each one until it lands
  on the home TV's origin, about 25000 tries. Even then the credential
  works only from the owner's own network.
- Shared keeps every TV in the public loader's one origin, so its form of
  this bug stays open. Records match by host alone (`heldFor`,
  `isAnotherTV` and `fromLink` in `Packages/BrowserCore/Loader/src/pairing.ts`),
  and they must match host and port, or a TV id, before Shared is turned
  on.
- Not yet seen on a real Apple TV: the update path (phones forgotten, a
  base kept across launches) is item 84 of the
  [device checklist](../device-checklist.md).
