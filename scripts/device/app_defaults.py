"""Prints what tv-check.mts must know of the app's device suite, as JSON: the profile used last, App
Language's choice, and the profiles, in use and under Recently Deleted. Profiles are ids, never names;
`test` says whether the name is the one `-WBProfile <id>` gives a profile it makes.

    python3 -I scripts/device/app_defaults.py <the suite's .plist, copied off the TV>

The lists are `CompactBlob`s (Packages/BrowserCore/Sources/BrowserCore/CompactBlob.swift): a 16-byte
header, then JSON as it is or in an .xz stream. A blob this cannot read is an error, never an empty
list: the caller decides from the lists whether a new profile would push out one the owner keeps.
Standard library only.
"""

import json
import lzma
import plistlib
import struct
import sys

HEADER = 16


def payload(blob: bytes) -> bytes:
    """The bytes in `blob`, a CompactBlob or plain JSON."""
    if not blob.startswith(b"WBSB"):
        return blob
    version, codec, length = struct.unpack_from("<BB2xI", blob, 4)
    if version > 1 or codec not in (0, 1):
        raise ValueError(f"a blob of version {version}, codec {codec}")
    body = blob[HEADER:]
    data = lzma.decompress(body) if codec == 1 else body
    if len(data) != length:
        raise ValueError(f"a blob of {len(data)} bytes, not {length}")
    return data


def rows(suite: dict, key: str) -> list[dict]:
    """The list under `key`, whichever way it is wrapped; empty when nothing is stored."""
    stored = suite.get(key)
    if stored is None:
        return []
    value = json.loads(payload(stored))
    if not isinstance(value, list):
        raise ValueError(f"{key} is not a list")
    return value


def profile(row: dict) -> dict:
    """A `Profile` as it is stored: `i` its id, `n` its name."""
    return {"id": row["i"], "test": row["n"] == f"Test {row['i']}"}


def summary(suite: dict) -> dict:
    return {
        "last": suite.get("profiles.last", "default"),
        "appLanguage": suite.get("settings.appLanguage"),
        # An app whose first profile is its only one has stored no list yet.
        "profiles": [profile(row) for row in rows(suite, "profiles.list")] or [{"id": "default", "test": False}],
        "deleted": [profile(row["p"]) for row in rows(suite, "profiles.deleted")],
    }


if __name__ == "__main__":
    with open(sys.argv[1], "rb") as file:
        print(json.dumps(summary(plistlib.load(file))))
