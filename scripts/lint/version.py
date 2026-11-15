"""Fails when the app's version is not where release-please and the update check expect it.

The version lives in one line of Config/Version.xcconfig, marked for release-please, and equals
.release-please-manifest.json (CONTRIBUTING.md, Releases). A hand edit to one of the two would
make the next release PR start from the wrong number. The project file must set neither
MARKETING_VERSION nor CURRENT_PROJECT_VERSION: a setting there wins over the xcconfig, so the app
would report its old version and the update check would compare against it (it said 1.0.0 before
2026-11-15). The version must be major.minor.patch, which is what the update check parses.

    python -I scripts/lint/version.py      (mise run lint:version)
"""

import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
XCCONFIG = "Config/Version.xcconfig"
MANIFEST = ".release-please-manifest.json"
PROJECT = "Browser.xcodeproj/project.pbxproj"
MARKER = "x-release-please-version"
LINE = re.compile(r"^MARKETING_VERSION\s*=\s*(\S+)\s*//\s*" + MARKER + r"\s*$", re.MULTILINE)
SEMVER = re.compile(r"^\d+\.\d+\.\d+$")


def findings(root: pathlib.Path) -> list[str]:
    found = []
    text = (root / XCCONFIG).read_text()
    lines = LINE.findall(text)
    if len(lines) != 1:
        found.append(f"{XCCONFIG}: expected one `MARKETING_VERSION = <version> // {MARKER}` line, found {len(lines)}")
        return found
    version = lines[0]
    if not SEMVER.match(version):
        found.append(f"{XCCONFIG}: MARKETING_VERSION {version!r} is not major.minor.patch")
    manifest = json.loads((root / MANIFEST).read_text()).get(".")
    if manifest != version:
        found.append(f"{MANIFEST}: names {manifest!r}, {XCCONFIG} names {version!r}")
    project = (root / PROJECT).read_text()
    for name in ("MARKETING_VERSION", "CURRENT_PROJECT_VERSION"):
        for number, line in enumerate(project.splitlines(), 1):
            if line.strip().startswith(name + " ="):
                found.append(f"{PROJECT}:{number}: sets {name}, which wins over {XCCONFIG}")
    return found


def main() -> int:
    result = findings(ROOT)
    for finding in result:
        print(finding)
    return 1 if result else 0


if __name__ == "__main__":
    sys.exit(main())
