#!/bin/sh
# Writes build-info.json into the app bundle: the commit (with -dirty when the checkout had
# uncommitted changes, new files included), the branch and the build time, so a build on the
# TV can be told apart from every other one (Settings, and the launch line in the diagnostics
# log).
out="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}/build-info.json"
# Xcode's script sandbox cannot read a worktree's git folder, so scripts/device/install.sh
# reads git outside it and passes WB_BUILD_COMMIT and WB_BUILD_BRANCH as build settings.
commit="${WB_BUILD_COMMIT:-}"
branch="${WB_BUILD_BRANCH:-}"
if [ -z "$commit" ]; then
    commit=$(git -C "${SRCROOT}" rev-parse --short=12 HEAD 2>/dev/null || echo unknown)
    branch=$(git -C "${SRCROOT}" rev-parse --abbrev-ref HEAD 2>/dev/null || echo unknown)
    if [ "$commit" != unknown ] && [ -n "$(git -C "${SRCROOT}" status --porcelain 2>/dev/null | head -1)" ]; then
        commit="${commit}-dirty"
    fi
fi
built=$(date -u +%Y-%m-%dT%H:%M:%SZ)
printf '{"commit":"%s","branch":"%s","built":"%s"}\n' "$commit" "$branch" "$built" > "$out"
