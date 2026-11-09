# C17: header checks (redirect, `Origin` on a 403)

Area: Video. Row C17 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

The redirect half is done (2026-11-09): no `Origin` on media requests, and
no Referer after a redirect to another host
([`2026-11-09-playback-hardening.md`](../done/2026-11-09-playback-hardening.md)).
`Origin` sent only as a retry after a 403 is not built: the rule now is
never to send it.
