"""Fails when a file names the default bundle id instead of following APP_BUNDLE_ID.

The bundle id is a build setting (Config/Signing.xcconfig, overridden in the gitignored
Config/Local.xcconfig; README.md, Names). Code takes it from the running bundle, scripts from
scripts/bundle-id.sh, the App Group is group.$(APP_BUNDLE_ID) in both targets' entitlements and
Info.plist (`WBAppGroup`). A literal copy of the default works until someone builds with their own
id, and then a suite, a Keychain item, a launch or the Top Shelf silently uses the wrong one
(2026-11-12, the move to an explicit App ID). The default is read from Signing.xcconfig, so this
file does not name it either. It also checks that the app embeds the Top Shelf extension: the move
to a wildcard profile (7df2dc0) stopped embedding it, and nothing noticed for six days. And that
the app, and only the app, carries the iCloud key-value store's identifier, written with the build
setting (docs/storage.md, iCloud): a literal would point a build with another id at someone
else's store, and a missing one makes the iCloud copy silently do nothing. The free-account
switch (WB_FREE_ACCOUNT in Config/Signing.xcconfig) must leave a normal build as it was: the project
file names the entitlements through WB_APP_ENTITLEMENTS and WB_TOPSHELF_ENTITLEMENTS, both
Info.plists name the group through WB_APP_GROUP, and their NO values are the files and the group
above.

    python -I scripts/lint/bundle-id.py      (mise run lint:bundle-id)
"""

import pathlib
import plistlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SIGNING = "Config/Signing.xcconfig"
# Files that may name the default: where it is set, and the docs that say what it is.
ALLOWED = {
    SIGNING,
    "README.md",
    "docs/roadmap/done/2026-11-06-webby-imported.md",
    "docs/roadmap/done/2026-11-12-explicit-app-id.md",
}
GROUP = "group.$(APP_BUNDLE_ID)"
INFO_GROUP = "$(WB_APP_GROUP)"
# The NO side of the free-account switch, as Config/Signing.xcconfig must write it.
SWITCH = {
    "WB_APP_ENTITLEMENTS": "$(WB_APP_ENTITLEMENTS_$(WB_FREE_ACCOUNT))",
    "WB_APP_ENTITLEMENTS_NO": "Browser/Resources/Browser.entitlements",
    "WB_TOPSHELF_ENTITLEMENTS": "$(WB_TOPSHELF_ENTITLEMENTS_$(WB_FREE_ACCOUNT))",
    "WB_TOPSHELF_ENTITLEMENTS_NO": "TopShelf/TopShelf.entitlements",
    "WB_APP_GROUP": "$(WB_APP_GROUP_$(WB_FREE_ACCOUNT))",
    "WB_APP_GROUP_NO": GROUP,
    "WB_FREE_ACCOUNT": "NO",
}
PROJECT_ENTITLEMENTS = {
    'CODE_SIGN_ENTITLEMENTS = "$(WB_APP_ENTITLEMENTS)";': 2,
    'CODE_SIGN_ENTITLEMENTS = "$(WB_TOPSHELF_ENTITLEMENTS)";': 2,
}
KVSTORE_KEY = "com.apple.developer.ubiquity-kvstore-identifier"
KVSTORE = "$(TeamIdentifierPrefix)$(APP_BUNDLE_ID)"
APP_ENTITLEMENTS = "Browser/Resources/Browser.entitlements"
ENTITLEMENTS = ("Browser/Resources/Browser.entitlements", "TopShelf/TopShelf.entitlements")
INFO_PLISTS = ("Browser/Resources/Info.plist", "TopShelf/Info.plist")
PROJECT = "Browser.xcodeproj/project.pbxproj"
EMBED = "TopShelf.appex in Embed Foundation Extensions"


def default_id(root: pathlib.Path) -> str:
    text = (root / SIGNING).read_text()
    match = re.search(r"^APP_BUNDLE_ID\s*=\s*(\S+)", text, re.MULTILINE)
    if not match:
        raise ValueError(f"no APP_BUNDLE_ID in {SIGNING}")
    return match.group(1)


def literal_findings(root: pathlib.Path, files: list[str]) -> list[str]:
    needle = default_id(root).encode()
    found = []
    for name in files:
        if name in ALLOWED:
            continue
        path = root / name
        if not path.is_file():
            continue
        for number, line in enumerate(path.read_bytes().splitlines(), 1):
            if needle in line:
                found.append(f"{name}:{number}: names the default bundle id; derive it (README.md, Names)")
    return found


def group_findings(root: pathlib.Path) -> list[str]:
    found = []
    for name in ENTITLEMENTS:
        groups = plistlib.loads((root / name).read_bytes()).get("com.apple.security.application-groups")
        if groups != [GROUP]:
            found.append(f"{name}: application-groups is {groups!r}, expected [{GROUP!r}]")
        # Each Apple TV user gets their own data (owner, 2026-11-12), in the app and the extension
        # alike, or the two read different containers. A signing change dropped it once, silently.
        users = plistlib.loads((root / name).read_bytes()).get("com.apple.developer.user-management")
        if users != ["runs-as-current-user"]:
            found.append(f"{name}: user-management is {users!r}, expected ['runs-as-current-user']")
    for name in ENTITLEMENTS:
        kvstore = plistlib.loads((root / name).read_bytes()).get(KVSTORE_KEY)
        if name == APP_ENTITLEMENTS and kvstore != KVSTORE:
            found.append(f"{name}: {KVSTORE_KEY} is {kvstore!r}, expected {KVSTORE!r}")
        if name != APP_ENTITLEMENTS and kvstore is not None:
            found.append(f"{name}: {KVSTORE_KEY} is set; only the app uses iCloud")
    for name in INFO_PLISTS:
        value = plistlib.loads((root / name).read_bytes()).get("WBAppGroup")
        if value != INFO_GROUP:
            found.append(f"{name}: WBAppGroup is {value!r}, expected {INFO_GROUP!r}")
    return found


def switch_findings(root: pathlib.Path) -> list[str]:
    """The free-account switch's NO side is the normal build: the files and the group above."""
    found = []
    text = (root / SIGNING).read_text()
    for name, expected in SWITCH.items():
        match = re.search(rf"^{name}\s*=[ \t]*(\S*)[ \t]*$", text, re.MULTILINE)
        value = match.group(1) if match else None
        if value != expected:
            found.append(f"{SIGNING}: {name} is {value!r}, expected {expected!r}")
    project = (root / PROJECT).read_text()
    for line, count in PROJECT_ENTITLEMENTS.items():
        if project.count(line) != count:
            found.append(f"{PROJECT}: {line} appears {project.count(line)} times, expected {count} (Debug and Release)")
    if "CODE_SIGN_ENTITLEMENTS" in project.replace("CODE_SIGN_ENTITLEMENTS = \"$(WB_", ""):
        found.append(f"{PROJECT}: CODE_SIGN_ENTITLEMENTS names a file; name WB_APP_ENTITLEMENTS or WB_TOPSHELF_ENTITLEMENTS")
    return found


def embed_findings(root: pathlib.Path) -> list[str]:
    """The Browser target copies TopShelf.appex into PlugIns, or the shelf never reaches a TV."""
    text = (root / PROJECT).read_text()
    # The build file, listed in a copy phase (subfolder 13: PlugIns) of the Browser target.
    phase = re.search(r"/\* Embed Foundation Extensions \*/ = \{(.*?)\n\t\t\};", text, re.DOTALL)
    target = re.search(r"/\* Browser \*/ = \{\n\t\t\tisa = PBXNativeTarget;(.*?)\n\t\t\};", text, re.DOTALL)
    if not (phase and "dstSubfolderSpec = 13;" in phase.group(1) and EMBED in phase.group(1)):
        return [f"{PROJECT}: no Embed Foundation Extensions phase copying TopShelf.appex"]
    if not (target and "/* Embed Foundation Extensions */" in target.group(1) and "PBXTargetDependency" in target.group(1)):
        return [f"{PROJECT}: the Browser target neither embeds nor depends on the TopShelf target"]
    return []


def repository_files(root: pathlib.Path) -> list[str]:
    """Tracked files and new ones git does not ignore, so a file not yet added is checked too."""
    out = subprocess.run(
        ["git", "-C", str(root), "ls-files", "--cached", "--others", "--exclude-standard", "-z"],
        capture_output=True,
        check=True,
    ).stdout
    return [name for name in out.decode().split("\0") if name]


def main() -> int:
    findings = (
        literal_findings(ROOT, repository_files(ROOT))
        + group_findings(ROOT)
        + switch_findings(ROOT)
        + embed_findings(ROOT)
    )
    for finding in findings:
        print(finding)
    return 1 if findings else 0


if __name__ == "__main__":
    sys.exit(main())
