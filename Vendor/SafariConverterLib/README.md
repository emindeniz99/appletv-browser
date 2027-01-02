# SafariConverterLib (vendored)

AdGuard's filter list converter and advanced-rule engine, copied from
<https://github.com/AdguardTeam/SafariConverterLib> at
`44a3ba4a78f8fa6876e307b8aef3e2ae481f71b8` (tag v4.3.4). Licence: GPL-3.0,
in `LICENSE` next to this file.

**Seven-day rule exception, for SafariConverterLib 4.3.2 only.** 4.3.2 was
released on 2026-11-19 and would have cleared the rule (AGENTS.md, "New
releases wait seven days") on 2026-11-26. It came in on 2026-11-21 because
it fixes GHSA-m8p4-xghg-8g4c: 4.3.1 let a list's CSS rule make pages load an
address of the list author's choosing. The owner approved the exception for
this version, in chat, on 2026-11-21. It covers no other version: the next
one waits its seven days. (Written without the tag's `v` so the update
script, which moves every `v<tag>` here, leaves this record alone.)

- `Sources/ContentBlockerConverter` and `Sources/FilterEngine` are upstream's
  files, byte for byte, read line by line before they came in
  ([`docs/audits/2026-11-07-safariconverterlib.md`](../../docs/audits/2026-11-07-safariconverterlib.md)),
  with four changes of ours. First, `FilterEngine` reads integers out of small `Data`
  values with `loadUnaligned` where upstream uses `load` (six reads in
  `FilterRuleStorage.swift`, `FilterRuleSerialization.swift` and
  `EngineMeta.swift`). `load` needs aligned bytes, and a Debug build of the app
  trapped at launch on the first one ("load from misaligned raw pointer",
  docs/bugs/2026-11-07-debug-unaligned-read.md). `FilterEngineAlignmentTests` in `Packages/BrowserCore` fails
  when an update brings an aligned load back.
  Second, scriptlet arguments keep their backslashes:
  `ScriptletParser.extractArguments` removes a backslash only before the
  argument's own quote, as AdGuard's own parser does (upstream also turned
  `\\` into `\`), and `RuleConverter.convertUboScriptletRule` reads uBO's
  `+js(...)` arguments as uBO does and quotes them for that parser
  (`uboScriptletArguments`, `quotedScriptletArgument`; upstream split on
  `", "` and wrapped each piece in quotes unescaped). Third, since 4.3.4,
  `RuleConverter.wrapInDoubleQuotes`, which quotes Adblock Plus snippet
  arguments, quotes them with `quotedScriptletArgument` as well; upstream
  escapes every backslash there for its own parser, which unescapes `\\`
  where ours does not. Fourth, a `$popup` rule is for windows alone:
  `BlockerEntryFactory.addLoadContext` limits it to the top page, unless the
  rule also names `$document` or `$subdocument` (`NetworkRule.isPopupOnly`);
  upstream's also blocked frames
  (docs/bugs/2027-01-02-popup-rules-block-frames.md). The idea is upstream's
  open pull request 127; drop ours when a release has it, if
  `$frame,xhr,popup` still reaches frames there. All four are marked "Local
  change" in the source.
  Audit findings 16 and 17 and the v4.3.4 section have the causes;
  `ScriptletArgumentTests` in `Packages/BrowserCore` fails when an update
  brings the second or third back, and `SafariListConverterTests` ("A $popup
  rule …") the fourth. None of them touches the CSS check that 4.3.2
  added; `CSSAddressTests` fails when an update loses it.
- `Sources/ContentBlockerConverter/ContentBlockerConverterVersion.swift` is
  ours. Upstream generates it with its `GenerateVersion` build plugin, which
  Xcode will not run until someone trusts it; the file holds the values the
  plugin generated at this commit.
- `Package.swift` is ours: the two targets, no plugin, no command-line tool,
  and the dependencies at exact versions (PunycodeSwift 3.0.0, swift-psl
  1.1.226; neither has a plugin).

The app reaches it through `BrowserBlocking` in `Packages/BrowserCore`.

## Updating

```bash
scripts/vendor/update-safariconverter.sh            # the newest v* release tag
scripts/vendor/update-safariconverter.sh v4.3.4     # or a tag or a full commit
```

It fetches that revision into a temporary folder, replaces the two source
folders and `LICENSE`, puts back each file with a local change that
upstream did not change and names the ones it did change (merge those by
hand), writes the versions into
`ContentBlockerConverterVersion.swift` from upstream's `CHANGELOG.md` and
`Extension/package.json` (nothing from upstream runs), moves the pinned
commit here, in `Package.swift`, `docs/SOURCES.md`,
`Packages/BrowserCore/Package.swift` and `scripts/blocklists/build.sh`, and
prints the files added, removed and changed, the line delta, upstream's
dependency pins and `git diff --stat`. It never commits.

The tag and the versions are upstream's text, and they land in a script
that runs and in Swift. So the script takes only a plain release tag
(`vX.Y.Z`) or a full commit, passes over any other tag when it looks for the
newest, and stops with status 2, before it changes anything, on a version
that is not plain. It ends with status 3 when a local change needs a merge
by hand.

Then:

1. Read the diff to the audit's standard and add what you found to
   `docs/audits/`.
2. Move the PunycodeSwift and swift-psl pins in `Package.swift` here (and
   swift-psl in `Packages/BrowserCore/Package.swift`) if upstream moved them.
3. Rebuild the block lists (`scripts/blocklists/build.sh`), run the tests,
   then commit.
