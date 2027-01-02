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
every line break in an issue. The line breaks were taken out the same day.

---

**Title:** Scriptlet arguments differ from AGTree and uBO: `\\` is read as `\`, and `+js()` arguments are split on `", "`

SafariConverterLib 4.3.4 and `master` (`83db39f`) give some scriptlets other arguments than AGTree (as tsurlfilter uses it) and uBlock Origin give them for the same rule. 4.3.4 fixed the rules that were dropped over a quote in an argument; these two are left.

### Steps to reproduce

```swift
import ContentBlockerConverter

let rules = [
    #"giphy.com#%#//scriptlet('trusted-replace-node-text', 'script', 'banner_image', '/"htlAds\\":\[\\".{1,5}\\".*?\]/', '"htlAds\":[]')"#,
    #"example.org#%#//scriptlet('remove-node-text', 'script', '/\\x|-a0/')"#,
    #"9gag.com##+js(rmnt, script, void 0||window\,)"#,
    #"example.org##+js(trusted-click-element, '#a, #b', 2000)"#,
    #"example.org##+js(set, a.b,'')"#,
]

for rule in rules {
    let converted = ContentBlockerConverter()
        .convertArray(rules: [rule], safariVersion: .safari16_4, advancedBlocking: true)
        .advancedRulesText!
    let content = converted[converted.range(of: "//scriptlet(")!.lowerBound...]
        .trimmingCharacters(in: .whitespacesAndNewlines)
    print(try ScriptletParser.parse(cosmeticRuleContent: content).args.joined(separator: "   "))
}
```

### Actual

The arguments after the scriptlet's name, three spaces between them (the converter's own log lines left out):

```text
script   banner_image   /"htlAds\":\[\".{1,5}\".*?\]/   "htlAds\":[]
script   /\x|-a0/
script   void 0||window\,
'#a   #b'   2000
a.b,''
```

`WebExtension.lookup` returns the same arguments from a built engine.

### Expected

Lines 1 and 2 as AGTree reads them, lines 3 to 5 as uBO's `ArglistParser` and AGTree's uBO parser both read them:

```text
script   banner_image   /"htlAds\\":\[\\".{1,5}\\".*?\]/   "htlAds\":[]
script   /\\x|-a0/
script   void 0||window,
#a, #b   2000
a.b   (and an empty second argument)
```

### 1. AdGuard syntax: `\\` in a quoted argument becomes `\`

`ScriptletParser.extractArguments` removes the backslash before the argument's own quote and also the first of two backslashes. AGTree's `QuoteUtils.removeQuotesAndUnescape`, which tsurlfilter's `CosmeticRule` calls for each parameter, removes only the one before the quote.

The first rule is in AdGuard Base filter. Its pattern no longer asks for the backslashes it is there to find. Four more Base filter rules have the second rule's `\\x`. Read as `\x` it matches any text with an "x" in it, and in one of them `remove-node-text` then empties every such script.

Count: 5 of the 11,268 scriptlet rules in today's Safari builds of AdGuard Base, Tracking Protection, Social Media, Mobile Ads and Annoyances get another argument than AGTree gives. All 5 are in Base.

### 2. uBO syntax: `+js()` arguments are split on `", "`

`RuleConverter.convertUboScriptletRule` splits on `", "`, or on `,` when that gives one piece. uBO's `ArglistParser` and AGTree's `UboParameterListParser` split on unescaped commas, read `\,` as a comma, take a quoted argument whole and trim spaces.

Count: in today's uBlock filters, Badware risks, Privacy, Quick fixes and Unbreak, 137 of 10,444 scriptlet rules get other arguments than uBO gives:

- 88 keep `\,`. In about 73 of them it is in a plain string or in a `{n,m}` quantifier, so the match changes. One is uBlock filters' `www.youtube.com##+js(trusted-replace-xhr-response, /"adPlacements.*?([A-Z]"\}|"\}{2\,4})\}\]\,/, …)`.
- 34 are split at other commas.
- 15 keep a backtick quote, a `\'` inside a `'…'` argument, or a space before or after an argument.

### Versions

SafariConverterLib 4.3.4 (`44a3ba4`) and `master` (`83db39f`), Swift 6.4.2, macOS 27.3. Compared with AGTree in tsurlfilter `6962396` and with `src/js/arglist-parser.js` in uBlock `826b4d2`. Lists as served on 2027-01-02.

### Suggested fix

1. `ScriptletParser.extractArguments`: treat a backslash as an escape only before the argument's own quote, as AGTree does.
2. `RuleConverter.convertUboScriptletRule`: split the arguments as uBO does, then quote each one for `ScriptletParser`.

They have to go together: since 4.3.4 `wrapInDoubleQuotes` writes every `\` as `\\` and counts on the parser to undo it.

We run both in a copy of 4.3.4 ([`RuleConverter.swift`](https://github.com/emindeniz99/appletv-browser/blob/8a6316b1c921d23be0a0ecd8a6ea34e01ee7c2cb/Vendor/SafariConverterLib/Sources/ContentBlockerConverter/Rules/RuleConverter.swift#L142-L234), [`ScriptletParser.swift`](https://github.com/emindeniz99/appletv-browser/blob/8a6316b1c921d23be0a0ecd8a6ea34e01ee7c2cb/Vendor/SafariConverterLib/Sources/ContentBlockerConverter/Rules/ScriptletParser.swift#L91-L95)). With it, every rule of the lists above that converts gets the arguments AGTree or uBO gives. On `master` it changes what `testScriptletUboRuleCommas`, `testScriptletUboRuleRawArgsWithQuotes`, `testScriptletAbpRuleMultiple` and `testWrapInDoubleQuotesSpecialCases` expect, so say if you want a pull request.

Related: #93, `4b9f0c2`.

Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>
