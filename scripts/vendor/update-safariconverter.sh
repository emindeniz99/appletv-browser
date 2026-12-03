#!/bin/bash
# Replaces the vendored copy of AdGuard's SafariConverterLib (Vendor/SafariConverterLib) with
# another upstream revision, and prints what changed. It never commits or pushes.
#
# Usage: scripts/vendor/update-safariconverter.sh [<tag-or-commit>]
#        (default: the newest v* release tag)
#
# 1. Fetches that revision into a temporary folder under $WB_WORK_ROOT/vendor-tmp (default
#    build/vendor-tmp in the repo; docs/testing.md).
# 2. Replaces Sources/ContentBlockerConverter and Sources/FilterEngine and LICENSE with
#    upstream's, keeping our ContentBlockerConverterVersion.swift. Our local changes (the
#    vendored README lists them) are the files that differ from upstream's old revision: one
#    upstream did not change is put back, one it changed is named for a merge by hand.
# 3. Writes that file's three versions the way upstream's GenerateVersion plugin would: the
#    first released "## [x.y.z]" in CHANGELOG.md (older releases, which committed the file
#    themselves, wrote "## [vx.y.z]"), and @adguard/scriptlets and
#    @adguard/extended-css from Extension/package.json. Nothing from upstream runs.
# 4. Moves the pinned commit in the vendored README, its Package.swift, docs/SOURCES.md (only
#    "**Vendored** at", so the row's other provenance stays; the watch table's "read through"
#    moves by hand once the code is read),
#    Packages/BrowserCore/Package.swift and scripts/blocklists/build.sh.
# 5. Prints the old and new commit, the files added, removed and changed, the line delta,
#    upstream's dependency pins (PunycodeSwift and swift-psl stay SwiftPM dependencies; move
#    their pins by hand if upstream did) and `git diff --stat`.
#
# The tag and the three versions are text upstream chooses, and they land in build.sh (which
# runs) and in Swift. So the script takes only a plain tag (vX.Y.Z), passes over any other when
# it looks for the newest, and stops with status 2, before it changes anything, on a tag or a
# version that is not plain (docs/bugs/2026-12-03-converter-update-writes-upstream-text.md).
# It ends with status 3 when a local change needs a merge by hand: the files are written, but
# the update is not done.
#
# Read docs/audits/2026-11-07-safariconverterlib.md first: a new revision is unread code.

set -euo pipefail

# WB_CONVERTER_UPSTREAM: another repository in its place, for the script's tests.
UPSTREAM="${WB_CONVERTER_UPSTREAM:-https://github.com/AdguardTeam/SafariConverterLib.git}"
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
VENDOR="${REPO}/Vendor/SafariConverterLib"
VERSION_FILE="${VENDOR}/Sources/ContentBlockerConverter/ContentBlockerConverterVersion.swift"
# A release tag, and a version as CHANGELOG.md and Extension/package.json give it: digits and
# dots, a version's optional "-suffix" of letters, digits and dots. No quote, `$`, `\` or space
# can reach build.sh or the Swift file.
TAG_PATTERN='^v[0-9]+(\.[0-9]+){1,3}$'
VERSION_PATTERN='^[0-9]+(\.[0-9]+){1,3}(-[0-9A-Za-z.]+)?$'
COMMIT_PATTERN='^[0-9a-f]{40}$'
PINNED_FILES=(
    "${VENDOR}/README.md"
    "${VENDOR}/Package.swift"
    "${REPO}/docs/SOURCES.md"
    "${REPO}/Packages/BrowserCore/Package.swift"
    "${REPO}/scripts/blocklists/build.sh"
)

# The pin the vendored copy is at now, from its README: "`<40 hex>` (tag <tag>)".
OLD_COMMIT="$(grep -oE '`[0-9a-f]{40}` \(tag [^)]+\)' "${VENDOR}/README.md" | head -1 | cut -d'`' -f2)"
OLD_TAG="$(grep -oE '`[0-9a-f]{40}` \(tag [^)]+\)' "${VENDOR}/README.md" | head -1 | sed -E 's/.*\(tag ([^)]+)\)/\1/')"
if [[ -z "${OLD_COMMIT}" || -z "${OLD_TAG}" ]]; then
    echo "error: no pinned commit found in ${VENDOR}/README.md" >&2
    exit 1
fi

# Upstream's tags that are plain releases, from `git ls-remote --tags` on stdin.
plain_tags() {
    sed -e 's#^[0-9a-f]*[[:space:]]*refs/tags/##' -e 's#\^{}$##' | grep -E "${TAG_PATTERN}" || true
}

REF="${1:-}"
if [[ -z "${REF}" ]]; then
    TAGS="$(git ls-remote --tags --refs "${UPSTREAM}" 'v*')"
    REF="$(plain_tags <<<"${TAGS}" | sort -V | tail -1)"
    if grep -qvE "${TAG_PATTERN}" < <(sed 's#^.*refs/tags/##' <<<"${TAGS}"); then
        echo "note: passed over upstream tags that are not plain releases (vX.Y.Z):" >&2
        sed 's#^.*refs/tags/##' <<<"${TAGS}" | grep -vE "${TAG_PATTERN}" | sed 's/^/  /' >&2
    fi
fi
if ! [[ "${REF}" =~ ${COMMIT_PATTERN} || "${REF}" =~ ${TAG_PATTERN} ]]; then
    echo "error: not a release tag (vX.Y.Z) or a full commit: ${REF}" >&2
    exit 2
fi

TMP_ROOT="${WB_WORK_ROOT:-${REPO}/build}/vendor-tmp"
mkdir -p "${TMP_ROOT}"
WORK="$(mktemp -d "${TMP_ROOT}/safariconverter.XXXXXX")"
trap 'rm -rf "${WORK}"' EXIT

git -C "${WORK}" init --quiet src
git -C "${WORK}/src" remote add origin "${UPSTREAM}"
if [[ "${REF}" =~ ${COMMIT_PATTERN} ]]; then
    git -C "${WORK}/src" fetch --quiet --depth 1 origin "${REF}"
else
    git -C "${WORK}/src" fetch --quiet --depth 1 origin "refs/tags/${REF}:refs/tags/${REF}"
fi
git -C "${WORK}/src" checkout --quiet --detach FETCH_HEAD
SRC="${WORK}/src"
NEW_COMMIT="$(git -C "${SRC}" rev-parse HEAD)"
# The release tag for the README: the one asked for, or the newest one at that commit.
if [[ "${REF}" =~ ${COMMIT_PATTERN} ]]; then
    NEW_TAG="$(git ls-remote --tags "${UPSTREAM}" | awk -v c="${NEW_COMMIT}" '$1 == c' | plain_tags \
        | sort -V | tail -1)"
    NEW_TAG="${NEW_TAG:-none}"
else
    NEW_TAG="${REF}"
fi

# The versions GenerateVersion would write.
# Releases before v4.3.1 wrote "## [v4.3.0]"; the plugin reads the number either way.
LIBRARY_VERSION="$(grep -E '^## \[v?[0-9]' "${SRC}/CHANGELOG.md" | head -1 | sed -E 's/^## \[v?([^]]+)\].*/\1/')"
package_version() {
    /usr/bin/python3 -I -c '
import json, sys
deps = json.load(open(sys.argv[1]))["dependencies"]
print(deps[sys.argv[2]].strip("^~>=< "))' "${SRC}/Extension/package.json" "$1"
}
SCRIPTLETS_VERSION="$(package_version @adguard/scriptlets)"
EXTENDED_CSS_VERSION="$(package_version @adguard/extended-css)"
if [[ -z "${LIBRARY_VERSION}" || -z "${SCRIPTLETS_VERSION}" || -z "${EXTENDED_CSS_VERSION}" ]]; then
    echo "error: could not read the versions from CHANGELOG.md and Extension/package.json" >&2
    exit 1
fi
for version in "${LIBRARY_VERSION}" "${SCRIPTLETS_VERSION}" "${EXTENDED_CSS_VERSION}"; do
    if ! [[ "${version}" =~ ${VERSION_PATTERN} ]]; then
        echo "error: upstream's version text is not a plain version: ${version}" >&2
        exit 2
    fi
done

# What is there now, to compare with what comes in.
snapshot() {
    (cd "${VENDOR}/Sources" && find ContentBlockerConverter FilterEngine -type f \
        ! -name ContentBlockerConverterVersion.swift -exec shasum -a 256 {} + | sort -k2)
}
lines() {
    (cd "${VENDOR}/Sources" && find ContentBlockerConverter FilterEngine -name '*.swift' \
        ! -name ContentBlockerConverterVersion.swift -exec cat {} + | wc -l | tr -d ' ')
}
snapshot >"${WORK}/before"
LINES_BEFORE="$(lines)"
cp -R "${VENDOR}/Sources" "${WORK}/ours"

rsync -a --delete --exclude ContentBlockerConverterVersion.swift \
    "${SRC}/Sources/ContentBlockerConverter" "${SRC}/Sources/FilterEngine" "${VENDOR}/Sources/"
cp "${SRC}/LICENSE" "${VENDOR}/LICENSE"

# Our local changes: a file of ours that is not upstream's old revision byte for byte.
git -C "${SRC}" fetch --quiet --depth 1 origin "${OLD_COMMIT}"
KEPT=()
MERGE=()
while IFS= read -r file; do
    [[ "${file}" == */ContentBlockerConverterVersion.swift ]] && continue
    if git -C "${SRC}" show "${OLD_COMMIT}:Sources/${file}" 2>/dev/null | cmp -s - "${WORK}/ours/${file}"; then
        continue
    fi
    if git -C "${SRC}" diff --quiet "${OLD_COMMIT}" HEAD -- "Sources/${file}"; then
        cp "${WORK}/ours/${file}" "${VENDOR}/Sources/${file}"
        KEPT+=("${file}")
    else
        MERGE+=("${file}")
    fi
done < <(cd "${WORK}/ours" && find ContentBlockerConverter FilterEngine -type f | sort)

/usr/bin/python3 -I - "${VERSION_FILE}" "${LIBRARY_VERSION}" "${SCRIPTLETS_VERSION}" "${EXTENDED_CSS_VERSION}" \
    "${NEW_COMMIT:0:7}" "${NEW_TAG}" <<'PY'
import re, sys
path, library, scriptlets, extended, commit, tag = sys.argv[1:]
text = open(path, encoding="utf-8").read()
# A function, not a template, as the replacement: re.sub reads nothing in the value.
for name, value in (("library", library), ("scriptlets", scriptlets), ("extendedCSS", extended)):
    text = re.sub(r'(public static let %s = ")[^"]*(")' % name, lambda m, v=value: m[1] + v + m[2], text)
text = re.sub(r"generated at [0-9a-f]{7} \([^)]*\)", lambda m: "generated at %s (%s)" % (commit, tag), text)
open(path, "w", encoding="utf-8").write(text)
PY

/usr/bin/python3 -I - "${OLD_COMMIT}" "${NEW_COMMIT}" "${OLD_TAG}" "${NEW_TAG}" "${PINNED_FILES[@]}" <<'PY'
import sys
old, new, old_tag, new_tag, *paths = sys.argv[1:]
pairs = [(old, new), (old[:7], new[:7]), (old_tag, new_tag)]
for path in paths:
    lines = open(path, encoding="utf-8").read().split("\n")
    for index, line in enumerate(lines):
        # In SOURCES.md only the vendored pin: the row's other commits name where code came
        # from, and the watch table's "read through" moves by hand, once someone has read the
        # new code.
        if path.endswith("SOURCES.md"):
            pin = "**Vendored** at `%s` (%s)"
            lines[index] = line.replace(pin % (old[:7], old_tag), pin % (new[:7], new_tag))
            continue
        for a, b in pairs:
            line = line.replace(a, b)
        lines[index] = line
    open(path, "w", encoding="utf-8").write("\n".join(lines))
PY

snapshot >"${WORK}/after"
LINES_AFTER="$(lines)"

echo "SafariConverterLib: ${OLD_COMMIT:0:7} (${OLD_TAG}) -> ${NEW_COMMIT:0:7} (${NEW_TAG})"
echo "Versions: library ${LIBRARY_VERSION}, scriptlets ${SCRIPTLETS_VERSION}, extended-css ${EXTENDED_CSS_VERSION}"
awk '{print $2}' "${WORK}/before" >"${WORK}/before.names"
awk '{print $2}' "${WORK}/after" >"${WORK}/after.names"
echo "Added:";   comm -13 "${WORK}/before.names" "${WORK}/after.names" | sed 's/^/  /'
echo "Removed:"; comm -23 "${WORK}/before.names" "${WORK}/after.names" | sed 's/^/  /'
echo "Changed:"
join -1 2 -2 2 <(sort -k2 "${WORK}/before") <(sort -k2 "${WORK}/after") | awk '$2 != $3 {print "  " $1}'
echo "Local changes kept (upstream did not change these files):"
for file in "${KEPT[@]+"${KEPT[@]}"}"; do echo "  ${file}"; done
echo "Local changes to merge by hand (upstream changed these files; ours are in git):"
for file in "${MERGE[@]+"${MERGE[@]}"}"; do echo "  ${file}"; done
echo "Swift lines: ${LINES_BEFORE} -> ${LINES_AFTER} ($((LINES_AFTER - LINES_BEFORE)))"
echo "Upstream's dependency pins (ours are in Vendor/SafariConverterLib/Package.swift):"
grep -E '\.package\(url:' "${SRC}/Package.swift" | grep -vi argument-parser | sed 's/^ */  /'
echo
git -C "${REPO}" diff --stat -- Vendor docs/SOURCES.md Packages/BrowserCore/Package.swift scripts/blocklists/build.sh
echo
echo "Nothing was committed. Read the diff, run the tests, then commit."
if [[ ${#MERGE[@]} -gt 0 ]]; then
    echo "Not done: ${#MERGE[@]} local change(s) to merge by hand, listed above." >&2
    exit 3
fi
