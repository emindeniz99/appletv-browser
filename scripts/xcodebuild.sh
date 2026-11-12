#!/bin/sh
# xcodebuild with the compile cache every checkout shares (docs/testing.md, Compile cache): a
# worktree's build reuses what another worktree, or an earlier commit, already compiled.
# Usage: scripts/xcodebuild.sh <xcodebuild arguments>
#   Adds Config/CompileCache.xcconfig and the cache folder, runs xcodebuild, then deletes cache
#   generations older than the two in use. Run it under devlock "xcode-build" like any build.
# Environment: WB_WORK_ROOT (docs/testing.md, Work folder; default build/): the cache is
# $WB_WORK_ROOT/xcode-cas, so checkouts share it only when they share WB_WORK_ROOT.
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
xcodebuild -xcconfig "$root/Config/CompileCache.xcconfig" COMPILATION_CACHE_CAS_PATH="$cas" "$@"
status=$?
if [ -d "$cas/builtin" ]; then
    xcrun llvm-cas --cas "$cas/builtin" --prune || echo "warning: could not prune $cas" >&2
fi
exit $status
