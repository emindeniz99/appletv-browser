# A page can make the rule guard turn the block lists' rules off on its site

Status: fixed (c9ebf218, d9e913ca)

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

Reproduced by `RuleGuardTests.testAPageThatArrangesToLookBrokenGetsTheRuleOffOnlyUntilTheAppQuits`
(BrowserUITests) with the test server's `/rule-guard?kind=steered`
(docs/test-pages.md, row 36): a page the rule does not break, which locks
its own scrolling once its screen-sized promo is hidden. With
`127.0.0.1#$#.wb-promo { display: none !important; }` the first launch
reported `promo-hidden`, the guard stopped the rule and the reload
reported `promo-shown`; after a relaunch the first load reported
`promo-shown` again: the rule stayed off on the site.

## Why the guard exists

The guard came with the fix for
docs/bugs/2026-11-08-scriptlet-backslash.md: uBlock filters' rule for a
site, `+js(rmnt, script, /\/interstitial\?|\\x/)`, reached the page as
`/\x/` and emptied 38 of its 65 inline scripts, the one that builds the
age dialog among them, and the page stayed blurred with nothing to press.
That converter bug is fixed and tested (`ScriptletArgumentTests`); the
guard is for the next rule that takes out far more than it should, from a
list's mistake, a converter bug or a site that changed. Every fix below
was judged by whether that page still recovers on its first visit.

## The approaches, compared

What a page can do and what the user sees, for each way the guard could
treat its verdict. "Arrange" means the page makes itself look broken: it
locks or blurs itself and gives an element a hiding rule matches the size
of the screen, or adds inline scripts that a remove-node-text rule's
pattern matches.

| Approach | Can a site turn a rule off for itself, and for how long | The 2026-11-08 page on its first visit | What the user sees and does on the TV | Storage | Cost and risk |
| --- | --- | --- | --- | --- | --- |
| Before: stop for good | yes, once, for good (the newest 40 stops) | recovers: one reload | one reload, once | 2 KB share, `blocking.disabledAdvancedRules` | — |
| **A. Stop until the app quits, never written (chosen)** | yes, for the rest of the launch; at each new launch it has to arrange it again, and the user sees the page reload | recovers: one reload | one reload per site and launch; nothing to press | none: the share and the stored list go (storage step 3 to 4) | small: `AdvancedBlocker` keeps its list in memory only |
| A'. Stop for the visit (the tab's stay on the site) | yes, for the visit; again at each visit | recovers | one reload per visit | none | each web view holds its stops; they must reach the scripts and the advanced CSS's user style sheets, which a web view keeps for the hosts it left (back and forward pages) and refreshes. A stop that ended with the visit would put the rule back on such a page, and the guard would not look again |
| B. Written, with an expiry | yes, until it expires; then again | recovers | one reload per expiry | the share, with a date per entry | the page's verdict stays on disk, which is the complaint |
| C. Written once it fired on N visits or launches | yes, for good: a page that arranges it does it on every visit and reaches any count | recovers only with A for the first N | as A until N | the share, with counts | it filters out the accidental breakage the guard is for and lets the deliberate one through |
| D. A, and a question whether to keep it off for good | yes, for the launch; for good after a yes | recovers | a question once the guard fired, over a page the site drew | the share, for the answers | a new alert, for a gain of one reload per launch |
| **E. Ask before any stop (runner-up)** | no: the page can only make the app ask; the user decides | recovers after one press | a tvOS alert over the page 2 s after its load, taking focus; a site can raise it at each launch | the share, for the user's yes | a new alert, its strings, when not to ask (another tab, the player, a panel, the text prompt), the phone's presses on it, UI tests |
| F. A check the page cannot steer | — | — | — | — | not found, see below |

**F. A check the page cannot steer.** None exists among measures of the
page. A page can tell whether a rule applies to it: its element's
computed `display` is `none`, its own scripts did not run. So it can look
broken with the rule and fine without it. Loading the page with and
without the rule, or comparing snapshots the browser takes, compares two
drawings the page made. What the page cannot steer is the rule itself: a
remove-node-text pattern that matches nearly any script (the 2026-11-08
one matched any "x") could be caught from its text alone. A precise rule
that breaks because the site changed cannot, so such a check would add to
the guard, not replace it; it is not done here.

**Other blockers.** None of those in
docs/research/2026-11-21-ready-made-blockers.md has a guard: uBlock
Origin, AdGuard, wBlock and Brave stop no rule on their own. A rule that
breaks a page is left to the lists' maintainers, and to the user's own
switch for the site (uBlock Origin's power button and its switch for
cosmetic filtering, AdGuard's allowlist). This browser has the same
switches: Pause Blocking in the page menu and Block Ads and Trackers in
Website Settings, both written as the user's choice.

**Chosen first: A** (c9ebf218). No approach without the user in it stops a page that
keeps arranging to look broken; how long a stop lasts only sets how often
the page has to arrange it, and how often a broken page reloads once
more. A takes the page's verdict off the disk, so nothing a page does
lasts past the app's launch or reaches a backup, needs no new prompt, and
keeps the 2026-11-08 page recovering on its first visit. It was taken
over A' because the advanced CSS's per-host user style sheets (built at
the same time on fix/advanced-css-user-sheets) stay on a web view for the
pages it left,
and a stop that ended while such a page was still open or in the back
list would hide its content again with no guard to look.

**Runner-up: E**, the only one that takes the page out of the decision.
It was not taken because the decision would be steered anyway: the user
answers by looking at a page the site drew, and a page that arranges to
look broken (locked, blurred, its content gone) gets a yes. It helps only
where the arranging cannot be seen, such as extra scripts for a
remove-node-text pattern. In exchange every trip of the guard would put a
modal question over the page on the TV, one a site can raise at each
launch. Whether that trade is worth it is the owner's call.

**The owner chose E on 2026-11-21**, in their words translated: "let's not
silently overlook sites tricking us." A replaced the same day; how the
question works is in "The fix" below.

## What a site can still do

- Make itself look broken so that the TV asks, and hope for a yes. Keep
  Blocking holds focus at the start and Menu answers it; the message says
  that a page can also look like this so that its ads show. A yes keeps
  the rule off on the site for good, as Pause Blocking would, until Reset
  This Site, Clear History or the list's own change of the rule's text.
- Ask once per run at most: after Keep Blocking the site, with its
  subdomains, is not asked again until the app quits or another profile
  opens, also when it reloads itself.
- Nothing else of the block lists: the guard never touches network rules,
  the hiding rules compiled into WebKit's lists, or other scriptlets
  (`json-prune`, `set-constant`, `abort-on-property-read`).

## The fix

First (c9ebf218, approach A): the guard's stop was no longer written, and
storage step 3 to 4 (`StoreStep.guardStopsDropped`) removes the list that
earlier builds wrote, `blocking.disabledAdvancedRules`, from each
profile's keep suite ([`storage.md`](../storage.md#migrations)). The
step stays.

Then, the owner's choice (approach E): the guard turns nothing off by
itself ([`engine.md`](../engine.md#the-advanced-rule-guard)).

- **The question**, a system alert over the page about 2 s after its load:
  "A block list rule may be breaking `<site>`", what the rule did (it hid
  something that covers the screen and left the page blurred or unable to
  scroll, or it emptied many of the page's scripts), that a page can also
  make itself look like this so that its ads show, and "Turn the rule off
  on this site?" Answers: **Keep Blocking**, focused first and Menu's
  answer, since the page may have arranged it; **Turn Off on This Site**.
  English and Turkish in the String Catalog; a paired phone presses either,
  as it presses Pause Blocking.
- **Turn Off on This Site** is the user's choice, so it is kept as the
  site's other choices are: `DisabledAdvancedRules` again `Codable`, in the
  profile's keep suite under a new key, `blocking.advancedRulesOff` (no
  storage step: a new key), the newest 40 in the 2 KB share
  `DefaultsBudget.disabledAdvancedRules`, taken from the sites with ad
  blocking off again. Kept rather than until the app quits: the user judged
  the page, the 2026-11-08 page would otherwise ask at every launch, and a
  question met at every launch trains a reflex yes, which helps the pages
  that trick more than the ones that are broken. A list that changes the
  rule makes another digest, so the answer lapses with the rule. Reset This
  Site, Clear History and Reset Everything take it back; backups do not
  carry it. The page reloads once without the rules.
- **Keep Blocking** keeps the rules and puts the site in
  `AdvancedRuleGuard.Declines`, in memory: not asked again until the app
  quits or another profile opens. Not kept for good: a later list update
  may really break the site, and then the TV should ask.
- **When not to ask:** a tab in the background, or with the start page, a
  reader, Reader, the raised toolbar, a panel or sheet, the native player,
  the text prompt or another alert over the page. The question waits with
  its page (`BrowserTab.ruleQuestion`) while the rules keep applying, and
  is asked once that has gone (a dismissal, the toolbar lowering, the tab
  shown). Another document drops it; that one is measured anew. A question
  that waited while its site was answered is not asked
  (`AdvancedRuleGuard.stillToAsk`).
- **Private tabs** are asked the same way. Both answers last until the
  last private tab closes (`PrivateSession`), as Pause Blocking there does.
- The check, its thresholds and the log's reasons are unchanged; the log
  line is now `Advanced rule may break this site: <reason>`.

Tests:

- `RuleGuardTests` (BrowserUITests, with the test server) answers both ways
  on both pages. Steered page, Keep Blocking (focused first): the promo
  stays hidden, and the page's own second load gets no question. Steered
  page, Turn Off on This Site: one reload with `promo-shown`, and after a
  relaunch `promo-shown` first, with no question. Scripts page (the
  2026-11-08 breakage), Turn Off: `0-of-10-ran`, then `10-of-10-ran`; Keep
  Blocking: `0-of-10-ran` only. All four pass in the simulator; they
  cannot pass on the build before the question, where nothing asks and the
  guard reloaded by itself, but were not run on it (the Mac was loaded).
- `AdvancedRuleGuardTests`: a verdict becomes a question about the page's
  site with what its rules did; a site answered Keep Blocking (or its
  subdomain) is not asked again in the run, another site is; a waiting
  question is dropped once its site was answered, or keeps only the rules
  still on; the answers are stored within their share and read back; Reset
  This Site takes back the site's and its parent's.
- `StoreMigrationsTests.guardStopsDropped`, from the first fix.
