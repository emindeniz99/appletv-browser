"""Draws the app icon, its Top Shelf images and docs/icon.png from round 4's draw.py.

    python -I scripts/icon/build.py      (mise run icon)

The icon is "Closest, glass" (DESIGN.md, The app icon): draw.py's build() with the parts its
FINISHED list gives "closest-glass", so the app carries the drawing the owner chose and nothing
drawn by hand. This script rewrites the whole brand asset folder:

- App Icon.imagestack (the home screen's 400 x 240, at 1x and 2x) and App Icon - App Store.imagestack
  (1280 x 768), each with draw.py's five layers, back first: Back, Dial, Ticks, Needle, Glass. tvOS
  moves the upper layers apart when the remote tilts the icon;
- the Top Shelf images, 1920 x 720 and the wide 2320 x 720, at 1x and 2x: the back stretched to the
  width, the other layers at the height's scale in the middle;
- docs/icon.png, every layer flat at 800 x 480.

Headless Chrome draws each SVG to PNG, as it drew round 4's stub apps on the home screen; oxipng
then recompresses losslessly and drops the alpha channel of the opaque images (the back layer and
the Top Shelf images, which tvOS wants opaque). Before writing anything it checks the layers above
the back at 400 x 240: no pixel in the corners the home screen rounds off (a radius of about 18% of
the tile's height, measured in round 4), and no solid shape within draw.py's margin of 104 px of
1280 x 768 from an edge. `mise run lint:icon` checks the sizes and layers afterwards.

Needs Google Chrome (or CHROME=<path>) and oxipng (`brew install oxipng`).
"""

import concurrent.futures
import importlib.util
import json
import math
import os
import pathlib
import shutil
import struct
import subprocess
import sys
import tempfile
import zlib

ROOT = pathlib.Path(__file__).resolve().parents[2]
ROUND_4 = ROOT / "docs/design/2026-12-02-name-and-icon-round4"
ICON = "closest-glass"
BRAND = ROOT / "Browser/Resources/Assets.xcassets/App Icon & Top Shelf Image.brandassets"
DOCS_ICON = ROOT / "docs/icon.png"
CHROME = os.environ.get("CHROME", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
STACKS = [("App Icon - App Store", (1280, 768), ["1x"]), ("App Icon", (400, 240), ["1x", "2x"])]
SHELVES = [("Top Shelf Image Wide", "top-shelf-image-wide", (2320, 720)), ("Top Shelf Image", "top-shelf-image", (1920, 720))]
MARGIN = 104 / 768  # draw.py's margin, as a share of the canvas's height
CORNER = 0.18  # the home screen's corner radius, as a share of the tile's height (measured in round 4)
INFO = {"author": "xcode", "version": 1}


def load_draw():
    spec = importlib.util.spec_from_file_location("draw", ROUND_4 / "draw.py")
    draw = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(draw)
    return draw


def layers(draw):
    """The icon's SVG layers, back first, as draw.py builds them."""
    changes = {cid: parts for cid, _, _, parts in draw.FINISHED}[ICON]
    return draw.build({**draw.OCEAN_PARTS, **changes})


def stretched(back_svg):
    """The back layer filling any shape: its gradient stretches with the tile, as a Top Shelf needs."""
    return back_svg.replace("<svg ", '<svg preserveAspectRatio="none" ', 1)


def shoot(job):
    """Draws one HTML body of w x h with headless Chrome. Opaque jobs get a black page behind them."""
    body, out, w, h, opaque, tmp = job
    page = pathlib.Path(tempfile.mkdtemp(dir=tmp))
    (page / "page.html").write_text(
        f"<!doctype html><style>html,body{{margin:0;background:{'#000' if opaque else 'transparent'}}}"
        f"img{{position:absolute;display:block}}</style>{body}",
        encoding="utf-8",
    )
    args = [CHROME, "--headless=new", "--disable-gpu", "--no-first-run", "--no-default-browser-check",
            f"--user-data-dir={page}/profile", "--hide-scrollbars", "--force-device-scale-factor=1",
            "--allow-file-access-from-files", "--default-background-color=00000000",
            "--disable-extensions", "--disable-background-networking", "--disable-component-update",
            f"--window-size={w},{h}", f"--screenshot={out}", f"file://{page}/page.html"]
    # Chrome's crash handler can hold a pipe open for a minute after Chrome exits, so no pipes.
    for _ in range(3):  # headless Chrome now and then exits with 2 and writes nothing
        subprocess.run(args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if os.path.exists(out):
            return out
    sys.exit(f"Chrome drew nothing for {out}")


def img(svg, x, y, w, h):
    return f'<img src="file://{svg}" style="left:{x:.1f}px;top:{y:.1f}px;width:{w:.1f}px;height:{h:.1f}px">'


def rgba_rows(png):
    """The rows of an 8-bit RGBA PNG, as Chrome writes them, as bytes (no other kind is needed)."""
    data = pathlib.Path(png).read_bytes()
    pos, idat, w = 8, b"", 0
    while pos < len(data):
        length, kind = struct.unpack(">I4s", data[pos:pos + 8])
        chunk = data[pos + 8:pos + 8 + length]
        if kind == b"IHDR":
            w, h, depth, colour, _, _, interlace = struct.unpack(">IIBBBBB", chunk)
            if (depth, colour, interlace) != (8, 6, 0):
                sys.exit(f"{png}: not an 8-bit RGBA PNG without interlace")
        elif kind == b"IDAT":
            idat += chunk
        pos += 12 + length
    raw, stride, rows, prev = zlib.decompress(idat), w * 4, [], bytearray(w * 4)
    for y in range(h):
        kind, line = raw[y * (stride + 1)], bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        for i in range(stride):
            a = line[i - 4] if i >= 4 else 0
            b, c = prev[i], prev[i - 4] if i >= 4 else 0
            if kind == 1:
                line[i] = (line[i] + a) & 255
            elif kind == 2:
                line[i] = (line[i] + b) & 255
            elif kind == 3:
                line[i] = (line[i] + (a + b) // 2) & 255
            elif kind == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[i] = (line[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        rows.append(line)
        prev = line
    return rows


def spans(png):
    """Per row, (y, first x, last x) of the visible pixels (alpha 8 or more) and of the solid ones (128 or more)."""
    visible, solid = [], []
    for y, row in enumerate(rgba_rows(png)):
        alphas = row[3::4]
        for found, least in ((visible, 8), (solid, 128)):
            xs = [x for x, a in enumerate(alphas) if a >= least]
            if xs:
                found.append((y, xs[0], xs[-1]))
    return visible, solid


def check_safe_zone(pngs, w, h):
    """Fails when a layer above the back shows a pixel in a corner the home screen rounds off, or
    puts a solid shape within draw.py's margin of an edge. Soft shadows and the glass highlight are
    not solid, so only the first rule holds them."""
    edge, radius = MARGIN * h, CORNER * h
    for name, png in pngs:
        visible, solid = spans(png)
        if not visible:
            sys.exit(f"{name}: the layer is empty")
        for y, *xs in visible:
            for x in xs:
                px, py = x + 0.5, y + 0.5
                cx = radius if px < radius else w - radius if px > w - radius else None
                cy = radius if py < radius else h - radius if py > h - radius else None
                if cx is not None and cy is not None and math.hypot(px - cx, py - cy) > radius:
                    sys.exit(f"{name}: the pixel at ({x}, {y}) of {w} x {h} is in a rounded-off corner")
        if solid:
            room = min(min(s[1] for s in solid), solid[0][0], w - 1 - max(s[2] for s in solid), h - 1 - solid[-1][0])
            if room < edge:
                sys.exit(f"{name}: a solid shape comes {room} px from an edge of {w} x {h}; the margin is {edge:.1f}")
            print(f"{name}: solid shapes {room} px or more inside each edge of {w} x {h} (margin {edge:.1f})")
        print(f"{name}: no pixel in the rounded corners (radius {radius:.1f})")


def contents(folder, data):
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "Contents.json").write_text(json.dumps({"info": INFO, **data}, indent=2) + "\n", encoding="utf-8")


def main():
    for tool in (CHROME, shutil.which("oxipng")):
        if not tool or not os.path.exists(tool):
            sys.exit("Needs Google Chrome (or CHROME=<path>) and oxipng (brew install oxipng).")
    draw = load_draw()
    names = [name for name, _ in layers(draw)]
    with tempfile.TemporaryDirectory() as tmp:
        svgs = {}
        for name, text in layers(draw):
            svgs[name] = pathlib.Path(tmp, f"{name}.svg")
            svgs[name].write_text(text, encoding="utf-8")
        svgs["back-stretched"] = pathlib.Path(tmp, "back-stretched.svg")
        svgs["back-stretched"].write_text(stretched(svgs["back"].read_text(encoding="utf-8")), encoding="utf-8")
        out = pathlib.Path(tmp, "out")
        jobs, moves = [], []  # moves: (drawn file, its place in the repository)
        for stack, (w, h), scales in STACKS:
            for scale in scales:
                k = int(scale[0])
                for name in names:
                    drawn = out / stack / f"{name}@{scale}.png"
                    drawn.parent.mkdir(parents=True, exist_ok=True)
                    jobs.append((img(svgs[name], 0, 0, w * k, h * k), drawn, w * k, h * k, name == "back", tmp))
                    place = BRAND / f"{stack}.imagestack/{name.title()}.imagestacklayer/Content.imageset/{name}@{scale}.png"
                    moves.append((drawn, place))
        for shelf, _, (w, h) in SHELVES:
            for scale, k in (("1x", 1), ("2x", 2)):
                sw, sh = w * k, h * k
                lw = 1280 * sh / 768  # the upper layers keep the icon's 5:3 at the shelf's height
                body = img(svgs["back-stretched"], 0, 0, sw, sh) + "".join(
                    img(svgs[name], (sw - lw) / 2, 0, lw, sh) for name in names[1:])
                drawn = out / shelf / f"topshelf@{scale}.png"
                drawn.parent.mkdir(parents=True, exist_ok=True)
                jobs.append((body, drawn, sw, sh, True, tmp))
                moves.append((drawn, BRAND / f"{shelf}.imageset/topshelf@{scale}.png"))
        drawn = out / "icon.png"
        jobs.append(("".join(img(svgs[name], 0, 0, 800, 480) for name in names), drawn, 800, 480, True, tmp))
        moves.append((drawn, DOCS_ICON))

        # Four Chromes at a time: each spends most of its time starting and stopping, not drawing.
        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
            list(pool.map(shoot, jobs))
        check_safe_zone([(name, out / "App Icon" / f"{name}@1x.png") for name in names[1:]], 400, 240)
        subprocess.run(["oxipng", "-o", "4", "--strip", "safe", "-q", *[str(d) for d, _ in moves]], check=True)

        shutil.rmtree(BRAND, ignore_errors=True)
        assets = []
        for stack, (w, h), scales in STACKS:
            folder = BRAND / f"{stack}.imagestack"
            contents(folder, {"layers": [{"filename": f"{name.title()}.imagestacklayer"} for name in reversed(names)]})
            for name in names:
                layer = folder / f"{name.title()}.imagestacklayer"
                contents(layer, {})
                contents(layer / "Content.imageset",
                         {"images": [{"filename": f"{name}@{s}.png", "idiom": "tv", "scale": s} for s in scales]})
            assets.append({"filename": f"{stack}.imagestack", "idiom": "tv", "role": "primary-app-icon", "size": f"{w}x{h}"})
        for shelf, role, (w, h) in SHELVES:
            contents(BRAND / f"{shelf}.imageset",
                     {"images": [{"filename": f"topshelf@{s}.png", "idiom": "tv", "scale": s} for s in ("1x", "2x")]})
            assets.append({"filename": f"{shelf}.imageset", "idiom": "tv", "role": role, "size": f"{w}x{h}"})
        contents(BRAND, {"assets": assets})
        for drawn, place in moves:
            place.parent.mkdir(parents=True, exist_ok=True)
            shutil.move(drawn, place)
    print(f"Drew {len(moves)} images: the two icon stacks ({', '.join(n.title() for n in names)}), "
          "the Top Shelf images and docs/icon.png.")


if __name__ == "__main__":
    main()
