"""Renders the icon concepts' previews and the contact sheet with headless Chrome.

    python3 -I docs/design/2026-11-21-name-and-icon/render.py

Each concept is three SVG layers (back, middle, front, 1280 x 768, the App Store size). The
preview stacks them under a rounded mask, as tvOS draws an icon at rest, at the home screen's
400 x 240 points rendered at 2x (800 x 480 px). The contact sheet puts the three side by side on
a 1920 x 1080 dark screen: at rest, focused (scaled, with the layers shifted as the parallax
does when the remote tilts it), and small, as seen from across a room, on dark and light.

The corner radius and the parallax shift are approximations: Apple publishes neither. Needs
Google Chrome in /Applications (or CHROME=<path>); writes only into this folder and a temporary
folder of its own.
"""

import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
CHROME = os.environ.get("CHROME", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
CONCEPTS = [
    ("a-sofa", "A, Sofa", "A sofa facing a lit web page"),
    ("b-pointer", "B, Pointer", "The app's pointer on a link"),
    ("c-phone", "C, Phone", "A phone driving the TV's pointer"),
]
RADIUS = 0.1  # of the icon's height; tvOS masks the corners, the value is not published


def layers(concept, w, h, shift=0.0):
    """The three layers, stacked; shift moves back and front apart as the parallax does."""
    url = f"file://{HERE}/{concept}"
    moves = {"back": -0.6 * shift, "middle": 0.0, "front": 1.0 * shift}
    return "".join(
        f'<img src="{url}/{name}.svg" style="position:absolute;left:0;top:0;width:{w}px;height:{h}px;'
        f'transform:translate({moves[name] * w:.1f}px,{-0.4 * moves[name] * h:.1f}px) scale({1 + abs(moves[name]) * 1.6:.3f})">'
        for name in ("back", "middle", "front")
    )


def icon(concept, w, h, shift=0.0, shadow=False):
    style = f"position:relative;width:{w}px;height:{h}px;border-radius:{RADIUS * h:.1f}px;overflow:hidden"
    if shadow:
        style += ";box-shadow:0 24px 48px rgba(0,0,0,.55)"
    return f'<div style="{style}">{layers(concept, w, h, shift)}</div>'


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
        if result.returncode == 0:
            print(os.path.relpath(out, HERE))
            return
    sys.exit(f"Chrome failed on {out}:\n{result.stderr[-2000:]}")


def contact_sheet():
    cols = []
    for concept, title, line in CONCEPTS:
        cols.append(
            '<div style="width:560px;display:flex;flex-direction:column;align-items:center">'
            f'{icon(concept, 400, 240)}'
            f'<div style="margin-top:22px;font-size:34px;font-weight:600">{title}</div>'
            f'<div style="margin-top:6px;font-size:24px;color:rgba(235,235,245,.6)">{line}</div>'
            f'<div style="margin-top:56px">{icon(concept, 460, 276, shift=0.025, shadow=True)}</div>'
            '<div style="margin-top:18px;font-size:22px;color:rgba(235,235,245,.6)">Focused, tilted right</div>'
            '<div style="margin-top:44px;display:flex;gap:24px">'
            f'<div style="padding:22px;background:#0B0B0D;border-radius:12px">{icon(concept, 120, 72)}</div>'
            f'<div style="padding:22px;background:#E5E5EA;border-radius:12px">{icon(concept, 120, 72)}</div>'
            "</div>"
            '<div style="margin-top:12px;font-size:22px;color:rgba(235,235,245,.6)">Small, on Dark and Light</div>'
            "</div>"
        )
    body = (
        '<div style="padding:56px 80px 0;font-size:40px;font-weight:600">Icon concepts, 2026-11-21</div>'
        f'<div style="display:flex;justify-content:space-between;padding:44px 40px 0">{"".join(cols)}</div>'
    )
    return page(body, 1920, 1080, "#1C1C1E")


def main():
    if not os.path.exists(CHROME):
        sys.exit(f"Chrome not found at {CHROME}; set CHROME=<path>")
    with tempfile.TemporaryDirectory() as tmp:
        for concept, _, _ in CONCEPTS:
            shoot(page(icon(concept, 800, 480), 800, 480), os.path.join(HERE, f"{concept}.png"), 800, 480, tmp)
        shoot(contact_sheet(), os.path.join(HERE, "contact-sheet.png"), 1920, 1080, tmp)


if __name__ == "__main__":
    main()
