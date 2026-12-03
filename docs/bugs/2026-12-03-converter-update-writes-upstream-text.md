# The converter's update script writes upstream's tag and version text into a shell script and a Swift file

Status: open

Found on 2026-12-03 by the security review of everything since `603f6ef`
([audit](../audits/2026-12-03-review-since-1116.md), L4), low. Line
numbers are main `00282b28`.

## What happens

`scripts/vendor/update-safariconverter.sh` says "Nothing from upstream
runs". Two of its inputs are text that upstream chooses, and it writes
both into files that run or compile:

- **The tag.** With no argument it takes the newest `v*` tag by `sort -V`
  (`:52`) and puts it wherever the old tag stands in five files
  (`:148-156`). One is `scripts/blocklists/build.sh:16`, inside a
  double-quoted string: `CONVERTER_LABEL="SafariConverterLib v4.3.2 (…)"`.
  git accepts `v99.0.0$(touch${IFS}x)` as a tag name, and `sort -V` puts
  it last. The next `mise run blocklists`, on the Mac and in CI, would run
  the command inside it.
- **The version.** The first released heading of upstream's
  `CHANGELOG.md`, up to its `]` (`:81`), goes between the quotes of
  `public static let library = "…"` in
  `ContentBlockerConverterVersion.swift` (`:135`). A heading with a quote
  ends the string, and the rest is Swift.

[`vendor-text.py`](../research/2026-12-03-security-review-checks/vendor-text.py)
replays the two substitutions on this checkout's files without fetching
or writing anything (its output is in `results.log` beside it):

```text
CONVERTER_LABEL="SafariConverterLib v99.0.0$(touch${IFS}x) (175c4b8), Safari 26"
public static let library = "4.4.0"; print("x") //"
```

## Who could use it

Whoever can push a tag or a changelog line to upstream's repository. That
person can also change the Swift sources. Those the owner reads line by
line before the commit
([`audits/2026-11-07-safariconverterlib.md`](../audits/2026-11-07-safariconverterlib.md)).
The tag and the version land in two files the script edits itself, which a
reader of upstream's diff has no reason to open, and `build.sh` runs
before any commit.

A smaller gap in the same script: when upstream changed a file that holds
one of our local changes, the script has already replaced it with
upstream's and only prints its name. It still exits 0.
`FilterEngineAlignmentTests`, `ScriptletArgumentTests` and
`CSSAddressTests` would catch the loss.

## Suggested fix (small)

The script stops unless the tag matches `^v[0-9]+(\.[0-9]+){1,3}$` and
each version `^[0-9][0-9A-Za-z.+-]*$`. It exits with a status of its own
when a local change needs a merge by hand.
