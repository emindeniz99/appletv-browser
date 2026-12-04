# Audit: PunycodeSwift 3.0.0 to 5.0.0, 2026-12-04

Read before moving the vendored converter's PunycodeSwift pin from 3.0.0
to 5.0.0 (released 2026-11-23, so past the seven-day rule on 2026-11-30).
The first audit
([`2026-11-07-safariconverterlib.md`](2026-11-07-safariconverterlib.md))
read 3.0.0 whole. This one reads every line between the two tags. The
questions: does the encoding the converter calls change; does anything new
run at build time; does the package bring dependencies or plugins.

| What | Revision | Lines read | Verdict |
| --- | --- | --- | --- |
| `Sources/` | `3.0.0` (`30a462b`) to `5.0.0` (`810da54`), 80 commits | 3 files, +201 −24, every line | Pass |
| `Package.swift`, `LICENSE` | same | +10 −4 | Pass, with the platform note below |
| `Tests/` | same | +132 | Read; they confirm the behaviour below |
| The rest: CI workflows, fastlane, `run.sh`, `scripts/gen_docs.sh`, the Xcode project, Gemfile, docs | same | 71 files, +1,158 −8,588 (7,563 of the removed lines are the generated jazzy site) | Nothing of it reaches a SwiftPM build |
| GitHub security advisories | repository and global database, 2026-12-04 | none | none |

Verdict: **the code passes, and the update is blocked.** swift-psl, our
other dependency of the converter, declares
`.package(url: "https://github.com/gumob/PunycodeSwift.git", exact: "3.0.0")`
in every release up to its head on 2026-12-04 (`39b7536`, v1.1.213), and
SwiftPM resolves one version per package across the graph. With 5.0.0 in
our manifest it stops:

```text
error: Dependencies could not be resolved because root depends on 'swift-psl' 1.1.209.
'swift-psl' 1.1.209 cannot be used because 'swift-psl' 1.1.209 depends on 'punycodeswift' 3.0.0 and root depends on 'punycodeswift' 5.0.0.
```

(`swift package resolve --package-path Vendor/SafariConverterLib` with
`exact: "5.0.0"`, 2026-12-04.) swift-psl uses PunycodeSwift only in its
`ResourceBuilder` tool, which we do not build, but the constraint still
applies. Every 4.x release is excluded the same way, so 3.0.0 is the newest
version that resolves, and the pin stays there. The converter's API did not
change (below), so no local change to the vendored files would help.

What would unblock it, in order of cost:

1. swift-psl moves its pin (to `futamura` and 5.x). Then move ours, add
   `.macOS(.v12)` to the vendored `Package.swift` (below), and run the
   comparison under [Our lists](#our-lists) for real. AdGuard's
   SafariConverterLib still asks for 3.0.0 too, which does not block us:
   we use our own manifest.
2. Vendor swift-psl's `PublicSuffixList` target, which has no
   dependencies. It would then need its own update path for the list
   data, which changes every day. Not worth it for this update.

Staying on 3.0.0 is safe for us. Its known defects are on the decoding
side, which nothing calls (4.0.0's fix, PunycodeSwift issue 78), or need a carriage
return, which never reaches it (first audit, finding 11). The 3.0.0
encoder's arithmetic cannot overflow a 64-bit `Int` for any domain a list
can hold.

## How it was fetched

`git clone https://github.com/futamura/PunycodeSwift.git` into a scratch
folder on the external disk, with one worktree per tag. Nothing in it ran.

- Both tags are lightweight. `3.0.0` is `30a462b`, the commit our pins
  name. `5.0.0` is `810da54`, a merge commit made on GitHub, which signed
  it; the key was not checked here.
- The GitHub releases: 4.0.0 to 4.0.4 between 2026-08-18 and 2026-10-05,
  5.0.0 on 2026-11-23.
- `LICENSE` is MIT before and after. Only the copyright holder's name
  changed, from "Gumob" to "Kojiro Futamura" (the same author, renamed
  with the account).
- 3.0.0's CI deleted and re-pushed a tag when its version was built again
  (`update_tag` in `.github/workflows/main.yml`). 4.0.0 removed that, and
  its release workflow refuses to replace a tag. Our pins name the
  revision, so a moved tag would fail to resolve rather than bring other
  code; that was true before too.

## What the converter calls

`import Punycode` appears in two vendored files, and both call only
`String.idnaEncoded`, only on a domain that holds a non-ASCII character:

- `NetworkRuleParser.encodeDomainIfRequired`: the domain of a pattern
  that starts with `||`, `//`, `://`, `http://`, `|https://`, `|ws://` and
  the like, as `extractDomain` finds it. That function
  accepts only lowercase ASCII letters, digits, `-`, `.` and non-ASCII
  bytes, and returns no domain otherwise. If the encoding returns nil, the
  pattern stays as written, and `SimpleRegex` then rejects it as
  non-ASCII, so the rule fails to convert.
- `Rule.addDomains`: each domain of a `$domain=`/`$from=` list and of a
  cosmetic rule's domain list (`a.com,b.com##…`). If the encoding returns
  nil, the domain stays as written.

`idnaEncoded` keeps its name and type (`String?`) in 5.0.0. Nothing calls
`punycodeEncoded`, the decoding side, or the new URL functions.

## Changes in the encoding

All in `Sources/Punycode.swift` (`encodeIDNA`, `encodePunycode`) and
`Sources/Helpers.swift` (`isValid`):

1. **The name is mapped before encoding (4.0.0).** 3.0.0 split on `.` and
   lowercased only the labels that needed encoding. 5.0.0 first applies
   NFKC (`precomposedStringWithCompatibilityMapping`), lowercases the whole
   name, applies NFC, and turns U+3002 (ideographic full stop) into `.`;
   NFKC already turns U+FF0E into `.` and U+FF61 into U+3002. What changes
   for a rule:
   - Full-width and other compatibility forms fold: `ＧＯＯ．ＧＬ`
     becomes `goo.gl`, where 3.0.0 made one `xn--` label of it.
   - A decomposed name (`bu\u{0308}cher.de`) encodes like the composed one
     (`xn--bcher-kva.de`).
   - `例え。jp` is two labels.
   - The ASCII labels of a non-ASCII domain in a domain list are lowercased:
     `$domain=Bücher.DE` gives `xn--bcher-kva.de`, where 3.0.0 kept `DE`.
     In a `||` pattern this cannot happen, since `extractDomain` rejects
     uppercase ASCII.

   Each of these is closer to the host a browser sends, which is mapped
   by UTS #46. 5.0.0 does not apply the whole UTS #46 table, which, for
   example, removes U+200B (zero-width space); neither version does.
2. **C1 control characters (U+0080 to U+009F) make the encoding fail
   (4.0.0).** `isValid` changed from "below U+D880 or from U+E000" (every
   scalar Swift can hold) to "not U+0080 to U+009F". 3.0.0 encoded such a
   label; 5.0.0 returns nil. A `||` rule with one then fails to convert. In
   a domain list the raw domain is kept and reaches WebKit's JSON as
   non-ASCII; what WebKit does with that was not checked. No domain in our
   lists has one.
3. **Overflow checks (4.0.0).** `delta` is now advanced with
   `multipliedReportingOverflow`/`addingReportingOverflow` and the encoding
   returns nil on overflow, where 3.0.0 trapped. Unreachable for a domain,
   as before.
4. **Unchanged:** the counting that loops forever on `"\r\n"` (finding 11
   of the first audit) is still there: `handled` counts `Character`s of the
   output and the loop runs to the count of scalars. Lines are still split
   on every newline before conversion.

The decoding side gained the overflow checks, a check for input that ends
mid-number, the C1 check and a case-insensitive `xn--`; nothing calls it.
`idnaEncodedURL`/`idnaDecodedURL` are new and unused.

## Build-time code and dependencies

- `Package.swift`: tools 5.1 to 5.9; no dependencies, no plugins, no
  `unsafeFlags`, one library and one test target, as before. 4.0.0
  declares platforms (macOS 10.13, iOS 12, tvOS 12, watchOS 4, visionOS
  1), and 5.0.0 raises them to macOS 12, iOS 15, tvOS 15, watchOS 9,
  visionOS 1.
- **Platform note.** The vendored converter's manifest names only tvOS 26,
  so on the Mac (the block list builder, the package tests) SwiftPM gives
  its targets the default macOS floor, 10.13, below 5.0.0's 12. When the
  move becomes possible, the manifest needs `.macOS(.v12)` or higher. Not
  verified: resolution fails first.
- The Xcode project lost its "Lint codes with swift-format" shell phase,
  which rewrote sources on every build. SwiftPM never used the project.
- The rest (CI, fastlane lanes, `run.sh`, the DocC script, the Swift
  Package Index file) runs only on the maintainer's machine or runners.
  CocoaPods publishing ended with 4.0.0.

## Our lists

**No rule in the default lists would encode differently.** The lists were
fetched on 2026-12-04 by `mise run blocklists` (6 groups, 358,702 rules,
PunycodeSwift 3.0.0). Seven rules have a non-ASCII domain where the
converter looks for one, five distinct domains:

| Group | Rules | Domains |
| --- | ---: | --- |
| ads | 1 | `bahisşirketleri*.com` (a `||` pattern; `extractDomain` rejects the `*`, so neither version encodes it) |
| annoyances | 6 | `przesył-energii.pl`, `inkomstförsäkring.se`, `wanderwege-graubünden.ch` (cosmetic domain lists), `ariel.jp` followed by U+200B (an exception) |

Each one is already NFC and lowercase and has no compatibility form, so
the 5.0.0 mapping leaves it as 3.0.0 reads it. `ariel.jp` with its
zero-width space encodes to an `xn--` label under both versions and so
never matches the site; that is the list's typo, and the rule is an
exception that does nothing either way.

How: [`2026-12-04-punycodeswift-5.0.0/idn_mapping.py`](2026-12-04-punycodeswift-5.0.0/idn_mapping.py)
over `$BLOCKLIST_WORK/lists/group-*.txt`. It finds the domains as the two
call sites above do (erring towards more), and compares 3.0.0's labels with
5.0.0's mapping, done with Python's NFKC, NFC and lowercase. It reads the
code, not runs it: 5.0.0 cannot be built here (the verdict), so the
`rule-dump` comparison of both versions that the Scriptlets audit made was
not possible.

## When the pin can move

1. Move the exact pin in `Vendor/SafariConverterLib/Package.swift` and add
   `.macOS(.v12)` there.
2. Resolve and put `futamura` back by hand in all three `Package.resolved`
   files, then resolve again and check that nothing changes
   (`lint:package-urls`; the swift-psl row in
   [`SOURCES.md`](../SOURCES.md#watching-for-new-commits)).
3. Run `rule-dump` over the group texts under both versions and compare
   with `cmp`, and add a package test with non-ASCII domains in `||`
   patterns and `$domain=` lists, including the four mapping cases above.
4. Update `THIRD_PARTY_NOTICES.md` (the copyright line changed), the
   vendored README and `SOURCES.md`.
