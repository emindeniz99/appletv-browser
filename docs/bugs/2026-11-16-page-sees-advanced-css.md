# A page can read and remove the block lists' cosmetic CSS

Status: open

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
