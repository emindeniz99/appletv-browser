#!/bin/bash
# Puts into a checkout what git ignores but a build needs: the signing team
# (Config/Local.xcconfig), this machine's mise env (mise.local.toml) and the bundled block lists,
# copied from the repository's main checkout, and the PDF.js bundle at the version
# Vendor/pdfjs/package.json names. A new worktree has none of them, so its first build fails; on
# 2026-11-15 the milestone check found that out only at its UI build, after lint and the package
# tests had run.
#   scripts/worktree-inputs.sh [<checkout>]     (default: this script's checkout)
# The merge gate and the milestone check run it; run it once in a new worktree (mise run setup).
set -euo pipefail
tree=$(cd "${1:-$(dirname "$0")/..}" && pwd)
main=$(git -C "$tree" worktree list --porcelain | sed -n '1s/^worktree //p')

if [ "$main" != "$tree" ]; then
    for f in Config/Local.xcconfig mise.local.toml; do
        if [ -f "$main/$f" ]; then cp "$main/$f" "$tree/$f"; fi
    done
    if [ -d "$main/Browser/Resources/Blocklists" ]; then
        rsync -a "$main/Browser/Resources/Blocklists/" "$tree/Browser/Resources/Blocklists/"
    fi
fi
if [ ! -f "$tree/Browser/Resources/Blocklists/blocklist-manifest.json" ]; then
    echo "error: no block lists in $tree/Browser/Resources/Blocklists." \
        "Run mise run blocklists in $main (docs/testing.md, Block lists)." >&2
    exit 1
fi

want=$(sed -n -E 's/.*"pdfjs-dist"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' "$tree/Vendor/pdfjs/package.json")
if [ ! -f "$tree/Browser/Resources/PDFjs.bundle/pdfjs-dist@$want" ]; then
    mise -C "$tree" run pdfjs
fi
