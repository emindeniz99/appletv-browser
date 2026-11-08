# A scriptlet exception written with another alias turns nothing off

Status: open

Found by the rule comparison ([`testing.md`](../testing.md#comparing-the-conversion-with-ubos-and-adguards-reading)),
not on a page. uBO and AdGuard match a scriptlet exception to its rule by the
scriptlet and its arguments, whatever name either uses. The engine matches
them by text (`RuleFactory.filterOutExceptions`, keyed on the rule's
content), and the converter keeps each rule's own alias: an exception
written `site.example#@#+js(set, Object.prototype.x, undefined)` becomes
`//scriptlet("ubo-set", …)`, while the rule it should turn off, written
`+js(set-constant, …)`, becomes `//scriptlet("ubo-set-constant", …)`, so the
scriptlet still runs on that site. 8 exceptions in `ads` on the 2026-11-08
lists, on 7 sites (`set`/`set-constant`, `aopr`, `acis`, `google-ima` and
`prevent-fetch` aliases). Open: the
fix is to match exceptions by the library's canonical name (the comparison's
`canonical()` does that) where the engine applies them, or to write every
uBO alias as its canonical name in the rewrite.
