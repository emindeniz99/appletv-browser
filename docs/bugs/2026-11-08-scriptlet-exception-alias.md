# A scriptlet exception written with another alias turns nothing off

Status: fixed (a2e5bf5)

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
`prevent-fetch` aliases). One of them is in AdGuard's syntax
(`#@%#//scriptlet('ubo-acis.js', …)` for a uBO `+js(acis, …)`), so its
quotes differ as well as its name.

Fix: `SafariListConverter` writes every scriptlet call of the advanced rules
one way (`ScriptletNames`, in BrowserBlocking; the vendored code is
unchanged): the first name of its entry in the bundled
`scriptlets.corelibs.json`, with uBO's `x` read as `x.js`, and each argument
quoted as the converter quotes uBO's. A name the library lacks stays as
written, and so does a call that would not parse back to the same arguments.
The output format gained `-names`, so groups converted before are converted
again. `AdvancedRulesEngineTests` pairs each alias case and the AdGuard-syntax
one, and checks that an exception with other arguments leaves the rule on.
On the same group texts, rule-compare's cause went from 8 to 0 and left the
baseline; every other rule reads the same, except one uBO rule using
`fingerprint2` (6 copies, one per group), which now runs as
`fingerprint2.js`, as in uBO. The bundled lists carry the fix once they are
built again (`mise run blocklists`).
