# Draft: upstream issue for SafariConverterLib's scriptlet arguments

**For the owner** (rewritten 2027-01-02 after a second check; **posted**
that day, word for word, as
[issue 128](https://github.com/AdguardTeam/SafariConverterLib/issues/128)):

- **Where:** a new issue at
  <https://github.com/AdguardTeam/SafariConverterLib/issues/new>, from your
  GitHub account. The project has no issue template and no contributing
  file; recent issues use the headings below.
- **What becomes public:** the text, under your GitHub login, with two
  links to our vendored fix in this repository.
- **Recommendation: do not send the November text. Send the one below.**
  The November text was written against 4.3.1. Since then 4.3.4
  (2026-12-10, `4b9f0c2`) fixed its loudest symptom, rules that vanished
  over a `"` in a uBO argument. Of its four examples one comes out right
  today and one fails in another way, its patch no longer applies, and
  its first fix alone would now break what 4.3.4 added.
- **How sure:**
  - *High* that both faults are in 4.3.4 and in `master` (`83db39f`): run
    on 2027-01-02, through `WebExtension.lookup` too.
  - *High* on the expected values: uBlock Origin's own `ArglistParser`
    and AdGuard's own AGTree were both run on the same rules. They agree
    with each other on 10,434 of 10,444 uBO rules in today's lists.
  - *Medium* that AdGuard calls part 1 a bug. Issue #93 and 4.3.4 made
    `\\` an escape on purpose. Our case is that AGTree, which AdGuard's
    browser extension uses, reads the same rule text the other way, and
    that five rules in AdGuard's own Base filter only make sense that way.
  - Part 2 matters to AdGuard only for uBO lists a user adds: AdGuard's
    own Safari lists hold no `+js()` rule, their compiler rewrites them
    first. 4.3.4 was made for such a list, so they do care.
- **One issue, not two:** the two fixes depend on each other (see
  "Suggested fix").
- **No pull request yet.** The GitHub repository is a mirror of an
  internal one (`.github/workflows/mirror.yml`), and the one open outside
  pull request (#127, 2026-12-24) has no answer. A port of our fix to
  `master` builds and gives the right arguments for every rule measured,
  but 16 assertions in four of their tests fail, because those tests fix
  the text form 4.3.4 chose. That is their design to change, so the issue
  offers a pull request and does not bring one. The old
  `2026-11-08-adguard-scriptlet-escapes.diff` is deleted: it was for 4.3.1.
- **Last line of the text:** the `Co-Authored-By` line is your rule for
  AI-drafted text on GitHub. It names the model that wrote this version.

How it was checked, the scripts, and what was not checked:
[`2027-01-02-upstream-reports.md`](2027-01-02-upstream-reports.md).

Everything below the line is the text to post.

Posted wrapped as it stood here, it showed cut sentences, because GitHub keeps
every line break in an issue. The line breaks were taken out the same day. The owner
then chose the shorter text below, which replaced the first one in the issue.

---

**Title:** Scriptlet arguments change during conversion: `\\` becomes `\`, and commas in `+js()` rules are split differently

Some scriptlet rules reach the scriptlet with different arguments than the rule says. I found two cases, both in 4.3.4 and in the current `master` (`83db39f`).

## 1. AdGuard rules: two backslashes become one

This rule is in AdGuard Base filter:

```adblock
giphy.com#%#//scriptlet('trusted-replace-node-text', 'script', 'banner_image', '/"htlAds\\":\[\\".{1,5}\\".*?\]/', '"htlAds\":[]')
```

The pattern the scriptlet gets:

```text
expected: /"htlAds\\":\[\\".{1,5}\\".*?\]/
actual:   /"htlAds\":\[\".{1,5}\".*?\]/
```

The rule looks for a backslash before each quote in a script's text. After the conversion it no longer does.

AGTree, which the AdGuard browser extension uses, keeps both backslashes.

**How many rules:** 5 of the 11,268 scriptlet rules in today's Safari builds of AdGuard Base, Tracking Protection, Social Media, Mobile Ads and Annoyances, all in Base.

**Cause:** `ScriptletParser.extractArguments` removes a backslash before another backslash. AGTree removes it only before the quote that surrounds the argument.

## 2. uBlock Origin rules: commas are handled differently

An escaped comma keeps its backslash:

```adblock
9gag.com##+js(rmnt, script, void 0||window\,)
```

```text
expected last argument: void 0||window,
actual last argument:   void 0||window\,
```

A comma inside quotes splits the argument in two:

```adblock
example.org##+js(trusted-click-element, '#a, #b', 2000)
```

```text
expected: [#a, #b]  [2000]
actual:   ['#a]  [#b']  [2000]
```

**How many rules:** 137 of the 10,444 scriptlet rules in today's uBlock filters, Badware risks, Privacy, Quick fixes and Unbreak, compared with uBlock Origin's own parser. One of them is a YouTube ad rule.

**Cause:** `RuleConverter.convertUboScriptletRule` splits the text at `", "` (or at `,` when that finds only one piece). uBlock Origin splits at commas that are not escaped and not inside quotes, and reads `\,` as a comma.

## Suggested fix

1. In `ScriptletParser`, remove a backslash only before the argument's own quote.
2. In `RuleConverter`, split `+js()` arguments the way uBlock Origin does, then quote each one.

Change 1 cannot go in alone: `wrapInDoubleQuotes` now doubles every backslash and relies on the parser to undo it, so that quoting has to change with it. Change 2 can go in alone.

We use this fix in our own copy of 4.3.4: [RuleConverter.swift](https://github.com/emindeniz99/appletv-browser/blob/8a6316b1c921d23be0a0ecd8a6ea34e01ee7c2cb/Vendor/SafariConverterLib/Sources/ContentBlockerConverter/Rules/RuleConverter.swift#L142-L234), [ScriptletParser.swift](https://github.com/emindeniz99/appletv-browser/blob/8a6316b1c921d23be0a0ecd8a6ea34e01ee7c2cb/Vendor/SafariConverterLib/Sources/ContentBlockerConverter/Rules/ScriptletParser.swift#L91-L95). On `master`, four existing tests would need new expected values. I can open a pull request if you want one.

Related: #93

<details>
<summary>Code to reproduce</summary>

```swift
import ContentBlockerConverter

let rules = [
    #"giphy.com#%#//scriptlet('trusted-replace-node-text', 'script', 'banner_image', '/"htlAds\\":\[\\".{1,5}\\".*?\]/', '"htlAds\":[]')"#,
    #"9gag.com##+js(rmnt, script, void 0||window\,)"#,
    #"example.org##+js(trusted-click-element, '#a, #b', 2000)"#,
]

for rule in rules {
    let converted = ContentBlockerConverter()
        .convertArray(rules: [rule], safariVersion: .safari16_4, advancedBlocking: true)
        .advancedRulesText!
    let content = converted[converted.range(of: "//scriptlet(")!.lowerBound...]
        .trimmingCharacters(in: .whitespacesAndNewlines)
    try ScriptletParser.parse(cosmeticRuleContent: content).args.forEach { print($0) }
}
```

Swift 6.4.2, macOS 27.3. Compared with AGTree in tsurlfilter `6962396` and `src/js/arglist-parser.js` in uBlock `826b4d2`. Lists as served on 2027-01-02.

</details>

Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>
Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>
