"""Tests for player-assets.py: an asset made from a page's address anywhere but the native player's
loader lets AVFoundation read what the page's playlist names, `file:` addresses included
(docs/bugs/2026-12-04-playlist-file-addresses.md), so the lint must find every way to make one."""

import importlib.util
import pathlib
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("player_assets", pathlib.Path(__file__).with_name("player-assets.py"))
player_assets = importlib.util.module_from_spec(spec)
spec.loader.exec_module(player_assets)


def checkout(code: str, path: str = "Browser/Video/NativeVideoPlayer.swift") -> pathlib.Path:
    root = pathlib.Path(tempfile.mkdtemp())
    file = root / path
    file.parent.mkdir(parents=True)
    file.write_text(code)
    return root


class PlayerAssetsTests(unittest.TestCase):
    def test_every_way_to_make_an_asset_from_an_address_is_found(self):
        # The first is the line NativeVideoPlayer had before the loader.
        for code in (
            "let item = AVPlayerItem(asset: AVURLAsset(url: source.url, options: options))\n",
            "let asset = AVURLAsset.init(url: url)\n",
            "let asset = AVAsset(url: url)\n",
            "let player = AVPlayer(url: url)\n",
            "let item = AVPlayerItem(url: url)\n",
            "let queue = AVQueuePlayer(url: url)\n",
        ):
            with self.subTest(code=code):
                found = player_assets.findings(checkout(code))
                self.assertEqual(len(found), 1, found)

    def test_the_loader_itself_and_the_top_shelf_are_covered_as_they_should_be(self):
        self.assertEqual(
            player_assets.findings(checkout("AVURLAsset(url: url)\n", "Browser/Video/PlaybackLoader.swift")), [])
        self.assertEqual(len(player_assets.findings(checkout("AVURLAsset(url: url)\n", "TopShelf/Shelf.swift"))), 1)

    def test_an_item_from_the_loaders_asset_and_comments_pass(self):
        for code in (
            "let item = AVPlayerItem(asset: asset)\n",
            "player = AVPlayer(playerItem: item)\n",
            "// Before the loader: AVURLAsset(url: source.url)\n",
        ):
            with self.subTest(code=code):
                self.assertEqual(player_assets.findings(checkout(code)), [])

    def test_this_checkout_is_clean(self):
        self.assertEqual(player_assets.findings(), [])


if __name__ == "__main__":
    unittest.main()
