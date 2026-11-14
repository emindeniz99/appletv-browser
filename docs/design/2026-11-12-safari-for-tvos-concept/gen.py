"""Builds the design pass's concept page: drawn 16:9 mockups in inline SVG (1920 x 1080 user
units, one per tvOS point), in the Dark and the Light appearance, with the toolbar table, the
remote's mapping, the owner's decisions and the build order.

The rules it draws are in DESIGN.md; the reasons and the decision log are in
docs/design/2026-11-12-safari-for-tvos.md. Sites are made up (`.example`), every drawing is our
own, and nothing loads from the network.

The output has no <!doctype>, <html>, <head> or <body> tags, so it can also be published inside
another page's skeleton; a browser opens it as a local file all the same. Characters outside
ASCII are written as numeric entities, so it reads the same whatever encoding is assumed.

    python3 -I docs/design/2026-11-12-safari-for-tvos-concept/gen.py \\
        docs/design/2026-11-12-safari-for-tvos-concept.html
"""

import html
import sys

LABEL = "var(--tv-label)"
SECOND = "var(--tv-secondary)"
ACCENT = "var(--tv-accent)"
ONFOCUS = "var(--tv-on-focus)"
RAISED = "var(--tv-raised)"
FOCUS = "var(--tv-focus)"
HAIR = 'stroke="var(--tv-hairline)" stroke-width="1.5"'
LIFT = 'filter="url(#lift)"'

# The TV's own colours in each appearance: (Dark, Light). The web page inside a drawing keeps
# its own.
TV = {
    "neutral": ("#0B0B0D", "#F2F2F7"),
    "raised": ("#1C1C1E", "#FFFFFF"),
    "private": ("#242426", "#DCDCE0"),
    "label": ("#FFFFFF", "#000000"),
    "secondary": ("rgba(235,235,245,.6)", "rgba(60,60,67,.78)"),
    "chrome": ("rgba(38,38,42,.74)", "rgba(250,250,252,.82)"),
    "chrome-native": ("rgba(255,255,255,.10)", "rgba(255,255,255,.80)"),
    "chrome-private": ("rgba(74,74,78,.80)", "rgba(206,206,211,.88)"),
    "well": ("rgba(0,0,0,.28)", "rgba(0,0,0,.06)"),
    "ctl": ("rgba(255,255,255,.08)", "rgba(0,0,0,.05)"),
    "hairline": ("rgba(255,255,255,.16)", "rgba(0,0,0,.12)"),
    "scrim": ("rgba(0,0,0,.45)", "rgba(0,0,0,.45)"),
    "panel": ("rgba(24,24,28,.97)", "rgba(234,234,239,.97)"),
    "panel-private": ("rgba(54,54,58,.97)", "rgba(208,208,213,.97)"),
    "alert": ("rgba(44,44,48,.94)", "rgba(246,246,248,.96)"),
    "accent": ("#0A85FF", "#0066D6"),
    "focus": ("#FFFFFF", "#FFFFFF"),
    "on-focus": ("#000000", "#000000"),
    "destructive": ("#FF453A", "#D70015"),
}

_uid = [0]


def uid(prefix="c"):
    _uid[0] += 1
    return f"{prefix}{_uid[0]}"


def esc(s):
    return html.escape(s, quote=False)


def rect(x, y, w, h, rx=0, fill="none", extra=""):
    return f'<rect x="{x:g}" y="{y:g}" width="{w:g}" height="{h:g}" rx="{rx:g}" fill="{fill}" {extra}/>'


def circle(cx, cy, r, fill="none", extra=""):
    return f'<circle cx="{cx:g}" cy="{cy:g}" r="{r:g}" fill="{fill}" {extra}/>'


def text(x, y, s, cls="t-body", fill=LABEL, anchor="start", extra=""):
    return (
        f'<text x="{x:g}" y="{y:g}" class="{cls}" fill="{fill}" text-anchor="{anchor}" '
        f'dominant-baseline="central" {extra}>{esc(s)}</text>'
    )


def icon(name, cx, cy, size=30, color=LABEL, extra=""):
    return (
        f'<use href="#i-{name}" x="{cx - size / 2:g}" y="{cy - size / 2:g}" width="{size:g}" height="{size:g}" '
        f'style="color:{color}" {extra}/>'
    )


def tw(s, size):
    """Rough text width."""
    return len(s) * size * 0.53


def cut(s, width, size=29):
    """`s` shortened to fit `width`."""
    n = int(width / (size * 0.53))
    return s if len(s) <= n else s[: n - 1].rstrip() + "..."


def svg(body, label, theme="dark"):
    return (
        f'<svg class="tv tv-{theme}" viewBox="0 0 1920 1080" role="img" aria-label="{html.escape(label)}" '
        f'xmlns="http://www.w3.org/2000/svg">{body}</svg>'
    )


def mini(body, x, y, w):
    """A whole screen drawn small."""
    h = w * 9 / 16
    cid = uid("m")
    return (
        f'<clipPath id="{cid}">{rect(x, y, w, h, 14, "#000")}</clipPath><g clip-path="url(#{cid})">'
        f'<svg x="{x:g}" y="{y:g}" width="{w:g}" height="{h:g}" viewBox="0 0 1920 1080">{body}</svg></g>'
        + rect(x, y, w, h, 14, "none", HAIR)
    )


# ---------------------------------------------------------------- fake pages


def news_page():
    """A made-up news site, full screen."""
    out = [rect(0, 0, 1920, 1080, 0, "#ffffff")]
    out.append(text(120, 210, "The Example Post", "serif", "#15151a", extra='font-size="46" font-weight="700"'))
    for i, word in enumerate(["World", "Travel", "Science", "Culture", "Sport"]):
        out.append(text(760 + i * 170, 212, word, "t-cap1", "#55555f"))
    out.append(rect(120, 250, 1680, 2, 0, "#d8d8de"))
    out.append(text(120, 330, "Night trains return to the coast line", "serif", "#15151a", extra='font-size="68" font-weight="700"'))
    out.append(text(120, 400, "Sleeper services start again in spring, forty years after the last one left.", "t-body", "#44444e"))
    out.append(rect(120, 450, 1100, 560, 8, "url(#g-sea)"))
    out.append('<path d="M120 860 C 420 760, 700 900, 1220 800 L1220 1010 L120 1010 Z" fill="#1d3b53" opacity="0.55"/>')
    out.append(circle(980, 590, 54, "#ffe9b0", 'opacity="0.9"'))
    for i in range(9):
        w = [520, 480, 500, 430, 510, 470, 500, 380, 450][i]
        out.append(rect(1280, 470 + i * 46, w, 16, 8, "#d5d5dc"))
    out.append(text(1280, 930, "Read next", "t-cap1", "#15151a"))
    out.append(rect(1280, 960, 520, 16, 8, "#d5d5dc"))
    out.append(rect(1280, 1000, 420, 16, 8, "#d5d5dc"))
    return "".join(out)


def films_page():
    """A made-up film site with a dark page of its own."""
    out = [rect(0, 0, 1920, 1080, 0, "#14141a")]
    out.append(text(120, 210, "Films tonight", "t-title3", "#f2f2f5"))
    for i, word in enumerate(["New", "Drama", "Comedy", "Documentary"]):
        out.append(text(760 + i * 190, 212, word, "t-cap1", "#9a9aa6"))
    cols = ["#7a2c4a", "#2c4a7a", "#4a7a2c", "#7a5a2c", "#5a2c7a"]
    for i, c in enumerate(cols):
        out.append(rect(120 + i * 344, 300, 304, 456, 12, c))
        out.append(rect(120 + i * 344, 786, 220, 18, 9, "#3a3a46"))
        out.append(rect(120 + i * 344, 822, 150, 14, 7, "#2c2c36"))
    return "".join(out)


THUMBS = {
    "news": ("#ffffff", "#2c5a7a", "#d5d5dc", "The Example Post", "N", "#29A6F2"),
    "films": ("#14141a", "#7a2c4a", "#3a3a46", "Films tonight", "F", "#ED5CAD"),
    "recipes": ("#fbf3e4", "#e08a2c", "#e3d6bd", "Weeknight Recipes", "R", "#FF9E33"),
    "maps": ("#dfeedd", "#4c9a6a", "#b9d8c2", "City map", "M", "#33C773"),
    "weather": ("#2d6fb8", "#ffd35c", "#5d93cf", "Ten-day forecast", "W", "#8C6BFA"),
    "radio": ("#1b1730", "#8C6BFA", "#3a3360", "Late radio", "L", "#1ABDBD"),
}
NAMES = {"news": "Example Post", "films": "Films", "recipes": "Recipes", "maps": "Maps", "weather": "Weather", "radio": "Radio"}


def thumb(x, y, w, h, kind, rx=16):
    bg, hero, bar = THUMBS[kind][:3]
    cid = uid("clip")
    s = f'<clipPath id="{cid}">{rect(x, y, w, h, rx, "#000")}</clipPath><g clip-path="url(#{cid})">'
    s += rect(x, y, w, h, 0, bg)
    s += rect(x, y, w, h * 0.13, 0, bar)
    s += rect(x + w * 0.06, y + h * 0.22, w * 0.56, h * 0.6, 6, hero)
    for i in range(4):
        s += rect(x + w * 0.67, y + h * (0.24 + i * 0.14), w * (0.26 - i * 0.03), h * 0.06, 4, bar)
    return s + "</g>"


def monogram(cx, cy, size, kind):
    letter, color = THUMBS[kind][4], THUMBS[kind][5]
    s = rect(cx - size / 2, cy - size / 2, size, size, size * 0.24, color)
    dark = color in ("#FF9E33", "#33C773", "#FAC733", "#1ABDBD")
    return s + (
        f'<text x="{cx:g}" y="{cy:g}" text-anchor="middle" dominant-baseline="central" font-size="{size * 0.5:g}" '
        f'font-weight="700" fill="{"#000" if dark else "#fff"}" class="sans">{letter}</text>'
    )


# ------------------------------------------------------------------ toolbar

TB_NAMES = {
    "sidebar": "Sidebar", "back": "Back", "fwd": "Forward", "menu": "Page Menu", "address": "Address",
    "offer": "Play Video", "reload": "Reload", "share": "Share", "plus": "New Tab", "tabs": "All Tabs",
}
TB_ICONS = {
    "sidebar": "sidebar", "back": "back", "fwd": "fwd", "menu": "menu", "offer": "play",
    "reload": "reload", "share": "share", "plus": "plus", "tabs": "tabs",
}


def tip(cx, y, name):
    """The focused control's name, on a small chip under the toolbar."""
    w = tw(name, 25) + 40
    return rect(cx - w / 2, y + 106, w, 44, 22, "var(--tv-chrome)", HAIR) + text(cx, y + 128, name, "t-cap1", LABEL, "middle")


def toolbar(host=None, focus=None, selected=None, private=False, disabled=("fwd",), offer=False,
            native=False, left=338, field=720, y=60, groups=False):
    """The expanded toolbar: one capsule, or three glass groups. `host` None draws the placeholder."""
    cy = y + 45
    chrome = "var(--tv-chrome-native)" if native else ("var(--tv-chrome-private)" if private else "var(--tv-chrome)")
    well = left + 262
    pos = {
        "sidebar": left + 45, "back": left + 123, "fwd": left + 201, "menu": well + 33,
        "offer": well + field - 93, "reload": well + field - 33,
        "share": well + field + 61, "plus": well + field + 139, "tabs": well + field + 217,
    }
    mid = well + field / 2
    out = []
    glass = HAIR + ' filter="url(#soft)"'
    if groups:
        out.append(rect(left, y, 246, 90, 45, chrome, glass))
        out.append(rect(well - 12, y, field + 24, 90, 45, chrome, glass))
        out.append(rect(well + field + 16, y, 246, 90, 45, chrome, glass))
    else:
        out.append(rect(left, y, field + 524, 90, 45, chrome, glass))
    out.append(rect(well, y + 12, field, 66, 33, "var(--tv-well)"))
    for key, cx in pos.items():
        if key == "offer" and not offer:
            continue
        inner = key in ("menu", "offer", "reload")
        r = 27 if inner else 33
        size = 30 if inner else 34
        on = "-on" if key == selected and key == "sidebar" else ""
        if key == focus:
            out.append(circle(cx, cy, r + 4, FOCUS, LIFT))
            out.append(icon(TB_ICONS[key] + on, cx, cy, size + 2, ONFOCUS))
            out.append(tip(cx, y, TB_NAMES[key]))
        elif key == selected:
            out.append(circle(cx, cy, r, ACCENT, 'opacity="0.22"'))
            out.append(icon(TB_ICONS[key] + on, cx, cy, size, ACCENT))
        else:
            out.append(icon(TB_ICONS[key], cx, cy, size, LABEL, f'opacity="{0.35 if key in disabled else 1}"'))
    label, fill = ("Search or enter website name", SECOND) if host is None else (host, LABEL)
    lead = "hand" if private else ("lock" if host else "search")
    room = field - 190
    label = cut(label, room - (tw("Private   ", 29) if private else 0) - 44)
    width = tw(("Private   " if private else "") + label, 29) + 44
    x0 = max(mid - width / 2, well + 76)
    if focus == "address":
        out.append(rect(well + 72, y + 18, field - (200 if offer else 144), 54, 27, FOCUS, LIFT))
        out.append(icon(lead, x0 + 15, cy, 28, ONFOCUS))
        out.append(text(x0 + 44, cy, label, "t-body", ONFOCUS))
        out.append(tip(mid, y, "Address"))
    else:
        out.append(icon(lead, x0 + 15, cy, 28, LABEL if private or host else SECOND))
        if private:
            out.append(text(x0 + 44, cy, "Private", "t-body", LABEL))
            out.append(text(x0 + 44 + tw("Private   ", 29), cy, label, "t-body", fill))
        else:
            out.append(text(x0 + 44, cy, label, "t-body", fill))
    return "".join(out)


def pill(host, private=False, progress=None):
    """The reading pill: the site's name, Private in a private tab, and the progress line."""
    words = ("Private   " if private else "") + host
    w = tw(words, 25) + 86
    x = 960 - w / 2
    chrome = "var(--tv-chrome-private)" if private else "var(--tv-chrome)"
    cid = uid("p")
    out = rect(x, 60, w, 48, 24, chrome, HAIR + ' filter="url(#soft)"')
    out += icon("hand" if private else "lock", x + 32, 84, 24, LABEL)
    if private:
        out += text(x + 54, 84, "Private", "t-cap1")
        out += text(x + 54 + tw("Private   ", 25), 84, host, "t-cap1", SECOND)
    else:
        out += text(x + 54, 84, host, "t-cap1")
    if progress is not None:
        out += f'<clipPath id="{cid}">{rect(x, 60, w, 48, 24, "#000")}</clipPath>'
        out += f'<g clip-path="url(#{cid})">{rect(x, 104, w * progress, 4, 0, ACCENT)}</g>'
    return out


def highlight(x, y, w, h, r=10, ghost=None):
    """Smart focus on a page: an accent outline that takes the element's shape. `ghost` is where it was."""
    out = ""
    if ghost:
        gx, gy, gw, gh, gr = ghost
        out += rect(gx, gy, gw, gh, gr, "none", f'stroke="{ACCENT}" stroke-width="4" stroke-dasharray="10 10" opacity="0.5"')
        out += (
            f'<path d="M{gx + gw / 2:g} {gy + gh + 10:g} V{y - 26:g}" '
            f'fill="none" stroke="{ACCENT}" stroke-width="5" stroke-linecap="round" opacity="0.6" marker-end="url(#arrow)"/>'
        )
    out += rect(x, y, w, h, r, "rgba(10,133,255,0.10)", f'stroke="{ACCENT}" stroke-width="5" filter="url(#soft)"')
    return out


# ------------------------------------------------------------------ sidebar

TABS = [
    ("news", "The Example Post", None),
    ("recipes", "Weeknight Recipes: red lentil soup with lemon", None),
    ("films", "Films tonight", None),
    ("radio", "Late radio, live set", "speaker"),
    ("maps", "City map", None),
    ("weather", "Ten-day forecast", "loading"),
    ("news", "Night trains return to the coast line", None),
    ("recipes", "Bread for beginners", None),
    ("maps", "Train times", None),
]
PRIVATE_TABS = [("films", "The Long Harbour", None), ("news", "Example Post: local news", None)]


def switch(x, y, w, left, right, right_on=False):
    """The "N Tabs | Private N" control, shared by the sidebar and All Tabs."""
    half = (w - 12) / 2
    out = rect(x, y, w, 66, 33, "var(--tv-ctl)")
    out += rect(x + 6 + (half if right_on else 0), y + 6, half, 54, 27, ACCENT, 'opacity="0.22"')
    lx, rx = x + 6 + half / 2, x + 6 + half * 1.5
    out += text(lx, y + 33, left, "t-body", SECOND if right_on else ACCENT, "middle")
    rw = tw(right, 29) + 36
    out += icon("hand", rx - rw / 2 + 13, y + 33, 26, ACCENT if right_on else SECOND)
    out += text(rx + 18, y + 33, right, "t-body", ACCENT if right_on else SECOND, "middle")
    return out


def sidebar(wide=True, private=False, profile=False, focus=1, current=0):
    """The sidebar with the tab list. `focus` and `current` are row indices; -1 puts focus on New Tab."""
    pw = 640 if wide else 490
    cw = pw - 80
    px, x = 40, 80
    panel = "var(--tv-panel-private)" if private else "var(--tv-panel)"
    out = rect(px, 30, pw, 1020, 40, panel, HAIR + " " + LIFT)
    y = 60
    if profile:
        out += circle(x + 30, y + 40, 30, "var(--tv-ctl)", f'stroke="{ACCENT}" stroke-width="4"')
        out += icon("person", x + 30, y + 40, 34, LABEL)
        out += text(x + 80, y + 28, "Living Room", "t-body") + text(x + 80, y + 62, "Profile", "t-cap2", SECOND)
        out += icon("chev", x + cw - 12, y + 40, 22, SECOND)
        y += 100
    tabs = PRIVATE_TABS if private else TABS
    out += switch(x - 16, y, cw + 32, f"{len(TABS)} Tabs", f"Private {len(PRIVATE_TABS)}", private)
    y += 78

    def row(ry, label, lead=None, kind=None, state="rest", trail=None):
        o = ""
        fg = LABEL
        if state == "focus":
            o += rect(px + 12, ry, pw - 24, 66, 28, FOCUS, LIFT)
            fg = ONFOCUS
        elif state == "current":
            o += rect(px + 12, ry, pw - 24, 66, 28, ACCENT, 'opacity="0.2"')
        if kind:
            o += monogram(x + 20, ry + 33, 40, kind)
        else:
            o += icon(lead, x + 20, ry + 33, 32, fg)
        room = cw - 64 - (44 if trail else 0)
        o += text(x + 56, ry + 33, cut(label, room), "t-body", fg)
        if trail == "speaker":
            o += icon("speaker", x + cw - 14, ry + 33, 28, fg if state == "focus" else SECOND)
        elif trail == "loading":
            o += f'<path d="M{x + cw - 26:g} {ry + 33:g} a12 12 0 1 1 12 12" fill="none" stroke="{SECOND}" stroke-width="3.5" stroke-linecap="round"/>'
        return o

    out += row(y, "New Private Tab" if private else "New Tab", lead="plus", state="focus" if focus == -1 else "rest")
    y += 74
    bottom = 800
    cid = uid("s")
    out += f'<clipPath id="{cid}">{rect(px, y - 30, pw, bottom - y + 26, 0, "#000")}</clipPath><g clip-path="url(#{cid})">'
    for i, (kind, title, trail) in enumerate(tabs):
        state = "focus" if i == focus else ("current" if i == current else "rest")
        out += row(y + i * 70, title, kind=kind, state=state, trail=trail)
    out += "</g>"
    out += rect(x, bottom + 4, cw, 1.5, 0, "var(--tv-hairline)")
    out += row(814, "Bookmarks", lead="bookmark") + row(884, "History", lead="clock") + row(954, "Settings", lead="gear")
    return out


def beside(wide):
    """Where the toolbar goes while the sidebar is open: (left, field width)."""
    return (700, 616) if wide else (573, 720)


# ------------------------------------------------------------------ cells


def page_card(x, y, kind, title=None, focus=False, current=False, w=410, progress=None):
    h = w * 9 / 16
    out = []
    t = title or THUMBS[kind][3]
    if focus:
        fw, fh = w * 1.09, h * 1.09
        fx, fy = x - (fw - w) / 2, y - (fh - h) / 2
        out.append(rect(fx, fy, fw, fh, 18, "#000", LIFT))
        out.append(thumb(fx, fy, fw, fh, kind, 18))
        out.append(rect(fx, fy, fw, fh, 18, "none", 'stroke="rgba(255,255,255,0.55)" stroke-width="2"'))
        ty, px, py, pw = fy + fh + 30, fx, fy + fh, fw
    else:
        out.append(thumb(x, y, w, h, kind))
        out.append(rect(x, y, w, h, 16, "none", HAIR))
        ty, px, py, pw = y + h + 30, x, y + h, w
    if progress is not None:
        out.append(rect(px + 16, py - 22, pw - 32, 8, 4, "rgba(255,255,255,0.35)"))
        out.append(rect(px + 16, py - 22, (pw - 32) * progress, 8, 4, "#fff"))
    tx = x
    if current:
        out.append(circle(x + 9, ty, 7, ACCENT))
        tx = x + 28
    out.append(monogram(tx + 13, ty, 26, kind))
    out.append(text(tx + 38, ty, t, "t-cap1", LABEL if (focus or current) else SECOND))
    return "".join(out)


def site_tile(cx, y, kind, focus=False, size=132):
    if focus:
        s = size * 1.14
        return (
            rect(cx - s / 2, y + size / 2 - s / 2, s, s, s * 0.24, "#000", LIFT)
            + monogram(cx, y + size / 2, s, kind)
            + text(cx, y + size + 40, NAMES[kind], "t-cap1", LABEL, "middle")
        )
    return monogram(cx, y + size / 2, size, kind) + text(cx, y + size + 30, NAMES[kind], "t-cap1", SECOND, "middle")


def list_row(x, y, w, title, lead=None, trailing=None):
    out = rect(x, y, w, 66, 20, RAISED) + icon(lead, x + 44, y + 33, 30, SECOND) + text(x + 84, y + 33, title, "t-body")
    if trailing:
        out += text(x + w - 28, y + 33, trailing, "t-cap1", SECOND, "end")
    return out


def menu_row(x, y, w, title, lead, trailing=None, check=False, chev=False):
    out = icon(lead, x + 42, y + 33, 30, ACCENT if check else LABEL) + text(x + 80, y + 33, title, "t-body")
    if trailing:
        out += text(x + w - (64 if (check or chev) else 28), y + 33, trailing, "t-cap1", SECOND, "end")
    if check:
        out += icon("check", x + w - 38, y + 33, 28, ACCENT)
    if chev:
        out += icon("chev", x + w - 36, y + 33, 22, SECOND)
    return out


def toast(s):
    """A one-time hint: a glass capsule at the bottom centre."""
    w = tw(s, 31) + 96
    return rect(960 - w / 2, 938, w, 72, 36, "var(--tv-chrome)", HAIR + ' filter="url(#soft)"') + text(960, 974, s, "t-callout", LABEL, "middle")


def note(x, y, s):
    """A drawing's own label: not part of the TV screen."""
    w = tw(s, 25) + 44
    return rect(x, y, w, 48, 24, "#5b2bd6") + text(x + 22, y + 24, s, "t-cap1", "#fff")


# ------------------------------------------------------------------ mockups


def m_toolbar():
    b = news_page() + toolbar("news.example", focus="address")
    return svg(b, "A web page with the floating toolbar raised and focus on the address")


def m_cycle():
    page = news_page() + highlight(108, 286, 1196, 92)
    bar = news_page() + toolbar("news.example", focus="address")
    left, field = beside(True)
    side = news_page() + rect(0, 0, 1920, 1080, 0, "var(--tv-scrim)")
    side += toolbar("news.example", selected="sidebar", left=left, field=field) + sidebar(focus=0, current=0)
    b = rect(0, 0, 1920, 1080, 0, "var(--tv-neutral)")
    xs, w, y = [80, 690, 1300], 540, 330
    for i, (body, name) in enumerate([(page, "1  The page"), (bar, "2  The toolbar"), (side, "3  The sidebar")]):
        b += mini(body, xs[i], y, w) + text(xs[i], y + w * 9 / 16 + 44, name, "t-callout")
    for i, words in enumerate(["Play/Pause, or a fresh swipe up at the top", "Play/Pause"]):
        x1, x2 = xs[i] + w + 14, xs[i + 1] - 22
        b += f'<path d="M{x1} {y + 150} H{x2}" stroke="{LABEL}" stroke-width="5" stroke-linecap="round" fill="none"/>'
        b += f'<path d="M{x2 + 16} {y + 150} l-16 -11 v22 z" fill="{LABEL}"/>'
        b += text((xs[i] + w / 2 + xs[i + 1] + w / 2) / 2, y - 40, words, "t-cap1", LABEL, "middle")
    b += (
        f'<path d="M{xs[2] + w / 2} {y + 390} V{y + 470} H{xs[0] + w / 2} V{y + 404}" stroke="{LABEL}" stroke-width="5" '
        f'stroke-linecap="round" stroke-linejoin="round" fill="none"/>'
        f'<path d="M{xs[0] + w / 2} {y + 388} l-11 16 h22 z" fill="{LABEL}"/>'
    )
    b += text(960, y + 512, "Play/Pause again: back to the page", "t-cap1", LABEL, "middle")
    b += text(960, 150, "Play/Pause steps forward. Back steps the other way, one step at a time.", "t-headline", LABEL, "middle")
    b += text(960, 950, "While a video plays, tvOS keeps Play/Pause for the video. A fresh swipe up at the top still raises the toolbar.", "t-body", SECOND, "middle")
    return svg(b, "The Play/Pause cycle: the page, the toolbar, the sidebar, and the page again")


def m_focus():
    b = news_page() + pill("news.example", progress=0.62)
    b += highlight(108, 286, 1196, 92, 12, ghost=(912, 186, 118, 52, 10))
    return svg(b, "Smart focus moving from one link to the next, and the reading pill while the page loads")


def m_pill_private():
    b = films_page() + pill("films.example", private=True, progress=0.35)
    b += highlight(112, 292, 320, 472, 16)
    return svg(b, "A private tab: the pill says Private while the page loads")


def m_sidebar():
    left, field = beside(True)
    b = thumb(0, 0, 1920, 1080, "recipes", 0) + rect(0, 0, 1920, 1080, 0, "var(--tv-scrim)")
    b += toolbar("news.example", selected="sidebar", left=left, field=field) + sidebar(focus=1, current=0)
    return svg(b, "The sidebar with the list of tabs; the focused tab's picture shows behind it")


def m_sidebar_private():
    left, field = beside(True)
    b = films_page() + rect(0, 0, 1920, 1080, 0, "var(--tv-scrim)")
    b += toolbar("films.example", selected="sidebar", private=True, left=left, field=field)
    b += sidebar(private=True, profile=True, focus=0, current=0)
    return svg(b, "The Private side of the switch, with the profile row that shows from the second profile on")


def m_sidebar_narrow():
    left, field = beside(False)
    b = news_page() + rect(0, 0, 1920, 1080, 0, "var(--tv-scrim)")
    b += toolbar("news.example", selected="sidebar", left=left, field=field) + sidebar(wide=False, focus=0, current=0)
    return svg(b, "The narrow sidebar, in the Light appearance", "light")


def m_tabs():
    b = rect(0, 0, 1920, 1080, 0, "var(--tv-neutral)")
    b += text(80, 108, "All Tabs", "t-title2")
    b += switch(690, 75, 540, "5 Tabs", "Private 2")
    b += circle(1729, 108, 33, "var(--tv-ctl)") + icon("plus", 1729, 108, 32)
    b += circle(1807, 108, 33, "var(--tv-ctl)") + icon("more", 1807, 108, 32)
    xs = [80, 530, 980, 1430]
    for i, k in enumerate(["recipes", "news", "films", "maps"]):
        b += page_card(xs[i], 230, k, focus=(i == 1), current=(i == 1))
    b += page_card(80, 605, "weather")
    b += toast("Hold Select to close a tab")
    return svg(b, "All Tabs: a grid of page pictures with the same switch in its header")


def m_start():
    b = rect(0, 0, 1920, 1080, 0, "var(--tv-neutral)")
    b += toolbar(None, native=True, disabled=("back", "fwd", "reload", "share", "menu"))
    b += text(80, 232, "Continue Watching", "t-callout")
    cards = [("films", "The Long Harbour", 0.62), ("radio", "Late radio, live set", 0.2), ("news", "Night trains, the film", 0.85), ("weather", "Storm season explained", 0.4)]
    for i, (k, t, p) in enumerate(cards):
        b += page_card(80 + i * 450, 276, k, t, progress=p, focus=(i == 0))
    b += thumb(1880, 276, 410, 231, "recipes")
    b += text(80, 654, "Favorites", "t-callout")
    for i, k in enumerate(["news", "films", "recipes", "maps", "weather", "radio"]):
        b += site_tile(210 + i * 300, 692, k)
    b += text(80, 948, "Frequently Visited", "t-callout")
    for i, k in enumerate(["maps", "weather", "recipes", "news", "radio", "films"]):
        b += site_tile(210 + i * 300, 986, k)
    return svg(b, "The start page in the Light appearance: Continue Watching first, then Favorites", "light")


def m_search():
    b = rect(0, 0, 1920, 1080, 0, "var(--tv-neutral)")
    b += rect(80, 60, 1760, 76, 38, RAISED) + icon("search", 126, 98, 32, SECOND)
    b += text(164, 98, "Search or enter website name", "t-headline", SECOND) + icon("mic", 1796, 98, 32, SECOND)
    for i, ch in enumerate("abcdefghijklmnopqrstuvwxyz"):
        cx = 152 + i * 58
        if ch == "a":
            b += rect(cx - 30, 166, 60, 60, 16, FOCUS, LIFT) + text(cx, 196, ch, "t-callout", ONFOCUS, "middle")
        else:
            b += text(cx, 196, ch, "t-callout", LABEL, "middle")
    b += text(152 + 26 * 58 + 30, 196, "123", "t-cap1", SECOND, "middle") + text(152 + 26 * 58 + 110, 196, "space", "t-cap1", SECOND, "middle")
    b += text(80, 300, "Favorites", "t-callout")
    for i, k in enumerate(["news", "films", "recipes", "maps", "weather", "radio"]):
        b += site_tile(210 + i * 300, 338, k)
    b += text(80, 600, "Recent Searches", "t-callout")
    for i, sgt in enumerate(["night train timetable", "red lentil soup", "storm season"]):
        b += list_row(80, 630 + i * 74, 1160, sgt, lead="clock")
    b += text(1320, 640, "Other ways to type", "t-callout", SECOND)
    b += icon("mic", 1340, 702, 30, SECOND) + text(1376, 702, "Hold the Siri button to dictate", "t-cap1", SECOND)
    b += icon("phone", 1340, 756, 30, SECOND) + text(1376, 756, "Use the iPhone's keyboard", "t-cap1", SECOND)
    return svg(b, "The search screen before anything is typed: Favorites, then recent searches")


def m_pagemenu():
    b = news_page() + rect(0, 0, 1920, 1080, 0, "var(--tv-scrim)") + toolbar("news.example", selected="menu")
    x, y, w = 600, 162, 560
    b += rect(x, y, w, 842, 40, "var(--tv-panel)", HAIR + " " + LIFT)
    ix, iw = x + 12, w - 24
    cy = y + 12
    seg = (iw - 16) / 3
    b += rect(ix, cy, seg, 66, 28, "var(--tv-ctl)") + text(ix + seg / 2, cy + 33, "A", "t-cap2", LABEL, "middle")
    b += rect(ix + seg + 8, cy, seg, 66, 28, "var(--tv-ctl)") + text(ix + seg + 8 + seg / 2, cy + 33, "175%", "t-body", LABEL, "middle")
    b += rect(ix + 2 * seg + 16, cy, seg, 66, 28, FOCUS, LIFT) + text(ix + 2 * seg + 16 + seg / 2, cy + 33, "A", "t-headline", ONFOCUS, "middle")
    cy += 78
    b += rect(ix + 16, cy, iw - 32, 1.5, 0, "var(--tv-hairline)")
    cy += 12
    for title, ic in [("Reader", "reader"), ("Dark", "moon"), ("Hide Distracting Items", "eyeoff"), ("Clear Overlays", "layers")]:
        b += menu_row(ix, cy, iw, title, ic)
        cy += 70
    cy += 6
    b += rect(ix + 16, cy, iw - 32, 1.5, 0, "var(--tv-hairline)")
    cy += 12
    b += menu_row(ix, cy, iw, "Find on Page", "search")
    cy += 70
    half = (iw - 8) / 2
    b += rect(ix, cy, half, 66, 28, "var(--tv-ctl)") + icon("up", ix + 42, cy + 33, 30) + text(ix + 80, cy + 33, "Top", "t-body")
    b += rect(ix + half + 8, cy, half, 66, 28, "var(--tv-ctl)") + icon("down", ix + half + 50, cy + 33, 30) + text(ix + half + 88, cy + 33, "Bottom", "t-body")
    cy += 78
    b += rect(ix + 16, cy, iw - 32, 1.5, 0, "var(--tv-hairline)")
    cy += 12
    b += menu_row(ix, cy, iw, "Block Ads on This Site", "shield", trailing="23", check=True)
    cy += 70
    b += menu_row(ix, cy, iw, "Request Desktop Website", "desktop")
    cy += 70
    b += menu_row(ix, cy, iw, "Pointer Mode", "pointer", trailing="Smart Focus", chev=True)
    cy += 70
    b += menu_row(ix, cy, iw, "Website Settings", "gear", chev=True)
    return svg(b, "The page menu: one glass menu under the address, with Zoom first, at the 175% default")


def m_variants():
    b = news_page()
    b += toolbar("news.example", focus="address", y=60)
    b += toolbar("news.example", focus="address", y=560, groups=True)
    b += note(80, 81, "A  One capsule") + note(80, 581, "B  Three groups")
    return svg(b, "The toolbar drawn two ways in the Light appearance: one capsule, and three glass groups", "light")


def m_states():
    b = rect(0, 0, 1920, 1080, 0, "var(--tv-neutral)")
    cols = [("At rest", 470), ("Focused", 780), ("Selected", 1090), ("Selected + focused", 1400), ("Unavailable", 1710)]
    for name, cx in cols:
        b += text(cx, 92, name, "t-callout", SECOND, "middle")
    for name, cy in [("Toolbar button", 230), ("List row", 430), ("The tab switch", 630), ("Page card", 870)]:
        b += text(80, cy, name, "t-body")
    b += rect(80, 130, 1760, 1.5, 0, "var(--tv-hairline)")
    cy = 230
    for i, (_, cx) in enumerate(cols):
        b += rect(cx - 70, cy - 45, 140, 90, 45, "var(--tv-ctl)", HAIR)
        if i == 0:
            b += icon("sidebar", cx, cy, 34)
        elif i == 1:
            b += circle(cx, cy, 37, FOCUS, LIFT) + icon("sidebar", cx, cy, 36, ONFOCUS)
        elif i == 2:
            b += circle(cx, cy, 33, ACCENT, 'opacity="0.22"') + icon("sidebar-on", cx, cy, 34, ACCENT)
        elif i == 3:
            b += circle(cx, cy, 37, FOCUS, LIFT) + icon("sidebar-on", cx, cy, 36, ONFOCUS)
        else:
            b += icon("sidebar", cx, cy, 34, LABEL, 'opacity="0.35"')
    cy = 430
    for i, (_, cx) in enumerate(cols):
        x, w = cx - 130, 260
        if i in (1, 3):
            b += rect(x - 8, cy - 37, w + 16, 74, 22, FOCUS, LIFT) + text(x + 24, cy, "Dark", "t-body", ONFOCUS)
            if i == 3:
                b += icon("check", x + w - 30, cy, 28, ONFOCUS)
        else:
            b += f'<g opacity="{0.35 if i == 4 else 1}">' + rect(x, cy - 33, w, 66, 20, RAISED) + text(x + 24, cy, "Dark", "t-body")
            if i == 2:
                b += icon("check", x + w - 34, cy, 28, ACCENT)
            b += "</g>"
    cy = 630
    for i, (_, cx) in enumerate(cols):
        x, w = cx - 110, 220
        b += rect(x - 6, cy - 33, w + 12, 66, 33, "var(--tv-ctl)")
        if i in (1, 3):
            b += rect(x - 4, cy - 31, w + 8, 62, 31, FOCUS, LIFT)
            b += text(cx + (14 if i == 3 else 0), cy, "Private", "t-body", ONFOCUS, "middle")
            if i == 3:
                b += icon("check", cx - 70, cy, 26, ONFOCUS)
        elif i == 2:
            b += rect(x, cy - 27, w, 54, 27, ACCENT, 'opacity="0.22"') + text(cx, cy, "Private", "t-body", ACCENT, "middle")
        else:
            b += text(cx, cy, "Private", "t-body", LABEL, "middle", f'opacity="{0.35 if i == 4 else 1}"')
    cy, w = 870, 240
    for i, (_, cx) in enumerate(cols):
        if i == 4:
            b += text(cx, cy, "does not apply", "t-cap1", SECOND, "middle")
        else:
            b += page_card(cx - w / 2, cy - 100, "recipes", "Recipes", focus=(i in (1, 3)), current=(i in (2, 3)), w=w)
    return svg(b, "How focus and selected differ, for four kinds of control")


def m_private():
    b = rect(0, 0, 1920, 1080, 0, "var(--tv-private)")
    b += toolbar(None, private=True, native=True, disabled=("back", "fwd", "reload", "share", "menu"))
    b += text(80, 262, "Private Browsing", "t-title3")
    b += text(80, 326, "This tab keeps no history, no site icons and no video positions.", "t-body", SECOND)
    b += text(80, 368, "Sign-ins end when the last private tab closes.", "t-body", SECOND)
    b += text(80, 476, "Favorites", "t-callout")
    for i, k in enumerate(["news", "films", "recipes", "maps", "weather", "radio"]):
        b += site_tile(210 + i * 300, 514, k, focus=(i == 0))
    return svg(b, "A private tab's start page: grey surfaces and the word Private, no purple")


def m_dialog():
    b = rect(0, 0, 1920, 1080, 0, "var(--tv-neutral)") + text(80, 108, "All Tabs", "t-title2")
    for i, k in enumerate(["recipes", "news", "films", "maps"]):
        b += page_card([80, 530, 980, 1430][i], 230, k)
    b += rect(0, 0, 1920, 1080, 0, "var(--tv-scrim)")
    x, y, w, h = 660, 372, 600, 336
    b += rect(x, y, w, h, 56, "var(--tv-alert)", HAIR + " " + LIFT)
    b += text(x + 44, y + 67, "Close all 5 tabs?", "t-headline")
    b += text(x + 44, y + 132, "Private tabs stay open. You can reopen", "t-body", SECOND)
    b += text(x + 44, y + 168, "closed tabs from the New Tab button.", "t-body", SECOND)
    by, bw = y + h - 110, (w - 112) / 2
    b += rect(x + 39, by - 4, bw + 10, 74, 37, FOCUS, LIFT) + text(x + 44 + bw / 2, by + 33, "Cancel", "t-body", ONFOCUS, "middle")
    b += rect(x + 68 + bw, by, bw, 66, 33, "var(--tv-ctl)")
    b += text(x + 68 + bw * 1.5, by + 33, "Close All", "t-body", "var(--tv-destructive)", "middle")
    return svg(b, "A system alert, drawn roughly: a card on the dimmed screen, Cancel on the left with focus")


# ---------------------------------------------------------------- the page

SPRITE = """
<svg width="0" height="0" style="position:absolute" aria-hidden="true" focusable="false">
<defs>
<linearGradient id="g-sea" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#f4c58a"/><stop offset="0.55" stop-color="#c9788a"/><stop offset="1" stop-color="#34506e"/></linearGradient>
<filter id="lift" x="-40%" y="-40%" width="180%" height="200%"><feDropShadow dx="0" dy="14" stdDeviation="16" flood-color="#000" flood-opacity="0.45"/></filter>
<filter id="soft" x="-20%" y="-40%" width="140%" height="200%"><feDropShadow dx="0" dy="6" stdDeviation="10" flood-color="#000" flood-opacity="0.22"/></filter>
<marker id="arrow" viewBox="0 0 10 10" refX="7" refY="5" markerWidth="5" markerHeight="5" orient="auto-start-reverse"><path d="M0 0L10 5L0 10z" fill="#0A85FF"/></marker>
<symbol id="i-sidebar" viewBox="0 0 24 24"><g fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"><rect x="3" y="5" width="18" height="14" rx="3.5"/><path d="M9.5 5v14"/></g></symbol>
<symbol id="i-sidebar-on" viewBox="0 0 24 24"><g fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"><rect x="3" y="5" width="18" height="14" rx="3.5"/></g><path d="M6.5 5.2h3v13.6h-3a3.3 3.3 0 0 1-3.3-3.3v-7A3.3 3.3 0 0 1 6.5 5.2z" fill="currentColor"/></symbol>
<symbol id="i-back" viewBox="0 0 24 24"><path d="M14.5 5.5 8 12l6.5 6.5" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/></symbol>
<symbol id="i-fwd" viewBox="0 0 24 24"><path d="M9.5 5.5 16 12l-6.5 6.5" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/></symbol>
<symbol id="i-chev" viewBox="0 0 24 24"><path d="M9 5l7 7-7 7" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/></symbol>
<symbol id="i-menu" viewBox="0 0 24 24"><path d="M5 7.5h14M5 12h14M5 16.5h8" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"/></symbol>
<symbol id="i-reload" viewBox="0 0 24 24"><g fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M18.5 12a6.5 6.5 0 1 1-2-4.7"/><path d="M18.8 3.8v4h-4"/></g></symbol>
<symbol id="i-share" viewBox="0 0 24 24"><g fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M12 14.5V3.5M8 7l4-3.5L16 7"/><path d="M8 10.5H7a2 2 0 0 0-2 2V19a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-6.5a2 2 0 0 0-2-2h-1"/></g></symbol>
<symbol id="i-plus" viewBox="0 0 24 24"><path d="M12 5v14M5 12h14" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"/></symbol>
<symbol id="i-more" viewBox="0 0 24 24"><g fill="currentColor"><circle cx="6" cy="12" r="1.9"/><circle cx="12" cy="12" r="1.9"/><circle cx="18" cy="12" r="1.9"/></g></symbol>
<symbol id="i-tabs" viewBox="0 0 24 24"><g fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"><rect x="8" y="8" width="12.5" height="12.5" rx="3"/><path d="M16 8V6.5a3 3 0 0 0-3-3H6.5a3 3 0 0 0-3 3V13a3 3 0 0 0 3 3H8"/></g></symbol>
<symbol id="i-lock" viewBox="0 0 24 24"><rect x="5.5" y="10.5" width="13" height="10" rx="2.5" fill="currentColor"/><path d="M8.5 10.5V8a3.5 3.5 0 0 1 7 0v2.5" fill="none" stroke="currentColor" stroke-width="2.2"/></symbol>
<symbol id="i-hand" viewBox="0 0 24 24"><g fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"><path d="M8 12V6.2M11.2 11V4.2M14.4 11V5M17.6 12.5V7.4"/><path d="M8 12l-1.8-1.6a1.6 1.6 0 0 0-2.3 2.2l3.4 5.2c1 1.6 2.6 2.7 5 2.7 3.2 0 5.3-2.3 5.3-5.6v-2.4"/></g></symbol>
<symbol id="i-search" viewBox="0 0 24 24"><g fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round"><circle cx="10.5" cy="10.5" r="6"/><path d="M15.2 15.2 20 20"/></g></symbol>
<symbol id="i-mic" viewBox="0 0 24 24"><g fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round"><rect x="9" y="3.5" width="6" height="10.5" rx="3"/><path d="M6 11.5a6 6 0 0 0 12 0M12 17.5V21"/></g></symbol>
<symbol id="i-phone" viewBox="0 0 24 24"><g fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round"><rect x="7" y="3" width="10" height="18" rx="2.8"/><path d="M11 18h2"/></g></symbol>
<symbol id="i-gear" viewBox="0 0 24 24"><g fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round"><circle cx="12" cy="12" r="3.2"/><path d="M12 3.5v2.3M12 18.2v2.3M3.5 12h2.3M18.2 12h2.3M6 6l1.6 1.6M16.4 16.4 18 18M6 18l1.6-1.6M16.4 7.6 18 6"/></g></symbol>
<symbol id="i-bookmark" viewBox="0 0 24 24"><path d="M7 4h10a1 1 0 0 1 1 1v15l-6-4.2L6 20V5a1 1 0 0 1 1-1z" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linejoin="round"/></symbol>
<symbol id="i-clock" viewBox="0 0 24 24"><g fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="8.2"/><path d="M12 7.5V12l3 2"/></g></symbol>
<symbol id="i-person" viewBox="0 0 24 24"><g fill="currentColor"><circle cx="12" cy="8.5" r="3.8"/><path d="M4.5 20c.8-4 3.8-6 7.5-6s6.7 2 7.5 6z"/></g></symbol>
<symbol id="i-play" viewBox="0 0 24 24"><path d="M8.5 5.5v13l10.5-6.5z" fill="currentColor"/></symbol>
<symbol id="i-check" viewBox="0 0 24 24"><path d="M5 12.5l4.8 4.8L19 7.5" fill="none" stroke="currentColor" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round"/></symbol>
<symbol id="i-shield" viewBox="0 0 24 24"><path d="M12 3l7 2.6v5.4c0 4.6-2.9 8-7 10-4.1-2-7-5.4-7-10V5.6z" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linejoin="round"/></symbol>
<symbol id="i-reader" viewBox="0 0 24 24"><g fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round"><rect x="5" y="3.5" width="14" height="17" rx="2.5"/><path d="M8.5 8h7M8.5 12h7M8.5 16h4"/></g></symbol>
<symbol id="i-moon" viewBox="0 0 24 24"><path d="M19 14.5A7.5 7.5 0 0 1 9.5 5a7.5 7.5 0 1 0 9.5 9.5z" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linejoin="round"/></symbol>
<symbol id="i-eyeoff" viewBox="0 0 24 24"><g fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round"><path d="M3 12c2.2-3.6 5.2-5.5 9-5.5s6.8 1.9 9 5.5c-2.2 3.6-5.2 5.5-9 5.5S5.2 15.6 3 12z"/><circle cx="12" cy="12" r="2.6"/><path d="M5 4.5l14 15"/></g></symbol>
<symbol id="i-layers" viewBox="0 0 24 24"><g fill="none" stroke="currentColor" stroke-width="2.1" stroke-linejoin="round"><path d="M12 4l8.5 4.5L12 13 3.5 8.5z"/><path d="M4 13l8 4.2 8-4.2" stroke-linecap="round"/></g></symbol>
<symbol id="i-desktop" viewBox="0 0 24 24"><g fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round"><rect x="3.5" y="5" width="17" height="11" rx="2.2"/><path d="M9 20h6M12 16v4"/></g></symbol>
<symbol id="i-pointer" viewBox="0 0 24 24"><path d="M6 4l12 7.5-5.2 1.2 3 5.8-2.3 1.2-3-5.8L6 17.5z" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linejoin="round"/></symbol>
<symbol id="i-speaker" viewBox="0 0 24 24"><g fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M4 10v4h3.5L12 18V6L7.5 10z" fill="currentColor"/><path d="M15.5 9a4.2 4.2 0 0 1 0 6M18 6.5a8 8 0 0 1 0 11"/></g></symbol>
<symbol id="i-up" viewBox="0 0 24 24"><path d="M12 19V6M6.5 11 12 5.5 17.5 11" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"/></symbol>
<symbol id="i-down" viewBox="0 0 24 24"><path d="M12 5v13M6.5 13 12 18.5 17.5 13" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"/></symbol>
</defs>
</svg>
"""

CSS_HEAD = """
:root{
  --bg:#f5f5f7; --fg:#17171c; --muted:#5a5a66; --card:#ffffff; --line:#dcdce3; --link:#0a66d1; --chip:#ececf1; --mark:#b3261e;
%TV%
}
@media (prefers-color-scheme: dark){
  :root:not([data-theme="light"]){ --bg:#0f0f13; --fg:#f1f1f5; --muted:#a3a3af; --card:#18181d; --line:#2b2b33; --link:#62adff; --chip:#22222a; --mark:#ff8a80; }
}
:root[data-theme="dark"]{ --bg:#0f0f13; --fg:#f1f1f5; --muted:#a3a3af; --card:#18181d; --line:#2b2b33; --link:#62adff; --chip:#22222a; --mark:#ff8a80; }
%MAP%
"""

CSS_BODY = """
*{box-sizing:border-box}
html{-webkit-text-size-adjust:100%}
body{margin:0;background:var(--bg);color:var(--fg);font:17px/1.55 -apple-system,BlinkMacSystemFont,"SF Pro Text","Helvetica Neue",Arial,sans-serif;overflow-x:hidden}
main{max-width:1040px;margin:0 auto;padding:28px 16px 80px}
h1{font-size:clamp(28px,6vw,44px);line-height:1.12;margin:0 0 12px;letter-spacing:-.01em}
h2{font-size:clamp(22px,4.4vw,30px);line-height:1.2;margin:56px 0 12px}
h3{font-size:19px;margin:0 0 6px}
p{margin:0 0 12px}
.lede{font-size:19px;color:var(--muted);max-width:62ch}
.note{border-left:3px solid var(--line);padding:2px 0 2px 14px;color:var(--muted);margin:16px 0}
.chips{display:flex;flex-wrap:wrap;gap:8px;margin:16px 0 0;padding:0;list-style:none}
.chips li{background:var(--chip);border-radius:999px;padding:5px 12px;font-size:14px}
.mock{margin:22px 0 34px}
.tvwrap{border-radius:14px;overflow:hidden;background:#000;box-shadow:0 0 0 1px var(--line),0 12px 32px rgba(0,0,0,.18)}
.tvwrap svg{display:block;width:100%;height:auto}
.tvwrap.big{overflow-x:auto;-webkit-overflow-scrolling:touch}
.tvwrap.big svg{width:260%;max-width:none}
.mock .bar{display:flex;justify-content:space-between;align-items:baseline;gap:12px;margin:10px 0 4px}
.mock .tag{font-size:13px;font-weight:600;color:var(--muted);border:1px solid var(--line);border-radius:999px;padding:1px 9px;margin-left:8px;white-space:nowrap}
.mock button{font:inherit;font-size:14px;color:var(--link);background:none;border:1px solid var(--line);border-radius:999px;padding:4px 12px}
.mock ul{margin:6px 0 0;padding-left:20px}
.mock li{margin:3px 0}
figcaption{color:var(--fg)}
.scroll{overflow-x:auto;-webkit-overflow-scrolling:touch;border:1px solid var(--line);border-radius:12px;background:var(--card)}
table{border-collapse:collapse;width:100%;font-size:15px;line-height:1.4}
th,td{text-align:left;vertical-align:top;padding:9px 12px;border-bottom:1px solid var(--line)}
th{font-weight:600;white-space:nowrap}
tr:last-child td{border-bottom:0}
table.wide{min-width:760px}
@media (max-width:680px){
  table.wide{min-width:0}
  table.wide thead{display:none}
  table.wide,table.wide tbody,table.wide tr,table.wide td{display:block}
  table.wide tr{padding:12px 14px;border-bottom:1px solid var(--line)}
  table.wide tr:last-child{border-bottom:0}
  table.wide td{padding:2px 0;border:0}
  table.wide td:first-child{font-weight:600;font-size:16px;margin-bottom:4px}
  table.wide td:not(:first-child)::before{content:attr(data-label) ": ";color:var(--muted)}
  table.wide td:empty{display:none}
}
.cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(260px,1fr));gap:12px}
.card{background:var(--card);border:1px solid var(--line);border-radius:12px;padding:14px 16px}
.card p:last-child{margin-bottom:0}
.q{counter-reset:q;list-style:none;padding:0;margin:0}
.q li{counter-increment:q;background:var(--card);border:1px solid var(--line);border-radius:12px;padding:14px 16px 14px 52px;margin:0 0 10px;position:relative}
.q li::before{content:counter(q);position:absolute;left:16px;top:13px;width:24px;height:24px;border-radius:50%;background:var(--chip);text-align:center;font-weight:600;font-size:14px;line-height:24px}
.inf{color:var(--mark);font-weight:600}
small,.small{font-size:14px;color:var(--muted)}
footer{margin-top:56px;color:var(--muted);font-size:14px}
svg text{font-family:-apple-system,BlinkMacSystemFont,"SF Pro Display","Helvetica Neue",Arial,sans-serif}
svg .serif{font-family:"New York","Iowan Old Style",Georgia,serif}
svg .t-title2{font-size:57px;font-weight:500}
svg .t-title3{font-size:48px;font-weight:500}
svg .t-headline{font-size:38px;font-weight:500}
svg .t-callout{font-size:31px;font-weight:500}
svg .t-body{font-size:29px;font-weight:500}
svg .t-cap1{font-size:25px;font-weight:500}
svg .t-cap2{font-size:23px;font-weight:500}
"""


def css():
    decl = "".join(f"  --tvd-{k}:{d}; --tvl-{k}:{l};\n" for k, (d, l) in TV.items())
    dark = ".tv-dark{" + "".join(f"--tv-{k}:var(--tvd-{k});" for k in TV) + "}\n"
    light = ".tv-light{" + "".join(f"--tv-{k}:var(--tvl-{k});" for k in TV) + "}\n"
    return CSS_HEAD.replace("%TV%", decl.rstrip("\n")).replace("%MAP%", dark + light) + CSS_BODY


def figure(n, title, appearance, svg_markup, bullets):
    items = "".join(f"<li>{b}</li>" for b in bullets)
    return (
        f'<figure class="mock" id="m{n}"><div class="tvwrap">{svg_markup}</div>'
        f'<figcaption><div class="bar"><h3>{n}. {title}<span class="tag">{appearance}</span></h3>'
        f'<button type="button" data-zoom>Enlarge</button></div><ul>{items}</ul></figcaption></figure>'
    )


def table(head, rows, wide=False):
    h = "".join(f"<th>{c}</th>" for c in head)
    r = "".join(
        "<tr>" + "".join(f'<td data-label="{html.escape(head[i])}">{c}</td>' for i, c in enumerate(row)) + "</tr>"
        for row in rows
    )
    return f'<div class="scroll"><table class="{"wide" if wide else ""}"><thead><tr>{h}</tr></thead><tbody>{r}</tbody></table></div>'


def build():
    shots = [
        ("The page, with the toolbar", "Dark", m_toolbar(), [
            "Play/Pause raises the toolbar from anywhere on a page. A fresh swipe up at the top of the page does too. Focus starts on the address.",
            "Left to right: Sidebar, Back, Forward, then the address field (page menu, site, Reload), then Share, New Tab, All Tabs.",
            "Buttons are icons. The focused one's name shows under the toolbar.",
            "Down or Back sends you back to the page. No timer hides the toolbar. Forward is dimmed here: it keeps its place when it does not apply.",
        ]),
        ("Play/Pause steps through three places", "Dark", m_cycle(), [
            "The page, then the toolbar, then the sidebar with the toolbar still there, then the page again.",
            "Back goes the other way, one step at a time.",
            "Play/Pause is the main way to the toolbar. The first time a profile opens a page, a hint says so.",
            "Up works too, with a fresh swipe once the page is already at its top. A swipe that scrolls to the top raises nothing. It is the way in while a video plays, when tvOS keeps Play/Pause for the video.",
        ]),
        ("Smart focus, and the pill while a page loads", "Dark", m_focus(), [
            "A swipe moves the highlight to the next link in that direction. It slides there and takes the link's shape. Select clicks.",
            "When nothing lies that way on screen, the page scrolls. No pointer and no mode name by default.",
            "The pill shows the site while the page loads and when the site changes, with a thin progress line. Then it hides.",
            "Hold Select switches this page to the pointer, and again switches back. A new page starts in smart focus. Pointer Mode in the page menu keeps the choice for a site.",
            "Smart focus is the default from the start. A trial on the TV checks your seven most-used sites and five public ones; a site that fails gets a fix or its own Pointer Mode. Then you decide once whether smart focus stays.",
        ]),
        ("The pill in a private tab", "Dark", m_pill_private(), [
            "The pill carries the word Private. Grey, not purple.",
            "It never shows over a playing video.",
        ]),
        ("The sidebar lists your tabs", "Dark", m_sidebar(), [
            "Top to bottom: the 9 Tabs and Private switch, New Tab, the tab rows, then Bookmarks, History and Settings pinned at the bottom.",
            "A row is the site's icon and the title. A glyph at the end only for sound or loading.",
            "Blue wash: the tab you are on. White: the row with focus. Its saved picture shows large behind the sidebar.",
            "No profile row here: with one profile, nothing about profiles shows.",
            "Hold Select on a row: Close Tab, Close Other Tabs, Move, Add Bookmark, Show All Tabs. A hint says so the first time the sidebar opens.",
            "The toolbar stays, beside the sidebar.",
        ]),
        ("The Private side, and a second profile", "Dark", m_sidebar_private(), [
            "The other side of the switch. Private titles never show on the normal side.",
            "The sidebar and the toolbar take the private grey.",
            "The profile row at the top appears once a second profile exists.",
        ]),
        ("The narrow sidebar, to compare", "Light", m_sidebar_narrow(), [
            "490 points wide. The wide one is 640, a third of the screen. You pick on the TV.",
            "Narrow leaves about 19 characters for a title; wide about 29.",
            "This is the Light appearance. It turns on in the last stage; until then the app is Dark only.",
        ]),
        ("All Tabs", "Dark", m_tabs(), [
            "The grid of page pictures stays, for telling similar tabs apart, Close All and Reopen Closed.",
            "The same switch in its header. Focus opens on the tab you came from (the blue dot).",
            "Hold Select to close a tab. The first time you open All Tabs, the hint at the bottom says so. No visible Close button.",
            "Play/Pause returns to the page; it does not close anything.",
        ]),
        ("The start page", "Light", m_start(), [
            "What an empty or new tab shows. Continue Watching comes first when it holds anything, then Favorites, Frequently Visited, Recently Closed.",
            "The app opens on your last tab, so you see this page only in a new tab.",
            "No wordmark, greeting, clock, Home button or row of shortcut buttons.",
        ]),
        ("The search screen, before you type", "Dark", m_search(), [
            "Select on the address opens tvOS's own search screen with the one-line keyboard.",
            "Favorites are here before anything is typed. That is what replaces the Home button.",
            "While you type: the best matching site, your bookmarks and history, then the search engine's suggestions, then Find on This Page.",
        ]),
        ("The page menu", "Dark", m_pagemenu(), [
            "One menu from the left end of the address field. Zoom is first.",
            "Pages open at 175% by default. A page too wide for that is fitted to the screen once, after it loads, and the site keeps that zoom. A zoom you set yourself is left alone. The fit never goes below 100%.",
            "Pointer Mode keeps the pointer for a site that needs it. For one page, hold Select.",
            "Translate joins this menu if Apple's Translation framework works on the TV. That is not tested yet.",
        ]),
        ("One capsule or three groups", "Light", m_variants(), [
            "A: one glass capsule around everything, as on Vision Pro. B: three glass groups, as tvOS 26 draws its player.",
            "Same controls, same order, same sizes. You pick on the TV.",
            "The glass is the system's own, untinted. A tint is added only if text on it measures too faint on the TV.",
        ]),
        ("Focus and selected", "Dark", m_states(), [
            "Focused: bright platter, dark content, lifted. Cards grow. tvOS draws this.",
            "Selected or on: the accent colour as a wash, a checkmark or a dot. It never grows and never turns white.",
            "Unavailable: dimmed, skipped by focus, and still in its place.",
        ]),
        ("Private browsing", "Dark", m_private(), [
            "Grey surfaces and the word Private in the address field. No purple.",
            "It follows what Apple's private look is on other devices. For Apple TV that is an inference.",
        ]),
        ("Dialogs", "Dark", m_dialog(), [
            "Dialogs are tvOS's own alerts, with nothing styled by the app. This drawing only stands in for one.",
            "The phone remote can press their buttons. The app's own dialog stays only as the fallback.",
        ]),
    ]
    figs = [figure(i + 1, t, a, s, b) for i, (t, a, s, b) in enumerate(shots)]

    remote = table(
        ["Button", "On a page", "In the toolbar", "Start page", "Sidebar", "All Tabs", "Menus, panels"],
        [
            ["Swipe or arrow", "Moves focus to the next link that way; with none on screen, scrolls", "Moves focus", "Moves focus", "Moves focus", "Moves focus", "Moves focus"],
            ["Select", "Clicks the focused element", "Activates", "Activates", "Shows the tab", "Shows the tab", "Activates"],
            ["Hold Select", "Switches this page to the pointer; again, back to smart focus. Over a slider or a map, the pointer grabs it", "That button's menu", "The tile's menu", "The tab's menu (Close Tab first)", "The card's menu (Close Tab first)", "A row's menu"],
            ["Play/Pause", "To the toolbar, focus on the address", "To the sidebar", "To the toolbar", "To the page", "To the page", "To the page"],
            ["Up, a fresh swipe at the top", "Raises the toolbar", "", "To the toolbar", "", "To the header", ""],
            ["Back", "Back a page. On a tab's first page: closes the tab if another tab opened it and returns there, else raises the toolbar; a second Back right after leaves the app", "Collapses it", "An empty tab closes if there are others; the only tab leaves the app", "To the toolbar", "Closes it", "One level back"],
            ["Hold Play/Pause", "Plays the focused video in the native player (as today)", "", "", "", "", ""],
            ["Siri button", "tvOS", "tvOS", "tvOS", "tvOS", "tvOS", "Dictates into the search field"],
            ["TV button", "tvOS", "tvOS", "tvOS", "tvOS", "tvOS", "tvOS"],
        ],
        wide=True,
    )

    toolbar_tbl = table(
        ["", "Control", "Select", "Hold Select"],
        [
            ["1", "Sidebar", "Opens or closes the sidebar", ""],
            ["2", "Back", "Back in this tab", "Tab History"],
            ["3", "Forward", "Forward in this tab", "Tab History"],
            ["4", "Page menu", "Zoom, Reader, Dark, Hide Distracting Items, Find, this site's switches, Pointer Mode", ""],
            ["5", "Address", "The search screen", ""],
            ["6", "Page offer", "Play Video or Send Enter, only when the page has one", ""],
            ["7", "Reload", "Reload, or Stop while loading", ""],
            ["8", "Share", "Add Bookmark, Add to Favorites, Send to Phone, QR Code", ""],
            ["9", "New Tab", "A new tab on the start page", "New Private Tab, Reopen Closed Tab"],
            ["10", "All Tabs", "The grid of all tabs", "Close This Tab, Close Other Tabs, New Private Tab"],
        ],
    )

    today = table(
        ["Screen", "Today", "Agreed"],
        [
            ["Browser controls", "Play/Pause opens a full-screen menu over the page: a header, an address bar and 46 labelled buttons in five sections. It scrolls.", "One toolbar with ten controls, an eleven-row page menu, a four-item Share menu and a sidebar."],
            ["Using a page", "A pointer you steer with the thumb. Links mode is one of four modes behind a held Select.", "Smart focus: the highlight moves from link to link and the page scrolls when there is none. Hold Select for the pointer on a page."],
            ["On a page", "A glass capsule at the top shows the site and the pointer mode, then fades.", "The same idea, smaller: the site's name, on a site change and while loading."],
            ["Switching tabs", "The menu, then All Tabs, then the grid.", "Play/Pause twice, Down, Select: four presses to the next tab."],
            ["Start page", "A large “Web Browser” wordmark, a greeting, a clock, a search card, a favourites grid and a row of six shortcut buttons.", "The toolbar and shelves: videos to continue, favourites, sites you visit often."],
            ["All Tabs", "A grid that opens on the first card. Private tabs are tinted purple with a Private badge. Play/Pause closes a tab.", "Opens on the current tab. Private tabs on their own side, untinted. Closing is in the held menu."],
            ["This Site", "A full-screen panel: a row of seven buttons, then grouped rows.", "The page menu for the common things; Website Settings for the rest."],
            ["Settings", "One long list. Rule counts, compile times and SHA-256 values sit between choices. Back in a pushed page closes all of Settings (a bug, now filed).", "A short list of pages. Engine details move to Advanced. Back goes back one page."],
            ["Private", "Purple pill, purple capsule, purple-tinted thumbnails. The search screen shows no sign.", "Grey chrome and the word Private, on every screen."],
            ["Appearance", "Dark only.", "Light and Dark, following the system. Light arrives in the last stage."],
            ["Page zoom", "100% by default.", "175% by default. A page too wide for it is fitted once."],
            ["Type", "Fixed sizes from 18 to 140 points; much text at 18 to 22.", "Apple's tvOS text styles. Nothing under 23 points."],
            ["First launch", "The Remote Controls Guide opens over the browser.", "No tutorial. Three short hints, each once, where they apply. The guide stays in Settings."],
            ["An address that cannot load", "A blank white page.", "A native screen with the reason, Reload and Edit Address."],
        ],
        wide=True,
    )

    stages = table(
        ["Stage", "What", "Risk"],
        [
            ["1", "Tokens with Light and Dark values (the app stays Dark), text styles, a test that keeps code and DESIGN.md equal; the 175% default zoom with the automatic fit", "Low"],
            ["2", "One panel style; Settings as pages with Advanced; the Back fix; the Remote Controls Guide corrected", "Medium"],
            ["3", "Start page as shelves with Continue Watching first; the app opens on the last tab; native error screen; Top Shelf look", "Low"],
            ["4", "All Tabs with the switch, closing in the held menu, and its hint; Bookmarks, History; the search screen with Favorites first", "Medium"],
            ["5", "This Site becomes the page menu (with Pointer Mode) and Website Settings; the Translate test", "Medium"],
            ["6", "The toolbar and the pill; the sidebar with the tab list and the Play/Pause cycle; held Select for the pointer; smart focus as the default, then its trial and your decision; then the menu goes", "High"],
            ["7", "Light turned on and checked once; accessibility in both appearances; on the TV: untinted glass, one capsule or three, wide or narrow sidebar", "Medium"],
        ],
    )

    body = f"""
<main>
<h1>Web Browser, redesigned for the couch</h1>
<p class="lede">How the Apple TV browser should look and work: the page first, one floating glass toolbar, a sidebar that lists your tabs, and focus that moves from link to link. Nothing here is built yet. These are drawings of the agreed design.</p>
<ul class="chips"><li>Agreed 12 to 14 November 2026</li><li>{len(shots)} drawn screens</li><li>Light and Dark</li><li>Not started</li></ul>
<p class="note">The model is Safari on Vision Pro, then Safari on iPad, in tvOS 26 and 27's own look. The app follows that design language. It does not pretend to be Safari: it stays “Web Browser”, and nothing here uses Apple's names, icons or pictures. Sites in the drawings are made up.</p>

<h2>The idea</h2>
<div class="cards">
<div class="card"><h3>The page is the hero</h3><p>Chrome covers the page only while you use it. Today's menu covers all of it with 46 buttons.</p></div>
<div class="card"><h3>Focus, on the page too</h3><p>The highlight moves from link to link, as it moves between buttons in any Apple TV app. The pointer is for the pages that need one.</p></div>
<div class="card"><h3>One toolbar, fixed places</h3><p>Every control starts from one toolbar. A control that does not apply is dimmed, never moved.</p></div>
<div class="card"><h3>Tabs one step away</h3><p>The sidebar lists your tabs. The next tab is four presses from the page.</p></div>
</div>

<h2>The screens</h2>
<p class="small">Each drawing is a 1920 × 1080 TV screen, scaled to fit. The tag says which appearance it shows. Tap Enlarge to scroll around one at a readable size.</p>
{"".join(figs)}

<h2>The toolbar, control by control</h2>
{toolbar_tbl}

<h2>What the remote does</h2>
{remote}
<p class="small" style="margin-top:10px">While a page's audio or video plays, tvOS gives Play/Pause to the media, so the app never sees it. A fresh swipe up at the top and Back on a tab's first page still reach the toolbar.</p>

<h2>Today and agreed</h2>
<p>Described, not shown. The audit's 98 screenshots of today's app stay out of this page.</p>
{today}

<h2>What you decided</h2>
<p>Four rounds, 12 to 14 November 2026. Where they differ, the later one stands.</p>
<ol class="q">
<li><strong>Private is grey, with the word “Private”.</strong> No purple.</li>
<li><strong>Play/Pause is the main way to the toolbar</strong> and steps page, toolbar, sidebar, page. Up raises it too, with a fresh swipe once the page is at its top. No timer hides the toolbar. This replaced “Up is the main way” of earlier on 14 November.</li>
<li><strong>Back on a tab's first page works as in Safari.</strong> A tab that another tab opened closes and you return to it. Any other tab shows the toolbar, and a second Back right after leaves the app. An empty tab closes if there are others; the only tab leaves the app.</li>
<li><strong>The pill shows on a site change and while loading, then hides.</strong> It has a thin progress line and says Private in a private tab. This replaced the scroll-following pill of 12 November.</li>
<li><strong>Toolbar buttons are icons</strong>, with the focused one's name under the toolbar.</li>
<li><strong>Smart focus is the default.</strong> A trial on your seven most-used sites and five public ones blocks nothing: a site that fails gets a fix or its own Pointer Mode, and afterwards you decide once whether smart focus stays. This replaced the pass mark of earlier on 14 November. Hold Select switches a page to the pointer and back; Pointer Mode keeps a site's choice.</li>
<li><strong>The sidebar lists the tabs</strong>, wide by default, with the Tabs and Private switch. All Tabs stays for pictures, Close All and Reopen Closed.</li>
<li><strong>In All Tabs, Play/Pause returns to the page</strong> and a tab closes from the held menu. This replaced “Play/Pause closes the tab” of 12 November. No swipe-up close, and no visible Close button: a one-time hint teaches the hold.</li>
<li><strong>Light and Dark</strong>, following the system. The colours carry both from the first stage; Light is turned on and checked in the last one.</li>
<li><strong>Continue Watching first</strong> on the start page; the app opens on the last tab; no Home button.</li>
<li><strong>Pages open at 175%.</strong> A page too wide for it is fitted once and the site keeps that zoom.</li>
<li><strong>No tutorial.</strong> Three hints, each once: Play/Pause for the toolbar, and Hold Select to close a tab in All Tabs and in the sidebar. The guide stays in Settings.</li>
<li><strong>A deleted profile can come back.</strong> Deleting still removes it from every Apple TV that syncs; the TV that deleted it keeps it for 30 days under Recently Deleted in Settings.</li>
<li><strong>With one profile, nothing about profiles shows.</strong></li>
<li><strong>No Privacy Report shelf for now.</strong></li>
</ol>

<h2>Build order</h2>
{stages}
<p class="small" style="margin-top:10px">None has started. Each stage is its own branch and leaves the app usable. Stages 1 to 6 are built and checked in Dark only. The old menu stays until stage 6 is finished.</p>

<h2>What is not certain</h2>
<ul>
<li><span class="inf">You pick on the TV:</span> one capsule or three groups, the wide or the narrow sidebar, and whether Left at the edge should open the sidebar.</li>
<li><span class="inf">Inferred:</span> the toolbar's size, the sidebar's widths, every corner radius, how much a focused card grows, and every Light colour. Apple publishes the safe area, the grid, the text sizes and the 66-point control; the rest is derived.</li>
<li><span class="inf">Our drawing:</span> “the toolbar stays” beside the open sidebar is drawn as the toolbar moving into the room that is left, with a narrower address field.</li>
<li><span class="inf">Not measured:</span> how readable text on the system's untinted glass is over a white or a black page. That needs the TV.</li>
<li><span class="inf">Not tried:</span> the fresh swipe up at the top on pages with their own scrolling areas; the sliding highlight inside a web page; whether tvOS lets an app play the focus click; whether the phone remote can press a held menu's items.</li>
<li><span class="inf">Settled since:</span> with the pointer over a slider or a map, held Select grabs it; a profile with a PIN goes to Recently Deleted and Restore asks for its PIN; the automatic fit never goes below 100%; no site blocks smart focus, and you decide once after its trial.</li>
<li>Nothing was run on a simulator or the Apple TV for this design.</li>
</ul>

<footer>
<p>The rules and tokens are in <code>DESIGN.md</code> at the repository root; the reasons, the decision log and each stage's details are in <code>docs/design/2026-11-12-safari-for-tvos.md</code>; the stages are in <code>docs/ROADMAP.md</code>. This page is generated by <code>docs/design/2026-11-12-safari-for-tvos-concept/gen.py</code>.</p>
<p>All drawings on this page are our own. No Apple screenshots, artwork or third-party logos are used.</p>
</footer>
</main>
<script>
document.addEventListener('click', function (e) {{
  var b = e.target.closest('[data-zoom]');
  if (!b) return;
  var w = b.closest('figure').querySelector('.tvwrap');
  var on = w.classList.toggle('big');
  b.textContent = on ? 'Fit' : 'Enlarge';
  if (on) w.scrollLeft = (w.scrollWidth - w.clientWidth) / 2;
}});
</script>
"""
    page = (
        '<meta charset="utf-8">\n'
        '<meta name="viewport" content="width=device-width, initial-scale=1">\n'
        "<title>Web Browser Redesign</title>\n"
        f"<style>{css()}</style>\n{SPRITE}\n{body}"
    )
    # ASCII only: the file has no document skeleton to carry an encoding for every reader.
    return "".join(c if ord(c) < 128 else f"&#{ord(c)};" for c in page)


if __name__ == "__main__":
    out = build()
    with open(sys.argv[1], "w", encoding="ascii") as f:
        f.write(out)
    print(len(out), "bytes")
