"""What scripts/vendor/update-safariconverter.sh would write for a tag and a CHANGELOG heading an
upstream chose, replayed on this checkout's files with the script's own two substitutions. Nothing
is fetched and nothing is written. For docs/audits/2026-12-03-review-since-1116.md, finding L4.
Run: run.sh.
"""

import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[3]
BUILD = ROOT / "scripts/blocklists/build.sh"
VERSION = ROOT / "Vendor/SafariConverterLib/Sources/ContentBlockerConverter/ContentBlockerConverterVersion.swift"

# A tag git accepts as a ref name and `sort -V | tail -1` picks as the newest.
old_tag = re.search(r"SafariConverterLib (v[0-9.]+) ", BUILD.read_text(encoding="utf-8")).group(1)
new_tag = "v99.0.0$(touch${IFS}x)"
line = next(text for text in BUILD.read_text(encoding="utf-8").split("\n") if old_tag in text)
print("build.sh after the update:      ", line.replace(old_tag, new_tag))

# The first released heading of upstream's CHANGELOG.md, as the script's sed reads it.
library = '4.4.0"; print("x") //'
text = VERSION.read_text(encoding="utf-8")
written = re.sub(r'(public static let %s = ")[^"]*(")' % "library", r"\g<1>%s\g<2>" % library, text)
print("version file after the update:  ", next(t for t in written.split("\n") if "static let library" in t).strip())
