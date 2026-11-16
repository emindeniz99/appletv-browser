"""Fails when a built app still holds a testing flag's name or a type the distribution build removes
(docs/testing.md, The distribution build). Run on the distribution build's app, after the build:

    python -I scripts/lint/distribution-build.py <path/to/Browser.app>

scripts/distribution/build.sh runs it (mise run build:distribution, mise run lint:distribution).

It reads every Mach-O file in the app as bytes and looks for:

- each flag of docs/testing.md's "Launch flags in Release builds", with and without its `-`. A
  Swift string literal over 15 bytes is a C string in the binary; one of 15 bytes or fewer is a
  small string, which the optimizer may build in registers, so its first eight bytes are also
  looked for among the 64-bit values `movz`/`movk` put together. A flag whose name is also an
  Info.plist key (the build's update feed, loader and Shortcut link) is looked for only with its
  `-`: the app reads the build's value by that key.
- each removed type's name, which Swift's type metadata carries for every type compiled in. The
  sources must still declare each one, so a rename cannot leave the list checking nothing.

Run on the normal Release build (2026-11-16) it found 49 of the 52 flags the app reads, 22 of them
only in registers, and all four types; the other three are the ones named like Info.plist keys.
"""

import importlib.util
import pathlib
import plistlib
import re
import struct
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
PLISTS = ("Browser/Resources/Info.plist", "TopShelf/Info.plist")
SOURCES = "Packages/BrowserCore/Sources"
# The types under `#if !DISTRIBUTION`, and the file that declares each.
REMOVED_TYPES = {
    "LaunchArguments": "BrowserCore/LaunchArguments.swift",
    "AgentRequest": "BrowserRemote/AgentAccess.swift",
    "AgentTarget": "BrowserRemote/AgentAccess.swift",
    "AgentKey": "BrowserRemote/AgentAccess.swift",
}
MACH_O = {b"\xcf\xfa\xed\xfe", b"\xce\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xbe\xba\xfe\xca"}
SMALL_STRING = 15


def flags(root: pathlib.Path) -> set[str]:
    spec = importlib.util.spec_from_file_location("launch_flags", root / "scripts/lint/launch-flags.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.documented(root)


def plist_keys(root: pathlib.Path) -> set[str]:
    keys: set[str] = set()
    for name in PLISTS:
        path = root / name
        if path.exists():
            keys |= set(plistlib.loads(path.read_bytes()))
    return keys


def binaries(app: pathlib.Path) -> list[pathlib.Path]:
    found = []
    for path in sorted(app.rglob("*")):
        if path.is_file() and not path.is_symlink():
            with path.open("rb") as file:
                if file.read(4) in MACH_O:
                    found.append(path)
    return found


def register_values(data: bytes) -> set[int]:
    """Every 64-bit value a run of arm64 `movz`/`movk` builds in a register, read word by word."""
    registers: dict[int, int] = {}
    values: set[int] = set()
    for (word,) in struct.iter_unpack("<I", data[: len(data) - len(data) % 4]):
        top = word & 0xFF800000
        if top not in (0xD2800000, 0xF2800000):
            continue
        shift = 16 * ((word >> 21) & 3)
        chunk = ((word >> 5) & 0xFFFF) << shift
        register = word & 31
        if top == 0xD2800000:  # movz
            registers[register] = chunk
        else:  # movk
            registers[register] = (registers.get(register, 0) & ~(0xFFFF << shift)) | chunk
        values.add(registers[register])
    return values


def spellings(root: pathlib.Path) -> list[str]:
    keys = plist_keys(root)
    names = []
    for flag in sorted(flags(root)):
        names.append("-" + flag)
        if flag not in keys:
            names.append(flag)
    return names


def findings(root: pathlib.Path, app: pathlib.Path) -> list[str]:
    found = []
    for name, file in REMOVED_TYPES.items():
        source = root / SOURCES / file
        if not source.exists() or not re.search(rf"\b(?:struct|enum|class)\s+{name}\b", source.read_text()):
            found.append(f"{SOURCES}/{file} no longer declares {name}: update REMOVED_TYPES")
    files = binaries(app)
    if not files:
        return found + [f"{app}: no Mach-O file"]
    names = spellings(root)
    for path in files:
        data = path.read_bytes()
        values = register_values(data)
        where = path.relative_to(app).as_posix()
        for name in names:
            encoded = name.encode()
            if encoded in data:
                found.append(f"{where}: holds the flag {name}")
            elif len(encoded) <= SMALL_STRING and int.from_bytes(encoded[:8], "little") in values:
                found.append(f"{where}: builds the flag {name} as a small string")
        for name in REMOVED_TYPES:
            # As a name of its own: metadata's `AgentKey`, a symbol's `8AgentKeyO`, never the
            # end of a longer name such as `AVURLAssetHTTPUserAgentKey`.
            if re.search(rb"(?<![A-Za-z_])" + name.encode() + rb"(?![a-z0-9_])", data):
                found.append(f"{where}: holds the type {name}")
    return found


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: python -I scripts/lint/distribution-build.py <path/to/Browser.app>", file=sys.stderr)
        return 2
    app = pathlib.Path(sys.argv[1])
    found = findings(ROOT, app)
    for finding in found:
        print(finding)
    if not found:
        print(f"distribution build: no testing flag or removed type in {len(binaries(app))} binaries")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
