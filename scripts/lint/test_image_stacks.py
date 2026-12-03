"""Tests for image-stacks.py. Each case is a way a redraw can leave the icon wrong: a layer drawn
at the wrong size (actool compiles it without a word), a listed layer gone or a stale one left
beside the new ones (actool counts it as a layer), a missing 2x image for a 4K TV, and a back
layer or Top Shelf image with an alpha channel, which tvOS wants opaque."""

import importlib.util
import json
import pathlib
import shutil
import struct
import tempfile
import unittest
import zlib

spec = importlib.util.spec_from_file_location("image_stacks", pathlib.Path(__file__).with_name("image-stacks.py"))
image_stacks = importlib.util.module_from_spec(spec)
spec.loader.exec_module(image_stacks)

BRAND = "Browser/Resources/Assets.xcassets/App Icon & Top Shelf Image.brandassets"
LAYERS = ["back", "dial", "needle"]


def chunk(kind: bytes, data: bytes) -> bytes:
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def png(path: pathlib.Path, w: int, h: int, alpha: bool = False) -> None:
    """A PNG header and nothing more: the lint reads only the size and whether there is alpha."""
    path.parent.mkdir(parents=True, exist_ok=True)
    header = struct.pack(">IIBBBBB", w, h, 8, 6 if alpha else 2, 0, 0, 0)
    path.write_bytes(image_stacks.PNG + chunk(b"IHDR", header) + chunk(b"IEND", b""))


def contents(folder: pathlib.Path, data: dict) -> None:
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "Contents.json").write_text(json.dumps({"info": {"author": "xcode", "version": 1}, **data}))


def checkout() -> pathlib.Path:
    """A brand asset folder as scripts/icon/build.py writes it, with three layers."""
    root = pathlib.Path(tempfile.mkdtemp())
    brand = root / BRAND
    contents(root / image_stacks.CATALOGUE, {})
    assets = []
    for stack, (w, h), scales in (("App Icon - App Store", (1280, 768), ["1x"]), ("App Icon", (400, 240), ["1x", "2x"])):
        folder = brand / f"{stack}.imagestack"
        contents(folder, {"layers": [{"filename": f"{n.title()}.imagestacklayer"} for n in reversed(LAYERS)]})
        for name in LAYERS:
            imageset = folder / f"{name.title()}.imagestacklayer/Content.imageset"
            contents(imageset.parent, {})
            contents(imageset, {"images": [{"filename": f"{name}@{s}.png", "idiom": "tv", "scale": s} for s in scales]})
            for s in scales:
                k = int(s[0])
                png(imageset / f"{name}@{s}.png", w * k, h * k, alpha=name != "back")
        assets.append({"filename": f"{stack}.imagestack", "idiom": "tv", "role": "primary-app-icon", "size": f"{w}x{h}"})
    for shelf, role, (w, h) in (("Top Shelf Image Wide", "top-shelf-image-wide", (2320, 720)),
                                ("Top Shelf Image", "top-shelf-image", (1920, 720))):
        imageset = brand / f"{shelf}.imageset"
        contents(imageset, {"images": [{"filename": f"topshelf@{s}.png", "idiom": "tv", "scale": s} for s in ("1x", "2x")]})
        png(imageset / "topshelf@1x.png", w, h)
        png(imageset / "topshelf@2x.png", w * 2, h * 2)
        assets.append({"filename": f"{shelf}.imageset", "idiom": "tv", "role": role, "size": f"{w}x{h}"})
    contents(brand, {"assets": assets})
    return root


def layer(root: pathlib.Path, stack: str, name: str) -> pathlib.Path:
    return root / BRAND / f"{stack}.imagestack/{name.title()}.imagestacklayer"


class ImageStackTests(unittest.TestCase):
    def setUp(self):
        self.root = checkout()
        self.addCleanup(shutil.rmtree, self.root)

    def test_the_repository_passes(self):
        self.assertEqual(image_stacks.findings(image_stacks.ROOT), [])

    def test_a_complete_brand_folder_passes(self):
        self.assertEqual(image_stacks.findings(self.root), [])

    def test_a_layer_at_the_wrong_size_fails(self):
        # A 2x layer drawn at 1x: the home screen enlarges it, blurred, on a 4K TV.
        png(layer(self.root, "App Icon", "dial") / "Content.imageset/dial@2x.png", 400, 240, alpha=True)
        found = image_stacks.findings(self.root)
        self.assertEqual(len(found), 1)
        self.assertIn("dial@2x.png: 400 x 240 px", found[0])
        self.assertIn("needs 800 x 480", found[0])

    def test_a_listed_layer_that_is_gone_fails(self):
        shutil.rmtree(layer(self.root, "App Icon - App Store", "needle"))
        found = image_stacks.findings(self.root)
        self.assertEqual(len(found), 1)
        self.assertIn("'Needle.imagestacklayer', which is missing", found[0])

    def test_a_stale_layer_left_beside_the_listed_ones_fails(self):
        # What a redraw from three layers to five would leave if it only added folders.
        contents(layer(self.root, "App Icon", "middle"), {})
        found = image_stacks.findings(self.root)
        self.assertEqual(len(found), 1)
        self.assertIn("Middle.imagestacklayer: a layer folder not listed", found[0])

    def test_a_missing_2x_image_fails(self):
        imageset = layer(self.root, "App Icon", "needle") / "Content.imageset"
        (imageset / "needle@2x.png").unlink()
        contents(imageset, {"images": [{"filename": "needle@1x.png", "idiom": "tv", "scale": "1x"}]})
        found = image_stacks.findings(self.root)
        self.assertEqual(len(found), 1)
        self.assertIn("has no image at 2x", found[0])

    def test_a_listed_image_that_is_gone_fails(self):
        (layer(self.root, "App Icon", "back") / "Content.imageset/back@1x.png").unlink()
        self.assertTrue(any("back@1x.png: listed but missing" in f for f in image_stacks.findings(self.root)))

    def test_a_back_layer_with_alpha_fails_and_an_upper_one_does_not(self):
        png(layer(self.root, "App Icon", "back") / "Content.imageset/back@1x.png", 400, 240, alpha=True)
        found = image_stacks.findings(self.root)
        self.assertEqual(len(found), 1)
        self.assertIn("the back layer must be opaque", found[0])

    def test_a_palette_back_layer_with_transparency_fails(self):
        path = layer(self.root, "App Icon", "back") / "Content.imageset/back@2x.png"
        header = struct.pack(">IIBBBBB", 800, 480, 8, 3, 0, 0, 0)
        path.write_bytes(image_stacks.PNG + chunk(b"IHDR", header) + chunk(b"PLTE", b"\0\0\0")
                         + chunk(b"tRNS", b"\0") + chunk(b"IEND", b""))
        self.assertEqual(len(image_stacks.findings(self.root)), 1)

    def test_a_top_shelf_image_with_alpha_or_the_wrong_size_fails(self):
        shelf = self.root / BRAND / "Top Shelf Image Wide.imageset"
        png(shelf / "topshelf@1x.png", 2320, 720, alpha=True)
        png(shelf / "topshelf@2x.png", 3840, 1440)
        found = image_stacks.findings(self.root)
        self.assertEqual(len(found), 2)
        self.assertTrue(any("must be opaque" in f for f in found))
        self.assertTrue(any("needs 4640 x 1440" in f for f in found))

    def test_one_layer_or_six_fail(self):
        stack = self.root / BRAND / "App Icon.imagestack"
        for names in (["Back"], ["Glass", "Needle", "Ticks", "Dial", "Face", "Back"]):
            contents(stack, {"layers": [{"filename": f"{n}.imagestacklayer"} for n in names]})
            self.assertTrue(any("tvOS needs two to five" in f for f in image_stacks.findings(self.root)), names)

    def test_an_unlisted_image_in_a_set_fails(self):
        png(layer(self.root, "App Icon", "dial") / "Content.imageset/middle@1x.png", 400, 240, alpha=True)
        found = image_stacks.findings(self.root)
        self.assertEqual(len(found), 1)
        self.assertIn("middle@1x.png: not listed", found[0])


if __name__ == "__main__":
    unittest.main()
