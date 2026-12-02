"""Writes round 4's icons: round 3's E, Ocean, studied one part at a time.

    python3 -I docs/design/2026-12-02-name-and-icon-round4/draw.py

Every icon here is one compass built from parts: the tile, the bezel, the face, the ticks, the
needle, the dial's size and place, and the remote's four dots. E, Ocean is the default of every
part. A variation changes one part and keeps the rest, so the sheet can be read part by part; the
finished icons change several. Each icon is up to five SVG layers on the App Store canvas
(1280 x 768), back first: the tile, the dial, the ticks, the needle and a glass highlight, so the
tvOS parallax pulls the needle off the dial. Shapes above the back stay at least 104 px inside
each edge. Everything is drawn from scratch from DESIGN.md's tokens and tints of them, and from
the current icon's three gradient colours (scripts/icon/render.swift); nothing is traced from
Apple's artwork.

Writes each icon's layers into its own folder and concepts.json, which round 1's render.py reads:

    python3 -I docs/design/2026-11-21-name-and-icon/render.py docs/design/2026-12-02-name-and-icon-round4
"""

import json
import math
import os

HERE = os.path.dirname(os.path.abspath(__file__))
W, H = 1280, 768

# DESIGN.md tokens, and the tints and shades of them used here.
CORAL, CORAL_LIGHT, CORAL_DEEP = "#F2544F", "#FF8A7F", "#D9443F"  # monogram-1 and tints
GOLD_DARK, GOLD = "#FFD60A", "#A05A00"  # accent-gold-dark, accent-gold
OCEAN_DARK, OCEAN, SKY_DARK = "#0A85FF", "#0066D6", "#64D2FF"  # accent-ocean(-dark), accent-sky-dark
NEUTRAL_DARK, RAISED, RAISED_2 = "#0B0B0D", "#1C1C1E", "#2C2C2E"  # neutral-dark, surface-raised(-2)-dark
GREY_3, GREY_2, GREY_1 = "#48484A", "#8E8E93", "#C7C7CC"  # monogram-neutral-dark, monogram-neutral, a tint
NEUTRAL = "#F2F2F7"  # neutral
WHITE = "#FFFFFF"
# The current icon's back (scripts/icon/render.swift): indigo to blue to cyan, corner to corner.
INDIGO, BLUE, CYAN = "#1E1B4B", "#1D4ED8", "#06B6D4"
NAVY, NAVY_DEEP = "#1A2F6B", "#10204F"  # shades of accent-ocean, for a needle on a white face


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
    out = []
    for stop in stops:
        offset, colour, opacity = stop if len(stop) == 3 else (*stop, 1)
        extra = f' stop-opacity="{opacity}"' if opacity != 1 else ""
        out.append(f'<stop offset="{offset}" stop-color="{colour}"{extra}/>')
    return "".join(out)


def linear(gid, stops, x1=0, y1=0, x2=0, y2=1, user=False):
    units = ' gradientUnits="userSpaceOnUse"' if user else ""
    return f'<linearGradient id="{gid}" x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}"{units}>{_stops(stops)}</linearGradient>'


def radial(gid, stops, cx=0.5, cy=0.5, r=0.5):
    return f'<radialGradient id="{gid}" cx="{cx}" cy="{cy}" r="{r}">{_stops(stops)}</radialGradient>'


def ring(cx, cy, r_out, r_in, fill):
    def circle(r):
        return f"M {cx - r:.1f} {cy:.1f} a {r:.1f} {r:.1f} 0 1 0 {2 * r:.1f} 0 a {r:.1f} {r:.1f} 0 1 0 {-2 * r:.1f} 0 Z"
    return f'<path d="{circle(r_out)} {circle(r_in)}" fill="{fill}" fill-rule="evenodd"/>'


def ticks(cx, cy, r, sets, skip=()):
    """Tick marks inward from radius r. sets: (every n degrees, length, width, colour, opacity),
    finest first; a coarser set takes the place of the finer ones under it. skip: bearings left bare."""
    taken, out = set(skip), []
    for step, length, width, colour, opacity in reversed(sets):
        for k in range(int(round(360 / step))):
            deg = round(k * step, 3)
            if deg in taken:
                continue
            taken.add(deg)
            (x1, y1), (x2, y2) = pt(cx, cy, r, deg), pt(cx, cy, r - length, deg)
            out.append(
                f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}" stroke="{colour}" '
                f'stroke-opacity="{opacity}" stroke-width="{width:.1f}" stroke-linecap="round"/>'
            )
    return "\n  ".join(out)


SOFT = '<filter id="soft" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="9"/></filter>'
LIFT = '<filter id="lift" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="16"/></filter>'

# E, Ocean, as round 3 drew it: the default of every part.
OCEAN_PARTS = {
    "tile": "black",      # black, rim, graphite, navy, blue, light
    "bezel": "silver",    # silver, glass, none, brass, graphite
    "face": "ocean",      # ocean, flat, deep, side, linear, white, frosted
    "ticks": "five",      # five (every 5 degrees, the eight winds, the cardinals), winds, cardinals
    "inner_ring": False,  # a faint ring inside the ticks
    "glass": 0.22,        # the highlight's strength; 0 leaves the layer out
    "angle": 0,           # the needle's bearing; Safari's is 45
    "needle": "classic",  # classic (two facets), slim, broad, flat (one colour a half)
    "south": "white",     # the needle's south half: white, or navy on a white face
    "hub": True,
    "r": 268,             # the dial's outer radius; 280 is the most the 104 px margin allows
    "cx": 640, "cy": 384,
    "dots": None,         # the remote's four dots: None, cardinals, button, bezel, pad, ring
    "dot_r": 9,           # a ring dot's radius, for dots "ring"
}

TILE_NOTES = {
    "black": "the app's Dark greys, lighter behind the dial (surface-raised-2-dark to neutral-dark), as in E",
    "rim": "E's near-black, lighter again toward the edges, so the tile's edge shows on a black screen",
    "graphite": "a lighter graphite (monogram-neutral-dark to surface-raised-dark), lighter behind the dial",
    "navy": "a deep navy, shades of accent-ocean, lighter behind the dial",
    "blue": "the current icon's gradient, indigo to blue to cyan, corner to corner, with its soft glow",
    "light": "white to neutral, darker at the edges",
}


def back_layer(p):
    tile = p["tile"]
    if tile == "black":
        defs = radial("room", [(0, "#3A3A3C"), (0.55, RAISED), (1, NEUTRAL_DARK)], cy=0.46, r=0.75)
    elif tile == "rim":
        defs = radial("room", [(0, "#3A3A3C"), (0.55, RAISED), (1, "#38383B")], cy=0.46, r=0.75)
    elif tile == "graphite":
        defs = radial("room", [(0, "#636366"), (0.55, GREY_3), (1, RAISED_2)], cy=0.46, r=0.75)
    elif tile == "navy":
        defs = radial("room", [(0, "#24498F"), (0.55, "#112A5E"), (1, "#081733")], cy=0.46, r=0.75)
    elif tile == "light":
        defs = radial("room", [(0, WHITE), (0.6, NEUTRAL), (1, "#D1D1D6")], cy=0.46, r=0.75)
    elif tile == "blue":
        defs = (
            linear("room", [(0, INDIGO), (0.55, BLUE), (1, CYAN)], 0, 0, W, H, user=True) + "\n    "
            + f'<radialGradient id="glow" cx="{W / 2}" cy="{H / 2}" r="496" gradientUnits="userSpaceOnUse">'
            + _stops([(0, WHITE, 0.18), (1, WHITE, 0)]) + "</radialGradient>"
        )
    body = f'<rect width="{W}" height="{H}" fill="url(#room)"/>'
    if tile == "blue":
        body += f'\n  <rect width="{W}" height="{H}" fill="url(#glow)"/>'
    return svg(f"Back. Opaque and full-bleed: {TILE_NOTES[tile]}.", body, defs)


BEZEL_WIDTH = {"silver": 32, "brass": 32, "graphite": 32, "glass": 12, "none": 0}


def geometry(p):
    r_out = p["r"]
    face = r_out - BEZEL_WIDTH[p["bezel"]]
    k = face / 236  # E's face radius
    return r_out, face, face - 14 * k, k


FACES = {
    "ocean": ("a blue face, accent-sky-dark at the top to accent-ocean-dark and accent-ocean, deeper at the rim",
              radial, [(0, SKY_DARK), (0.45, OCEAN_DARK), (0.85, OCEAN), (1, "#004C9E")], {"cy": 0.3, "r": 0.75}),
    "flat": ("a nearly even blue, accent-ocean-dark to a little deeper", radial,
             [(0, "#1A8CFF"), (1, "#0A6FE0")], {"cy": 0.4, "r": 0.6}),
    "deep": ("a deeper blue, light at the top and dark at the rim", radial,
             [(0, "#4FB3FF"), (0.4, OCEAN_DARK), (0.8, "#0050A8"), (1, "#002E66")], {"cy": 0.28, "r": 0.78}),
    "side": ("E's blue, lit from the upper left", radial,
             [(0, SKY_DARK), (0.45, OCEAN_DARK), (0.85, OCEAN), (1, "#004C9E")], {"cx": 0.32, "cy": 0.24, "r": 0.85}),
    "linear": ("E's blue as a plain top-to-bottom gradient", linear,
               [(0, SKY_DARK), (0.5, OCEAN_DARK), (1, OCEAN)], {}),
    "white": ("a white face, white to neutral, with blue ticks", radial,
              [(0, WHITE), (0.75, NEUTRAL), (1, "#DCDCE2")], {"cy": 0.35, "r": 0.7}),
    "frosted": ("a frosted face: white at 22% with a brighter top, the tile showing through", radial,
                [(0, WHITE, 0.55), (0.7, WHITE, 0.32), (1, WHITE, 0.26)], {"cy": 0.3, "r": 0.75}),
}

BEZELS = {
    "silver": "a silver bezel with a bevel, as in E",
    "brass": "a brass bezel with a bevel (accent-gold-dark to accent-gold), round 3's C",
    "graphite": "a graphite ring (monogram-neutral to surface-raised-dark)",
    "glass": "a thin ring of white glass, brighter at the top",
    "none": "no bezel; the face fills the dial",
}


def dial_layer(p):
    cx, cy = p["cx"], p["cy"]
    r_out, face, _, _ = geometry(p)
    note, kind, stops, opts = FACES[p["face"]]
    lift_opacity = {"light": 0.22, "blue": 0.35}.get(p["tile"], 0.5)
    parts = [f'<circle cx="{cx}" cy="{cy + 16}" r="{r_out}" fill="#000000" fill-opacity="{lift_opacity}" filter="url(#lift)"/>']
    defs = [LIFT, kind("face", stops, **opts)]
    bezel = p["bezel"]
    if bezel in ("silver", "brass", "graphite"):
        metal = {
            "silver": [(0, WHITE), (0.45, GREY_1), (1, GREY_3)],
            "brass": [(0, "#FFF0B8"), (0.3, "#F0C24A"), (0.62, GOLD), (0.85, "#D9A23A"), (1, "#FFE08A")],
            "graphite": [(0, "#7C7C80"), (0.45, GREY_3), (1, RAISED)],
        }[bezel]
        edge = {"silver": GREY_3, "brass": "#6B3E00", "graphite": NEUTRAL_DARK}[bezel]
        light = {"silver": WHITE, "brass": "#FFF0B8", "graphite": GREY_2}[bezel]
        defs += [linear("metal", metal, 0.2, 0, 0.8, 1),
                 linear("bevel", [(0, edge, 0.7), (0.5, edge, 0), (1, light, 0.9)], 0.2, 0, 0.8, 1)]
        parts += [ring(cx, cy, r_out, face, "url(#metal)"),
                  f'<circle cx="{cx}" cy="{cy}" r="{face + 6}" fill="none" stroke="url(#bevel)" stroke-width="8"/>']
    elif bezel == "glass":
        defs += [linear("rim", [(0, WHITE, 0.95), (0.5, WHITE, 0.6), (1, WHITE, 0.8)], 0, 0, 0, 1)]
        parts += [ring(cx, cy, r_out, face, "url(#rim)")]
    parts.append(f'<circle cx="{cx}" cy="{cy}" r="{face}" fill="url(#face)"/>')
    if p["face"] == "white":
        parts.append(f'<circle cx="{cx}" cy="{cy}" r="{face - 3}" fill="none" stroke="{GREY_2}" stroke-opacity="0.35" stroke-width="6"/>')
    elif p["face"] == "frosted":
        parts.append(f'<circle cx="{cx}" cy="{cy}" r="{face - 3}" fill="none" stroke="{WHITE}" stroke-opacity="0.5" stroke-width="6"/>')
    else:
        parts.append(f'<circle cx="{cx}" cy="{cy}" r="{face - 3}" fill="none" stroke="#003F84" stroke-opacity="0.6" stroke-width="6"/>')
    return svg(f"Dial. {BEZELS[bezel][0].upper() + BEZELS[bezel][1:]}, around {note}; a soft shadow below it.",
               "\n  ".join(parts), "\n    ".join(defs))


def ticks_layer(p):
    cx, cy = p["cx"], p["cy"]
    r_out, face, r, k = geometry(p)
    ink = OCEAN if p["face"] == "white" else WHITE
    sets = {
        "five": [(5, 12 * k, 5 * k, ink, 0.5), (45, 22 * k, 7 * k, ink, 0.85), (90, 34 * k, 10 * k, ink, 1)],
        "winds": [(45, 22 * k, 7 * k, ink, 0.85), (90, 34 * k, 10 * k, ink, 1)],
        "cardinals": [(90, 34 * k, 10 * k, ink, 1)],
    }[p["ticks"]]
    words = {"five": "a tick every 5 degrees, the eight winds longer, the cardinals longest",
             "winds": "the eight winds only, the cardinals longer", "cardinals": "the four cardinals only"}[p["ticks"]]
    dots, out, defs = p["dots"], [], []
    if dots in ("cardinals", "button", "ring"):
        out.append(ticks(cx, cy, r, sets, skip=(0, 90, 180, 270)))
        if dots != "ring":
            words += "; the remote's four dots in place of the cardinal ticks, north in coral"
    elif dots == "pad":
        out.append(ticks(cx, cy, r, sets[:2]))
    else:
        out.append(ticks(cx, cy, r, sets))
    if dots:
        size = {"bezel": 11 * k, "pad": 19 * k, "ring": p["dot_r"] * k}.get(dots, 16 * k)
        at = {"bezel": r_out - BEZEL_WIDTH[p["bezel"]] / 2, "pad": r * 0.6, "ring": r - size}.get(dots, r - 17 * k)
        for bearing in (0, 90, 180, 270):
            x, y = pt(cx, cy, at, bearing)
            fill = ink if dots == "ring" else CORAL if bearing == 0 else (GREY_3 if dots == "bezel" else ink)
            out.append(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{size:.1f}" fill="{fill}"/>')
        if dots == "bezel":
            words += "; the remote's four dots on the bezel, north in coral"
        if dots == "pad":
            words += "; the remote's four dots inside the ring, around a select button, north in coral"
        if dots == "ring":
            words += f"; the remote's four marks as dots on the ring in place of the cardinal ticks, all {'white' if ink == WHITE else 'blue'}, {p['dot_r']} px across the radius"
    if dots in ("button", "pad"):
        out.append(f'<circle cx="{cx}" cy="{cy}" r="{70 * k:.1f}" fill="{WHITE}" fill-opacity="0.08" stroke="{ink}" stroke-opacity="0.4" stroke-width="{5 * k:.1f}"/>')
        words += "; a ring for the select button round the hub"
    if p["inner_ring"]:
        out.append(f'<circle cx="{cx}" cy="{cy}" r="{r - 46 * k:.1f}" fill="none" stroke="{ink}" stroke-opacity="0.3" stroke-width="{5 * k:.1f}"/>')
        words += "; a faint ring inside them"
    colour = "Ocean blue (accent-ocean)" if ink == OCEAN else "white"
    return svg(f"Ticks. A compass ring in {colour}: {words}.", "\n  ".join(out), "\n    ".join(defs))


NEEDLES = {"classic": 25, "slim": 15, "broad": 40, "flat": 25}


def needle_layer(p):
    cx, cy = p["cx"], p["cy"]
    _, face, _, k = geometry(p)
    length, half, b = 178 * k, NEEDLES[p["needle"]] * k, p["angle"]
    tip_n, tip_s = pt(cx, cy, length, b), pt(cx, cy, length, b + 180)
    left, right = pt(cx, cy, half, b - 90), pt(cx, cy, half, b + 90)
    if p["south"] == "navy":
        south = (NAVY, NAVY_DEEP)
    else:
        south = (WHITE, GREY_1)
    nl, nd = CORAL_LIGHT, CORAL_DEEP
    sl, sd = south
    if p["needle"] == "flat":
        nl = nd = CORAL
        sd = sl
    c = (cx, cy)
    shadow_opacity = 0.25 if p["face"] == "white" else 0.4
    parts = [
        f'<polygon points="{fmt([tip_n, right, tip_s, left])}" fill="#000000" fill-opacity="{shadow_opacity}" '
        f'transform="translate(0 {12 * k:.1f})" filter="url(#soft)"/>',
        f'<polygon points="{fmt([tip_n, left, c])}" fill="{nl}"/>',
        f'<polygon points="{fmt([tip_n, c, right])}" fill="{nd}"/>',
        f'<polygon points="{fmt([tip_s, c, left])}" fill="{sl}"/>',
        f'<polygon points="{fmt([tip_s, right, c])}" fill="{sd}"/>',
    ]
    defs = [SOFT]
    if p["hub"]:
        parts.append(f'<circle cx="{cx}" cy="{cy}" r="{18 * k:.1f}" fill="url(#hub)"/>')
        defs.append(linear("hub", [(0, WHITE), (1, GREY_1)], 0, 0, 1, 1))
    shape = {"classic": "in two facets a half", "slim": "slim, in two facets a half", "broad": "broad, in two facets a half",
             "flat": "one flat colour a half"}[p["needle"]]
    south_words = "navy (shades of accent-ocean)" if p["south"] == "navy" else "white and silver"
    bearing = "upright" if b == 0 else f"leaning to bearing {b % 360} degrees (Safari's needle points to 45)"
    hub = "a white hub" if p["hub"] else "no hub"
    return svg(f"Needle. {bearing[0].upper() + bearing[1:]}, {shape}: coral to the north (monogram-1 and tints), "
               f"{south_words} to the south; {hub}. Its shadow falls on the face.",
               "\n  ".join(parts), "\n    ".join(defs))


def glass_layer(p):
    cx, cy = p["cx"], p["cy"]
    _, face, _, _ = geometry(p)
    s = p["glass"]
    return svg(
        f"Glass. A highlight over the face's upper half, white at {s:.0%} fading to nothing, clipped to the face; "
        "its own layer, so it slides over the needle when the icon tilts.",
        f'<ellipse cx="{cx}" cy="{cy - face * 0.5:.1f}" rx="{face * 0.9:.1f}" ry="{face * 0.56:.1f}" fill="url(#shine)" clip-path="url(#face)"/>',
        f'<clipPath id="face"><circle cx="{cx}" cy="{cy}" r="{face}"/></clipPath>\n    '
        + linear("shine", [(0, WHITE, s), (0.8, WHITE, 0)]),
    )


def build(p):
    layers = [("back", back_layer(p)), ("dial", dial_layer(p)), ("ticks", ticks_layer(p)), ("needle", needle_layer(p))]
    if p["glass"]:
        layers.append(("glass", glass_layer(p)))
    return layers


COUSIN = {"tile": "navy", "bezel": "glass", "angle": -30, "dots": "pad"}

# Each row varies one part of E, Ocean; E is every row's first cell unless a row names another.
# (title, line, [(id, title, line, changes)], first cell)
ROWS = [
    ("Needle angle", "Safari's needle points to 45 degrees, red to the upper right", [
        ("needle-20", "20 degrees", "North-north-east, 25 off Safari's", {"angle": 20}),
        ("needle-340", "-20 degrees", "North-north-west", {"angle": -20}),
        ("needle-320", "-40 degrees", "North-west, Safari's mirror less 5", {"angle": -40}),
        ("needle-300", "-60 degrees", "West-north-west", {"angle": -60}),
    ]),
    ("Needle shape", "Upright, as in E, so only the shape changes", [
        ("needle-slim", "Slim", "Narrower, two facets", {"needle": "slim"}),
        ("needle-broad", "Broad", "Wider, two facets", {"needle": "broad"}),
        ("needle-flat", "Flat", "One colour a half", {"needle": "flat"}),
        ("needle-nohub", "No hub", "The halves meet bare", {"hub": False}),
    ]),
    ("Tile", "Judge each on the small Dark and Light screens", [
        ("tile-rim", "Lighter rim", "E's black, lighter at the edges", {"tile": "rim"}),
        ("tile-graphite", "Graphite", "A lighter grey", {"tile": "graphite"}),
        ("tile-navy", "Navy", "A deep navy gradient", {"tile": "navy"}),
        ("tile-blue-white", "Blue, white dial", "The current icon's tile; Safari reversed",
         {"tile": "blue", "face": "white", "south": "navy", "bezel": "glass"}),
        ("tile-blue-frosted", "Blue, frosted dial", "The current icon's tile, a glass face",
         {"tile": "blue", "face": "frosted", "bezel": "glass", "glass": 0}),
        ("tile-light", "Light", "Safari's own tile colour", {"tile": "light"}),
    ]),
    ("Bezel", "The ring around the face", [
        ("bezel-glass", "White glass", "A thin white ring", {"bezel": "glass"}),
        ("bezel-none", "None", "The face fills the dial", {"bezel": "none"}),
        ("bezel-graphite", "Graphite", "A dark metal ring", {"bezel": "graphite"}),
        ("bezel-brass", "Brass", "Round 3's C, for comparison", {"bezel": "brass"}),
    ]),
    ("Face", "The blue's direction and depth", [
        ("face-flat", "Flat", "Nearly one blue", {"face": "flat"}),
        ("face-deep", "Deep", "Darker at the rim", {"face": "deep"}),
        ("face-side", "From the left", "Lit from the upper left", {"face": "side"}),
        ("face-linear", "Top to bottom", "A plain linear gradient", {"face": "linear"}),
    ]),
    ("Ticks and glass", "How busy the ring is, and the highlight", [
        ("ticks-winds", "Eight winds", "No 5-degree ticks", {"ticks": "winds"}),
        ("ticks-cardinals", "Cardinals", "Four ticks only", {"ticks": "cardinals"}),
        ("ticks-ring", "Inner ring", "A faint ring inside the ticks", {"inner_ring": True}),
        ("glass-none", "No highlight", "The glass layer left out", {"glass": 0}),
    ]),
    ("Size and place", "The dial in the 5:3 tile; 280 is the largest the safe margin allows", [
        ("size-small", "Smaller", "Radius 220", {"r": 220}),
        ("size-large", "Largest", "Radius 280", {"r": 280}),
        ("place-left", "Left", "Off-centre, the right side empty", {"cx": 430}),
        ("place-low", "Low", "Sitting lower, a little sky above", {"cy": 410, "r": 250}),
    ]),
    ("A TV touch", "The Siri Remote's clickpad, generic: four dots and a centre button", [
        ("dots-cardinals", "Dots", "Four dots for the cardinals", {"dots": "cardinals"}),
        ("dots-button", "Dots and button", "With a select ring round the hub", {"dots": "button"}),
        ("dots-bezel", "Dots on the bezel", "The ring keeps its ticks", {"dots": "bezel"}),
        ("dots-pad", "A pad inside", "Dots around a select ring, inside the ticks", {"dots": "pad"}),
    ]),
    ("Cousin, quiet: dot size", "The remote's marks on the ring, all white; Cousin first, for comparison", [
        ("quiet-6", "Small dots", "Radius 6, about a tick's width", {**COUSIN, "dots": "ring", "dot_r": 6}),
        ("quiet-9", "Medium dots", "Radius 9", {**COUSIN, "dots": "ring", "dot_r": 9}),
        ("quiet-12", "Large dots", "Radius 12, a tick's length", {**COUSIN, "dots": "ring", "dot_r": 12}),
    ], "cousin"),
]

# The finished icons, on a scale of closeness to Safari. (id, title, line, changes)
FINISHED = [
    ("closest", "Closest", "Navy, needle north-west", {"tile": "navy", "angle": -40}),
    ("closest-glass", "Closest, glass", "The same, a glass ring", {"tile": "navy", "angle": -40, "bezel": "glass"}),
    ("cousin-quiet", "Cousin, quiet", "Four dots on the ring", {**COUSIN, "dots": "ring", "dot_r": 12}),
    ("cousin", "Cousin", "The remote's pad inside", COUSIN),
    ("own", "Own", "Reversed, on today's blue", {"tile": "blue", "face": "white", "south": "navy", "bezel": "glass",
                                                            "angle": -30, "dots": "pad"}),
]

# Round 3's E, as committed, and the current icon's home-screen layers (2x), both read in place.
E_OCEAN = ["../2026-12-01-name-and-icon-round3/e-ocean", "E, Ocean", "Round 3, as drawn", ["back", "dial", "ticks", "needle", "glass"]]
STACK = "../../../Browser/Resources/Assets.xcassets/App Icon & Top Shelf Image.brandassets/App Icon.imagestack"
CURRENT = ["current", "Current", "The globe and arrow today",
           [f"{STACK}/{n.title()}.imagestacklayer/Content.imageset/{n}@2x.png" for n in ("back", "middle", "front")]]


def main():
    icons = []
    for _, _, cells, *_ in ROWS:
        icons += [(cid, {**OCEAN_PARTS, **changes}) for cid, _, _, changes in cells]
    icons += [(cid, {**OCEAN_PARTS, **changes}) for cid, _, _, changes in FINISHED]
    names = {}
    for cid, parts in icons:
        os.makedirs(os.path.join(HERE, cid), exist_ok=True)
        layers = build(parts)
        for old in os.listdir(os.path.join(HERE, cid)):
            if old.endswith(".svg"):
                os.remove(os.path.join(HERE, cid, old))
        for name, text in layers:
            with open(os.path.join(HERE, cid, f"{name}.svg"), "w", encoding="utf-8") as f:
                f.write(text)
        names[cid] = [name for name, _ in layers]
    done = {cid: [cid, ct, cl, names[cid]] for cid, ct, cl, _ in FINISHED}
    rows = [{"title": t, "line": line,
             "concepts": [done[first[0]] if first else E_OCEAN] + [[cid, ct, cl, names[cid]] for cid, ct, cl, _ in cells]}
            for t, line, cells, *first in ROWS]
    finished = [CURRENT] + list(done.values())
    spec = {
        "preview": {"size": [1280, 768], "only": [cid for cid, *_ in FINISHED]},
        "sheets": [
            {"file": "variations.png", "title": "E, Ocean, one part at a time, 2026-12-02", "rows": rows},
            {"file": "contact-sheet.png", "title": "Five finished, from closest to Safari to most its own", "columns": 6,
             "concepts": finished},
        ],
    }
    with open(os.path.join(HERE, "concepts.json"), "w", encoding="utf-8") as f:
        json.dump(spec, f, indent=2)
        f.write("\n")
    print(f"{len(icons)} icons")


if __name__ == "__main__":
    main()
