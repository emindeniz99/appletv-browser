"""Writes round 2's icon concepts as three SVG layers each (back, middle, front).

    python3 -I docs/design/2026-12-01-name-and-icon-round2/draw.py

Every layer is 1280 x 768, the App Store size. The back layer is opaque and full-bleed; every
middle and front shape stays at least 104 px inside each edge (round 1's safe zone). No text,
no glows, no shadows, no lines thinner than 6 px. Colours are DESIGN.md tokens or shades of
them; the comment in each file names them. Run render.py afterwards for the previews.
"""

import math
import os

HERE = os.path.dirname(os.path.abspath(__file__))
W, H = 1280, 768
CX, CY = W / 2, H / 2

# DESIGN.md tokens, and the few shades of them used here.
CORAL, CORAL_DEEP, CORAL_DARK = "#F2544F", "#C93C38", "#9E2A27"  # monogram-1 and two shades
ORANGE = "#FF9E33"  # monogram-2
YELLOW = "#FAC733"  # monogram-8
GOLD_DARK, SUNSET_DARK, SUNSET = "#FFD60A", "#FF9E0A", "#B75000"  # accent-gold-dark, accent-sunset-dark, accent-sunset
ROSE, ROSE_DARK = "#CF176B", "#FF2E91"  # accent-rose, accent-rose-dark
EMERALD, GREEN = "#1F7F36", "#33C773"  # accent-emerald, monogram-3
NEBULA, NEBULA_DARK, VIOLET = "#5856D6", "#7A6BDE", "#8C6BFA"  # accent-nebula, its Dark value, monogram-5
NIGHT = "#1E1B4B"  # round 1's evening room, a dark shade of Nebula
RAISED, RAISED_2, NEUTRAL_DARK = "#1C1C1E", "#2C2C2E", "#0B0B0D"  # surface-raised-dark, surface-raised-2-dark, neutral-dark
SEPIA, SEPIA_INK = "#F6EEDB", "#3A2A1A"  # Reader's Sepia page and its text (DESIGN.md, Reader's page)
WHITE = "#FFFFFF"


def pt(cx, cy, r, deg):
    """A point r from (cx, cy) at a compass bearing: 0 is north, 90 east."""
    a = math.radians(deg - 90)
    return cx + r * math.cos(a), cy + r * math.sin(a)


def poly(points, fill, extra=""):
    return f'<polygon points="{" ".join(f"{x:.1f},{y:.1f}" for x, y in points)}" fill="{fill}"{extra}/>'


def star(cx, cy, R, r0, colours, start=0, n=4):
    """A compass rose's points: n points, each split along its spine into two shades.

    colours is (left, right) for every point, or a list of such pairs, one per point."""
    step = 360 / n
    out = []
    for k in range(n):
        left, right = colours[k] if isinstance(colours, list) else colours
        t = start + k * step
        tip, a, b = pt(cx, cy, R, t), pt(cx, cy, r0, t - step / 2), pt(cx, cy, r0, t + step / 2)
        out += [poly([(cx, cy), a, tip], left), poly([(cx, cy), tip, b], right)]
    return "\n  ".join(out)


def svg(comment, body, defs=""):
    defs = f"\n  <defs>\n    {defs}\n  </defs>" if defs else ""
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">\n'
        f"  <!-- {comment} -->{defs}\n  {body}\n</svg>\n"
    )


def gradient(gid, stops, x2=0, y2=1):
    s = "".join(f'<stop offset="{o}" stop-color="{c}"/>' for o, c in stops)
    return f'<linearGradient id="{gid}" x1="0" y1="0" x2="{x2}" y2="{y2}">{s}</linearGradient>'


def chevron(cx, cy, size, direction, colour, width):
    """A back or forward chevron, as the toolbar draws Back and Forward."""
    d = -1 if direction == "back" else 1
    pts = f"M {cx - d * size * 0.35:.1f} {cy - size:.1f} L {cx + d * size * 0.45:.1f} {cy:.1f} L {cx - d * size * 0.35:.1f} {cy + size:.1f}"
    return f'<path d="{pts}" fill="none" stroke="{colour}" stroke-width="{width}" stroke-linecap="round" stroke-linejoin="round"/>'


def sofa_from_behind(dx=0, dy=0, s=1.0):
    """Round 1's coral sofa, seen from behind, facing whatever is above it."""
    def r(x, y, w, h, rx, fill):
        return f'<rect x="{CX + (x - CX) * s + dx:.1f}" y="{y * s + dy:.1f}" width="{w * s:.1f}" height="{h * s:.1f}" rx="{rx * s:.1f}" fill="{fill}"/>'
    return "\n  ".join([
        r(372, 622, 26, 36, 8, CORAL_DARK), r(882, 622, 26, 36, 8, CORAL_DARK),
        r(420, 404, 214, 170, 56, CORAL), r(646, 404, 214, 170, 56, CORAL),
        r(334, 456, 118, 180, 48, CORAL_DEEP), r(828, 456, 118, 180, 48, CORAL_DEEP),
        r(404, 522, 472, 114, 30, "#D9443F"),
    ])


CONCEPTS = {}


def concept(cid):
    def wrap(fn):
        CONCEPTS[cid] = fn
        return fn
    return wrap


@concept("d-clickpad")
def clickpad():
    back = svg(
        "D, Clickpad, back layer. Opaque and full-bleed: monogram-2 to monogram-1, warm, nowhere near Safari's blue.",
        '<rect width="1280" height="768" fill="url(#warm)"/>',
        gradient("warm", [(0, ORANGE), (1, CORAL)], 1, 1),
    )
    dots = "\n  ".join(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="24" fill="{WHITE}" fill-opacity="0.85"/>' for x, y in (pt(CX, CY, 146, b) for b in (90, 180, 270)))
    middle = svg(
        "D, Clickpad, middle layer. A remote's direction pad, generic: a ring (surface-raised-2-dark) around a dark pad "
        "(surface-raised-dark), a centre button and a dot at three of the four presses. No remote body, no buttons below it.",
        f'<circle cx="{CX}" cy="{CY}" r="240" fill="{RAISED_2}"/>\n'
        f'  <circle cx="{CX}" cy="{CY}" r="206" fill="{RAISED}"/>\n'
        f'  <circle cx="{CX}" cy="{CY}" r="70" fill="{RAISED_2}"/>\n  {dots}',
    )
    tip, l, r, tail = pt(CX, CY, 192, 0), pt(CX, CY, 130, -19), pt(CX, CY, 130, 19), pt(CX, CY, 84, 0)
    front = svg(
        "D, Clickpad, front layer. The pad's Up press has become north: a point where the fourth dot would be, split "
        "white and grey like a rose's point, inside the pad. Not red and white: that pair is Safari's needle.",
        poly([tail, l, tip], WHITE) + "\n  " + poly([tail, tip, r], "#C7C7CC"),
    )
    return back, middle, front


@concept("e-chart")
def chart():
    lines = []
    for ox in (CX - 470, CX, CX + 470):
        for k in range(16):
            x2, y2 = pt(ox, CY, 1600, k * 22.5)
            lines.append(f'<line x1="{ox:.1f}" y1="{CY}" x2="{x2:.1f}" y2="{y2:.1f}"/>')
    back = svg(
        "E, Chart, back layer. Opaque and full-bleed: Reader's Sepia page with a sea chart's rhumb lines, the net of "
        "bearings old charts drew from each wind rose. The net is the joke: sailors drew a web.",
        f'<rect width="1280" height="768" fill="{SEPIA}"/>\n'
        f'  <g stroke="{SEPIA_INK}" stroke-opacity="0.16" stroke-width="7">\n    ' + "\n    ".join(lines) + "\n  </g>",
    )
    middle = svg(
        "E, Chart, middle layer. The rose's four half-winds (NE, SE, SW, NW), in gold (monogram-8 and accent-gold).",
        star(CX, CY, 176, 40, (YELLOW, "#A05A00"), start=45),
    )
    pairs = [(CORAL, CORAL_DARK)] + [(SEPIA_INK, "#6B5440")] * 3
    front = svg(
        "E, Chart, front layer. The four cardinal points, north in coral (monogram-1 and a dark shade), the others in "
        "the Sepia page's ink; a small hub on top.",
        star(CX, CY, 268, 62, pairs) + f'\n  <circle cx="{CX}" cy="{CY}" r="30" fill="{SEPIA}" stroke="{SEPIA_INK}" stroke-width="12"/>',
    )
    return back, middle, front


@concept("f-rose")
def rose():
    back = svg(
        "F, Rose, back layer. Opaque and full-bleed: a garden green, accent-emerald darkened toward the top.",
        '<rect width="1280" height="768" fill="url(#leaf)"/>',
        gradient("leaf", [(0, "#0E3A1A"), (1, EMERALD)]),
    )
    middle = svg(
        "F, Rose, middle layer. The wind rose's four points in rose (accent-rose-dark and accent-rose), and four leaves "
        "between them (monogram-3 and accent-emerald).",
        star(CX, CY, 190, 46, (GREEN, EMERALD), start=45) + "\n  " + star(CX, CY, 268, 66, (ROSE_DARK, ROSE)),
    )
    petals = "\n  ".join(
        f'<circle cx="{x:.1f}" cy="{y:.1f}" r="46" fill="{ROSE_DARK}"/>' for x, y in (pt(CX, CY, 70, k * 60 + 30) for k in range(6))
    )
    turns = [(10 + 72 * t / 400, 2.25 * t) for t in range(0, 401, 4)]  # an Archimedean spiral, 2.5 turns
    spiral = " ".join(f"{x:.1f},{y:.1f}" for x, y in (pt(CX, CY, r, a) for r, a in turns))
    front = svg(
        "F, Rose, front layer. The bloom at the rose's heart, seen from above: scalloped petals in accent-rose-dark, "
        "the furled centre as a spiral in accent-rose. A compass rose that is a rose.",
        f'{petals}\n  <circle cx="{CX}" cy="{CY}" r="92" fill="{ROSE_DARK}"/>\n'
        f'  <polyline points="{spiral}" fill="none" stroke="{ROSE}" stroke-width="15" stroke-linecap="round" stroke-linejoin="round"/>',
    )
    return back, middle, front


@concept("g-lodestar")
def lodestar():
    back = svg(
        "G, Lodestar, back layer. Opaque and full-bleed: night above, round 1's evening room at the floor "
        "(shades of accent-nebula).",
        '<rect width="1280" height="768" fill="url(#night)"/>\n'
        f'  <rect y="628" width="1280" height="140" fill="{NIGHT}" fill-opacity="0.35"/>',
        gradient("night", [(0, NEUTRAL_DARK), (0.55, NIGHT), (1, "#4B47C4")]),
    )
    sx, sy = CX, 250
    middle = svg(
        "G, Lodestar, middle layer. The guiding star drawn as a compass rose: eight points, gold (accent-gold-dark and "
        "accent-sunset-dark), the half-winds in monogram-8 and accent-sunset.",
        star(sx, sy, 92, 22, (YELLOW, SUNSET), start=45) + "\n  " + star(sx, sy, 146, 34, (GOLD_DARK, SUNSET_DARK)),
    )
    front = svg(
        "G, Lodestar, front layer. Round 1's coral sofa (monogram-1), seen from behind: you, steering by the star.",
        sofa_from_behind(),
    )
    return back, middle, front


@concept("h-globe")
def globe():
    back = svg(
        "H, Globe, back layer. Opaque and full-bleed: accent-sunset-dark to accent-sunset.",
        '<rect width="1280" height="768" fill="url(#sun)"/>',
        gradient("sun", [(0, SUNSET_DARK), (1, SUNSET)], 1, 1),
    )
    pairs = [(WHITE, SEPIA)] + [(SEPIA_INK, "#5A4330")] * 3
    middle = svg(
        "H, Globe, middle layer. A wind rose behind the globe: north in white and Sepia, the rest in the Sepia ink.",
        star(CX, CY, 272, 64, pairs) + "\n  " + star(CX, CY, 222, 50, ("#5A4330", SEPIA_INK), start=45),
    )
    g = 170
    front = svg(
        "H, Globe, front layer. The web's globe on the rose's hub: a disc in accent-sunset with meridians and parallels "
        "in Sepia, thick enough to read small. The rose's points come out of it.",
        f'<circle cx="{CX}" cy="{CY}" r="{g}" fill="{SUNSET}"/>\n'
        f'  <g fill="none" stroke="{SEPIA}" stroke-width="20">\n'
        f'    <circle cx="{CX}" cy="{CY}" r="{g - 10}"/>\n'
        f'    <ellipse cx="{CX}" cy="{CY}" rx="{g * 0.48:.0f}" ry="{g - 10}"/>\n'
        f'    <line x1="{CX}" y1="{CY - g + 10}" x2="{CX}" y2="{CY + g - 10}"/>\n'
        f'    <line x1="{CX - g + 10}" y1="{CY}" x2="{CX + g - 10}" y2="{CY}"/>\n'
        f'    <path d="M {CX - g * 0.8:.0f} {CY - g * 0.5:.0f} Q {CX} {CY - g * 0.36:.0f} {CX + g * 0.8:.0f} {CY - g * 0.5:.0f}"/>\n'
        f'    <path d="M {CX - g * 0.8:.0f} {CY + g * 0.5:.0f} Q {CX} {CY + g * 0.36:.0f} {CX + g * 0.8:.0f} {CY + g * 0.5:.0f}"/>\n'
        "  </g>",
    )
    return back, middle, front


@concept("i-pocket")
def pocket():
    back = svg(
        "I, Pocket, back layer. Opaque and full-bleed: monogram-8 to monogram-2, a warm paper yellow.",
        '<rect width="1280" height="768" fill="url(#sun)"/>',
        gradient("sun", [(0, YELLOW), (1, ORANGE)], 1, 1),
    )
    middle = svg(
        "I, Pocket, middle layer. A pocket compass in line art, in the Sepia page's ink: the case, the bow it hangs "
        "from, and a dot at each cardinal point. Lines 30 px and more, so they hold at the small size.",
        f'<g fill="none" stroke="{SEPIA_INK}" stroke-width="32">\n'
        f'    <circle cx="{CX}" cy="412" r="206"/>\n'
        f'    <circle cx="{CX}" cy="154" r="34" stroke-width="24"/>\n'
        "  </g>\n"
        f'  <rect x="{CX - 22}" y="186" width="44" height="30" rx="8" fill="{SEPIA_INK}"/>\n  '
        + "\n  ".join(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="15" fill="{SEPIA_INK}"/>' for x, y in (pt(CX, 412, 148, b) for b in (0, 90, 180, 270))),
    )
    cy = 412
    tip, l, r, tail = pt(CX, cy, 124, 0), pt(CX, cy, 34, -90), pt(CX, cy, 34, 90), pt(CX, cy, 124, 180)
    front = svg(
        "I, Pocket, front layer. The needle, upright: north in monogram-1, south in the Sepia ink, a Sepia pivot.",
        f"{poly([l, tip, r], CORAL)}\n  {poly([l, tail, r], SEPIA_INK)}\n"
        f'  <circle cx="{CX}" cy="{cy}" r="16" fill="{SEPIA}"/>',
    )
    return back, middle, front


@concept("j-sofa-toolbar")
def sofa_toolbar():
    back = svg(
        "J, Sofa toolbar, back layer. Opaque and full-bleed: round 1's evening room in shades of accent-nebula.",
        '<rect width="1280" height="768" fill="url(#room)"/>\n'
        f'  <rect y="610" width="1280" height="158" fill="{NIGHT}" fill-opacity="0.35"/>',
        gradient("room", [(0, NIGHT), (0.78, "#4B47C4"), (1, NEBULA)]),
    )
    middle = svg(
        "J, Sofa toolbar, middle layer. The sofa's back is the browser's toolbar: a coral capsule (monogram-1) with the "
        "address field's darker well in it.",
        f'<rect x="300" y="236" width="680" height="200" rx="100" fill="{CORAL}"/>\n'
        f'  <rect x="420" y="296" width="440" height="76" rx="38" fill="{CORAL_DARK}" fill-opacity="0.55"/>',
    )
    front = svg(
        "J, Sofa toolbar, front layer. The seat, and the arms are the toolbar's Back and Forward buttons: round, "
        "with their chevrons. Legs in the darkest coral.",
        f'<rect x="420" y="586" width="30" height="46" rx="10" fill="{CORAL_DARK}"/>\n'
        f'  <rect x="830" y="586" width="30" height="46" rx="10" fill="{CORAL_DARK}"/>\n'
        f'  <rect x="330" y="404" width="620" height="196" rx="56" fill="#D9443F"/>\n'
        f'  <circle cx="312" cy="452" r="104" fill="{CORAL_DEEP}"/>\n'
        f'  <circle cx="968" cy="452" r="104" fill="{CORAL_DEEP}"/>\n'
        f"  {chevron(312, 452, 44, 'back', WHITE, 26)}\n  {chevron(968, 452, 44, 'forward', WHITE, 26)}",
    )
    return back, middle, front


@concept("k-paper-boat")
def paper_boat():
    back = svg(
        "K, Paper boat, back layer. Opaque and full-bleed: an evening sea, dark Nebula to accent-nebula.",
        '<rect width="1280" height="768" fill="url(#sea)"/>',
        gradient("sea", [(0, NIGHT), (1, NEBULA)]),
    )
    wave = "M 104 560 Q 216 500 328 560 T 552 560 T 776 560 T 1000 560 T 1176 556 L 1176 664 L 104 664 Z"
    middle = svg(
        "K, Paper boat, middle layer. Waves in accent-nebula-dark and monogram-5.",
        f'<path d="{wave}" fill="{NEBULA_DARK}"/>\n'
        f'  <rect x="104" y="600" width="1072" height="64" rx="32" fill="{VIOLET}"/>',
    )
    front = svg(
        "K, Paper boat, front layer. A web page folded into a boat: white paper, its text in grey, one link in "
        "monogram-1. The page sets sail.",
        f'<polygon points="330,404 476,574 804,574 950,404 806,476 474,476" fill="#E5E5EA"/>\n'
        f'  <polygon points="640,150 474,476 640,476" fill="#D1D1D6"/>\n'
        f'  <polygon points="640,150 806,476 640,476" fill="{WHITE}"/>\n'
        f'  <rect x="660" y="300" width="70" height="22" rx="11" fill="{CORAL}"/>\n'
        f'  <rect x="660" y="346" width="100" height="22" rx="11" fill="#C7C7CC"/>\n'
        f'  <rect x="660" y="392" width="124" height="22" rx="11" fill="#C7C7CC"/>',
    )
    return back, middle, front


def main():
    for cid, fn in CONCEPTS.items():
        os.makedirs(os.path.join(HERE, cid), exist_ok=True)
        for name, text in zip(("back", "middle", "front"), fn()):
            with open(os.path.join(HERE, cid, f"{name}.svg"), "w", encoding="utf-8") as f:
                f.write(text)
        print(cid)


if __name__ == "__main__":
    main()
