# Two possible picker holes upstream, parked (2026-11-22)

On 2026-11-16 we found two possible holes in other blockers' element
pickers by reading their code
([`2026-11-16-element-pickers.md`](2026-11-16-element-pickers.md)): one in
uBlock Origin Lite, one in Adblock Plus. Neither is in our picker. Nobody
has reproduced either. On 2026-11-22 the owner parked the check under Later
and asked us to write down what we know, so a later session can pick it up
without reading everything again.

This note adds no check of its own. Its sources: this repository, the
2026-11-16 research and the two projects' public release notes, read on
2026-11-22.

## What we know about each

Both come from the research's security table
([row by row](2026-11-16-element-pickers.md#security-where-the-ui-lives-and-what-a-page-can-do-to-the-rule))
and its [Not checked](2026-11-16-element-pickers.md#not-checked) list. The
research holds the detail; in short:

- **uBlock Origin Lite, attribute values.** Its picker
  (`platform/mv3/extension/js/scripting/picker.js`) escapes the tag, the id,
  the classes and attribute names. It does not escape attribute values; it
  cuts them at a line break (`picker.js` line 125). The slider's candidates
  use the attribute name alone, and a value appears when the user expands
  one. `ExtSelectorCompiler` validates the result and accepts selector
  lists.
- **Adblock Plus, a `$` in an element's address.** "Block element" (the
  composer, `host/adblockplus/src/composer/`) escapes names with
  `escapeCSS` and attribute values with `quoteCSS`. Its network filter is
  `||` plus the element's URL as written, so the research read that a `$`
  in the page's own resource address would become filter options. The
  composer keeps nothing until the user confirms in its popup.

## What nobody has verified, and why

- **Reading alone.** The 2026-11-16 session cloned each source into a
  directory of its own outside the repository and read it. It built and ran
  nothing, and its Not checked list says of both: read in the code, neither
  reproduced.
- **The local check stopped.** On 2026-11-21 a second session set out to
  check both holes on this machine. The model's safety filter stopped it
  before it wrote anything. Its branch, `docs/picker-holes-check`, points
  at main's `deb807d3` with a clean tree (seen 2026-11-22). Nobody tried
  again. The roadmap records the stop under Later, Parked by the owner.
- **Open questions.** We do not know whether either hole does anything in
  the running extension, whether a page can reach it in the picker's normal
  use, or how much harm it could do.

## The versions the reading covered

| Project | Read at | What ships that code |
|---|---|---|
| uBlock Origin Lite | `gorhill/uBlock` `main` at `9510a0b` (2026-11-15). uBO Lite's code lives in that repository, under `platform/mv3` | uBO Lite [2026.1116.1650](https://github.com/uBlockOrigin/uBOL-home/releases/tag/2026.1116.1650) (2026-11-16), whose release notes list `9510a0b` as its one code change |
| Adblock Plus | eyeo's extensions repository at `50dd9ba` (2026-11-16), `host/adblockplus/src/composer` | Adblock Plus [4.52.0](https://gitlab.com/eyeo/browser-extensions-and-premium/extensions/extensions/-/releases/adblockplus-4.52.0) (tag `adblockplus-4.52.0`, `fae10d48`, 2026-11-17). GitLab's compare lists one commit from `50dd9ba` to the tag, the release commit, and it changes no file in the composer (file names read, not the diff) |

## Release notes since 2026-11-16

Read on 2026-11-22. We read release notes and changelogs and opened none of
the commits they link.

### uBlock Origin Lite

- **No release since 2026.1116.1650**
  ([releases](https://github.com/uBlockOrigin/uBOL-home/releases)).
- **The changelog's next section**
  ([`CHANGELOG.md`](https://github.com/uBlockOrigin/uBOL-home/blob/main/CHANGELOG.md),
  last edited 2026-11-19) lists two picker-related changes for the next
  release: a fix for the mouse cursor flickering in picking mode
  ([`765c51daa1`](https://github.com/gorhill/uBlock/commit/765c51daa1),
  2026-11-18), and a security change that moves the DOM of the
  overlay-based tools into a shadow DOM
  ([`1765528bec`](https://github.com/gorhill/uBlock/commit/1765528bec),
  2026-11-16, after `9510a0b`). Neither title mentions attribute values or
  the selector text. We did not open the two commits, so we do not know if
  either changes how `picker.js` writes attribute values.
- **uBlock Origin's own releases**, from the same repository
  ([`CHANGELOG.md`](https://github.com/gorhill/uBlock/blob/master/CHANGELOG.md)):
  1.76.5b4 (2026-11-18), 1.76.5b6 (2026-11-19), 1.76.6 (2026-11-20) and
  1.76.7b0 (2026-11-20). Their picker items are the two above and a launch
  reliability fix
  ([`73b2bb6e29`](https://github.com/gorhill/uBlock/commit/73b2bb6e29),
  2026-11-17). None mentions attribute values. uBO Lite users get these
  changes when uBOL-home cuts a release.
- **Published advisories:**
  [`gorhill/uBlock`](https://github.com/gorhill/uBlock/security/advisories)
  lists one, GHSA-cmqw-9r2w-6wv2 (2026-11-15), the advisory the research
  started from. `uBlockOrigin/uBOL-home` lists none.

### Adblock Plus

- **One release since:** 4.52.0 (2026-11-17). Its notes cover how new
  installs get EasyList and the language filter lists. Nothing about
  "Block element" or the composer.
- **The next release's notes**
  ([`RELEASE_NOTES.md`](https://gitlab.com/eyeo/browser-extensions-and-premium/extensions/extensions/-/blob/main/host/adblockplus/RELEASE_NOTES.md),
  Unreleased, last edited 2026-11-19): the first run page for
  administrator installs, and a fix for `:-abp-contains()` element hiding
  filters with anchored regular expressions. That second item concerns how
  filters match, not the composer.

Neither project's notes since 2026-11-16 mention a fix for either hole.

## What our picker does

We fixed Hide an Element on 2026-11-16 against uBlock Origin's advisory
[GHSA-cmqw-9r2w-6wv2](https://github.com/gorhill/uBlock/security/advisories/GHSA-cmqw-9r2w-6wv2).
The comparison that followed found uBlock Origin and Brave doing the same
things their own way; our code copies none of theirs. The design is in
[`engine.md`](../engine.md#what-a-page-can-do-to-the-picker).

| What ours does | Code | Tests | Where it came from |
|---|---|---|---|
| No channel. The app runs each script with `evaluateJavaScript` in the main frame's client world and reads the value it returns. Without the client world the picker does not start | `ElementPicker`, `BrowserTab.evaluatePicker` | `SiteStyleRulesTests.picker` (the scripts compile). The test server's `/picker-attack` by hand: `forged=0` and `msg=0` ([`test-pages.md`](../test-pages.md), row 12c, simulator, 2026-11-16). No automated test covers a WebKit without the client world | The advisory: a page drove uBO's picker with forged messages. uBO added a secret to its channel (`9859477`); ours has no channel. Fixed in `5b69e46e` |
| Tag, id and classes go through `CSS.escape`, read through `Element.prototype`; the script leaves out generated-looking names and names with invisible characters | `ElementPicker.state` (`P.segment`, `P.read`, `P.stable`) | `scriptReadsNamesSafely`, `selectorsThePickerWrites`; `/picker-attack` boxes 1 to 4 | The advisory's line break. The research found uBO, uBO Lite and Brave escape the tag too, and AdGuard Assistant does not. uBO skips a form control named `id` or `classList`; ours reads through the prototype. `5b69e46e`, `19ac36e1` |
| `ElementPicker.isSelector` takes one line, at most six parts joined by ` > `, each `#id` or `tag.class:nth-of-type(n)`. The app checks the answer, each rule it keeps and each rule it puts in a style sheet | `ElementPicker`, `SiteStyleRules.add`, `styleSheetRules` | `selectorsRefused`, `storedRuleNotInjected`, `picker` (an attribute selector refused) | uBO's `b1f7d27` (1.76.0) parses the filter about to be created; ours allows the picker's own grammar and nothing else. `5b69e46e` |
| The rule's site comes from the document the picker read | `Selection.site(inTabAt:)` | `ruleIsForThePickedDocumentsSite`; `/picker-attack?nav=1` | Our own reading against the advisory ([`picker-rule-for-pending-site`](../bugs/2026-11-16-picker-rule-for-pending-site.md)). Brave takes the site from the sending frame's committed origin. `5b69e46e` |
| The question's label is one line of 100 characters | `Selection(json:)` | `labelIsOneShortLine` | Ours |
| The rules reach the page as WebKit user style sheets, in no element | `SiteStyleRules.styleSheets`, `BrowserWebView.applyStyleSheets` | `PageIsolationTests.testThePageCannotReadOrUndoItsSiteRules` and `testAChangeFromThePhoneReachesTheOpenPageAtOnce`; the style sheet tests in `SiteStyleRulesTests` | uBO's user-origin `insertCSS` and Brave's user-origin cosmetic sheets. AdGuard's Safari way, `css-display-none` in a content rule list, came second ([`page-sees-site-rules-style`](../bugs/2026-11-16-page-sees-site-rules-style.md)). `c6cb7cd4` |
| A hidden element is one selector followed by `{ display: none !important; }`, never a filter line, so never a network rule, a scriptlet or an exception | `SiteStyleRules` | `selectorsRefused` (`##`, `+js(`, `example.com##.ad`, `#@#.ad`) | Ours |

Neither upstream hole has a counterpart here. Our picker writes no
attribute selector (`isSelector` refuses quotes and brackets), and it
writes no network filter.

Nothing in our picker comes from AdGuard Assistant's: the research found it
leaves the tag unescaped, as ours did before `5b69e46e`.

The research also set up a watch: read new fixes in the uBO, Brave and
AdGuard Assistant picker files and turn each into a case for
`SiteStyleRulesTests` and `/picker-attack`. It has added no case yet. No
commit has changed `ElementPicker.swift`, `SiteStyleRulesTests.swift` or
`/picker-attack` since `c6cb7cd4` (2026-11-16). The research's starting
list against the cases we have:

- A tag name with `*` (uBO's 2026-11-14 parser fixes): `x\,\*` passes,
  `x,*` and `*` are refused.
- A tag name not after a space (the same fixes): a part's tag comes first
  or not at all (`isSelectorPart`). No case of its own.
- Form controls named like DOM properties: `scriptReadsNamesSafely` and
  `/picker-attack` box 4 (`19ac36e1`).
- Quotes in attribute values: the picker writes no attribute selector, and
  `a[href*="ad"]` is a refused case.
- A `$` in an element's URL: the picker writes no network filter.

## How to resume

1. **The account joins Anthropic's Cyber Verification Program.** The owner
   applies in Anthropic's Verification Portal. The
   [help page](https://support.claude.com/en/articles/14604842-real-time-cyber-safeguards-on-claude)
   (updated 2026-10-06) lists who can apply and the three tiers; Defense
   Access covers vulnerability triage and is the tier open to individuals.
   Enrolment needs data retention, and the page warns of refusals inside
   the program too. The owner picks the account and the tier.
2. **A local check against pinned versions.** Pin the code the reading
   covered: uBO Lite 2026.1116.1650 (`gorhill/uBlock` `9510a0b`) and
   Adblock Plus 4.52.0 (`adblockplus-4.52.0`, `fae10d48`). Clone each into
   a directory of its own outside the repository, as the research did, and
   run it on this machine against a local page, in a browser profile kept
   for this. Then read the newest release of each: uBO Lite's changelog
   lists `765c51daa1` and `1765528bec` for its next one. The result goes
   into a dated note in `docs/research/`, whether or not a hole reproduces.
3. **A report is a draft until the owner says send.** If a hole
   reproduces, the session writes the report as a draft in
   `docs/research/`, as
   [`2026-11-08-adguard-scriptlet-issue-draft.md`](2026-11-08-adguard-scriptlet-issue-draft.md)
   did. Nobody posts it, files it or e-mails it until the owner has read
   the exact text. The channels, checked on 2026-11-22:
   - **uBlock Origin Lite:**
     [`uBOL-home/SECURITY.md`](https://github.com/uBlockOrigin/uBOL-home/blob/main/SECURITY.md)
     asks for a draft security advisory on that repository (private
     vulnerability reporting is on) or a mail to the address it gives.
     [`gorhill/uBlock/SECURITY.md`](https://github.com/gorhill/uBlock/blob/master/SECURITY.md),
     where the picker's code lives, gives the same two routes for that
     repository, and GHSA-cmqw-9r2w-6wv2 is published there.
   - **Adblock Plus:** eyeo's extensions repository has no `SECURITY.md`
     (none at the root, in `.gitlab/`, `docs/` or `host/adblockplus/`).
     eyeo's [security page](https://eyeo.com/security/) asks for reports at
     security@eyeo.com, with the impact and the steps to reproduce. Its
     scope names eyeo's sites, public APIs and mobile apps, not the browser
     extensions.

## Not established

- The three later uBO commits, `765c51daa1`, `1765528bec` and
  `73b2bb6e29`: we read their titles, not their code, so we do not know if
  any of them touches uBO Lite's attribute values.
- eyeo's page does not say it takes browser extension reports at
  security@eyeo.com.
- Nobody knows yet if the safety filter lets the local check run once the
  account is in the program.
