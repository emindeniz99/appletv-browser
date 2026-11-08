# One hiding rule WebKit could not parse took up to 249 others with it

Status: fixed (b519419)

Found by the rule comparison (`mise run rule-compare`,
[`testing.md`](../testing.md#comparing-the-conversion-with-ubos-and-adguards-reading)),
not on a page. The converter sends an element hiding rule (`##`) to WebKit's
JSON unless it sees an Extended CSS operator at the top of the selector, and
it joins up to 250 hiding selectors of the same sites into one JSON rule.
WebKit drops a `css-display-none` rule whose selector list does not parse,
with every selector in it (WebCore's `ContentExtensionParser.cpp`: "Skip
rules with invalid selectors"). On the 2026-11-08 lists 344 selectors WebKit
rejects went into the JSON: uBO-only operators (`:remove-attr()`, `:others()`,
`:remove-class()`, `:matches-path()`, `:shadow()`, `:watch-attr()`), uBO's
HTML filters (`##^script:has-text(…)`), Extended CSS operators nested in
`:has()`, a `:has()` inside a `:has()`, and EasyList's `##selector { style }`
rules. WebKit skipped 313 JSON rules (229 in `ads`, 14 to 24 in each other
group), and 520 valid selectors of other rules went with them.

Cause: ours, in what reaches the converter. Fixed in `b519419`
(`ConverterInput.hidingRule`): before conversion, a hiding rule with an
Extended CSS operator anywhere, or a nested `:has()`, gets the Extended CSS
marker (`#?#`); `##selector { style }` becomes a CSS rule (`#$#`, or `#$?#`
for `remove: true`), as uBO reads it; a rule with an operator only uBO has,
or uBO's HTML filtering, is dropped, since neither WebKit nor Extended CSS
can apply it. The comparison then finds no JSON rule WebKit skips in any
group. `SafariListConverterTests` takes such rules through the converter and
fails without the change. The EasyList style rules (39 `#$#`, 3 `#$?#` with
`remove: true`) now apply as uBO applies them.
