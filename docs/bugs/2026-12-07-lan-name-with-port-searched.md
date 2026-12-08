# A LAN device name with a port, or an IPv6 address, goes to the search engine

Status: fixed (63529c9a)

Found in the audit of what came from Webby
([`2026-12-07-webby-audit-ui.md`](../research/2026-12-07-webby-audit-ui.md), M4).

## What happens

Typing `nas:5000`, `raspberrypi:8080` or `homeassistant:8123/lovelace`
searches for the text instead of opening the device's page. So does every
IPv6 address: `[::1]:8080`, `fe80::1`, `[2001:db8::1]:8080/x`.
`localhost:8080`, `192.168.1.1:8080` and `router.lan` open.

## The cause

`URLResolver.looksLikeHost` (Webby's) wants a dot and a letter-only TLD
unless the host is `localhost` or a dotted IPv4 address, and
`isIPAddress` knows only IPv4.

## Evidence

A package test printed a Google search address for each input above.

## Fix

Treat a single label followed by `:<port>` as a host and open it over
http, as `.local` names are, and a bracketed IPv6 literal as an IP
address. A bare word without a port stays a search. Add the inputs to
`URLResolverTests`.

## Fixed

`URLResolver.TypedHost` splits typed text into host, port and path once.
A single DNS label with a letter and a port from 1 to 65535 opens over
http with no https try, as `.local` names do; so does an IPv6 address,
bracketed with a port or bare without one (`fe80::1` opens as
`http://[fe80::1]`, and `fe80::1%en0` as `http://[fe80::1%25en0]`).
These stay searches: `nas`, `note:to self`, `c++:tips`, `time:10:30`,
`10:30`, `re:invent`, `std::vector`, a port of 0 or above 65535, and a
label that starts or ends with `-`. A search that happens to look like a
name with a port (`psalm:23`) fails as a host that is not found, and the
error offers a search for the typed text (`URLResolver.searchOffer`).

`URLResolverTests` holds every input above and checks that each opened
address keeps the typed host. Package tests on the Mac; not typed on the
TV or in the simulator.
