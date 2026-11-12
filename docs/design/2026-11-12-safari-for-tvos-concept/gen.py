"""Builds the design pass's concept page: ten drawn 16:9 mockups in inline SVG (1920 x 1080 user
units, one per tvOS point) with the toolbar table, the remote's mapping and the owner's answers.

The rules it draws are in DESIGN.md; the reasons are in docs/design/2026-11-12-safari-for-tvos.md.
Sites are made up (`.example`), every drawing is our own, and nothing loads from the network.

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
DARK = "var(--tv-on-light)"
RAISED = "var(--tv-raised)"

_uid = [0]


def uid(prefix="c"):
    _uid[0] += 1
    return f"{prefix}{_uid[0]}"


def esc(s):
    return html.escape(s, quote=False)


def rect(x, y, w, h, rx=0, fill="none", extra=""):
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{rx}" fill="{fill}" {extra}/>'


def circle(cx, cy, r, fill="none", extra=""):
    return f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="{fill}" {extra}/>'


def text(x, y, s, cls="t-body", fill=LABEL, anchor="start", extra=""):
    return (
        f'<text x="{x}" y="{y}" class="{cls}" fill="{fill}" text-anchor="{anchor}" '
        f'dominant-baseline="central" {extra}>{esc(s)}</text>'
    )


def icon(name, cx, cy, size=30, color=LABEL, extra=""):
    return (
        f'<use href="#i-{name}" x="{cx - size / 2}" y="{cy - size / 2}" width="{size}" height="{size}" '
        f'style="color:{color}" {extra}/>'
    )


def tw(s, size):
    """Rough text width."""
    return len(s) * size * 0.53


def svg(body, label):
    return (
        f'<svg viewBox="0 0 1920 1080" role="img" aria-label="{html.escape(label)}" '
        f'xmlns="http://www.w3.org/2000/svg">{body}</svg>'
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


THUMBS = {
    "news": ("#ffffff", "#2c5a7a", "#d5d5dc", "The Example Post", "news.example", "N", "#29A6F2"),
    "films": ("#14141a", "#7a2c4a", "#3a3a46", "Films tonight", "films.example", "F", "#ED5CAD"),
    "recipes": ("#fbf3e4", "#e08a2c", "#e3d6bd", "Weeknight Recipes", "recipes.example", "R", "#FF9E33"),
    "maps": ("#dfeedd", "#4c9a6a", "#b9d8c2", "City map", "maps.example", "M", "#33C773"),
    "weather": ("#2d6fb8", "#ffd35c", "#5d93cf", "Ten-day forecast", "weather.example", "W", "#8C6BFA"),
    "radio": ("#1b1730", "#8C6BFA", "#3a3360", "Late radio", "radio.example", "L", "#1ABDBD"),
}


def thumb(x, y, w, h, kind, rx=16):
    bg, hero, bar, _, _, _, _ = THUMBS[kind]
    cid = uid("clip")
    s = f'<clipPath id="{cid}">{rect(x, y, w, h, rx, "#000")}</clipPath><g clip-path="url(#{cid})">'
    s += rect(x, y, w, h, 0, bg)
    s += rect(x, y, w, h * 0.13, 0, bar)
    s += rect(x + w * 0.06, y + h * 0.22, w * 0.56, h * 0.6, 6, hero)
    for i in range(4):
        s += rect(x + w * 0.67, y + h * (0.24 + i * 0.14), w * (0.26 - i * 0.03), h * 0.06, 4, bar)
    s += "</g>"
    return s


def monogram(cx, cy, size, kind):
    letter, color = THUMBS[kind][5], THUMBS[kind][6]
    r = size * 0.24
    s = rect(cx - size / 2, cy - size / 2, size, size, r, color)
    dark = color in ("#FF9E33", "#33C773", "#FAC733", "#1ABDBD")
    s += (
        f'<text x="{cx}" y="{cy}" text-anchor="middle" dominant-baseline="central" font-size="{size * 0.5}" '
        f'font-weight="700" fill="{"#000" if dark else "#fff"}" class="sans">{letter}</text>'
    )
    return s


# ------------------------------------------------------------------ toolbar

TB = {
    "sidebar": 383,
    "back": 461,
    "fwd": 539,
    "menu": 633,
    "address": 960,
    "offer": 1227,
    "reload": 1287,
    "share": 1381,
    "plus": 1459,
    "tabs": 1537,
}
TB_NAMES = {
    "sidebar": "Sidebar",
    "back": "Back",
    "fwd": "Forward",
    "menu": "Page Menu",
    "address": "Address",
    "offer": "Play Video",
    "reload": "Reload",
    "share": "Share",
    "plus": "New Tab",
    "tabs": "Tabs",
}
TB_ICONS = {
    "sidebar": "sidebar",
    "back": "back",
    "fwd": "fwd",
    "menu": "menu",
    "offer": "play",
    "reload": "reload",
    "share": "share",
    "plus": "plus",
    "tabs": "tabs",
}


def tip(cx, name):
    """The focused control's name, on a small chip under the toolbar."""
    w = tw(name, 25) + 40
    return rect(cx - w / 2, 166, w, 44, 22, "var(--tv-chrome)") + text(cx, 188, name, "t-cap1", LABEL, "middle")


def toolbar(host=None, focus=None, selected=None, private=False, disabled=("fwd",), offer=False, dim=False, native=False):
    """The expanded toolbar. `host` None draws the placeholder."""
    cy = 105
    chrome = "var(--tv-chrome-native)" if native else ("var(--tv-chrome-private)" if private else "var(--tv-chrome)")
    out = [f'<g opacity="{0.45 if dim else 1}">']
    out.append(rect(338, 60, 1244, 90, 45, chrome, 'stroke="var(--tv-hairline)" stroke-width="1.5"'))
    out.append(rect(600, 72, 720, 66, 33, "var(--tv-well)"))
    for key, cx in TB.items():
        if key == "address" or (key == "offer" and not offer):
            continue
        inner = key in ("menu", "offer", "reload")
        r = 27 if inner else 33
        size = 30 if inner else 34
        if key == focus:
            out.append(circle(cx, cy, r + 4, "var(--tv-focus)", 'filter="url(#lift)"'))
            name = TB_ICONS[key] + ("-on" if key == selected and key == "sidebar" else "")
            out.append(icon(name, cx, cy, size + 2, DARK))
            out.append(tip(cx, TB_NAMES[key]))
        elif key == selected:
            out.append(circle(cx, cy, r, ACCENT, 'opacity="0.22"'))
            out.append(icon(TB_ICONS[key] + ("-on" if key == "sidebar" else ""), cx, cy, size, ACCENT))
        else:
            op = 0.35 if key in disabled else 1
            out.append(icon(TB_ICONS[key], cx, cy, size, LABEL, f'opacity="{op}"'))
    # the address
    if host is None:
        label, fill = "Search or enter website name", SECOND
    else:
        label, fill = host, LABEL
    lead = "hand" if private else ("lock" if host else "search")
    prefix = "Private   " if private else ""
    full = prefix + label
    width = tw(full, 29) + 44
    x0 = max(960 - width / 2, 684)
    if focus == "address":
        out.append(rect(672, 78, 520 if offer else 576, 54, 27, "var(--tv-focus)", 'filter="url(#lift)"'))
        out.append(icon(lead, x0 + 15, cy, 28, DARK))
        out.append(text(x0 + 44, cy, full, "t-body", DARK))
        out.append(tip(960, "Address"))
    else:
        out.append(icon(lead, x0 + 15, cy, 28, LABEL if private or host else SECOND))
        if private:
            out.append(text(x0 + 44, cy, "Private", "t-body", LABEL))
            out.append(text(x0 + 44 + tw("Private   ", 29), cy, label, "t-body", fill))
        else:
            out.append(text(x0 + 44, cy, label, "t-body", fill))
    out.append("</g>")
    return "".join(out)


def pointer(x, y):
    return circle(x, y, 17, "rgba(110,110,118,0.92)", 'stroke="#fff" stroke-width="3"')


# ------------------------------------------------------------------ mockups


def m_toolbar():
    b = news_page() + toolbar("news.example", focus="address")
    return svg(b, "A web page with the floating toolbar expanded and focus on the address")


def m_pill():
    b = news_page()
    w = tw("news.example", 25) + 78
    x = 960 - w / 2
    b += rect(x, 60, w, 48, 24, "var(--tv-chrome)", 'stroke="var(--tv-hairline)" stroke-width="1.5"')
    b += icon("lock", x + 30, 84, 24, LABEL)
    b += text(x + 52, 84, "news.example", "t-cap1")
    b += pointer(860, 640)
    return svg(b, "The same page while reading: only a small pill with the site's name")


def side_row(y, name, icon_name, state="rest", trailing=None):
    out = []
    if state == "focus":
        out.append(rect(52, y, 466, 66, 28, "var(--tv-focus)", 'filter="url(#lift)"'))
        fg = DARK
    elif state == "selected":
        out.append(rect(52, y, 466, 66, 28, ACCENT, 'opacity="0.2"'))
        fg = ACCENT
    else:
        fg = LABEL
    out.append(icon(icon_name, 98, y + 33, 32, fg))
    out.append(text(134, y + 33, name, "t-body", DARK if state == "focus" else LABEL))
    if trailing:
        out.append(text(494, y + 33, trailing, "t-body", DARK if state == "focus" else SECOND, "end"))
    return "".join(out)


def m_sidebar():
    b = news_page() + toolbar("news.example", selected="sidebar")
    b += rect(0, 0, 1920, 1080, 0, "var(--tv-scrim)")
    b += rect(40, 30, 490, 1020, 40, "var(--tv-panel)", 'stroke="var(--tv-hairline)" stroke-width="1.5"')
    # profile
    b += circle(100, 108, 30, "#3a3a44", f'stroke="{ACCENT}" stroke-width="4"')
    b += icon("person", 100, 108, 34, LABEL)
    b += text(150, 96, "Living Room", "t-body")
    b += text(150, 130, "Profile", "t-cap2", SECOND)
    b += icon("chev", 488, 108, 22, SECOND)
    b += rect(80, 168, 410, 1.5, 0, "var(--tv-hairline)")
    b += side_row(196, "Tabs", "tabs", "selected", "5")
    b += side_row(270, "Private", "hand", "rest", "2")
    b += rect(80, 356, 410, 1.5, 0, "var(--tv-hairline)")
    b += side_row(376, "Bookmarks", "bookmark", "focus")
    b += side_row(450, "History", "clock")
    b += side_row(954, "Settings", "gear")
    return svg(b, "The sidebar open on the leading edge, over the dimmed page")


def page_card(x, y, kind, title=None, focus=False, current=False, w=410, progress=None):
    h = w * 9 / 16
    out = []
    t = title or THUMBS[kind][3]
    if focus:
        k = 1.09
        fw, fh = w * k, h * k
        fx, fy = x - (fw - w) / 2, y - (fh - h) / 2
        out.append(rect(fx, fy, fw, fh, 18, "#000", 'filter="url(#lift)"'))
        out.append(thumb(fx, fy, fw, fh, kind, 18))
        out.append(rect(fx, fy, fw, fh, 18, "none", 'stroke="rgba(255,255,255,0.55)" stroke-width="2"'))
        ty = fy + fh + 30
        px, py, pw = fx, fy + fh, fw
    else:
        out.append(thumb(x, y, w, h, kind))
        ty = y + h + 30
        px, py, pw = x, y + h, w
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


def m_tabs():
    b = rect(0, 0, 1920, 1080, 0, "var(--tv-neutral)")
    b += text(80, 108, "Tabs", "t-title2")
    # segmented control
    b += rect(700, 75, 520, 66, 33, RAISED)
    b += rect(706, 81, 254, 54, 27, ACCENT, 'opacity="0.22"')
    b += text(833, 108, "5 Tabs", "t-body", ACCENT, "middle")
    b += icon("hand", 1018, 108, 26, SECOND)
    b += text(1100, 108, "Private", "t-body", SECOND, "middle")
    b += circle(1729, 108, 33, RAISED) + icon("plus", 1729, 108, 32)
    b += circle(1807, 108, 33, RAISED) + icon("more", 1807, 108, 32)
    xs = [80, 530, 980, 1430]
    kinds = ["recipes", "news", "films", "maps"]
    for i, k in enumerate(kinds):
        b += page_card(xs[i], 230, k, focus=(i == 1), current=(i == 1))
    b += page_card(80, 605, "weather")
    b += rect(700, 990, 520, 50, 25, "none")
    b += text(960, 1010, "Play/Pause closes the focused tab  \u00b7  Hold Select for more", "t-cap2", SECOND, "middle")
    return svg(b, "The tab overview: a grid of page pictures, focus on the current tab")


def site_tile(cx, y, kind, focus=False, size=132):
    out = []
    name = THUMBS[kind][3].split(" ")[0] if kind != "news" else "Example Post"
    names = {"news": "Example Post", "films": "Films", "recipes": "Recipes", "maps": "Maps", "weather": "Weather", "radio": "Radio"}
    name = names[kind]
    if focus:
        s = size * 1.14
        out.append(rect(cx - s / 2, y + size / 2 - s / 2, s, s, s * 0.24, "#000", 'filter="url(#lift)"'))
        out.append(monogram(cx, y + size / 2, s, kind))
        out.append(text(cx, y + size + 40, name, "t-cap1", LABEL, "middle"))
    else:
        out.append(monogram(cx, y + size / 2, size, kind))
        out.append(text(cx, y + size + 30, name, "t-cap1", SECOND, "middle"))
    return "".join(out)


def m_start():
    b = rect(0, 0, 1920, 1080, 0, "var(--tv-neutral)")
    b += toolbar(None, native=True, disabled=("back", "fwd", "reload", "share", "menu"))
    b += text(80, 232, "Favorites", "t-callout")
    for i, k in enumerate(["news", "films", "recipes", "maps", "weather", "radio"]):
        b += site_tile(80 + 130 + i * 300, 270, k, focus=(i == 0))
    b += text(80, 532, "Continue Watching", "t-callout")
    cards = [("films", "The Long Harbour", 0.62), ("radio", "Late radio, live set", 0.2), ("news", "Night trains, the film", 0.85), ("weather", "Storm season explained", 0.4)]
    for i, (k, t, p) in enumerate(cards):
        b += page_card(80 + i * 450, 566, k, t, progress=p)
    b += thumb(1880, 566, 410, 231, "recipes")
    b += text(80, 938, "Frequently Visited", "t-callout")
    for i, k in enumerate(["maps", "weather", "recipes", "news", "radio", "films"]):
        b += site_tile(80 + 130 + i * 300, 976, k)
    return svg(b, "The start page: the toolbar over shelves of favourites and videos to continue")


def list_row(x, y, w, title, sub=None, lead=None, state="rest", trailing=None, kind=None):
    out = []
    if state == "focus":
        out.append(rect(x - 6, y - 3, w + 12, 72, 22, "var(--tv-focus)", 'filter="url(#lift)"'))
        fg, sg = DARK, "rgba(0,0,0,0.6)"
    else:
        out.append(rect(x, y, w, 66, 20, RAISED))
        fg, sg = LABEL, SECOND
    tx = x + 28
    if kind:
        out.append(monogram(x + 44, y + 33, 40, kind))
        tx = x + 84
    elif lead:
        out.append(icon(lead, x + 44, y + 33, 30, sg if state != "focus" else DARK))
        tx = x + 84
    out.append(text(tx, y + 33, title, "t-body", fg))
    if sub:
        out.append(text(tx + tw(title, 29) + 24, y + 33, sub, "t-cap1", sg))
    if trailing:
        out.append(text(x + w - 28, y + 33, trailing, "t-cap1", sg, "end"))
    return "".join(out)


def m_search():
    b = rect(0, 0, 1920, 1080, 0, "var(--tv-neutral)")
    b += rect(80, 60, 1760, 76, 38, RAISED)
    b += icon("search", 126, 98, 32, SECOND)
    b += text(164, 98, "rec", "t-headline")
    b += rect(164 + tw("rec", 38) + 6, 78, 3, 40, 1.5, ACCENT)
    b += icon("mic", 1796, 98, 32, SECOND)
    letters = "abcdefghijklmnopqrstuvwxyz"
    x0 = 152
    step = 58
    for i, ch in enumerate(letters):
        cx = x0 + i * step
        if ch == "c":
            b += rect(cx - 30, 166, 60, 60, 16, "var(--tv-focus)", 'filter="url(#lift)"')
            b += text(cx, 196, ch, "t-callout", DARK, "middle")
        else:
            b += text(cx, 196, ch, "t-callout", LABEL, "middle")
    b += text(x0 + 26 * step + 30, 196, "123", "t-cap1", SECOND, "middle")
    b += text(x0 + 26 * step + 110, 196, "space", "t-cap1", SECOND, "middle")
    y = 268
    b += text(80, y, "Top Hit", "t-callout")
    b += list_row(80, y + 30, 1160, "Weeknight Recipes", "recipes.example", kind="recipes")
    y += 136
    b += text(80, y, "Bookmarks and History", "t-callout")
    b += list_row(80, y + 30, 1160, "Red lentil soup with lemon", "recipes.example", kind="recipes")
    b += list_row(80, y + 104, 1160, "Record floods, one year on", "news.example", kind="news")
    y += 210
    b += text(80, y, "Search Suggestions", "t-callout")
    for i, sgt in enumerate(["recipes for a crowd", "record player setup", "recycling days"]):
        b += list_row(80, y + 30 + i * 74, 1160, sgt, lead="search")
    y += 284
    b += text(80, y, "On This Page", "t-callout")
    b += list_row(80, y + 30, 1160, "Find “rec”", lead="search", trailing="3 matches")
    # right column: how to enter text
    b += text(1320, 298, "Other ways to type", "t-callout", SECOND)
    b += icon("mic", 1340, 360, 30, SECOND) + text(1376, 360, "Hold the Siri button to dictate", "t-cap1", SECOND)
    b += icon("phone", 1340, 414, 30, SECOND) + text(1376, 414, "Use the iPhone's keyboard", "t-cap1", SECOND)
    return svg(b, "The search screen: a one-line keyboard, then your own sites before the search engine's suggestions")


def menu_row(x, y, w, title, lead, state="rest", trailing=None, check=False):
    out = []
    if state == "focus":
        out.append(rect(x, y, w, 66, 28, "var(--tv-focus)", 'filter="url(#lift)"'))
        fg, sg = DARK, "rgba(0,0,0,0.6)"
    else:
        fg, sg = LABEL, SECOND
    out.append(icon(lead, x + 42, y + 33, 30, ACCENT if (check and state != "focus") else fg))
    out.append(text(x + 80, y + 33, title, "t-body", fg))
    if trailing:
        out.append(text(x + w - (64 if check else 28), y + 33, trailing, "t-cap1", sg, "end"))
    if check:
        out.append(icon("check", x + w - 38, y + 33, 28, DARK if state == "focus" else ACCENT))
    return "".join(out)


def m_pagemenu():
    b = news_page()
    b += rect(0, 0, 1920, 1080, 0, "var(--tv-scrim)")
    b += toolbar("news.example", selected="menu")
    x, y, w = 600, 162, 560
    b += rect(x, y, w, 772, 40, "var(--tv-panel)", 'stroke="var(--tv-hairline)" stroke-width="1.5"')
    ix, iw = x + 12, w - 24
    cy = y + 12
    # zoom row: three parts
    seg = (iw - 16) / 3
    b += rect(ix, cy, seg, 66, 28, "rgba(255,255,255,0.08)")
    b += text(ix + seg / 2, cy + 33, "A", "t-cap2", LABEL, "middle")
    b += rect(ix + seg + 8, cy, seg, 66, 28, "rgba(255,255,255,0.08)")
    b += text(ix + seg + 8 + seg / 2, cy + 33, "110%", "t-body", LABEL, "middle")
    b += rect(ix + 2 * seg + 16, cy, seg, 66, 28, "var(--tv-focus)", 'filter="url(#lift)"')
    b += text(ix + 2 * seg + 16 + seg / 2, cy + 33, "A", "t-headline", DARK, "middle")
    cy += 66 + 12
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
    b += rect(ix, cy, half, 66, 28, "rgba(255,255,255,0.08)")
    b += icon("up", ix + 42, cy + 33, 30) + text(ix + 80, cy + 33, "Top", "t-body")
    b += rect(ix + half + 8, cy, half, 66, 28, "rgba(255,255,255,0.08)")
    b += icon("down", ix + half + 50, cy + 33, 30) + text(ix + half + 88, cy + 33, "Bottom", "t-body")
    cy += 66 + 12
    b += rect(ix + 16, cy, iw - 32, 1.5, 0, "var(--tv-hairline)")
    cy += 12
    b += menu_row(ix, cy, iw, "Block Ads on This Site", "shield", trailing="23", check=True)
    cy += 70
    b += menu_row(ix, cy, iw, "Request Desktop Website", "desktop")
    cy += 70
    b += menu_row(ix, cy, iw, "Website Settings", "gear")
    b += icon("chev", ix + iw - 36, cy + 33, 22, SECOND)
    return svg(b, "The page menu: one glass menu under the address, with Zoom first")


def m_states():
    b = rect(0, 0, 1920, 1080, 0, "var(--tv-neutral)")
    cols = [("At rest", 470), ("Focused", 780), ("Selected", 1090), ("Selected + focused", 1400), ("Unavailable", 1710)]
    for name, cx in cols:
        b += text(cx, 92, name, "t-callout", SECOND, "middle")
    rows = [("Toolbar button", 230), ("List row", 430), ("Switch in a header", 630), ("Page card", 870)]
    for name, cy in rows:
        b += text(80, cy, name, "t-body")
    b += rect(80, 130, 1760, 1.5, 0, "var(--tv-hairline)")
    # toolbar button
    cy = 230
    for i, (_, cx) in enumerate(cols):
        b += rect(cx - 70, cy - 45, 140, 90, 45, "rgba(255,255,255,0.1)", 'stroke="var(--tv-hairline)" stroke-width="1.5"')
        if i == 0:
            b += icon("sidebar", cx, cy, 34)
        elif i == 1:
            b += circle(cx, cy, 37, "var(--tv-focus)", 'filter="url(#lift)"') + icon("sidebar", cx, cy, 36, DARK)
        elif i == 2:
            b += circle(cx, cy, 33, ACCENT, 'opacity="0.22"') + icon("sidebar-on", cx, cy, 34, ACCENT)
        elif i == 3:
            b += circle(cx, cy, 37, "var(--tv-focus)", 'filter="url(#lift)"') + icon("sidebar-on", cx, cy, 36, DARK)
        else:
            b += icon("sidebar", cx, cy, 34, LABEL, 'opacity="0.35"')
    # list row
    cy = 430
    for i, (_, cx) in enumerate(cols):
        x, w = cx - 130, 260
        if i in (1, 3):
            b += rect(x - 8, cy - 37, w + 16, 74, 22, "var(--tv-focus)", 'filter="url(#lift)"')
            b += text(x + 24, cy, "Dark", "t-body", DARK)
            if i == 3:
                b += icon("check", x + w - 30, cy, 28, DARK)
        else:
            b += f'<g opacity="{0.35 if i == 4 else 1}">'
            b += rect(x, cy - 33, w, 66, 20, RAISED) + text(x + 24, cy, "Dark", "t-body")
            if i == 2:
                b += icon("check", x + w - 34, cy, 28, ACCENT)
            b += "</g>"
    # segment
    cy = 630
    for i, (_, cx) in enumerate(cols):
        x, w = cx - 110, 220
        b += rect(x - 6, cy - 33, w + 12, 66, 33, RAISED)
        if i in (1, 3):
            b += rect(x - 4, cy - 31, w + 8, 62, 31, "var(--tv-focus)", 'filter="url(#lift)"')
            b += text(cx + (14 if i == 3 else 0), cy, "Private", "t-body", DARK, "middle")
            if i == 3:
                b += icon("check", cx - 70, cy, 26, DARK)
        elif i == 2:
            b += rect(x, cy - 27, w, 54, 27, ACCENT, 'opacity="0.22"') + text(cx, cy, "Private", "t-body", ACCENT, "middle")
        else:
            b += text(cx, cy, "Private", "t-body", LABEL, "middle", f'opacity="{0.35 if i == 4 else 1}"')
    # page card
    cy = 870
    w = 240
    for i, (_, cx) in enumerate(cols):
        if i == 4:
            b += text(cx, cy, "does not apply", "t-cap1", SECOND, "middle")
            continue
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
        b += site_tile(80 + 130 + i * 300, 514, k, focus=(i == 0))
    return svg(b, "A private tab's start page: grey surfaces and the word Private, no purple")


def m_dialog():
    b = rect(0, 0, 1920, 1080, 0, "var(--tv-neutral)")
    b += text(80, 108, "Tabs", "t-title2")
    xs = [80, 530, 980, 1430]
    for i, k in enumerate(["recipes", "news", "films", "maps"]):
        b += page_card(xs[i], 230, k)
    b += rect(0, 0, 1920, 1080, 0, "rgba(0,0,0,0.45)")
    x, y, w, h = 660, 372, 600, 336
    b += rect(x, y, w, h, 56, "var(--tv-dialog)", 'stroke="var(--tv-hairline)" stroke-width="1.5" filter="url(#lift)"')
    b += text(x + 44, y + 44 + 23, "Close all 5 tabs?", "t-headline")
    b += text(x + 44, y + 44 + 46 + 24 + 18, "Private tabs stay open. You can reopen", "t-body", SECOND)
    b += text(x + 44, y + 44 + 46 + 24 + 54, "closed tabs from the New Tab button.", "t-body", SECOND)
    by = y + h - 44 - 66
    bw = (w - 88 - 24) / 2
    b += rect(x + 44 - 5, by - 4, bw + 10, 74, 37, "var(--tv-focus)", 'filter="url(#lift)"')
    b += text(x + 44 + bw / 2, by + 33, "Cancel", "t-body", DARK, "middle")
    b += rect(x + 44 + bw + 24, by, bw, 66, 33, "rgba(255,255,255,0.1)")
    b += text(x + 44 + bw + 24 + bw / 2, by + 33, "Close All", "t-body", "var(--tv-destructive)", "middle")
    return svg(b, "A system alert, drawn roughly: a card on the dimmed screen, Cancel on the left with focus")


# ---------------------------------------------------------------- the page

SPRITE = """
<svg width="0" height="0" style="position:absolute" aria-hidden="true" focusable="false">
<defs>
<linearGradient id="g-sea" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#f4c58a"/><stop offset="0.55" stop-color="#c9788a"/><stop offset="1" stop-color="#34506e"/></linearGradient>
<filter id="lift" x="-40%" y="-40%" width="180%" height="200%"><feDropShadow dx="0" dy="14" stdDeviation="16" flood-color="#000" flood-opacity="0.5"/></filter>
<filter id="halo" x="-30%" y="-60%" width="160%" height="220%"><feDropShadow dx="0" dy="0" stdDeviation="5" flood-color="#000" flood-opacity="0.9"/></filter>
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
<symbol id="i-up" viewBox="0 0 24 24"><path d="M12 19V6M6.5 11 12 5.5 17.5 11" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"/></symbol>
<symbol id="i-down" viewBox="0 0 24 24"><path d="M12 5v13M6.5 13 12 18.5 17.5 13" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"/></symbol>
</defs>
</svg>
"""

CSS = """
:root{
  --bg:#f5f5f7; --fg:#17171c; --muted:#5a5a66; --card:#ffffff; --line:#dcdce3; --link:#0a66d1; --chip:#ececf1; --mark:#b3261e;
  --tv-neutral:#0B0B0D; --tv-raised:#1C1C1E; --tv-private:#242426; --tv-label:#ffffff; --tv-secondary:rgba(235,235,245,.6);
  --tv-chrome:rgba(0,0,0,.6); --tv-chrome-private:rgba(44,44,46,.72); --tv-chrome-native:rgba(255,255,255,.10); --tv-well:rgba(0,0,0,.28); --tv-hairline:rgba(255,255,255,.16);
  --tv-scrim:rgba(0,0,0,.45); --tv-panel:rgba(24,24,28,.97); --tv-dialog:rgba(44,44,48,.94); --tv-accent:#0A85FF; --tv-focus:#ffffff;
  --tv-on-light:#000000; --tv-destructive:#FF453A;
}
@media (prefers-color-scheme: dark){
  :root:not([data-theme="light"]){ --bg:#0f0f13; --fg:#f1f1f5; --muted:#a3a3af; --card:#18181d; --line:#2b2b33; --link:#62adff; --chip:#22222a; --mark:#ff8a80; }
}
:root[data-theme="dark"]{ --bg:#0f0f13; --fg:#f1f1f5; --muted:#a3a3af; --card:#18181d; --line:#2b2b33; --link:#62adff; --chip:#22222a; --mark:#ff8a80; }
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
.tvwrap{border-radius:14px;overflow:hidden;background:#000;box-shadow:0 1px 0 var(--line),0 12px 32px rgba(0,0,0,.18)}
.tvwrap svg{display:block;width:100%;height:auto}
.tvwrap.big{overflow-x:auto;-webkit-overflow-scrolling:touch}
.tvwrap.big svg{width:260%;max-width:none}
.mock .bar{display:flex;justify-content:space-between;align-items:baseline;gap:12px;margin:10px 0 4px}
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


def figure(n, title, svg_markup, bullets):
    items = "".join(f"<li>{b}</li>" for b in bullets)
    return (
        f'<figure class="mock" id="m{n}"><div class="tvwrap">{svg_markup}</div>'
        f'<figcaption><div class="bar"><h3>{n}. {title}</h3>'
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
    figs = [
        figure(1, "The page, with the toolbar", m_toolbar(), [
            "Play/Pause brings one glass toolbar over the page. Focus starts on the address.",
            "Left to right: Sidebar, Back, Forward, then the address field (page menu, site, Reload), then Share, New Tab, Tabs.",
            "Buttons are icons. The focused one's name shows under the toolbar.",
            "Down, Back or Play/Pause send you back to the page. Forward is dimmed here: it keeps its place when it does not apply.",
        ]),
        figure(2, "The page, while reading", m_pill(), [
            "At the top of a page the toolbar is a small pill with the site's name.",
            "Scroll down and it hides. Scroll up, or reach the top again, and it is back. No timer.",
            "The pointer, Links mode, Scroll mode and the held-Select mode switch are unchanged.",
        ]),
        figure(3, "The sidebar", m_sidebar(), [
            "Opened from the toolbar's first button. The page dims and does not move.",
            "Your profile on top, then Tabs, Private, Bookmarks, History. Settings sits at the bottom.",
            "Blue wash: where you are (Tabs). White: what has focus (Bookmarks).",
        ]),
        figure(4, "The tab overview", m_tabs(), [
            "Pictures of your tabs, four to a row. Focus opens on the tab you came from (the blue dot).",
            "Private tabs have their own side of the switch at the top.",
            "Play/Pause closes the focused tab. Hold Select for Close Tab, Close Other Tabs and Add Bookmark. No swipe-up close.",
        ]),
        figure(5, "The start page", m_start(), [
            "What an empty or new tab shows: the toolbar, then shelves. Favorites first, then Continue Watching, Frequently Visited, Recently Closed.",
            "There is no Home button. Favourites are also one Select away, on the search screen.",
            "No wordmark, greeting, clock or row of shortcut buttons. The toolbar and sidebar hold those now.",
            "A card cut off at the right edge means the shelf scrolls.",
        ]),
        figure(6, "The search screen", m_search(), [
            "Select on the address opens tvOS's own search screen with the one-line keyboard.",
            "Results in this order: the best matching site, your bookmarks and history, then the search engine's suggestions, then Find on This Page.",
            "Hold the Siri button to dictate, or type on the iPhone.",
        ]),
        figure(7, "The page menu", m_pagemenu(), [
            "One menu from the left end of the address field. It replaces This Site's button row and two rows of the old menu.",
            "Zoom is first. Zoom, Reader, Dark and the two switches keep the menu open so you can press again.",
            "Website Settings opens the full list (pointer mode, pop-ups, autoplay, JavaScript, site data).",
            "No Translate: tvOS has no translation API.",
        ]),
        figure(8, "Focus and selected", m_states(), [
            "Focused: bright platter, dark content, lifted. Cards grow. tvOS draws this.",
            "Selected or on: the accent colour as a wash, a checkmark or a dot. It never grows and never turns white.",
            "Unavailable: dimmed, skipped by focus, and still in its place.",
        ]),
        figure(9, "Private browsing", m_private(), [
            "Grey surfaces and the word Private in the address field. No purple.",
            "It follows what Apple's private look is on other devices. For Apple TV that is an inference.",
        ]),
        figure(10, "Dialogs", m_dialog(), [
            "Dialogs are tvOS's own alerts, with nothing styled by the app. This drawing only stands in for one.",
            "Cancel on the left, focus away from the destructive button, Menu answers Cancel: all tvOS's own behaviour.",
            "The phone remote presses their buttons through a private trigger being built on another branch. The app's own dialog stays only as the fallback.",
        ]),
    ]

    remote = table(
        ["Button", "On a page", "In the toolbar", "Start page", "Tab overview", "Sidebar, menus, panels"],
        [
            ["Select", "Click (as today)", "Activates", "Activates", "Opens the tab", "Activates"],
            ["Hold Select", "Switch mode, or grab (as today)", "That button's menu", "The tile's menu", "The card's menu", "A row's menu"],
            ["Back", "Back a page. On a tab's first page: closes the tab if another tab opened it and returns there, else shows the toolbar", "Back to the page", "Focus to the toolbar", "Closes it", "One level back"],
            ["Play/Pause", "Shows the toolbar, focus on the address", "Hides it", "Focus to the address", "Closes the focused tab", "Free"],
            ["Hold Play/Pause", "Plays the video under the pointer in the native player (as today)", "", "", "", ""],
            ["Up, past the top of the page", "Shows the toolbar", "", "To the toolbar", "To the header", ""],
            ["Down", "Moves the pointer", "Back to the page", "Into the shelves", "", ""],
            ["Siri button", "tvOS", "tvOS", "tvOS", "tvOS", "Dictates into the search field"],
            ["TV button", "tvOS (Picture in Picture's options while a small window plays)", "tvOS", "tvOS", "tvOS", "tvOS"],
        ],
        wide=True,
    )

    toolbar_tbl = table(
        ["", "Control", "Select", "Hold Select"],
        [
            ["1", "Sidebar", "Opens the sidebar", ""],
            ["2", "Back", "Back in this tab", "Tab History"],
            ["3", "Forward", "Forward in this tab", "Tab History"],
            ["4", "Page menu", "Zoom, Reader, Dark, Hide Distracting Items, Find, this site's switches", ""],
            ["5", "Address", "The search screen", ""],
            ["6", "Page offer", "Play Video or Send Enter, only when the page has one", ""],
            ["7", "Reload", "Reload, or Stop while loading", ""],
            ["8", "Share", "Add Bookmark, Add to Favorites, Send to Phone, QR Code", ""],
            ["9", "New Tab", "A new tab on the start page", "New Private Tab, Reopen Closed Tab"],
            ["10", "Tabs", "The tab overview", "Close This Tab, Close Other Tabs, New Private Tab"],
        ],
    )

    today = table(
        ["Screen", "Today", "Proposed"],
        [
            ["Browser controls", "Play/Pause opens a full-screen menu over the page: a header, an address bar and 46 labelled buttons in five sections. It scrolls.", "One toolbar with ten controls, a ten-row page menu, a four-item Share menu and a six-row sidebar."],
            ["On a page", "A glass capsule at the top shows the site and the pointer mode, then fades.", "The same idea, smaller: the site's name only. Mode changes already show a toast."],
            ["Start page", "A large “Web Browser” wordmark, a greeting, a clock, a search card, a favourites grid and a row of six shortcut buttons.", "The toolbar and shelves. Favourites, videos to continue, sites you visit often."],
            ["Tabs", "A grid that opens on the first card. Private tabs are tinted purple with a Private badge.", "Opens on the current tab. Private tabs on their own side, untinted."],
            ["This Site", "A full-screen panel: a row of seven buttons, then grouped rows.", "The page menu for the common things; Website Settings for the rest."],
            ["Settings", "One long list. Rule counts, compile times and SHA-256 values sit between choices. Back in a pushed page closes all of Settings (a bug, now filed).", "A short list of pages. Engine details move to Advanced. Back goes back one page."],
            ["Private", "Purple pill, purple capsule, purple-tinted thumbnails. The search screen shows no sign.", "Grey chrome and the word Private, on every screen."],
            ["Type", "Fixed sizes from 18 to 140 points; much text at 18 to 22.", "Apple's tvOS text styles. Nothing under 23 points."],
            ["An address that cannot load", "A blank white page.", "A native screen with the reason, Reload and Edit Address."],
        ],
        wide=True,
    )

    stages = table(
        ["Stage", "What", "Risk"],
        [
            ["1", "Tokens: one module, text styles, a test that keeps code and DESIGN.md equal", "Low"],
            ["2", "One panel style; Settings as pages with Advanced; the Back fix; the Remote Controls Guide corrected", "Medium"],
            ["3", "Start page as shelves; native error screen; Top Shelf look", "Low"],
            ["4", "Tab overview, Bookmarks, History, the search screen", "Medium"],
            ["5", "This Site becomes the page menu and Website Settings", "Medium"],
            ["6", "The toolbar and the sidebar replace the menu (three branches); the pill that follows the scroll; Back as in Safari", "High"],
            ["7", "Larger Text, Reduce Transparency, Increase Contrast, Reduce Motion; measuring and tuning on the Apple TV", "Low"],
        ],
    )

    body = f"""
<main>
<h1>Web Browser, redesigned for the couch</h1>
<p class="lede">How the Apple TV browser should look and work: the page first, one floating glass toolbar, a sidebar and shelves. Nothing here is built yet. These are drawings of the agreed design.</p>
<ul class="chips"><li>Agreed 12 November 2026</li><li>10 drawn screens</li><li>6 decisions</li><li>Not started</li></ul>
<p class="note">The model is Safari on Vision Pro, then Safari on iPad, in tvOS 26 and 27's own look. The app follows that design language. It does not pretend to be Safari: it stays “Web Browser”, and nothing here uses Apple's names, icons or pictures. Sites in the drawings are made up.</p>

<h2>The idea</h2>
<div class="cards">
<div class="card"><h3>The page is the hero</h3><p>Chrome covers the page only while you use it. Today's menu covers all of it with 46 buttons.</p></div>
<div class="card"><h3>One toolbar, fixed places</h3><p>Every control starts from one toolbar. A control that does not apply is dimmed, never moved.</p></div>
<div class="card"><h3>Focus for the chrome</h3><p>The pointer belongs to the web page. Everything else is reached with focus, like any Apple TV app.</p></div>
<div class="card"><h3>Glass on controls only</h3><p>The toolbar, sidebar and menus are the system's glass. Cards, rows and screens are solid.</p></div>
</div>

<h2>The screens</h2>
<p class="small">Each drawing is a 1920 × 1080 TV screen, scaled to fit. Tap Enlarge to scroll around one at a readable size.</p>
{"".join(figs)}

<h2>The toolbar, control by control</h2>
{toolbar_tbl}
<p class="small" style="margin-top:10px">Everything behind a held Select can also be reached by pressing: the tab overview, the sidebar, the page menu.</p>

<h2>What the remote does</h2>
<p>The page's own controls do not change. What changes is how you reach the browser's.</p>
{remote}
<p class="small" style="margin-top:10px">While a page's audio or video plays, tvOS gives Play/Pause to the media, so the app never sees it. Back on a tab's first page and Up past the top still reach the toolbar. The old menu had no second way in.</p>

<h2>Today and proposed</h2>
<p>Described, not shown. The audit's 98 screenshots of today's app stay out of this page.</p>
{today}

<h2>What you decided</h2>
<p>The six open questions, answered on 12 November 2026.</p>
<ol class="q">
<li><strong>Private is grey, with the word “Private”.</strong> No purple.</li>
<li><strong>Back on a tab's first page works as in Safari.</strong> A tab that another tab opened closes, and you return to the tab that opened it. Any other tab stays and Back shows the toolbar. No Home button: the start page is what an empty or new tab shows.</li>
<li><strong>The reading pill follows the scroll.</strong> It hides when you scroll down and shows when you scroll up or are at the top. No 4-second timer.</li>
<li><strong>Toolbar buttons are icons</strong>, with the focused one's name under the toolbar. This replaces the rule of 7 November that every button has a text label.</li>
<li><strong>No Privacy Report shelf for now.</strong> It moved to the roadmap's Later list.</li>
<li><strong>No swipe-up close in the tab overview.</strong> Play/Pause closes the focused tab, and the held-Select menu has Close Tab.</li>
</ol>

<h2>Build order</h2>
{stages}
<p class="small" style="margin-top:10px">None has started. Each stage is its own branch and leaves the app usable. The old menu stays until stage 6 is finished.</p>

<h2>What is not certain</h2>
<ul>
<li><span class="inf">Inferred:</span> the toolbar's size, the sidebar's width, every corner radius and how much a focused card grows. Apple publishes the safe area, the grid, the text sizes and the 66-point control; the rest is derived.</li>
<li><span class="inf">Not measured:</span> how readable white text on the toolbar is over a white page. The arithmetic says 5.7 to 1; the real glass needs the TV.</li>
<li><span class="inf">Not tried:</span> “Up past the top” and the pill's scroll rule on pages with their own scrolling areas. Such a page may keep the pill; “Up past the top” can be dropped if it misfires, since Play/Pause and Back remain.</li>
<li><span class="inf">Our reading:</span> Back in the toolbar of an empty tab closes that tab when there are others, else leaves the app. Your answer covered a tab that has a page.</li>
<li><span class="inf">Not checked:</span> whether the phone remote can press the items of a system menu. It cannot press a system alert's buttons without a private trigger, which another branch is adding.</li>
<li>Nothing was run on a simulator or the Apple TV for this proposal.</li>
</ul>

<footer>
<p>The rules and tokens are in <code>DESIGN.md</code> at the repository root; the reasons, sources and each stage's details are in <code>docs/design/2026-11-12-safari-for-tvos.md</code>; the stages are in <code>docs/ROADMAP.md</code>. This page is generated by <code>docs/design/2026-11-12-safari-for-tvos-concept/gen.py</code>.</p>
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
        f"<style>{CSS}</style>\n{SPRITE}\n{body}"
    )
    # ASCII only: the file has no document skeleton to carry an encoding for every reader.
    return "".join(c if ord(c) < 128 else f"&#{ord(c)};" for c in page)


if __name__ == "__main__":
    out = build()
    with open(sys.argv[1], "w", encoding="ascii") as f:
        f.write(out)
    print(len(out), "bytes")
