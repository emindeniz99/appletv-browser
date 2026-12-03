"""Fails when the app icon's image stacks or Top Shelf images are not what tvOS needs.

The build does not catch all of it: on 2026-12-03 actool compiled a 2x layer drawn at 400 x 240
without an error, a warning or a notice, and it counts a layer folder left out of Contents.json as
one more layer, so a stale one fails the build only past five layers or as a transparent back. So
for every brand asset folder in Browser/Resources/Assets.xcassets:

- each image stack lists two to five layers, every listed layer has its folder, and no layer
  folder is left unlisted;
- each layer has an image at every scale its role needs (the home screen's 400 x 240 at 1x and 2x,
  the App Store's 1280 x 768 at 1x), and every image is the stack's size times its scale, in pixels;
- the back layer (listed last) and the Top Shelf images (1x and 2x) are opaque PNGs, as tvOS asks;
- no image file sits in an image set without being listed.

    python -I scripts/lint/image-stacks.py      (mise run lint:icon)

scripts/icon/build.py writes these files; this checks them however they were made.
"""

import json
import pathlib
import struct
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
CATALOGUE = "Browser/Resources/Assets.xcassets"
SCALES = {"400x240": ["1x", "2x"], "1280x768": ["1x"]}  # a primary-app-icon stack's size: the scales it needs
SHELF_SCALES = ["1x", "2x"]
PNG = b"\x89PNG\r\n\x1a\n"


def png_facts(path: pathlib.Path):
    """(width, height, has alpha) from a PNG's header and chunks, or None if it is not a PNG."""
    data = path.read_bytes()
    if not data.startswith(PNG) or data[12:16] != b"IHDR":
        return None
    width, height, _, colour = struct.unpack(">IIBB", data[16:26])
    alpha = colour in (4, 6)
    pos = 8
    while pos + 8 <= len(data) and not alpha:
        length, kind = struct.unpack(">I4s", data[pos:pos + 8])
        if kind in (b"IDAT", b"IEND"):
            break
        alpha = kind == b"tRNS"
        pos += 12 + length
    return width, height, alpha


def read_contents(folder: pathlib.Path, found: list[str], root: pathlib.Path):
    path = folder / "Contents.json"
    if not path.is_file():
        found.append(f"{path.relative_to(root)}: missing")
        return None
    return json.loads(path.read_text(encoding="utf-8"))


def check_imageset(imageset, size, scales, opaque, label, found, root):
    """An image set holds one PNG per scale, each the size times the scale, opaque if asked."""
    contents = read_contents(imageset, found, root)
    if contents is None:
        return
    where = imageset.relative_to(root)
    images = {image.get("scale"): image.get("filename") for image in contents.get("images", [])}
    for scale in scales:
        if not images.get(scale):
            found.append(f"{where}: {label} has no image at {scale}")
    listed = {name for name in images.values() if name}
    for extra in sorted(p.name for p in imageset.iterdir() if p.suffix == ".png" and p.name not in listed):
        found.append(f"{where}/{extra}: not listed in Contents.json")
    w, h = size
    for scale, name in sorted(images.items()):
        if not name:
            continue
        path = imageset / name
        if not path.is_file():
            found.append(f"{where}/{name}: listed but missing")
            continue
        facts = png_facts(path)
        if facts is None:
            found.append(f"{where}/{name}: not a PNG")
            continue
        k = int(scale.rstrip("x")) if scale and scale.rstrip("x").isdigit() else 0
        if (facts[0], facts[1]) != (w * k, h * k):
            found.append(f"{where}/{name}: {facts[0]} x {facts[1]} px, {label} at {scale} needs {w * k} x {h * k}")
        if opaque and facts[2]:
            found.append(f"{where}/{name}: has an alpha channel; {label} must be opaque")


def check_stack(stack, size, found, root):
    contents = read_contents(stack, found, root)
    if contents is None:
        return
    where = stack.relative_to(root)
    names = [layer.get("filename") for layer in contents.get("layers", [])]
    if not 2 <= len(names) <= 5:
        found.append(f"{where}: {len(names)} layers listed; tvOS needs two to five")
    for extra in sorted(p.name for p in stack.iterdir() if p.suffix == ".imagestacklayer" and p.name not in names):
        found.append(f"{where}/{extra}: a layer folder not listed in Contents.json")
    scales = SCALES.get(f"{size[0]}x{size[1]}", ["1x"])
    for index, name in enumerate(names):
        layer = stack / (name or "")
        if not name or not layer.is_dir():
            found.append(f"{where}: lists {name!r}, which is missing")
            continue
        back = index == len(names) - 1
        label = "the back layer" if back else f"the layer {layer.stem}"
        check_imageset(layer / "Content.imageset", size, scales, back, label, found, root)


def findings(root: pathlib.Path) -> list[str]:
    found: list[str] = []
    brands = sorted((root / CATALOGUE).glob("*.brandassets"))
    if not brands:
        return [f"{CATALOGUE}: no brand asset folder"]
    for brand in brands:
        contents = read_contents(brand, found, root)
        if contents is None:
            continue
        roles = [asset.get("role") for asset in contents.get("assets", [])]
        for role in ("primary-app-icon", "top-shelf-image", "top-shelf-image-wide"):
            if role not in roles:
                found.append(f"{brand.relative_to(root)}: no {role}")
        for asset in contents.get("assets", []):
            path = brand / asset.get("filename", "")
            try:
                size = tuple(int(n) for n in asset.get("size", "").split("x"))
            except ValueError:
                size = ()
            if len(size) != 2:
                found.append(f"{path.relative_to(root)}: no size such as 400x240")
                continue
            if not path.is_dir():
                found.append(f"{path.relative_to(root)}: listed but missing")
            elif asset.get("role") == "primary-app-icon":
                check_stack(path, size, found, root)
            elif asset.get("role", "").startswith("top-shelf-image"):
                check_imageset(path, size, SHELF_SCALES, True, "a Top Shelf image", found, root)
    return found


def main() -> int:
    result = findings(ROOT)
    for finding in result:
        print(finding)
    return 1 if result else 0


if __name__ == "__main__":
    sys.exit(main())
