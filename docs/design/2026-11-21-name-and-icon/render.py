"""Renders the icon concepts' previews and the contact sheet with headless Chrome.

    python3 -I docs/design/2026-11-21-name-and-icon/render.py
    python3 -I docs/design/2026-11-21-name-and-icon/render.py docs/design/2026-12-01-name-and-icon-round2
    python3 -I docs/design/2026-11-21-name-and-icon/render.py <folder> --compare <icon.png> <out.png>

Each concept is three SVG layers (back, middle, front, 1280 x 768, the App Store size). The
preview stacks them under a rounded mask, as tvOS draws an icon at rest, at the home screen's
400 x 240 points rendered at 2x (800 x 480 px). The contact sheet puts them side by side, three
to a row, on a dark screen 1920 px wide: at rest, focused (scaled, with the layers shifted as the
parallax does when the remote tilts it), and small, as seen from across a room, on dark and light.

With no folder it draws round 1's concepts into this folder. A later round's folder lists its
concepts and sheets in concepts.json. --compare draws every concept of the folder at the small
sizes beside another icon, such as Safari's, into <out.png>: Apple's icon must not go into the
repository, so give a path outside it.

The corner radius and the parallax shift are approximations: Apple publishes neither. Needs
Google Chrome in /Applications (or CHROME=<path>); writes only into the folder, the --compare
output and a temporary folder of its own. When pngquant and oxipng are on PATH (Homebrew has
both) it shrinks each PNG with them, so the committed pictures stay small.
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
CHROME = os.environ.get("CHROME", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
ROUND_1 = {
    "sheets": [{
        "file": "contact-sheet.png",
        "title": "Icon concepts, 2026-11-21",
        "concepts": [
            ["a-sofa", "A, Sofa", "A sofa facing a lit web page"],
            ["b-pointer", "B, Pointer", "The app's pointer on a link"],
            ["c-phone", "C, Phone", "A phone driving the TV's pointer"],
        ],
    }],
}
RADIUS = 0.1  # of the icon's height; tvOS masks the corners, the value is not published


def layers(base, concept, w, h, shift=0.0):
    """The three layers, stacked; shift moves back and front apart as the parallax does."""
    url = f"file://{base}/{concept}"
    moves = {"back": -0.6 * shift, "middle": 0.0, "front": 1.0 * shift}
    return "".join(
        f'<img src="{url}/{name}.svg" style="position:absolute;left:0;top:0;width:{w}px;height:{h}px;'
        f'transform:translate({moves[name] * w:.1f}px,{-0.4 * moves[name] * h:.1f}px) scale({1 + abs(moves[name]) * 1.6:.3f})">'
        for name in ("back", "middle", "front")
    )


def icon(base, concept, w, h, shift=0.0, shadow=False):
    style = f"position:relative;width:{w}px;height:{h}px;border-radius:{RADIUS * h:.1f}px;overflow:hidden"
    if shadow:
        style += ";box-shadow:0 24px 48px rgba(0,0,0,.55)"
    return f'<div style="{style}">{layers(base, concept, w, h, shift)}</div>'


def picture(src, w, h):
    """Another icon from a PNG, scaled to fit the same box (for --compare)."""
    return (
        f'<div style="width:{w}px;height:{h}px;display:flex;align-items:center;justify-content:center">'
        f'<img src="file://{src}" style="max-width:{w}px;max-height:{h}px"></div>'
    )


def page(body, w, h, background="transparent"):
    return (
        "<!doctype html><meta charset=utf-8><style>html,body{margin:0;padding:0}"
        f"body{{width:{w}px;height:{h}px;background:{background};overflow:hidden;"
        "font-family:-apple-system,'SF Pro Text','Helvetica Neue',sans-serif;color:#fff}</style>"
        f"<body>{body}</body>"
    )


def shoot(html, out, w, h, tmp):
    src = os.path.join(tmp, os.path.basename(out) + ".html")
    with open(src, "w", encoding="utf-8") as f:
        f.write(html)
    args = [
        CHROME, "--headless=new", "--disable-gpu", "--no-first-run", "--no-default-browser-check",
        f"--user-data-dir={tmp}/profile", "--hide-scrollbars", "--force-device-scale-factor=1",
        "--allow-file-access-from-files", "--default-background-color=00000000",
        f"--window-size={w},{h}", f"--screenshot={out}", f"file://{src}",
    ]
    for attempt in range(3):  # headless Chrome now and then exits with 2 and writes nothing
        result = subprocess.run(args, capture_output=True, text=True)
        # It also exits non-zero on a teardown watchdog after the picture is written; that one is fine.
        if result.returncode == 0 or f"bytes written to file {out}" in result.stderr:
            shrink(out)
            print(out)
            return
    sys.exit(f"Chrome failed on {out}:\n{result.stderr[-2000:]}")


def shrink(png):
    """Fewer colours (pngquant keeps it only above quality 80), then lossless recompression."""
    if shutil.which("pngquant"):
        subprocess.run(["pngquant", "--quality=80-98", "--speed=1", "--force", "--skip-if-larger", "--ext", ".png", png], capture_output=True)
    if shutil.which("oxipng"):
        subprocess.run(["oxipng", "-o", "4", "--strip", "safe", "-q", png], capture_output=True)


ROW = 960  # one row of three columns, title excluded


def contact_sheet(base, sheet):
    rows = [sheet["concepts"][i:i + 3] for i in range(0, len(sheet["concepts"]), 3)]
    bands = []
    for row in rows:
        cols = []
        for concept, title, line in row:
            cols.append(
                '<div style="width:560px;display:flex;flex-direction:column;align-items:center">'
                f'{icon(base, concept, 400, 240)}'
                f'<div style="margin-top:22px;font-size:34px;font-weight:600">{title}</div>'
                f'<div style="margin-top:6px;font-size:24px;color:rgba(235,235,245,.6)">{line}</div>'
                f'<div style="margin-top:56px">{icon(base, concept, 460, 276, shift=0.025, shadow=True)}</div>'
                '<div style="margin-top:18px;font-size:22px;color:rgba(235,235,245,.6)">Focused, tilted right</div>'
                '<div style="margin-top:44px;display:flex;gap:24px">'
                f'<div style="padding:22px;background:#0B0B0D;border-radius:12px">{icon(base, concept, 120, 72)}</div>'
                f'<div style="padding:22px;background:#E5E5EA;border-radius:12px">{icon(base, concept, 120, 72)}</div>'
                "</div>"
                '<div style="margin-top:12px;font-size:22px;color:rgba(235,235,245,.6)">Small, on Dark and Light</div>'
                "</div>"
            )
        cols += ['<div style="width:560px"></div>'] * (3 - len(row))
        bands.append(f'<div style="display:flex;justify-content:space-between;padding:44px 40px 0;height:{ROW - 44}px">{"".join(cols)}</div>')
    height = 120 + ROW * len(rows)
    body = f'<div style="padding:56px 80px 0;font-size:40px;font-weight:600">{sheet["title"]}</div>{"".join(bands)}'
    return page(body, 1920, height, "#1C1C1E"), height


def comparison(base, concepts, other):
    """Every concept beside another icon at the small sizes, on dark and on light."""
    cells = [("Other", picture(other, 120, 72), picture(other, 60, 36))]
    cells += [(title.split(",")[0], icon(base, c, 120, 72), icon(base, c, 60, 36)) for c, title, _ in concepts]
    rows = []
    for background, ink in (("#0B0B0D", "rgba(235,235,245,.6)"), ("#E5E5EA", "rgba(60,60,67,.78)")):
        tiles = "".join(
            f'<div style="width:150px;display:flex;flex-direction:column;align-items:center;gap:14px">{small}{tiny}'
            f'<div style="font-size:20px;color:{ink}">{label}</div></div>'
            for label, small, tiny in cells
        )
        rows.append(f'<div style="display:flex;gap:10px;padding:28px 30px;background:{background}">{tiles}</div>')
    width = 60 + 160 * len(cells)
    return page("".join(rows), width, 2 * 250, "#1C1C1E"), width


def main(argv):
    if not os.path.exists(CHROME):
        sys.exit(f"Chrome not found at {CHROME}; set CHROME=<path>")
    base = os.path.abspath(argv[0]) if argv and not argv[0].startswith("--") else HERE
    spec = ROUND_1 if base == HERE else json.load(open(os.path.join(base, "concepts.json"), encoding="utf-8"))
    concepts = [c for sheet in spec["sheets"] for c in sheet["concepts"]]
    with tempfile.TemporaryDirectory() as tmp:
        if "--compare" in argv:
            i = argv.index("--compare")
            other, out = os.path.abspath(argv[i + 1]), os.path.abspath(argv[i + 2])
            html, width = comparison(base, concepts, other)
            shoot(html, out, width, 500, tmp)
            return
        for concept, _, _ in concepts:
            shoot(page(icon(base, concept, 800, 480), 800, 480), os.path.join(base, f"{concept}.png"), 800, 480, tmp)
        for sheet in spec["sheets"]:
            html, height = contact_sheet(base, sheet)
            shoot(html, os.path.join(base, sheet["file"]), 1920, height, tmp)


if __name__ == "__main__":
    main(sys.argv[1:])
