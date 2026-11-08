# Rule comparison and site smoke corpus

Rule comparison and site smoke corpus (2026-11-08, branch
`feat/rule-compare`; `c5a8192`, `b519419`, `c75f85c`; details in
[`testing.md`](../../testing.md#comparing-the-conversion-with-ubos-and-adguards-reading)).
`mise run rule-compare` holds what the pipeline makes of every rule of
the built groups (scriptlet names and arguments, selectors, domains,
network options, and the JSON's selectors against WebKit's own parser)
against a reference reader written from uBO's and AdGuard's parsers, and
fails on a difference its baseline does not accept; with the old
backslash bug put back it failed on 23 rules. It found that 344 hiding
selectors WebKit rejects made WebKit skip 313 JSON rules and 520 valid
selectors with them (fixed, [`2026-11-08-hiding-rule-parse-failure.md`](../../bugs/2026-11-08-hiding-rule-parse-failure.md)), and that 8 scriptlet
exceptions written with another alias turn nothing off (open).
`mise run smoke` opens 20 mainstream sites in a simulator with blocking
on and off and checks each loads, scrolls and is not locked, blurred or
covered, with the scriptlets it got and any guard firing.
