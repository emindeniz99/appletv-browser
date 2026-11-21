# A page can read and remove the block lists' cosmetic CSS

Status: fixed (54f097b5, 9943e687)

Found on 2026-11-16 while going through everything the app's scripts put
into a page's DOM (docs/bugs/2026-11-16-page-sees-site-rules-style.md).

Seen in the code: the advanced rules' CSS for a page (`##` rules the
content blocker cannot hold, and `#$#` rules with a body) goes in as an
unmarked `style` element appended by a client-world script at document
start, filled with `insertRule` (`AdvancedRulesScript.clientWorld`). The
page finds it in `document.styleSheets`, reads every rule in `cssRules`,
and can remove the element or delete rules, which shows what they hid.
The header of `AdvancedBlocker.swift` says the page cannot see or undo it.

What a site learns: which cosmetic rules of the user's block lists apply
to it, so roughly which lists are on. What it can do: undo them, as an
anti-adblock script would.

Not fixed with the site rules: the same WebKit user style sheets
(`PageStyleSheet`, at the author level, so the rule guard's inline
`display: block !important` check still overrides them) would take this
CSS out of the DOM, but two questions come first:

- `insertRule` keeps each list rule apart, so one that does not parse is
  dropped alone. In one style sheet a rule with an unclosed `{` swallows
  the rules after it; each rule needs checking, or a sheet of its own.
- The rules are worked out per page. A sheet gated to the page's host
  and replaced at the next main-frame navigation would show the old
  page's hidden elements while the new one loads; the old sheet has to
  stay until the new document commits.

A page can also find hidden elements by testing them with
`getComputedStyle`, as with every blocker; that stays.

Answered by the blocker comparison
([`research/2026-11-21-ready-made-blockers.md`](../research/2026-11-21-ready-made-blockers.md#what-to-take),
2026-11-21): the fix is the user style sheets, as AdGuard, wBlock, uBlock
Origin Lite and Ghostery do in Safari with `insertCSS({origin: 'USER'})`.
Switching to any of them would not fix it; Brave for iOS (an adopted sheet
put back every second) and DuckDuckGo (a `style` element) have the same
hole. On the two questions above:

- One rule per line, inserted in chunks, as wBlock does, drops only a bad
  selector; a rule with an unclosed `{` still needs its own check or its
  own sheet.
- WebKit matches a user style sheet's patterns against each document's own
  address, so a host's sheet can stay on the web view across the
  navigation, for a bounded number of hosts, as the site rules' do: the
  page being left keeps its rules until the new document commits. A rule
  the engine chose for a path, not a host, needs checking.

The fix's tests should also cover what wBlock found in Safari: inserted
sheets dropped when a page leaves through a cross-site commit, and then
missing after a back-forward restore. Whether a `_WKUserStyleSheet`
survives that is not measured yet.

## Reproduced

`PageIsolationTests.testThePageCannotReadOrUndoTheBlockListsCSS`
(BrowserUITests) gives the app test rules for the test server's host with
`-WBTestAdvancedRules` and opens `/advanced-css/a?undo=1` (docs/test-pages.md,
row 12g). On main the rules applied and the page reported `leak=1`: it
found them in `document.styleSheets`. The other new tests named below
failed on main at the same check.

## The ways compared

Measured on 2026-11-21 in the tvOS 27.2 simulator with a probe app that puts
the rules into a `WKWebView` as the app does
([`research/2026-11-21-advanced-css-sheets-probe`](../research/2026-11-21-advanced-css-sheets-probe/),
`run.sh <udid> <experiment> <seconds>`), and again by the UI tests.

| Way | The page reads it | The page undoes it | A malformed rule | The rule guard | Cost |
|---|---|---|---|---|---|
| A `style` element from the client world, one `insertRule` per rule (before) | yes, `document.styleSheets` | yes: removes it or deletes rules; an inline `!important` beats it | drops alone | its inline `display: block !important` shows the element for its measure | none |
| **One user style sheet per host, at the author level, rules checked** (chosen) | no | not by removing; an inline `!important`, or a page rule with higher specificity and `!important`, still beats it, as it beat the style element | drops alone once checked (`isWholeRule`); unchecked, one sheet with a rule that left a block open lost the three rules after it, and an open string or bracket the next one (measured) | measures as before: the hidden element measured 34 px tall | 1,000 rules applied 4 ms after the add (the page's computed style, polled from the app), 5,000 in 15 ms |
| One user style sheet per host, at the user level | no | no: neither inline `!important` nor the page's own `!important` showed the element | as above | breaks it: the element measured 0 px, so a hiding rule that took out a page's dialog would never be stopped | as above |
| One user style sheet per rule, author level | no | as the chosen way | drops alone without a check: each sheet is parsed alone (measured) | as the chosen way | 1,000 rules 11 ms, 5,000 rules 44 ms (3 times the chosen way), and every change of any sheet removes and adds every one again |
| Chunks of rules, one rule per line (wBlock) | no | as above | a rule left open takes the rest of its chunk | as above | between the two |
| A sheet per page, patterned to its path | no | as above | as above | as above | WebKit's patterns match the path and ignore the query; after `history.pushState` to another path, the next change of the view's sheets dropped the page's sheet (measured), so a single-page site would lose its rules |
| A content rule list (`css-display-none`) | no | no | — | — | holds selectors only, so no `#$#` rule with a body, and applies from the next load |
| Brave's adopted sheet, DuckDuckGo's style element | yes | yes | — | — | — |

## Chosen: one user style sheet per host

`AdvancedStyleSheets` (BrowserCore) and `BrowserWebView.applyStyleSheets`:
the CSS rules the engine gives a page go into one `_WKUserStyleSheet` for
its host, at the author level, patterned `*://host/*` (the host alone, not
its subdomains: the rules were worked out for it). `AdvancedRulesScript`
keeps only extended CSS in the client world; the guard's script is
unchanged.

**Runner-up: one sheet per rule.** It needs no check of its own, since
WebKit parses each sheet alone, and it measured fast enough for the few
rules a page gets today (2 on `m.youtube.com`). It loses on what it costs as
rules grow (3 times the chosen way at 1,000 and 5,000 rules) and on churn:
`applyStyleSheets` removes and adds every sheet of the view at each change,
the site rules' and Dark Pages' too, so each rule would be one more message
to the page's process at every navigation to another host. It is the way
to go if a rule ever gets past the check that should not.

The answers to the questions this file asked:

- **One rule that does not parse.** A rule joins a sheet only when it is
  one whole rule (`AdvancedStyleSheets.isWholeRule`): every block,
  parenthesis, bracket, string and comment it opens it closes, its first
  block ends it, and no `;` at the top ends it early (which also keeps
  `@import` out). A selector WebKit does not know is still whole: the
  parser drops that rule alone. The converter already refuses a `#$#` rule
  that does not end with `}`, but `.a { x; .b { }` still leaves the first
  block open, and so does an open parenthesis or comment. Tested:
  `AdvancedStyleSheetsTests`, and `testThePageCannotReadOrUndoTheBlockListsCSS`
  with three malformed test rules before four well-formed ones (all four
  apply; `AdvancedRulesEngineTests` checks that the engine keeps that order).
  On main, `insertRule` dropped the open parenthesis and the open comment
  too, but applied the rule with the open block: the parser closes what a
  rule leaves open at its end. That rule is now dropped. Closing it for the
  rule would be safe only if the check read CSS exactly as WebKit does:
  where the two disagree, the added closers could leave the next rule
  inside a block. Refusing errs the safe way.
- **The page being left, and a rule for one path.** A host's sheet holds
  the rules of its page on screen and, from the navigation decision until
  the next document commits, those of the page loading too; then the new
  page's alone. So the page being left keeps every rule while the next one
  loads, its path's rule included, and a `$path` rule no longer reaches the
  host's other path once it commits. Tested:
  `testThePageBeingLeftKeepsItsCSSAndAPathRuleStaysOnItsPath`, with a rule
  for `/advanced-css/a` alone and a page of the same host that answers after
  8 s. Where it may still apply: between the new document's commit in
  WebKit and the app's commit callback (one message to the app and one
  back), the new page has the old page's rules too. That window is not
  always short: on a loaded Mac the rule guard's reload still had the rule
  it had just stopped 1 s after its load (`RuleGuardTests`, steered page),
  so a rule the guard stops now leaves every web view's sheets at once
  (`AdvancedBlocker.disable` posts the change that refreshes them) instead
  of waiting for the reload's commit. And a page that moves to another path
  with `history.pushState` keeps the rules of the address it loaded, as
  with the style element.
- **A bounded number of hosts.** One sheet per host for the last 8 hosts of
  a web view (`AdvancedStyleSheets.maximumHosts`): the page shown, the one
  being left, a redirect's hops and the pages WebKit keeps for Back. A host
  that drops out gets its sheet again at its next navigation decision,
  before WebKit shows the page. Tested: `AdvancedStyleSheetsTests`.
- **A cross-site commit and a back-forward restore.** Measured with the
  probe (`nav`): with both hosts' sheets on the view, a cross-site load got
  only its own host's rules; back, from WebKit's back-forward cache
  (`pageshow` with `persisted` true), the first page had its own again, also
  when the view's sheets had been replaced while it waited in the cache, and
  when its sheet had been removed and came back only as Back started.
  wBlock's loss in Safari did not happen with `_WKUserStyleSheet`. Tested:
  `testTheBlockListsCSSFollowsEachPageAcrossSitesAndBack` (127.0.0.1, then
  localhost, then Back).
- **A WebKit without the private API.** `WebKitRuntime.userStyleSheet` is
  nil, the bridge check logs "… and the block lists' CSS rules (their
  content blocker rules, extended CSS and scriptlets still apply) turned
  off", and the CSS rules do not apply, rather than going back into the
  page's DOM, as for the site rules. Tested:
  `testWithoutUserStyleSheetsTheListsCSSStaysOutOfThePage` with
  `-WBTestNoUserStyleSheets YES`: the engine's scriptlet ran, the CSS did
  not apply, and the page found nothing.

The rule guard still works on the sheets: in the simulator,
`/rule-guard?kind=cover` with `-WBTestAdvancedRules '127.0.0.1#$#.age-gate
{ display: none !important; }'` logged `gate-hidden`, the guard stopped the
rule ("a hiding rule took out an element over 100% of the screen and left
the page scroll-locked and blurred"), and the reload logged `gate-shown`.

What a page can still do: tell that one of its elements is hidden, with
`getComputedStyle` or its size, as with every blocker; beat a rule with its
own inline `!important`, as it could the style element, which the author
level keeps for the guard; and see the inline styles extended CSS sets.

The sheets have no address of their own (`baseURL` nil), like the site
rules' and Dark Pages'. WebKit takes an extension's inserted sheet out of a
document by its address, so those got one each
(docs/bugs/2026-11-16-extension-css-in-adopted-sheets.md). The patterned
sheets need none: with three of them on one page, all without an address,
`_removeUserStyleSheet:` took out the one it was given and the other two
stayed; with patterned sheets and a web view's sheets on one page, taking
out one of either kind left all the others in place (the probe's `remove`
experiment, `results.log`). `applyStyleSheets` removes the view's own sheets one by one
and adds the new set, so the extensions' inserted sheets stay.

Seen on the way: the probe's `loads` experiment shows in WebKit what
GHSA-m8p4-xghg-8g4c says, which SafariConverterLib 4.3.2 fixes (pinned on
2026-11-21 under the owner's exception, `5b6191c`): `image-set("…")`,
`-webkit-image-set("…")` and `u\72l(…)` in a rule make the page load an
address from a user style sheet as from the style element. `@import`
cannot reach a page here, since
`isWholeRule` refuses a `;` at the top.
