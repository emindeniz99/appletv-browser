# A scriptlet emptied every inline script with an "x" in it

Status: fixed (3a85aa5)

On a site (simulator, lists ready, Web Inspector), the page stayed blurred
with no age dialog: of its 65 inline scripts, 38 were emptied, and none of
the 65 contained an "x". uBlock filters has a rule for the site,
`+js(rmnt, script, /\/interstitial\?|\\x/)`, meant to empty a script that
contains a literal backslash-x. It reached the page as `/\/interstitial\?|\x/`,
where `\x` means a plain "x", and remove-node-text emptied every script with
one, the one that builds the dialog among them.

Cause: two places in the vendored SafariConverterLib (audit finding 16).
`ScriptletParser` turned `\\` inside a quoted argument into `\`; AdGuard's
own parser removes a backslash only before the argument's own quote. And the
converter's rewrite of uBO rules split on `", "` and put each piece in
double quotes as it was; uBO splits on unescaped commas, reads `\,` as a
comma and keeps every other backslash. Upstream still has both in 4.3.4 and on
`master`, though 4.3.4 repaired the rules that were dropped over a quote
([checked 2027-01-02](../research/2027-01-02-upstream-reports.md),
[reported as issue 128](https://github.com/AdguardTeam/SafariConverterLib/issues/128)).

Fixed in the commit that adds `ScriptletArgumentTests`: the parser keeps
`\\`, and the uBO rewrite reads arguments as uBO does and quotes them for
the parser. The test takes rules with `\\`, `\"`, `\'`, `\/` and `\,` in
both syntaxes through the whole pipeline to the arguments the scriptlet
function receives; all six cases fail with the vendored files as they were.
On `/scriptlet-escapes` with the site's rule for 127.0.0.1
(`-WBTestAdvancedRules`, simulator, Release): before, `plain=emptied
escape=emptied`; after, `plain=ran escape=emptied`; without the rule, both
ran.

Scan of the six groups' input (2026-11-08 lists): 776 scriptlet rules have
a backslash in an argument (382 uBO, 394 AdGuard syntax). 149 now reach the
scriptlet with other arguments:

- 73 uBO rules were dropped before (a `"` inside an argument broke the
  rewrite) and now apply;
- 17 keep a double backslash (12 uBO, 5 AdGuard syntax), the bug above;
- 51 uBO rules with `\,` now get a comma instead of `\,`;
- 8 others, such as `/x/g,_` now split into two arguments as uBO splits it,
  and `\"` in a uBO argument keeping its backslash (in a regular expression
  `\"` and `"` match the same).

Two rules are still dropped, as before: one whose domain part is a regular
expression (the rewrite takes the first `(` of the whole line) and a generic
one with exceptions.

For the next rule that is too broad for a page, whatever the cause, the
advanced rule guard ([`engine.md`](../engine.md#the-advanced-rule-guard))
stops a remove-node-text rule that empties more than 30% of a page's inline
scripts, or a hiding rule that takes out an element over half the screen
and leaves the page scroll-locked or blurred, on that site, and reloads the
page once without it. With the old parser it would have caught this one:
on `/rule-guard` the same kind of rule emptied 10 of 11 scripts and was
stopped.
