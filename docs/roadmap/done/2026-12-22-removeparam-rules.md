# The lists' `$removeparam` rules, for pages

Built on 2026-12-22, branch `feat/removeparam-and-redirect-rules`, from the
roadmap's "From the blocker comparison (2026-11-21)". The rules are in
[`engine.md`](../../engine.md#the-lists-removeparam-rules), the numbers and
the alternatives in
[`2026-12-22-removeparam-and-redirect.md`](../../research/2026-12-22-removeparam-and-redirect.md).

## What was built

- **`RemoveParamRule`, `RemoveParamRules`, `AddressPattern`** in
  BrowserCore: a rule read or refused whole, and the set applied to an
  address with its exceptions. `TrackingParameterRemoval` runs it after
  ClearURLs' rules, only where blocking is on.
- **`BoundedRegex`**: a list's regular expression, stopped by ICU's own
  progress reports after 10 ms of processor time.
- **`CleanedClicks`**: a page that clicks itself back to the parameter gets
  it the second time. The loop was possible with ClearURLs' rules too
  ([`the bug`](../../bugs/2026-12-22-self-clicked-link-loops-without-its-parameter.md)).
- **The converter** sets the rules aside into each group's advanced rules
  (its output format is now `…-params`, so a TV converts its own groups
  again at their next new text). **My Filters** takes them, and says why a
  `$removeparam` line would do nothing.
- **`rule-compare`** counts them as applied, and fails when one is missing
  from the advanced rules.

## Not built, on the numbers

- `$redirect=` as a plain block: 61% of the 978 rules are covered already,
  and the rest are mostly video, surrogates and adblock checks. A test holds
  `$redirect-rule` to never becoming a block.
- `! Diff-Path:`: about 4 MB saved every 5 days.

## Tests

`RemoveParamRulesTests`, two in `SafariListConverterTests`, one in
`MyFiltersTests`, and two UI tests in `RemoveParamTests` on test page 61: the
loop, which fails without the guard, and Pause Blocking.

## What is left

- The TV: [`device-checklist.md`](../../device-checklist.md), item 124.
- The bundled lists carry the rules only once they are built again
  (`mise run blocklists`).
- Requests a page makes keep their parameters: WebKit gives an app no way to
  change them.
