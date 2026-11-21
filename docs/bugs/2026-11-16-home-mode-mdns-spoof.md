# A device on the home network can answer for the TV's `.local` name

Status: closed

Found by the pre-public security scan (M8, MEDIUM) and checked again on
2026-11-16 while fixing the public loader
([`design/2026-11-16-loader-transport-security.md`](../design/2026-11-16-loader-transport-security.md)).

In Home mode the QR code opens the TV's own copy of the loader at
`http://<tv-name>.local:47801/` once the TV has found a `.local` name that
resolves to its own address (`PhoneRemote.refreshAddress`, `localName`
before the IPv4 address). The page and its storage belong to that origin.
Any device on the same network can answer the phone's mDNS query for the
name before the TV does, serve its own page at that origin, and read the
credential the phone keeps there. It then drives the browser as that phone
until the phone is removed on the TV.

Why it is still open: it is the active attacker on the LAN that Home mode
already accepts ([`remote.md`](../remote.md#threat-model), Accepted for a
home LAN). The other way to name the TV, its IPv4 address, is open to the
same attacker through ARP, and adds the risk that the router gives the
address to another device later; it would also lose the phone's pairing
whenever the TV's address changes. Neither choice closes the gap; Shared
(the public loader over the pinned secure transport) does, and since
2026-11-16 Shared is safe to turn on.

What would close it for Home mode: nothing the page can do, since the page
itself comes from whoever answered. The decision left for the owner is
only which of the two LAN risks to prefer (the name, today, or the
address), or to recommend Shared on networks the owner does not control.

## Decision (owner, 2026-11-21)

Home mode keeps the TV's `.local` name, and this stays the risk Home mode
accepts on a home network. The IPv4 address has the same attacker and
loses the pairing whenever the TV's address changes. On a network the
owner does not control, Shared closes it
([`remote.md`](../remote.md), the table of the two choices); Shared waits
for the loader's hosting, which comes after the app's name.
