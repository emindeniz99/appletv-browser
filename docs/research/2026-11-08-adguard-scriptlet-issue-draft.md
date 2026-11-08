# Draft: upstream issue for SafariConverterLib's scriptlet argument escapes

Draft, 2026-11-08. Not posted. The owner reads the exact text below and says
"send" before anyone opens the issue or the pull request. It reports the two
bugs we fixed in our vendored copy
([`../BUGS.md`](../BUGS.md#a-scriptlet-emptied-every-inline-script-with-an-x-in-it-2026-11-08),
[`../../Vendor/SafariConverterLib/README.md`](../../Vendor/SafariConverterLib/README.md)),
for the ROADMAP item "Report the two scriptlet escape bugs to AdGuard's
SafariConverterLib".

Checked on 2026-11-08:

- Upstream `master` is `1cfdcaf` (tag v4.3.1), the commit we vendor. Both
  bugs are in it: `ScriptletParser.swift` line 91 and
  `RuleConverter.convertUboScriptletRule`, lines 142-155.
- No open or closed issue or pull request reports either bug. Searches for
  backslash, escape, quote, comma, `+js`, ubo and ScriptletParser found one
  related issue: #93, closed by `6a9d5e9` (2025-07-11), which added the
  `\\` to `\` step while fixing escaped quotes.
- The expected values come from the readers the two syntaxes belong to:
  AGTree's `QuoteUtils.removeQuotesAndUnescape` (tsurlfilter `0bca5b2`,
  `packages/agtree/src/utils/quotes.ts`) and uBO's `ArglistParser`
  (uBlock `f3e5e5e`, `src/js/arglist-parser.js`, which
  `static-filtering-parser.js` uses for `+js()`).
- The "actual" values come from running the repro below against upstream
  `master`, and the "expected" ones from the same repro with the patch.

The patch is
[`2026-11-08-adguard-scriptlet-escapes.diff`](2026-11-08-adguard-scriptlet-escapes.diff),
made against upstream `master` with `git format-patch`; it applies with
`git am`. It carries our vendored fix with upstream-style comments, adds
`ScriptletParserTests.testParseBackslashes` and
`RuleConverterTests.testScriptletUboRuleEscapes`, and changes one existing
case (see the issue text). Checks on this Mac (Swift 6.4.2):

- `git apply --check` passes on upstream `master` (`1cfdcaf`).
- `swift test` with the patch: 330 of 331 test cases passed (one of them
  is the repro below, which the patch does not include). The one failure is
  `WebExtensionTests.testSharedSingletonReturnsSameInstance`. It failed
  with "You don't have permission to save the file .webext" while creating
  a folder under `~/Library/Group Containers/`. That test does not touch
  scriptlets. We did not rerun it on unpatched `master`, so it is not
  confirmed as an environment failure.
- `swift format lint --strict` passes on the four files the patch touches.
  SwiftLint and periphery are not installed here, so neither ran.
- The patch header carries the owner's Git name and email, from the local
  Git config.

The repro rules come from AdGuard Base filter, uBlock filters and uBlock
filters – Quick fixes, as served on 2026-11-08. One domain list is shortened.

---

**Title:** Scriptlet arguments lose backslashes: `\\` becomes `\`, and uBO
`+js()` arguments are split on `", "`

### Environment

- SafariConverterLib v4.3.1 (`1cfdcaf`), the current `master`
- Swift 6.4.2, macOS 27.2; `safariVersion: .safari16_4`,
  `advancedBlocking: true`

### Bug 1: `ScriptletParser` turns `\\` into `\`

Inside a quoted argument, `ScriptletParser.extractArguments` drops the
backslash before a quote of the argument's own kind (correct) and also the
first of two backslashes. AGTree's `removeQuotesAndUnescape` only does the
first, so `\\` stays two backslashes. A scriptlet argument that holds a
regular expression then gets a different expression: `/\\"/` matches a
backslash followed by a quote, and `/\"/` matches the quote alone.

uBO rules hit this too, since the converter rewrites them into AdGuard syntax
and the same parser reads them.

### Bug 2: the `+js()` rewrite does not read arguments as uBO does

`RuleConverter.convertUboScriptletRule` splits on `", "` (or on `,` when that
gives one piece) and wraps each piece in double quotes, escaping inner quotes
only when the whole piece is quoted. uBO's `ArglistParser` splits on
unescaped commas, reads `\,` as a comma, accepts an argument quoted with `'`,
`"` or `` ` `` (and removes the backslash before that quote only), and keeps
every other backslash. So:

- `\,` reaches the scriptlet as `\,`.
- An unquoted argument that contains `"` ends the quoted string early. The
  converter reports no error, and the rule disappears when the engine is
  built.

### Steps to reproduce

```swift
import ContentBlockerConverter
import FilterEngine
import Foundation

let cases = [
    // AdGuard Base filter
    (#"giphy.com#%#//scriptlet('trusted-replace-node-text', 'script', 'banner_image', '/"htlAds\\":\[\\".{1,5}\\".*?\]/', '"htlAds\":[]')"#,
     "https://giphy.com/"),
    // uBlock filters
    (#"followfollow.com,sporcle.com,tapology.com,wsj.com##+js(rmnt, script, admiral, excludes, '/,\\"|self\.__next|pageProps/')"#,
     "https://www.wsj.com/"),
    // uBlock filters – Quick fixes
    (#"www.youtube.com##+js(rmnt, script, window\,"fetch")"#,
     "https://www.youtube.com/"),
    // uBlock filters (domain list shortened)
    (#"9gag.com##+js(rmnt, script, void 0||window\,)"#,
     "https://9gag.com/"),
]

for (rule, page) in cases {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let result = ContentBlockerConverter().convertArray(
        rules: [rule],
        safariVersion: .safari16_4,
        advancedBlocking: true
    )
    let webExtension = try WebExtension(containerURL: dir, version: .safari16_4)
    _ = try webExtension.buildFilterEngine(rules: result.advancedRulesText ?? "")
    let conf = webExtension.lookup(pageUrl: URL(string: page)!, topUrl: nil)
    print(result.errorsCount, conf?.scriptlets ?? [])
}
```

### Expected and actual arguments

The arguments `WebExtension.lookup` returns after the scriptlet name, each in
a code span exactly as the scriptlet receives it:

1. `giphy.com#%#//scriptlet('trusted-replace-node-text', …)` (bug 1)
   - Expected: `script`, `banner_image`, `/"htlAds\\":\[\\".{1,5}\\".*?\]/`,
     `"htlAds\":[]`
   - Actual: `script`, `banner_image`, `/"htlAds\":\[\".{1,5}\".*?\]/`,
     `"htlAds\":[]`. The pattern no longer requires a backslash before the
     quotes.
2. `wsj.com##+js(rmnt, script, admiral, excludes, '/,\\"|…/')` (bug 1
   through the uBO rewrite)
   - Expected: `script`, `admiral`, `excludes`,
     `/,\\"|self\.__next|pageProps/`
   - Actual: `script`, `admiral`, `excludes`, `/,\"|self\.__next|pageProps/`,
     which excludes every script with `,"` instead of `,\"`.
3. `www.youtube.com##+js(rmnt, script, window\,"fetch")` (bug 2)
   - Expected: `script`, `window,"fetch"`
   - Actual: no scriptlet. The converter emits
     `#%#//scriptlet("ubo-rmnt", "script", "window\,"fetch"")` with
     `errorsCount` 0, and `ScriptletParser` rejects it when the engine is
     built.
4. `9gag.com##+js(rmnt, script, void 0||window\,)` (bug 2)
   - Expected: `script`, `void 0||window,`
   - Actual: `script`, `void 0||window\,`, a needle no script contains.

### Impact

We ship lists from AdGuard, uBlock Origin, EasyList and others through this
converter. In those lists 776 scriptlet rules have a backslash in an argument
(382 in uBO syntax, 394 in AdGuard syntax). With both fixes, 149 of them reach
the scriptlet with different arguments than before:

- 73 uBO rules were dropped entirely (a `"` inside an argument) and now apply.
- 17 keep a double backslash (12 uBO, 5 AdGuard syntax).
- 51 uBO rules with `\,` now get a comma.
- 8 others, such as `/x/g,_`, which uBO splits into two arguments, and `\"`
  in an unquoted uBO argument, which keeps its backslash.

### Proposed fix

We run this fix in our copy and can open a pull request with it:

1. `ScriptletParser.extractArguments`: drop a backslash only when the next
   character is the argument's own quote (`if next == quoteChar`), as AGTree
   does.
2. `RuleConverter.convertUboScriptletRule`: split the arguments the way uBO's
   `ArglistParser` does, then quote each one for `ScriptletParser`: double
   quotes, or single quotes when the argument has double quotes and no single
   ones, with each quote of that kind escaped. `ScriptletParser` (after fix 1)
   removes exactly those backslashes.

Tests: `ScriptletParserTests.testParseBackslashes` and
`RuleConverterTests.testScriptletUboRuleEscapes` cover `\\`, `\"`, `\'`,
`\/` and `\,` in both syntaxes, with the rules above. One existing case
changes: `testScriptletUboRuleCommas` expects
`si.com##+js(aeld, scroll, function(e){u(n(e,1,a))})` to keep
`function(e){u(n(e,1,a))}` as one argument, and uBO splits it at each comma.
The pull request writes that case with `\,`, which gives the same argument
under both readers.

Related: #93.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
