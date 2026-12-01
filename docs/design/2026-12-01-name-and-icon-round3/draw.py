"""Writes round 3's icon concepts: compass dials, each as up to five SVG layers.

    python3 -I docs/design/2026-12-01-name-and-icon-round3/draw.py

Every layer is 1280 x 768, the App Store size, back first: an opaque full-bleed back, then the
dial, its ticks, its needle and a glass highlight, each a layer of its own so the tvOS parallax
pulls them apart. Shapes above the back stay at least 104 px inside each edge. Everything is drawn
from scratch from DESIGN.md's tokens and tints of them; nothing is traced from Apple's artwork.
Run round 1's render.py on this folder afterwards for the previews and the sheet.
"""

import math
import os

HERE = os.path.dirname(os.path.abspath(__file__))
W, H = 1280, 768
CX, CY = W / 2, H / 2

# DESIGN.md tokens, and the tints and shades of them used here.
CORAL, CORAL_LIGHT, CORAL_DEEP, CORAL_DARK = "#F2544F", "#FF8A7F", "#D9443F", "#9E2A27"  # monogram-1 and tints
ORANGE = "#FF9E33"  # monogram-2
YELLOW, GOLD_DARK, GOLD = "#FAC733", "#FFD60A", "#A05A00"  # monogram-8, accent-gold-dark, accent-gold
OCEAN_DARK, OCEAN, SKY_DARK, SKY = "#0A85FF", "#0066D6", "#64D2FF", "#0071A4"  # accent-ocean, accent-sky
TEAL = "#1ABDBD"  # monogram-7
NEBULA, NIGHT = "#5856D6", "#1E1B4B"  # accent-nebula and round 1's evening room, a dark shade of it
NEUTRAL_DARK, RAISED, RAISED_2 = "#0B0B0D", "#1C1C1E", "#2C2C2E"  # neutral-dark, surface-raised-dark, -2-dark
GREY_3, GREY_2, GREY_1 = "#48484A", "#8E8E93", "#C7C7CC"  # monogram-neutral-dark, monogram-neutral, a tint
SEPIA, SEPIA_INK, SEPIA_INK_2 = "#F6EEDB", "#3A2A1A", "#5A4330"  # Reader's Sepia page, its text, a tint
WHITE = "#FFFFFF"


def pt(cx, cy, r, deg):
    """A point r from (cx, cy) at a compass bearing: 0 is north, 90 east."""
    a = math.radians(deg - 90)
    return cx + r * math.cos(a), cy + r * math.sin(a)


def fmt(points):
    return " ".join(f"{x:.1f},{y:.1f}" for x, y in points)


def svg(comment, body, defs=""):
    defs = f"\n  <defs>\n    {defs}\n  </defs>" if defs else ""
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">\n'
        f"  <!-- {comment} -->{defs}\n  {body}\n</svg>\n"
    )


def _stops(stops):
    """(offset, colour) or (offset, colour, opacity) tuples as SVG stops."""
    out = []
    for stop in stops:
        offset, colour, opacity = stop if len(stop) == 3 else (*stop, 1)
        extra = f' stop-opacity="{opacity}"' if opacity != 1 else ""
        out.append(f'<stop offset="{offset}" stop-color="{colour}"{extra}/>')
    return "".join(out)


def linear(gid, stops, x1=0, y1=0, x2=0, y2=1):
    return f'<linearGradient id="{gid}" x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}">{_stops(stops)}</linearGradient>'


def radial(gid, stops, cx=0.5, cy=0.5, r=0.5):
    return f'<radialGradient id="{gid}" cx="{cx}" cy="{cy}" r="{r}">{_stops(stops)}</radialGradient>'


def ring(cx, cy, r_out, r_in, fill):
    """A ring as one path, so a gradient runs across the whole bezel."""
    def circle(r):
        return f"M {cx - r:.1f} {cy:.1f} a {r} {r} 0 1 0 {2 * r} 0 a {r} {r} 0 1 0 {-2 * r} 0 Z"
    return f'<path d="{circle(r_out)} {circle(r_in)}" fill="{fill}" fill-rule="evenodd"/>'


def ticks(cx, cy, r, sets, skip=()):
    """Tick marks inward from radius r. sets: (every n degrees, length, width, colour, opacity),
    finest first; a coarser set takes the place of the finer ones under it. skip: bearings left bare."""
    taken, out = set(skip), []
    for step, length, width, colour, opacity in reversed(sets):
        for k in range(int(360 / step)):
            deg = round(k * step, 3)
            if deg in taken:
                continue
            taken.add(deg)
            (x1, y1), (x2, y2) = pt(cx, cy, r, deg), pt(cx, cy, r - length, deg)
            out.append(
                f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}" stroke="{colour}" '
                f'stroke-opacity="{opacity}" stroke-width="{width}" stroke-linecap="round"/>'
            )
    return "\n  ".join(out)


def needle(cx, cy, north, south, half, colours, bearing=0):
    """A needle in two facets per half: colours = (north light, north dark, south light, south dark)."""
    tip_n, tip_s = pt(cx, cy, north, bearing), pt(cx, cy, south, bearing + 180)
    left, right = pt(cx, cy, half, bearing - 90), pt(cx, cy, half, bearing + 90)
    nl, nd, sl, sd = colours
    c = (cx, cy)
    return "\n  ".join([
        f'<polygon points="{fmt([tip_n, left, c])}" fill="{nl}"/>',
        f'<polygon points="{fmt([tip_n, c, right])}" fill="{nd}"/>',
        f'<polygon points="{fmt([tip_s, c, left])}" fill="{sl}"/>',
        f'<polygon points="{fmt([tip_s, right, c])}" fill="{sd}"/>',
    ])


def needle_shadow(cx, cy, north, south, half, bearing=0, dy=12, opacity=0.4):
    """The needle's outline, blurred and dropped below it: the needle floats over the dial."""
    tip_n, tip_s = pt(cx, cy, north, bearing), pt(cx, cy, south, bearing + 180)
    left, right = pt(cx, cy, half, bearing - 90), pt(cx, cy, half, bearing + 90)
    return (
        f'<polygon points="{fmt([tip_n, right, tip_s, left])}" fill="#000000" fill-opacity="{opacity}" '
        f'transform="translate(0 {dy})" filter="url(#soft)"/>'
    )


SOFT = '<filter id="soft" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="9"/></filter>'
LIFT = '<filter id="lift" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="16"/></filter>'


def lift(cx, cy, r, opacity):
    """The dial's soft shadow on the backdrop, so it stands off the back layer."""
    return f'<circle cx="{cx}" cy="{cy + 16}" r="{r}" fill="#000000" fill-opacity="{opacity}" filter="url(#lift)"/>\n  '


def rose_points(cx, cy, R, r0, colours, start=0, n=4):
    """A compass rose's points, each split along its spine into a light and a dark facet."""
    step, out = 360 / n, []
    for k in range(n):
        light, dark = colours[k] if isinstance(colours, list) else colours
        t = start + k * step
        tip, a, b = pt(cx, cy, R, t), pt(cx, cy, r0, t - step / 2), pt(cx, cy, r0, t + step / 2)
        out += [f'<polygon points="{fmt([(cx, cy), a, tip])}" fill="{light}"/>', f'<polygon points="{fmt([(cx, cy), tip, b])}" fill="{dark}"/>']
    return "\n  ".join(out)


def glass(cx, cy, r, strength=0.2):
    """A glass highlight: the upper part of the dial, white fading to nothing, clipped to the face."""
    return svg(
        f"Glass layer. A highlight over the dial's upper half, white at {strength:.0%} fading to nothing, clipped "
        "to the face. It is its own layer, so it slides over the needle when the remote tilts the icon.",
        f'<ellipse cx="{cx}" cy="{cy - r * 0.5:.1f}" rx="{r * 0.9:.1f}" ry="{r * 0.56:.1f}" fill="url(#shine)" clip-path="url(#face)"/>',
        f'<clipPath id="face"><circle cx="{cx}" cy="{cy}" r="{r}"/></clipPath>\n    '
        + linear("shine", [(0, WHITE, strength), (0.8, WHITE, 0)]),
    )


CONCEPTS = {}


def concept(cid):
    def wrap(fn):
        CONCEPTS[cid] = fn
        return fn
    return wrap


# The dial's proportions, shared by the four dials that fill the icon.
R_OUT, R_IN, R_TICK = 268, 236, 222


@concept("a-night-glass")
def night_glass():
    back = svg(
        "A, Night glass, back. Opaque and full-bleed: the app's Dark greys, lighter behind the dial "
        "(surface-raised-2-dark to neutral-dark).",
        '<rect width="1280" height="768" fill="url(#room)"/>',
        radial("room", [(0, "#3A3A3C"), (0.55, RAISED), (1, NEUTRAL_DARK)], cy=0.46, r=0.75),
    )
    dial = svg(
        "A, Night glass, dial. A dark metal bezel (monogram-neutral to surface-raised-dark) around a face of "
        "smoked glass, lighter at the top.",
        ring(CX, CY, R_OUT, R_IN, "url(#bezel)")
        + f'\n  <circle cx="{CX}" cy="{CY}" r="{R_IN}" fill="url(#glassface)"/>'
        + f'\n  <circle cx="{CX}" cy="{CY}" r="{R_IN - 3}" fill="none" stroke="{NEUTRAL_DARK}" stroke-width="6"/>',
        linear("bezel", [(0, GREY_2), (0.45, GREY_3), (1, RAISED)], 0.2, 0, 0.8, 1) + "\n    "
        + radial("glassface", [(0, RAISED_2), (0.75, "#161618"), (1, NEUTRAL_DARK)], cy=0.38, r=0.62),
    )
    tick = svg(
        "A, Night glass, ticks. A compass ring, not a clock face: a tick every 5 degrees, the eight winds "
        "longer, the cardinals longest, in white; north in coral (monogram-1).",
        ticks(CX, CY, R_TICK, [(5, 12, 5, WHITE, 0.32), (45, 22, 7, WHITE, 0.7), (90, 34, 10, WHITE, 0.95)])
        + "\n  " + ticks(CX, CY, R_TICK, [(360, 40, 12, CORAL, 1)]),
    )
    n = svg(
        "A, Night glass, needle. Upright, in two facets per half: coral (monogram-1 and a tint) to the north, "
        "silver greys to the south; a pale hub. Its shadow falls on the glass.",
        needle_shadow(CX, CY, 176, 176, 28) + "\n  "
        + needle(CX, CY, 176, 176, 28, (CORAL_LIGHT, CORAL_DEEP, "#E5E5EA", GREY_2))
        + f'\n  <circle cx="{CX}" cy="{CY}" r="22" fill="url(#hub)"/>\n  <circle cx="{CX}" cy="{CY}" r="7" fill="{RAISED}"/>',
        SOFT + "\n    " + linear("hub", [(0, "#F2F2F7"), (1, GREY_2)], 0, 0, 1, 1),
    )
    return back, dial, tick, n, glass(CX, CY, R_IN, 0.16)


@concept("b-clickpad")
def clickpad():
    back = svg(
        "B, Clickpad, back. Opaque and full-bleed: monogram-2 to monogram-1, with light from the top left.",
        '<rect width="1280" height="768" fill="url(#warm)"/>\n  <rect width="1280" height="768" fill="url(#light)"/>',
        linear("warm", [(0, ORANGE), (1, CORAL)], 0, 0, 1, 1) + "\n    "
        + radial("light", [(0, WHITE, 0.22), (1, WHITE, 0)], cx=0.2, cy=0.1, r=0.7),
    )
    dial = svg(
        "B, Clickpad, dial. A remote's direction pad, generic: a graphite ring (monogram-neutral-dark to "
        "surface-raised-dark) around a dark pad. No remote body.",
        ring(CX, CY, R_OUT, R_IN, "url(#ringg)")
        + f'\n  <circle cx="{CX}" cy="{CY}" r="{R_IN}" fill="url(#pad)"/>'
        + f'\n  <circle cx="{CX}" cy="{CY}" r="{R_IN - 3}" fill="none" stroke="{NEUTRAL_DARK}" stroke-width="6"/>',
        linear("ringg", [(0, "#636366"), (0.5, GREY_3), (1, RAISED)], 0.2, 0, 0.8, 1) + "\n    "
        + radial("pad", [(0, RAISED_2), (1, "#121214")], cy=0.4, r=0.6),
    )
    beads = []
    for bearing in (0, 90, 180, 270):
        x, y = pt(CX, CY, 196, bearing)
        fill = "url(#beadn)" if bearing == 0 else "url(#bead)"
        beads.append(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="17" fill="{fill}"/>')
    tick = svg(
        "B, Clickpad, ticks. The pad's four presses as the cardinal points: beads, north in coral; fine ticks "
        "around them for the touch ring.",
        ticks(CX, CY, R_TICK, [(6, 8, 4, WHITE, 0.22)]) + "\n  " + "\n  ".join(beads),
        radial("bead", [(0, WHITE), (1, GREY_1)], cx=0.4, cy=0.35, r=0.65) + "\n    "
        + radial("beadn", [(0, CORAL_LIGHT), (1, CORAL_DEEP)], cx=0.4, cy=0.35, r=0.65),
    )
    n = svg(
        "B, Clickpad, needle. The select button is the hub: a raised graphite disc; the needle crosses it, "
        "coral to the north and silver to the south, each in two facets.",
        f'<circle cx="{CX}" cy="{CY + 6}" r="70" fill="#000000" fill-opacity="0.35" filter="url(#soft)"/>\n'
        f'  <circle cx="{CX}" cy="{CY}" r="66" fill="url(#button)"/>\n  '
        + needle_shadow(CX, CY, 158, 158, 24, dy=8, opacity=0.35) + "\n  "
        + needle(CX, CY, 158, 158, 24, (CORAL_LIGHT, CORAL_DEEP, "#E5E5EA", GREY_2))
        + f'\n  <circle cx="{CX}" cy="{CY}" r="12" fill="url(#hub)"/>',
        SOFT + "\n    " + linear("button", [(0, "#545458"), (1, RAISED)], 0, 0, 0.4, 1) + "\n    "
        + linear("hub", [(0, "#F2F2F7"), (1, GREY_2)], 0, 0, 1, 1),
    )
    return back, dial, tick, n, glass(CX, CY, R_IN, 0.12)


@concept("c-brass-rose")
def brass_rose():
    lines = []
    for ox in (CX - 470, CX + 470):
        for k in range(16):
            x2, y2 = pt(ox, CY, 1600, k * 22.5)
            lines.append(f'<line x1="{ox:.1f}" y1="{CY}" x2="{x2:.1f}" y2="{y2:.1f}"/>')
    back = svg(
        "C, Brass rose, back. Opaque and full-bleed: Reader's Sepia page, darker at the edges, with a sea chart's "
        "rhumb lines from two roses beside the dial.",
        '<rect width="1280" height="768" fill="url(#paper)"/>\n'
        f'  <g stroke="{SEPIA_INK}" stroke-opacity="0.1" stroke-width="6">\n    ' + "\n    ".join(lines) + "\n  </g>",
        radial("paper", [(0, "#FBF6EA"), (0.6, SEPIA), (1, "#E4D5B2")], r=0.75),
    )
    dial = svg(
        "C, Brass rose, dial. A brass bezel (accent-gold-dark to accent-gold and back) around a paper compass card.",
        lift(CX, CY, R_OUT, 0.28) + ring(CX, CY, R_OUT, R_IN, "url(#brass)")
        + f'\n  <circle cx="{CX}" cy="{CY}" r="{R_OUT - 2}" fill="none" stroke="#6B3E00" stroke-width="4"/>'
        + f'\n  <circle cx="{CX}" cy="{CY}" r="{R_IN + 6}" fill="none" stroke="url(#bevel)" stroke-width="8"/>'
        + f'\n  <circle cx="{CX}" cy="{CY}" r="{R_IN}" fill="url(#card)"/>'
        + f'\n  <circle cx="{CX}" cy="{CY}" r="{R_IN - 3}" fill="none" stroke="#6B3E00" stroke-width="6"/>',
        LIFT + "\n    " + linear("brass", [(0, "#FFF0B8"), (0.3, "#F0C24A"), (0.62, GOLD), (0.85, "#D9A23A"), (1, "#FFE08A")], 0.15, 0, 0.85, 1)
        + "\n    " + radial("card", [(0, "#FFFBF1"), (0.8, SEPIA), (1, "#E9DBBA")], cy=0.42, r=0.6)
        + "\n    " + linear("bevel", [(0, "#6B3E00", 0.6), (0.5, "#6B3E00", 0), (1, "#FFF0B8", 0.8)], 0.2, 0, 0.8, 1),
    )
    tick = svg(
        "C, Brass rose, ticks. A card's degree ring in the Sepia ink: every 5 degrees, every 45 longer, the "
        "cardinals longest; an inner circle under them; north marked by a coral triangle (monogram-1) instead of a letter.",
        ticks(CX, CY, R_TICK, [(5, 12, 4, SEPIA_INK, 0.55), (45, 22, 6, SEPIA_INK, 0.8), (90, 30, 8, SEPIA_INK, 1)], skip=(0,))
        + f'\n  <circle cx="{CX}" cy="{CY}" r="{R_TICK - 40}" fill="none" stroke="{SEPIA_INK}" stroke-opacity="0.35" stroke-width="5"/>'
        + f'\n  <polygon points="{fmt([(CX, CY - R_TICK + 2), (CX - 16, CY - R_TICK + 32), (CX + 16, CY - R_TICK + 32)])}" fill="{CORAL}"/>',
    )
    cardinals = [(CORAL_LIGHT, CORAL_DEEP)] + [(SEPIA_INK_2, SEPIA_INK)] * 3
    n = svg(
        "C, Brass rose, rose. The card's wind rose, its points in two facets: half-winds in gold (monogram-8 and "
        "accent-gold), cardinals in the Sepia ink with north in coral (monogram-1); a brass pin.",
        f'<g filter="url(#soft)" opacity="0.3" transform="translate(0 10)">{rose_points(CX, CY, 176, 42, [("#000", "#000")] * 4)}</g>\n  '
        + rose_points(CX, CY, 128, 30, (YELLOW, GOLD), start=45) + "\n  "
        + rose_points(CX, CY, 176, 42, cardinals)
        + f'\n  <circle cx="{CX}" cy="{CY}" r="16" fill="url(#pin)" stroke="#6B3E00" stroke-width="4"/>',
        SOFT + "\n    " + linear("pin", [(0, "#FFF0B8"), (1, GOLD)], 0, 0, 1, 1),
    )
    return back, dial, tick, n, glass(CX, CY, R_IN, 0.22)


@concept("d-moonrise")
def moonrise():
    dx, dy, r_out, r_in = CX, 300, 190, 166
    stars = "\n  ".join(
        f'<circle cx="{x}" cy="{y}" r="{r}" fill="{WHITE}" fill-opacity="{o}"/>'
        for x, y, r, o in ((214, 150, 5, 0.55), (318, 254, 4, 0.4), (176, 342, 3, 0.35), (1044, 136, 5, 0.5),
                           (968, 246, 4, 0.4), (1118, 312, 3, 0.35), (386, 128, 3, 0.35), (902, 108, 3, 0.3))
    )
    back = svg(
        "D, Moonrise, back. Opaque and full-bleed: night above, round 1's evening room at the floor "
        "(shades of accent-nebula), and a few stars.",
        '<rect width="1280" height="768" fill="url(#night)"/>\n'
        f'  <rect y="628" width="1280" height="140" fill="{NIGHT}" fill-opacity="0.45"/>\n  {stars}',
        linear("night", [(0, NEUTRAL_DARK), (0.55, NIGHT), (1, "#4B47C4")]),
    )
    dial = svg(
        "D, Moonrise, dial. A compass rising behind the sofa like the moon: a soft gold halo, a brass bezel "
        "around a night-blue face (accent-nebula darkened), with a gold degree ring.",
        f'<circle cx="{dx}" cy="{dy}" r="{r_out + 90}" fill="url(#halo)"/>\n  '
        + ring(dx, dy, r_out, r_in, "url(#brass)")
        + f'\n  <circle cx="{dx}" cy="{dy}" r="{r_in}" fill="url(#face)"/>\n  '
        + ticks(dx, dy, r_in - 12, [(10, 10, 4, GOLD_DARK, 0.5), (90, 22, 7, GOLD_DARK, 0.95)]),
        linear("brass", [(0, "#FFF0B8"), (0.3, "#F0C24A"), (0.62, GOLD), (0.85, "#D9A23A"), (1, "#FFE08A")], 0.15, 0, 0.85, 1)
        + "\n    " + radial("face", [(0, "#2E2A78"), (1, NIGHT)], cy=0.4, r=0.6)
        + "\n    " + radial("halo", [(0.6, GOLD_DARK, 0.16), (1, GOLD_DARK, 0)]),
    )
    rose = svg(
        "D, Moonrise, rose. The dial's wind rose in gold (accent-gold-dark and accent-sunset-dark), half-winds "
        "in monogram-8 and accent-gold, north in coral.",
        rose_points(dx, dy, 86, 21, (YELLOW, GOLD), start=45) + "\n  "
        + rose_points(dx, dy, 124, 29, [(CORAL_LIGHT, CORAL_DEEP)] + [(GOLD_DARK, "#FF9E0A")] * 3)
        + f'\n  <circle cx="{dx}" cy="{dy}" r="12" fill="{GOLD_DARK}" stroke="{GOLD}" stroke-width="4"/>',
    )

    def r(x, y, w, h, rx, fill, opacity=1):
        extra = f' fill-opacity="{opacity}"' if opacity != 1 else ""
        return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{rx}" fill="{fill}"{extra}/>'
    sofa = svg(
        "D, Moonrise, sofa. Round 1's coral sofa (monogram-1), seen from behind, now shaded from the compass "
        "above it, its two back cushions meeting with a sheen along their tops, and a soft shadow on the floor. "
        "Scaled to 92% about its feet.",
        f'<ellipse cx="640" cy="652" rx="330" ry="22" fill="#000000" fill-opacity="0.35" filter="url(#soft)"/>\n'
        '  <g transform="translate(51.2 52.6) scale(0.92)">\n    '
        + "\n    ".join([
            r(372, 622, 26, 36, 8, CORAL_DARK), r(882, 622, 26, 36, 8, CORAL_DARK),
            r(420, 434, 224, 170, 56, "url(#cushion)"), r(636, 434, 224, 170, 56, "url(#cushion)"),
            r(334, 486, 118, 156, 48, "url(#arm)"), r(828, 486, 118, 156, 48, "url(#arm)"),
            r(404, 540, 472, 100, 30, "url(#seat)"),
            r(436, 442, 192, 70, 40, "url(#sheen)"), r(652, 442, 192, 70, 40, "url(#sheen)"),
        ])
        + "\n  </g>",
        SOFT + "\n    " + linear("cushion", [(0, CORAL_LIGHT), (0.5, CORAL), (1, CORAL_DEEP)]) + "\n    "
        + linear("sheen", [(0, WHITE, 0.22), (1, WHITE, 0)]) + "\n    "
        + linear("arm", [(0, CORAL), (1, "#B8332F")]) + "\n    "
        + linear("seat", [(0, CORAL_DEEP), (1, "#B8332F")]),
    )
    return back, dial, rose, sofa, glass(dx, dy, r_in, 0.18)


@concept("e-ocean")
def ocean():
    back = svg(
        "E, Ocean, back. Opaque and full-bleed: the app's Dark greys, lighter behind the dial. Safari's tile is "
        "white; this one is the tvOS dark look.",
        '<rect width="1280" height="768" fill="url(#room)"/>',
        radial("room", [(0, "#3A3A3C"), (0.55, RAISED), (1, NEUTRAL_DARK)], cy=0.46, r=0.75),
    )
    dial = svg(
        "E, Ocean, dial. A silver bezel around a blue face: accent-sky-dark at the top, accent-ocean-dark and "
        "accent-ocean, deeper at the rim.",
        lift(CX, CY, R_OUT, 0.5) + ring(CX, CY, R_OUT, R_IN, "url(#silver)")
        + f'\n  <circle cx="{CX}" cy="{CY}" r="{R_IN + 6}" fill="none" stroke="url(#bevel)" stroke-width="8"/>'
        + f'\n  <circle cx="{CX}" cy="{CY}" r="{R_IN}" fill="url(#sea)"/>'
        + f'\n  <circle cx="{CX}" cy="{CY}" r="{R_IN - 3}" fill="none" stroke="#003F84" stroke-opacity="0.6" stroke-width="6"/>',
        LIFT + "\n    " + linear("silver", [(0, WHITE), (0.45, GREY_1), (1, GREY_3)], 0.2, 0, 0.8, 1) + "\n    "
        + linear("bevel", [(0, GREY_3, 0.7), (0.5, GREY_3, 0), (1, WHITE, 0.9)], 0.2, 0, 0.8, 1) + "\n    "
        + radial("sea", [(0, SKY_DARK), (0.45, OCEAN_DARK), (0.85, OCEAN), (1, "#004C9E")], cy=0.3, r=0.75),
    )
    tick = svg(
        "E, Ocean, ticks. A compass ring in white: every 5 degrees, the eight winds longer, the cardinals longest.",
        ticks(CX, CY, R_TICK, [(5, 12, 5, WHITE, 0.5), (45, 22, 7, WHITE, 0.85), (90, 34, 10, WHITE, 1)]),
    )
    n = svg(
        "E, Ocean, needle. A classic needle, upright where Safari's leans to the north-east: coral to the north "
        "(monogram-1 and a tint), white and silver to the south.",
        needle_shadow(CX, CY, 178, 178, 25) + "\n  "
        + needle(CX, CY, 178, 178, 25, (CORAL_LIGHT, CORAL_DEEP, WHITE, GREY_1))
        + f'\n  <circle cx="{CX}" cy="{CY}" r="18" fill="url(#hub)"/>',
        SOFT + "\n    " + linear("hub", [(0, WHITE), (1, GREY_1)], 0, 0, 1, 1),
    )
    return back, dial, tick, n, glass(CX, CY, R_IN, 0.22)


@concept("f-meridian")
def meridian():
    back = svg(
        "F, Meridian, back. Opaque and full-bleed: dark Nebula to accent-nebula.",
        '<rect width="1280" height="768" fill="url(#sky)"/>',
        linear("sky", [(0, NIGHT), (1, NEBULA)], 0, 0, 1, 1),
    )
    g = R_IN
    dial = svg(
        "F, Meridian, dial. A silver bezel around a globe: a sphere in monogram-7 and accent-sky, its meridians "
        "and parallels in white standing in for the degree ring.",
        ring(CX, CY, R_OUT, R_IN, "url(#silver)")
        + f'\n  <circle cx="{CX}" cy="{CY}" r="{g}" fill="url(#sphere)"/>'
        + f'\n  <g fill="none" stroke="{WHITE}" stroke-opacity="0.28" stroke-width="6" clip-path="url(#globe)">'
        + "".join(f'\n    <ellipse cx="{CX}" cy="{CY}" rx="{g * f:.1f}" ry="{g}"/>' for f in (0.32, 0.64, 0.92))
        + f'\n    <line x1="{CX}" y1="{CY - g}" x2="{CX}" y2="{CY + g}"/>'
        + "".join(f'\n    <line x1="{CX - g}" y1="{CY + o:.1f}" x2="{CX + g}" y2="{CY + o:.1f}"/>' for o in (-0.62 * g, -0.32 * g, 0, 0.32 * g, 0.62 * g))
        + "\n  </g>",
        f'<clipPath id="globe"><circle cx="{CX}" cy="{CY}" r="{g}"/></clipPath>\n    '
        + linear("silver", [(0, WHITE), (0.45, GREY_1), (1, GREY_3)], 0.2, 0, 0.8, 1) + "\n    "
        + radial("sphere", [(0, "#7FE3E3"), (0.4, TEAL), (0.85, SKY), (1, "#00506F")], cx=0.38, cy=0.32, r=0.8),
    )
    tick = svg(
        "F, Meridian, ticks. The cardinal ticks only, in white, where the meridians meet the rim.",
        ticks(CX, CY, R_TICK, [(30, 18, 6, WHITE, 0.6), (90, 34, 10, WHITE, 1)]),
    )
    n = svg(
        "F, Meridian, needle. Upright, coral to the north (monogram-1 and a tint), white and silver to the south.",
        needle_shadow(CX, CY, 176, 176, 28) + "\n  "
        + needle(CX, CY, 176, 176, 28, (CORAL_LIGHT, CORAL_DEEP, WHITE, GREY_1))
        + f'\n  <circle cx="{CX}" cy="{CY}" r="20" fill="url(#hub)"/>',
        SOFT + "\n    " + linear("hub", [(0, WHITE), (1, GREY_1)], 0, 0, 1, 1),
    )
    return back, dial, tick, n, glass(CX, CY, R_IN, 0.22)


LAYERS = {
    "d-moonrise": ("back", "dial", "rose", "sofa", "glass"),
}


def main():
    for cid, fn in CONCEPTS.items():
        names = LAYERS.get(cid, ("back", "dial", "ticks", "needle", "glass"))
        os.makedirs(os.path.join(HERE, cid), exist_ok=True)
        for name, text in zip(names, fn()):
            with open(os.path.join(HERE, cid, f"{name}.svg"), "w", encoding="utf-8") as f:
                f.write(text)
        print(cid)


if __name__ == "__main__":
    main()
