#!/bin/bash
# Runs the four checks of docs/audits/2026-12-03-review-since-1116.md and prints what they find.
# They read this checkout and write nothing. Usage: run.sh (needs mise's Bun and Python).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
echo "== link-rules.mts"
mise -C "$root" exec -- bun "$here/link-rules.mts"
echo "== table-placeholders.mts"
mise -C "$root" exec -- bun "$here/table-placeholders.mts"
echo "== catalog-formats.py"
mise -C "$root" exec -- python -I "$here/catalog-formats.py"
echo "== vendor-text.py"
mise -C "$root" exec -- python -I "$here/vendor-text.py"
echo "== git check-ref-format on the tag vendor-text.py uses"
git check-ref-format 'refs/tags/v99.0.0$(touch${IFS}x)' && echo "git accepts it as a tag name"
