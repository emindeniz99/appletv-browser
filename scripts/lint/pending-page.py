"""Fails on a site's choice read for the tab's address where a page's own request may reach it.

As soon as a main-frame load starts, WebKit's `url` (and the tab's `url` after it) names the
address being loaded, while the old page stays on screen until the new one commits. A page can
start a load that never answers, so a choice read for that address is the choice of whatever site
the page chose: the advanced-rule guard asked about that site over the page and kept the answer
for it, and Pop-ups and Autoplay let the page borrow its choices
(docs/bugs/2026-12-03-rule-guard-names-pending-site.md). A page's own request takes the page on
screen from `BrowserTab.shownPage` (`ShownPage` in BrowserCore) instead, and one that lets the
page do more must hold for the load waiting too.

The check: in `Browser`, a call that reads a site's choice (`settings.<choice>(for:`,
`sitePreferences(for:`, `ContentBlocker`, `AdvancedBlocker`, `PageAddOns`, `CookieBanners`,
`SiteSettingsModel(page:`, `BlockingOffSites.site(of:`) whose first argument is the web view's or
the tab's address; any `webView.url ?? url` (or the other way round), which is how the guard's
question and the native player's cookies took "the page"; an extension's view of a tab checked
against the web view's address (`seesTab(…, url: view.url`) or answered with it (`"url": view.url`,
which `webNavigation.getFrame` gave until 2026-12-22); and any read of the engine's
`blockingPage`, the page being loaded, which chose the block lists, JavaScript and per-load choices
of the old page's frames before 2026-12-04 (docs/bugs/2026-12-04-pending-load-reaches-old-page.md).
Outside the tab and the engine, any read of a web view's `url` at all: it is the address asked for,
not the page on screen, and in a window its opener wrote into it may name a page that never came
(docs/bugs/2026-12-22-window-names-uncommitted-address.md). `BrowserTab.address` (`TabAddress`) is
what the tab may be named by, `committedURL` the page on screen.
Each such line is listed in pending-page.allow with why the address is right there: the user's own
action in a menu that names the site, the commit itself, a log line. A new one fails until it is
listed, and an entry that matches nothing any more is a finding too.

pending-page.allow: `path | the line, trimmed | the reason`.

    python -I scripts/lint/pending-page.py      (mise run lint:pending-page)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
ALLOW = pathlib.Path(__file__).with_name("pending-page.allow")
SOURCES = ("Browser",)
BUG = "docs/bugs/2026-12-03-rule-guard-names-pending-site.md"
WINDOW_BUG = "docs/bugs/2026-12-22-window-names-uncommitted-address.md"

# A call whose first argument names the site a choice is read for.
CHOICE = (
    r"(?:\b(?:self\.)?(?:settings|profileSettings|BrowserSettings\.shared)\.\w+\(\s*for:"
    r"|\bsitePreferences\(\s*for:"
    r"|\b(?:ContentBlocker|AdvancedBlocker|PageAddOns|CookieBanners)\.\w+\(\s*(?:for|on):"
    r"|\bSiteSettingsModel\(\s*page:"
    r"|\bBlockingOffSites\.site\(\s*of:)\s*"
)
# The web view's or a tab's address. In BrowserTab.swift a bare `url` is the tab's own.
ADDRESS = r"(?:(?:\w+\??\.)*\w*(?:[wW]ebView|[vV]iew|engine|[tT]ab|previous|owner)\??\.url|self\.url)\b"
FIRST_ARGUMENT = re.compile(CHOICE + ADDRESS)
FIRST_ARGUMENT_IN_TAB = re.compile(CHOICE + r"(?:" + ADDRESS + r"|url\b)")
TAB = "BrowserTab.swift"
# An extension's view of a tab, checked against the web view's address or answered with it.
EXTENSION_VIEW = re.compile(r"\bseesTab\([^)]*\burl:\s*" + ADDRESS + r"|\"url\":\s*" + ADDRESS)
# The engine's page being loaded, read anywhere but where it is set.
BLOCKING_PAGE = re.compile(r"\bblockingPage\b(?!\s*=[^=])")
ENGINE = "BrowserWebView.swift"
# The page's address as WebKit's url with the tab's for a fallback, or the other way round: how the
# guard's question, the native player's cookies and the pop-up choice took "the page" before.
FALLBACK = re.compile(
    r"(?:[\w?]+\.)*webView\??\.url\s*\?\?\s*(?:[\w?]+\.)*url\b"
    r"|(?:[\w?]+\.)*\burl\s*\?\?\s*(?:[\w?]+\.)*webView\??\.url\b"
)

# A web view's address, read outside the two files that turn it into the tab's own.
VIEW_ADDRESS = re.compile(r"\b\w*(?:[wW]ebView|[vV]iew)\??\.url\b(?!\s*=[^=])")


def swift_files(root: pathlib.Path) -> list[pathlib.Path]:
    return sorted(path for folder in SOURCES for path in (root / folder).rglob("*.swift"))


def allowed(path: pathlib.Path) -> list[tuple[str, str, str]]:
    entries = []
    for line in path.read_text().splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        parts = [part.strip() for part in line.split(" | ")]
        if len(parts) != 3 or not all(parts):
            entries.append(("", line, ""))
            continue
        entries.append((parts[0], parts[1], parts[2]))
    return entries


def findings(root: pathlib.Path, allow: pathlib.Path) -> list[str]:
    found = []
    entries = allowed(allow)
    used = [False] * len(entries)
    for entry in entries:
        if not entry[0]:
            found.append(f"{allow.name}: not `path | the line, trimmed | the reason`: {entry[1]}")
    for path in swift_files(root):
        name = path.relative_to(root).as_posix()
        pattern = FIRST_ARGUMENT_IN_TAB if path.name == TAB else FIRST_ARGUMENT
        for number, line in enumerate(path.read_text().splitlines(), 1):
            text = line.strip()
            view = path.name not in (TAB, ENGINE) and VIEW_ADDRESS.search(line)
            engine = path.name == ENGINE and BLOCKING_PAGE.search(line) and not text.startswith(("private var", "///"))
            if text.startswith("//") or not (
                pattern.search(line) or FALLBACK.search(line) or EXTENSION_VIEW.search(line) or view or engine
            ):
                continue
            match = next(
                (index for index, entry in enumerate(entries) if not used[index] and entry[:2] == (name, text)), None
            )
            if match is not None:
                used[match] = True
                continue
            if view and not (pattern.search(line) or FALLBACK.search(line) or EXTENSION_VIEW.search(line)):
                found.append(
                    f"{name}:{number}: a web view's `url` is the address asked for, not the page on screen"
                    f" ({WINDOW_BUG}). Take `committedURL`, or the tab's `address`; otherwise list the line in"
                    f" {allow.name} with why the address is right there"
                )
                continue
            found.append(
                f"{name}:{number}: a site's choice read for the tab's address, which names a load the page"
                f" may have started while it stays on screen ({BUG}). For a page's own request take"
                f" `shownPage` (ShownPage); otherwise list the line in {allow.name} with why the address"
                " is right there"
            )
    for index, entry in enumerate(entries):
        if entry[0] and not used[index]:
            found.append(f"{allow.name}: matches nothing any more: {entry[0]} | {entry[1]}")
    return found


def main() -> int:
    found = findings(ROOT, ALLOW)
    for finding in found:
        print(finding)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
