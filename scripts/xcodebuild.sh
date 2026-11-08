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
xcodebuild -xcconfig "$root/Config/CompileCache.xcconfig" COMPILATION_CACHE_CAS_PATH="$cas" "$@"
status=$?
if [ -d "$cas/builtin" ]; then
    xcrun llvm-cas --cas "$cas/builtin" --prune || echo "warning: could not prune $cas" >&2
fi
exit $status
