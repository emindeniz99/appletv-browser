#!/bin/sh
# xcodebuild with the compile cache every checkout shares (docs/testing.md, Compile cache): a
# worktree's build reuses what another worktree, or an earlier commit, already compiled.
# Usage: scripts/xcodebuild.sh <xcodebuild arguments>
#   First installs and copies PDF.js (mise run pdfjs: Vendor/pdfjs/bun.lock into
#   Browser/Resources/PDFjs.bundle, which git ignores), so every build from the scripts, the merge
#   gate's Release build included, bundles the version the lockfile names. Then adds
#   Config/CompileCache.xcconfig and the cache folder, runs xcodebuild, and deletes cache
#   generations older than the two in use. Run it under the "xcode-build" lock
#   (scripts/lock.sh) like any build.
# Environment: WB_WORK_ROOT (docs/testing.md, Work folder; default build/): the cache is
# $WB_WORK_ROOT/xcode-cas, so checkouts share it only when they share WB_WORK_ROOT.
# WB_DISTRIBUTION=YES passes Config/Distribution.xcconfig instead, which includes
# CompileCache.xcconfig and compiles out every testing hook (docs/testing.md, The distribution
# build; scripts/distribution/build.sh).
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
cas=${WB_WORK_ROOT:-$root/build}/xcode-cas
# Automatic signing registers the bundle id, its Top Shelf child and its App Group with the
# signing team. The repository's default id is for the simulator, never for registering: a device
# build needs APP_BUNDLE_ID in Config/Local.xcconfig (README.md, Names).
for arg in "$@"; do
    if [ "$arg" = -allowProvisioningUpdates ]; then
        id=$("$root/scripts/bundle-id.sh") || exit 1
        default=$(sed -n -E 's/^APP_BUNDLE_ID[[:space:]]*=[[:space:]]*([^[:space:]]+).*/\1/p' "$root/Config/Signing.xcconfig")
        if [ "$id" = "$default" ]; then
            echo "error: -allowProvisioningUpdates with the default bundle id $id would register it with" >&2
            echo "       your team; set APP_BUNDLE_ID in Config/Local.xcconfig (README.md, Names)" >&2
            exit 1
        fi
    fi
done
if ! mise -C "$root" run pdfjs >/dev/null; then
    echo "error: mise run pdfjs failed: PDF.js could not be installed from Vendor/pdfjs/bun.lock" >&2
    exit 1
fi
xcconfig="$root/Config/CompileCache.xcconfig"
if [ "${WB_DISTRIBUTION:-NO}" = YES ]; then
    xcconfig="$root/Config/Distribution.xcconfig"
fi
xcodebuild -xcconfig "$xcconfig" COMPILATION_CACHE_CAS_PATH="$cas" "$@"
status=$?
if [ -d "$cas/builtin" ]; then
    xcrun llvm-cas --cas "$cas/builtin" --prune || echo "warning: could not prune $cas" >&2
fi
exit $status
