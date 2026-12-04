"""Fails when a Package.resolved names a package at another address than the manifests declare.

On 2026-12-04 PunycodeSwift moved from gumob to futamura, and the manifests were changed to the new
address. The next Xcode build wrote the old address back into the project's Package.resolved: a
build folder's cached package state (SourcePackages/workspace-state.json) still held it, and Xcode
writes the resolved file from that state. Nothing noticed until an agent read its diff. The old
address belongs to an account someone else could hold, so a resolved file that names it is not a
detail. A resolve with an empty build folder writes it too (measured 2026-12-04, moving swift-psl):
swift-psl's own Package.swift still names gumob for the same identity, and SwiftPM records that
address in the pin.

Every `.package(url:)` in a Package.swift of this repository is the address of record. Each pin in
each Package.resolved whose identity matches one of those packages must name the same address,
compared without a trailing `.git` and case-insensitively. When this fails after a build or a
resolve, put the manifest's address back in the pin by hand; deleting SourcePackages does not stop
it.

    python -I scripts/lint/package-urls.py      (mise run lint:package-urls)
"""

import json
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
URL = re.compile(r'\.package\(\s*(?:name:\s*"[^"]*",\s*)?url:\s*"([^"]+)"')


def norm(url):
    url = url.strip().lower()
    return url[:-4] if url.endswith(".git") else url


def identity(url):
    return norm(url).rstrip("/").rsplit("/", 1)[-1]


def tracked(pattern, root):
    out = subprocess.run(["git", "-C", str(root), "ls-files", "-z", "--", pattern],
                         capture_output=True, check=True).stdout.decode()
    return [root / p for p in out.split("\0") if p]


def declared(root):
    urls = {}
    for manifest in tracked("*Package.swift", root):
        for url in URL.findall(manifest.read_text(encoding="utf-8")):
            urls.setdefault(identity(url), set()).add(norm(url))
    return urls


def findings(root):
    urls = declared(root)
    errors = []
    for ident, seen in sorted(urls.items()):
        if len(seen) > 1:
            errors.append(f"the manifests name {ident} at {len(seen)} addresses: {', '.join(sorted(seen))}")
    for resolved in tracked("*Package.resolved", root):
        pins = json.loads(resolved.read_text(encoding="utf-8")).get("pins", [])
        for pin in pins:
            location = pin.get("location", "")
            ident = (pin.get("identity") or identity(location)).lower()
            want = urls.get(ident)
            if want and norm(location) not in want:
                errors.append(f"{resolved.relative_to(root)} pins {ident} at {location}, the manifests at "
                              f"{', '.join(sorted(want))}: set the pin's location to the manifest's address "
                              "by hand (a resolve writes the other one back)")
    return errors


def main():
    errors = findings(ROOT)
    for error in errors:
        print(error)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
