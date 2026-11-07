#!/bin/bash
# Builds the block lists the app bundles (Browser/Resources/Blocklists, ignored by git).
#
# 1. Builds AdGuard's SafariConverterLib ConverterTool at a pinned commit, outside the repo.
# 2. Builds and runs blocklist-builder (scripts/blocklists), which fetches the default lists
#    and the two catalogs, converts each group with ConverterTool and writes the JSON files
#    and blocklist-manifest.json.
#
# Usage: scripts/blocklists/build.sh
# The tools and downloads go to /Volumes/<disk>/tools when that disk is mounted, else to
# build/ in the repo. BLOCKLIST_TOOLS and BLOCKLIST_WORK override the two folders.

set -euo pipefail

# SafariConverterLib v4.3.1. Read before moving the pin: Package.swift, Plugins/, and
# Sources/CommandLineWrapper (see docs/SOURCES.md for what was checked).
CONVERTER_REPO="https://github.com/AdguardTeam/SafariConverterLib.git"
CONVERTER_COMMIT="1cfdcaf042880a5e0027a8fc6f7ebf9ee667acc9"
CONVERTER_TAG="v4.3.1"

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
if [[ -d /Volumes/<disk>/tools ]]; then
    DEFAULT_ROOT="/Volumes/<disk>/tools"
else
    DEFAULT_ROOT="${REPO}/build"
fi
TOOLS="${BLOCKLIST_TOOLS:-${DEFAULT_ROOT}/safariconverter}"
WORK="${BLOCKLIST_WORK:-${DEFAULT_ROOT}/blocklists}"
OUTPUT="${REPO}/Browser/Resources/Blocklists"

if [[ ! -d "${TOOLS}/src/.git" ]]; then
    git clone --quiet "${CONVERTER_REPO}" "${TOOLS}/src"
fi
if [[ "$(git -C "${TOOLS}/src" rev-parse HEAD)" != "${CONVERTER_COMMIT}" ]]; then
    git -C "${TOOLS}/src" fetch --quiet origin
    git -C "${TOOLS}/src" checkout --quiet --detach "${CONVERTER_COMMIT}"
fi
if [[ "$(git -C "${TOOLS}/src" rev-parse HEAD)" != "${CONVERTER_COMMIT}" ]]; then
    echo "error: ${TOOLS}/src is not at ${CONVERTER_COMMIT}" >&2
    exit 1
fi
if [[ -n "$(git -C "${TOOLS}/src" status --porcelain)" ]]; then
    echo "error: ${TOOLS}/src has local changes; refusing to build from it" >&2
    exit 1
fi

echo "Building ConverterTool ${CONVERTER_TAG} (${CONVERTER_COMMIT:0:7})"
# --force-resolved-versions builds the dependencies at the revisions in the converter's own
# Package.resolved.
swift build --quiet -c release --product ConverterTool --package-path "${TOOLS}/src" \
    --scratch-path "${TOOLS}/build" --force-resolved-versions
CONVERTER="${TOOLS}/build/release/ConverterTool"

echo "Building blocklist-builder"
swift build --quiet -c release --package-path "${REPO}/scripts/blocklists" --scratch-path "${WORK}/builder"

"${WORK}/builder/release/blocklist-builder" \
    --converter "${CONVERTER}" \
    --converter-label "SafariConverterLib ${CONVERTER_TAG} (${CONVERTER_COMMIT:0:7}), --safari-version 26" \
    --output "${OUTPUT}" \
    --work "${WORK}/lists"
