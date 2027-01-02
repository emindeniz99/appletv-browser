# A second check of the two upstream reports (2027-01-02)

Two drafts wait for the owner: an issue for AdGuard's SafariConverterLib
([`2026-11-08-adguard-scriptlet-issue-draft.md`](2026-11-08-adguard-scriptlet-issue-draft.md))
and a bug for WebKit
([`2027-01-01-fixed-elements-webkit-report/report.md`](2027-01-01-fixed-elements-webkit-report/report.md)).
This is what a second reader checked before they go out, what changed in
the drafts, and what stays unchecked. Nothing was posted.

Scripts: [`2027-01-02-upstream-reports/`](2027-01-02-upstream-reports).

## SafariConverterLib

Verdict: the November text must not go out; a rewritten one can.

Revisions: SafariConverterLib `master` `83db39f` (2026-12-29) and v4.3.4
`44a3ba4`; tsurlfilter `696239691571` (AGTree); uBlock `826b4d2b3935`.

**What upstream changed since 4.3.1.** 4.3.2 is the CSS fix, 4.3.3 moves
two JavaScript dependencies. 4.3.4 (`4b9f0c2`) changes
`RuleConverter.wrapInDoubleQuotes`: it now writes every `\` as `\\` and
every `"` as `\"`, and `ScriptletParser` undoes both. That ends the rules
that were dropped over a quote, and it makes `\\` in a uBO argument come
out right. `master` adds empty `+js()` exceptions (`83db39f`). The split
on `", "` and the parser's `\\` to `\` are as they were.

**The references are the right ones, and they were run, not read.**

- AdGuard syntax: tsurlfilter's `CosmeticRule` reads each parameter with
  AGTree's `QuoteUtils.removeQuotesAndUnescape`. `agtree-reference.ts`
  runs AGTree's own body parser and that function.
- uBO syntax: `ubo-reference.mjs` drives uBO's own `ArglistParser` as
  `static-filtering-parser.js` does. AGTree has a parser for uBO
  arguments too, written "to provide consistency" with uBO's, and its
  converter unescapes `\,`; `agtree-reference.ts` runs those as well.
  The two agree on 10,434 of 10,444 uBO rules. The other ten have `\'` in
  an unquoted argument (AGTree's converter drops that backslash, uBO
  keeps it) or end in a backslash.

**The case list** ([`cases.txt`](2027-01-02-upstream-reports/cases.txt),
20 rules), through `WebExtension.lookup`:

| | AdGuard syntax (4) | uBO syntax (16) |
|---|---|---|
| `master` and v4.3.4 | 3 differ from AGTree | 11 differ from uBO |
| our vendored copy, and our fix put on `master` | 0 | 0 |

**Today's lists** (2027-01-02): AdGuard's Safari builds of filters 2, 3,
4, 11 and 14, and uBlock filters, Badware risks, Privacy, Quick fixes and
Unbreak. 21,712 scriptlet rules, each converted and then read with
`ScriptletParser.parse`, which is what `WebExtension.lookup` runs:

| | `master`, v4.3.4 | our vendored copy |
|---|---|---|
| AdGuard syntax, 11,268 rules: other arguments than AGTree | 5 | 0 |
| uBO syntax, 10,444 rules: other arguments than uBO | 137 | 0 |
| not converted at all, for other reasons | 8 | 8 |

The 137: 88 keep `\,` (by a rough sort 59 in a plain string, 14 in a
`{n,m}` quantifier, 15 elsewhere in a regular expression, where `\,` and
`,` match the same);
34 are split at other commas; 15 keep a backtick quote, a `\'` in a
quoted argument, or outer spaces. The 8 have a regular expression or a
long list of exceptions as their domain part.

The November counts (149 of 776) were of our six groups' input then, with
4.3.1, and no script for them was kept. They are not comparable and are
not used any more.

**Upstream's own tests** (`swift test`, Swift 6.4.2): unpatched `master`
passes 382 of 383. The one failure,
`WebExtensionTests.testSharedSingletonReturnsSameInstance`, cannot make a
folder under the user's `Library/Group Containers`; the November draft
could not say whether that was the environment, and it is. With our three
local changes put on `master`, the engine's tests pass as before and 16
assertions fail in four converter tests (`testScriptletUboRuleCommas`,
`testScriptletUboRuleRawArgsWithQuotes`, `testScriptletAbpRuleMultiple`,
`testWrapInDoubleQuotesSpecialCases`): they fix the text form 4.3.4 writes,
or expect the split on `", "`.

**Known upstream?** No. All issues and pull requests were listed, and
searched for backslash, escape, comma, quote, `+js`, ubo, rmnt and
ScriptletParser. #93 (closed 2025-07) is where `\\` became an escape.
Nothing reports either fault. The repository is a mirror of an internal
one; it has no issue template and no contributing file.

To run it again:

```bash
# checkouts: AdguardTeam/SafariConverterLib, AdguardTeam/tsurlfilter, gorhill/uBlock
cd docs/research/2027-01-02-upstream-reports
SCL_PATH=<SafariConverterLib> swift build -c release --package-path adguard-repro --scratch-path <build>
<build>/release/repro --lookup cases.txt | grep '^{' > scl.jsonl
bun agtree-reference.ts <tsurlfilter>/packages/agtree/src cases.txt > agtree.jsonl
node ubo-reference.mjs <uBlock>/src/js/arglist-parser.js cases.txt > ubo.jsonl
python3 measure.py compare scl.jsonl agtree.jsonl ubo.jsonl
# the lists: download them into one folder as .txt, then
python3 measure.py rules <lists> rules.tsv     # and the four commands above with rules.tsv, without --lookup
```

Not checked: AdGuard's CoreLibs, which is not public; a real Safari with
AdGuard's app; AGTree's whole converter (its per-scriptlet rewrites need
its compatibility tables, so only its general steps ran).

## WebKit

Verdict: send it, after the changes below.

- **The fault is there.** In an iOS 27.2 (24B8117) simulator made for this
  and deleted after, slim with `scripts/sim/slim-ios.json`: nothing 0 of
  30 scrolls wrong, a script's range 20, a script's caret 12, range or
  caret with an animation 0, and the six predicted offsets (300, 700, 700,
  -1500, 700, 0) in 3 of 3 pages. Both the old example and the new
  attachment gave these.
- **The source reading holds**, in the tag that simulator ships
  (`WebKit-7625.2.8.10.7`) and in main at `f67cb01623f6` (331878@main):
  `WebPage::updateVisibleContentRects()` sets the override rect, then calls
  `selectionIsInsideFixedPositionContainer()`, then `applyScrollUpdate()`;
  `VisiblePosition::canonicalPosition()` runs a layout;
  `LayoutFrameScope` makes the scroll type Programmatic for it;
  `LocalFrameView::updateLayoutViewport()` then sets the override rect
  again from `visualViewportRect()`; and
  `AsyncScrollingCoordinator::reconcileScrollingState()` no longer sets it.
  In main the function has moved from `WebPageIOS.mm` to `WebPageCocoa.mm`.
- **281074@main is what the draft says**: `3eace12cf58f`, 2024-07-18, bug
  276529, took `setLayoutViewportOverrideRect()` out of
  `reconcileScrollingState()`.
- **"REGRESSION" was not justified.** WebKit's guidelines keep the word for
  a regression that was tested. Only iOS 27.2 is installed here, and bug
  257119 shows the same symptom in 2023, before that commit. The title
  lost the word; the text gives the commit as a guess.
- **The version was wrong**: 8625.2.8.13.1 is the tvOS simulator's WebKit.
  The iOS 27.2 simulator has 8625.2.8.10.7.
- **The attachment is new.** The old files carried a tvOS half that
  reaches WebKit by name and clicks through private API, and a `build.sh`
  that needs `timeout`. Nothing private was in them. The new pair is iOS
  only, and it waits until the page has the scroll before it reads: under
  heavy load the old one once read too early in a control run (1 of 30,
  `scrollY` still 0).
- **No duplicate found**, through the tracker's search API: titles with
  "layout viewport", "visualViewport", "offsetTop", "elementFromPoint",
  "setContentOffset", "fixed" in Scrolling and "fixed selection" since
  July 2024; comments with `selectionIsInsideFixedPositionContainer`,
  `setContentOffset` or 281074@main. The nearest is 257119, open, which the
  text now names.
- **Fields**, from the tracker's own lists: Component Scrolling, Version
  Safari 27, Hardware iPhone / iPad, OS iOS 27.

Not checked: a device; an older iOS; a build of main; the long press and
the tap rows of the table (they need a finger, and are from 2027-01-01);
a debugger's view of the four steps.
