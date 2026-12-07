# A LAN device name with a port, or an IPv6 address, goes to the search engine

Status: open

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
