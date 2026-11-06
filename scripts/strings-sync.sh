#!/usr/bin/env bash
# Pulls every localizable string from the code into Browser/Resources/Localizable.xcstrings.
# Xcode does this while you build in the IDE; xcodebuild does not, so command-line
# builds and agents run this instead. Strings that disappeared from the code get
# marked stale, not deleted.
# Usage, from the repo root: bash scripts/strings-sync.sh
set -e
cd "$(dirname "$0")/.."
DD=build/strings-sync
xcodebuild -project Browser.xcodeproj -scheme Browser -configuration Debug \
  -destination 'generic/platform=tvOS' -derivedDataPath "$DD" CODE_SIGNING_ALLOWED=NO build -quiet
args=()
while IFS= read -r f; do args+=(--stringsdata "$f"); done < <(find "$DD" -path '*Browser.build*' -name '*.stringsdata')
xcrun xcstringstool sync Browser/Resources/Localizable.xcstrings "${args[@]}"
echo "Synced ${#args[@]} stringsdata files into Localizable.xcstrings."
