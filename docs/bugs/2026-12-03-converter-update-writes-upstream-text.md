# The converter's update script writes upstream's tag and version text into a shell script and a Swift file

Status: fixed (62fc4341)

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

## Fix

- **The tag.** Looking for the newest, the script sorts only the tags that
  match `^v[0-9]+(\.[0-9]+){1,3}$` and prints the others it passed over. A
  tag or commit given as the argument must be such a tag or 40 hex digits,
  or the script stops with status 2 before it fetches anything. For a
  commit, the README's tag is the newest plain one at that commit, or
  `none`.
- **The versions.** The CHANGELOG heading and the two package versions
  must match `^[0-9]+(\.[0-9]+){1,3}(-[0-9A-Za-z.]+)?$`, or the script
  stops with status 2 before it changes a file. No quote, `$`, backslash or
  space can pass.
- **The writing.** `build.sh`'s label is now single-quoted, so text there
  is never expanded. The Python that writes the Swift file passes a
  function to `re.sub`, so a backslash in the value is not read as a group.
- **The merge.** The script ends with status 3 when a local change needs a
  merge by hand.

`scripts/vendor/test_update_safariconverter.py` runs the real script
against a local stand-in for upstream (`WB_CONVERTER_UPSTREAM`, a new
variable for the tests). On main with only that variable added, 7 of its 8
tests failed: the hostile newest tag went into `build.sh` and the README;
a hostile tag as the argument was fetched; three hostile headings and a
package version went into the Swift file; the merge case exited 0; and the
double-quoted label ran `touch`. The plain release passed on both.

The class guard is the same test file, now in `mise run test:scripts`:
every input upstream chooses has a hostile case, and the label has a test
that it stays a literal. A search of `scripts/` for `ls-remote`, `sort -V`
and `CHANGELOG` found no other script that writes upstream's tag or
version into a file.
