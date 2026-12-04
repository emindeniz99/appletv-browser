"""Fails on an AVFoundation asset made from an address anywhere but the native player's loader.

AVFoundation loads whatever a playlist names once it has an address: `file:` and `data:`
playlists, keys and initialization sections included
(docs/bugs/2026-12-04-playlist-file-addresses.md). The native player's assets are made in one
place, `PlaybackLoader.makeAsset` (Browser/Video/PlaybackLoader.swift), which puts the address
behind the loader unless Check Video Streams is off. A second place that makes an asset, a player
or an item from an address would skip the loader without anyone deciding so, so this lint fails on
it: `AVURLAsset(`, `AVAsset(url:`, `AVPlayer(url:`, `AVPlayerItem(url:`, `AVQueuePlayer(url:`,
and their `.init` spellings, in the app and the Top Shelf extension.

    python -I scripts/lint/player-assets.py      (mise run lint:player-assets)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SOURCES = ("Browser", "TopShelf")
ALLOWED = "Browser/Video/PlaybackLoader.swift"
BUG = "docs/bugs/2026-12-04-playlist-file-addresses.md"
PATTERN = re.compile(
    r"\b(?:AVURLAsset|AVAsset|AVPlayer|AVPlayerItem|AVQueuePlayer)(?:\.init)?\(\s*(?:url\s*:|contentsOf\s*:)"
    r"|\bAVURLAsset(?:\.init)?\("
)


def code(line: str) -> str:
    """The line without its `//` comment (a string holding `//` is rare enough here)."""
    return line.split("//", 1)[0]


def findings(root: pathlib.Path = ROOT) -> list[str]:
    found = []
    for folder in SOURCES:
        for path in sorted((root / folder).rglob("*.swift")):
            relative = path.relative_to(root).as_posix()
            if relative == ALLOWED:
                continue
            for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                if PATTERN.search(code(line)):
                    found.append(
                        f"{relative}:{number}: an asset made from an address outside PlaybackLoader.makeAsset, "
                        f"which skips the native player's loader ({BUG}): {line.strip()}"
                    )
    return found


def main() -> int:
    found = findings()
    for line in found:
        print(line)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
