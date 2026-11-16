# A page can make the rule guard turn the block lists' rules off on its site

Status: open

Found on 2026-11-16 while going through everything the app's scripts put
into a page's DOM (docs/bugs/2026-11-16-page-sees-site-rules-style.md).

Seen in the code: the advanced-rule guard (`AdvancedRuleGuard`) measures
the page two seconds after its load, in the client world, and a hiding
rule whose element covers half the screen on a page that is scroll-locked
or blurred, or a `remove-node-text` rule that emptied over 30 % of the
inline scripts, is judged over-broad. `BrowserTab.stopOverBroadRules`
then turns that rule off for the site for good (UserDefaults, within
`DefaultsBudget.disabledAdvancedRules`) and reloads.

The page controls every input of that measure: it can lock its own
scrolling or blur itself, and give an element that a hiding rule matches
the size of the screen. So a site can turn off the cosmetic rules aimed
at it, on its own, and the choice outlives the visit. The report itself
cannot be forged (its handler is in the client world); the measured page
can.

Not fixed here: the guard was added for a real breakage (2026-11-08), so
a change needs a rule that tells a page broken by a rule from a page
that arranges to look broken, for example asking the user before a rule
is turned off for good, or forgetting it after a while.
