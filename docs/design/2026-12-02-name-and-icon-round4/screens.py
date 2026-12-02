"""Makes the note's home-screen figures from simulator screenshots.

    python3 -I docs/design/2026-12-02-name-and-icon-round4/screens.py <shots-dir>

<shots-dir> holds full-size screenshots (3840 x 2160, `xcrun simctl io <udid> screenshot`) of an
Apple TV simulator's home screen with the stubs from stubs.py installed in the order STUBS there
gives: dark/<id>.png and light/<id>.png, one per stub focused in the row below the dock (the ids
below), taken after focusing Settings so the background is the home screen's own, and
dark/dock-settings.png, Settings focused, the dock's row at rest. Writes into this folder, through
round 1's render.py, which crops with Chrome and shrinks the PNGs: home-dark.png and
home-light.png (the dock and the row below it, Cousin quiet focused), home-focused.png (each stub
focused, Dark above Light) and home-dots.png (the three dot sizes at rest in the dock, at 3/4 of
the screen's own pixels).
"""

import importlib.util
import os
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("render", os.path.join(HERE, "../2026-11-21-name-and-icon/render.py"))
render = importlib.util.module_from_spec(spec)
spec.loader.exec_module(render)

STUBS = ["ocean", "closest", "closest-glass", "cousin-quiet", "cousin", "own"]
TITLES = ["E, Ocean", "Closest", "Closest, glass", "Cousin, quiet", "Cousin", "Own"]
COLUMNS = [round(429 + 595.4 * i) for i in range(6)]  # the centres of the row below the dock, in pixels
ROW_Y = 870


def crop(src, x, y, w, h, scale):
    """A w x h region at (x, y) of a 3840 x 2160 screenshot, drawn at scale."""
    return (
        f'<div style="width:{w * scale:.0f}px;height:{h * scale:.0f}px;overflow:hidden;position:relative">'
        f'<img src="file://{src}" style="position:absolute;left:{-x * scale:.1f}px;top:{-y * scale:.1f}px;'
        f'width:{3840 * scale:.1f}px;height:{2160 * scale:.1f}px"></div>'
    )


def main(argv):
    if len(argv) != 1:
        sys.exit(__doc__)
    shots = os.path.abspath(argv[0])
    with tempfile.TemporaryDirectory() as tmp:
        for mode in ("dark", "light"):
            body = crop(os.path.join(shots, mode, "cousin-quiet.png"), 0, 100, 3840, 1100, 1 / 3)
            render.shoot(render.page(body, 1280, 367), os.path.join(HERE, f"home-{mode}.png"), 1280, 367, tmp)
        cells = []
        for mode in ("dark", "light"):
            for stub, x in zip(STUBS, COLUMNS):
                cells.append(crop(os.path.join(shots, mode, f"{stub}.png"), x - 297, ROW_Y - 190, 594, 380, 0.355))
        labels = "".join(f'<div style="width:211px;text-align:center;font-size:18px">{t}</div>' for t in TITLES)
        body = (
            '<div style="display:flex;flex-wrap:wrap;width:1276px;gap:0 2px;padding:0">' + "".join(cells) + "</div>"
            f'<div style="display:flex;gap:2px;padding:8px 0 0;color:rgba(235,235,245,.7)">{labels}</div>'
        )
        render.shoot(render.page(body, 1276, 306, "#1C1C1E"), os.path.join(HERE, "home-focused.png"), 1276, 306, tmp)
        # The dock's last three, Quiet 6, 9 and 12, at rest: where the dot size was picked.
        labels = "".join(f'<div style="width:425px;text-align:center;font-size:18px">Dots of radius {r}</div>' for r in (6, 9, 12))
        body = (crop(os.path.join(shots, "dark", "dock-settings.png"), 1940, 1625, 1740, 340, 0.733)
                + f'<div style="display:flex;padding:8px 0 0;color:rgba(235,235,245,.7)">{labels}</div>')
        render.shoot(render.page(body, 1275, 284, "#1C1C1E"), os.path.join(HERE, "home-dots.png"), 1275, 284, tmp)


if __name__ == "__main__":
    main(sys.argv[1:])
