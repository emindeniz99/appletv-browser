#!/bin/bash
# Builds the block lists the app bundles (Browser/Resources/Blocklists, ignored by git).
#
# Builds and runs blocklist-builder (scripts/blocklists), which fetches the default lists and the
# two catalogs, converts each group with SafariConverterLib (linked through BrowserBlocking, at
# the revision Packages/BrowserCore/Package.swift pins) and writes the JSON files and
# blocklist-manifest.json.
#
# Usage: scripts/blocklists/build.sh
# The build and downloads go to /Volumes/<disk>/tools when that disk is mounted, else to build/
# in the repo. BLOCKLIST_WORK overrides the folder.

set -euo pipefail

# The converter's version, for the manifest. The pin itself is in Packages/BrowserCore/Package.swift.
CONVERTER_LABEL="SafariConverterLib v4.3.1 (1cfdcaf), Safari 26"

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
if [[ -d /Volumes/<disk>/tools ]]; then
    DEFAULT_ROOT="/Volumes/<disk>/tools"
else
    DEFAULT_ROOT="${REPO}/build"
fi
WORK="${BLOCKLIST_WORK:-${DEFAULT_ROOT}/blocklists}"
OUTPUT="${REPO}/Browser/Resources/Blocklists"

echo "Building blocklist-builder"
# --force-resolved-versions builds the dependencies at the revisions in the committed
# Package.resolved, and fails instead of moving them.
swift build --quiet -c release --package-path "${REPO}/scripts/blocklists" --scratch-path "${WORK}/builder" \
    --force-resolved-versions

"${WORK}/builder/release/blocklist-builder" \
    --converter-label "${CONVERTER_LABEL}" \
    --output "${OUTPUT}" \
    --work "${WORK}/lists"
