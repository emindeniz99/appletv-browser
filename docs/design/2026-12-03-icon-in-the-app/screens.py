"""Makes the note's home-screen figures from simulator screenshots.

    python3 -I docs/design/2026-12-03-icon-in-the-app/screens.py <shots-dir>

<shots-dir> holds full-size screenshots (3840 x 2160, `xcrun simctl io <udid> screenshot`) of an
Apple TV simulator's home screen:

- dark/settings.png and dark/app.png: Settings, the app and round 4's stub of Closest, glass in the
  dock's row, with Settings focused, then the app;
- dark/row-app.png, dark/row-stub.png, light/row-app.png, light/row-stub.png: Settings and five
  stubs in the dock's row, the app and a second copy of the stub in the row below, with the app
  focused, then the stub, taken after focusing Settings so the background is the home screen's own.

Writes into this folder, through round 1's render.py, which draws with Chrome and shrinks the PNGs:
home-dock.png, home-dark.png, home-light.png and compare.png (the app beside the stub, and round
4's own picture of the stub, at the scale of round 4's home-focused.png).
"""

import importlib.util
import os
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("render", os.path.join(HERE, "../2026-11-21-name-and-icon/render.py"))
render = importlib.util.module_from_spec(spec)
spec.loader.exec_module(render)

ROUND_4 = os.path.join(HERE, "../2026-12-02-name-and-icon-round4/home-focused.png")
APP_X, STUB_X, ROW_Y = 430, 1026, 870  # the row below the dock: the centres of its first two tiles, in pixels
GREY = "rgba(235,235,245,.7)"


def crop(src, x, y, w, h, scale, source=(3840, 2160)):
    """A w x h region at (x, y) of a screenshot, drawn at scale."""
    return (
        f'<div style="width:{w * scale:.0f}px;height:{h * scale:.0f}px;overflow:hidden;position:relative;flex:none">'
        f'<img src="file://{src}" style="position:absolute;left:{-x * scale:.1f}px;top:{-y * scale:.1f}px;'
        f'width:{source[0] * scale:.1f}px;height:{source[1] * scale:.1f}px"></div>'
    )


def labels(titles, width):
    cells = "".join(f'<div style="width:{width}px;text-align:center;font-size:16px;flex:none">{t}</div>' for t in titles)
    return f'<div style="display:flex;gap:2px;padding:6px 0 0;color:{GREY}">{cells}</div>'


def main(argv):
    if len(argv) != 1:
        sys.exit(__doc__)
    shots = os.path.abspath(argv[0])
    with tempfile.TemporaryDirectory() as tmp:
        # The dock's row, Settings focused and then the app, whose Top Shelf image fills the screen.
        body = ('<div style="display:flex;gap:0">'
                + crop(os.path.join(shots, "dark/settings.png"), 0, 0, 3840, 2160, 1 / 6)
                + crop(os.path.join(shots, "dark/app.png"), 0, 0, 3840, 2160, 1 / 6) + "</div>"
                + labels(["Settings focused", "Web Browser focused"], 639))
        render.shoot(render.page(body, 1280, 388, "#1C1C1E"), os.path.join(HERE, "home-dock.png"), 1280, 388, tmp)
        # The dock and the row below it, the app focused, on the home screen's own background.
        for mode in ("dark", "light"):
            body = crop(os.path.join(shots, mode, "row-app.png"), 0, 100, 3840, 1100, 1 / 3)
            render.shoot(render.page(body, 1280, 367), os.path.join(HERE, f"home-{mode}.png"), 1280, 367, tmp)
        # Round 4's picture of the stub, the stub today and the app, focused, then at rest; Dark above
        # Light. Round 4's cells are 594 x 380 screenshot pixels at 0.355, 211 px apart plus a gap of 2.
        cells = []
        for row, mode in enumerate(("dark", "light")):
            cells.append(crop(ROUND_4, 2 * 213, row * 135, 211, 135, 1, source=(1276, 306)))
            for name, x in (("row-stub", STUB_X), ("row-app", APP_X), ("row-app", STUB_X), ("row-stub", APP_X)):
                cells.append(crop(os.path.join(shots, mode, f"{name}.png"), x - 297, ROW_Y - 190, 594, 380, 0.355))
        body = ('<div style="display:flex;flex-wrap:wrap;width:1063px;gap:0 2px">' + "".join(cells) + "</div>"
                + labels(["Stub, round 4", "Stub, focused", "App, focused", "Stub, at rest", "App, at rest"], 211))
        render.shoot(render.page(body, 1063, 298, "#1C1C1E"), os.path.join(HERE, "compare.png"), 1063, 298, tmp)


if __name__ == "__main__":
    main(sys.argv[1:])
