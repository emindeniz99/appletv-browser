#!/bin/bash
# The fresh-clone check (docs/testing.md#the-fresh-clone-check): does a new clone of this
# repository build and test with nothing but what git holds, on a machine without devlock?
#   scripts/fresh-clone-check.sh [--keep]          (mise run fresh-clone-check [-- --keep])
# It clones this checkout's HEAD (committed work only) with `git clone --no-local` into
# $WB_WORK_ROOT/fresh-clone-<time>/repo (default build/), so the clone has no Config/Local.xcconfig,
# no mise.local.toml and no block lists. Then, in the clone, each step after the one before passed:
#   mise trust && mise install; mise run blocklists; mise run pdfjs; mise run lint; mise run test;
#   a Debug build for the tvOS simulator with signing off (scripts/xcodebuild.sh, arm64 only).
# Every step runs with devlock hidden from PATH and without WB_WORK_ROOT, as on a contributor's
# Mac: the locks fall back (scripts/lock.sh) and every build lands inside the clone, so it starts
# cold (no shared compile cache) and takes several minutes. Each step runs in its own process
# group, which is killed when the step ends, so a test host it leaves behind does not live on.
# The package tests hold no native-tests lock here: run nothing else heavy at the same time.
# Prints each step's result and time; logs stay in fresh-clone-<time>/logs. The clone is deleted
# at the end, passed or not, unless --keep.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
keep=0
case "${1:-}" in
"") ;;
--keep) keep=1 ;;
*) echo "usage: scripts/fresh-clone-check.sh [--keep]" >&2; exit 2 ;;
esac
base="${WB_WORK_ROOT:-$root/build}/fresh-clone-$(date -u +%Y%m%dT%H%M%SZ)"
clone="$base/repo"
logs="$base/logs"
mkdir -p "$logs" "$base/path"
commit=$(git -C "$root" rev-parse HEAD)
echo "fresh-clone check of $(git -C "$root" log -1 --format='%h %s' "$commit")"
if [ -n "$(git -C "$root" status --porcelain --untracked-files=no)" ]; then
    echo "note: this checkout has uncommitted changes; the check sees only the commit"
fi

# PATH without devlock: a folder that holds it is replaced by one that links everything else in it.
path=""
mirrors=0
IFS=: read -ra dirs <<<"$PATH"
for dir in "${dirs[@]}"; do
    if [ -n "$dir" ] && [ -e "$dir/devlock" ]; then
        mirrors=$((mirrors + 1))
        mirror="$base/path/$mirrors"
        mkdir -p "$mirror"
        for file in "$dir"/*; do
            [ "$(basename "$file")" = devlock ] || ln -s "$file" "$mirror/"
        done
        dir=$mirror
    fi
    path="${path:+$path:}$dir"
done
if PATH="$path" command -v devlock >/dev/null; then echo "error: devlock is still on PATH" >&2; exit 1; fi
echo "devlock hidden from PATH ($mirrors folder(s) replaced); clone: $clone"

summary=()
total=$(date +%s)
running=""
finish() {
    # Stopped by hand (Ctrl-C): the step's process group is not in front, so stop it here.
    if [ -n "$running" ]; then kill -KILL -- -"$running" 2>/dev/null || true; fi
    echo "summary:"
    printf '%s\n' "${summary[@]}"
    if [ "$keep" = 1 ]; then echo "kept: $clone"; else rm -rf "$clone"; fi
    echo "logs: $logs"
}
trap finish EXIT
trap 'exit 130' INT TERM
# step <name> <command…>: runs it in the clone as a contributor would; stops the check on a failure.
step() {
    local name=$1 log="$logs/$1.log" started status=0 pid
    shift
    started=$(date +%s)
    set -m
    (cd "$clone" && exec env -u WB_WORK_ROOT -u WB_LOCK_NOTICE PATH="$path" "$@") >"$log" 2>&1 &
    pid=$!
    running=$pid
    wait "$pid" || status=$?
    set +m
    kill -KILL -- -"$pid" 2>/dev/null || true
    running=""
    local line
    line=$(printf '%-8s %-14s %5d s' "$([ "$status" = 0 ] && echo ok || echo FAILED)" "$name" $(($(date +%s) - started)))
    summary+=("$line")
    echo "$line"
    if [ "$status" != 0 ]; then
        tail -25 "$log"
        summary+=("FAILED at $name (exit $status, log: $log); later steps did not run")
        exit 1
    fi
}

started=$(date +%s)
git clone -q --no-local "$root" "$clone" >"$logs/clone.log" 2>&1
git -C "$clone" checkout -q --detach "$commit"
for ignored in Config/Local.xcconfig mise.local.toml Browser/Resources/Blocklists; do
    if [ -e "$clone/$ignored" ]; then echo "error: the clone has $ignored, which git should not hold" >&2; exit 1; fi
done
summary+=("$(printf '%-8s %-14s %5d s' ok clone $(($(date +%s) - started)))")
echo "${summary[0]}"

step mise-install sh -c 'mise trust && mise install'
step blocklists mise run blocklists
step pdfjs mise run pdfjs
step lint mise run lint
step test mise run test
step sim-build mise exec -- scripts/lock.sh run xcode-build "fresh-clone check: Debug simulator build" 1800 -- \
    scripts/xcodebuild.sh -project Browser.xcodeproj -scheme Browser -configuration Debug \
    -destination 'generic/platform=tvOS Simulator' ARCHS=arm64 -derivedDataPath build/DerivedData \
    CODE_SIGNING_ALLOWED=NO build -quiet
summary+=("all steps passed in $(($(date +%s) - total)) s")
