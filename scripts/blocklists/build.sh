#!/bin/bash
# Builds the block lists the app bundles (Browser/Resources/Blocklists, ignored by git).
#
# Builds and runs blocklist-builder (scripts/blocklists), which fetches the default lists and the
# two catalogs, converts each group with SafariConverterLib (linked through BrowserBlocking, at
# the revision Packages/BrowserCore/Package.swift pins) and writes the JSON files and
# blocklist-manifest.json.
#
# Usage: scripts/blocklists/build.sh
# The build and downloads go to $WB_WORK_ROOT/blocklists (default build/blocklists in the repo;
# docs/testing.md). BLOCKLIST_WORK overrides the folder.

set -euo pipefail

# The converter's version, for the manifest. The pin itself is in Packages/BrowserCore/Package.swift.
# scripts/vendor/update-safariconverter.sh rewrites it with upstream's tag: single quotes, so no
# text there can run.
CONVERTER_LABEL='SafariConverterLib v4.3.2 (175c4b8), Safari 26'

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="${BLOCKLIST_WORK:-${WB_WORK_ROOT:-${REPO}/build}/blocklists}"
OUTPUT="${REPO}/Browser/Resources/Blocklists"

echo "Building blocklist-builder"
# --force-resolved-versions builds the dependencies at the revisions in the committed
# Package.resolved, and fails instead of moving them.
swift build --quiet -c release --package-path "${REPO}/scripts/blocklists" --scratch-path "${WORK}/builder" \
    --force-resolved-versions

"${WORK}/builder/release/blocklist-builder" \
    --converter-label "${CONVERTER_LABEL}" \
    --library "${REPO}/Browser/Resources/AdGuard/scriptlets/scriptlets.corelibs.json" \
    --output "${OUTPUT}" \
    --work "${WORK}/lists"
