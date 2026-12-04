"""The numbers of docs/research/2026-12-04-cookie-notice-rules.md, from unpacked npm packages.

    python3 -I docs/research/2026-12-04-cookie-notice-rules/notice-shapes.py <old>/package <new>/package

For each package: the notice rules by the audit's first count (opt-out equal to opt-in) and by
scripts/vendor/autoconsent_notices.py (what the opt-out clicks, one way through the opt-in clicks),
and the rules each count has that the other lacks. Then, for the second count, what hiding a notice
instead of pressing it would have to work with: how many rules name a selector to hide (their
prehide selectors), how many look like a modal (a selector or step names a modal, overlay,
backdrop, lightbox or a class on body or html, which may lock scrolling), and how many are generic.
Reads only JSON; runs nothing from the packages.
"""

import importlib.util
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[3]
spec = importlib.util.spec_from_file_location("notices", ROOT / "scripts/vendor/autoconsent_notices.py")
notices = importlib.util.module_from_spec(spec)
spec.loader.exec_module(notices)

MODAL = re.compile(r"modal|overlay|backdrop|lightbox|^body|^html|[ ,(]body[.\[]|[ ,(]html[.\[]", re.IGNORECASE)


def strings(value):
    if isinstance(value, str):
        yield value
    elif isinstance(value, dict):
        for v in value.values():
            yield from strings(v)
    elif isinstance(value, list):
        for v in value:
            yield from strings(v)


def report(package):
    package = pathlib.Path(package)
    rules = json.loads((package / "rules/rules.json").read_text())["autoconsent"]
    version = json.loads((package / "package.json").read_text())["version"]
    equal = {r["name"] for r in rules if r.get("optOut")
             and notices.strip_comments(r["optOut"]) == notices.strip_comments(r.get("optIn"))
             and any(notices.clicks(s) for s in r["optOut"])}
    listed = set(notices.notice_rules(rules))
    by_name = {r["name"]: r for r in rules}
    prehide = [n for n in listed if by_name[n].get("prehideSelectors")]
    modal = sorted(n for n in listed if any(MODAL.search(s) for s in strings(
        [by_name[n].get(k) for k in ("prehideSelectors", "detectCmp", "detectPopup", "optOut")])))
    generic = [n for n in listed if not by_name[n].get("runContext", {}).get("urlPattern")]
    print(f"== autoconsent {version}")
    print(f"opt-out = opt-in: {len(equal)}; listed: {len(listed)} ({len(generic)} generic)")
    print(f"listed, not equal: {sorted(listed - equal)}")
    print(f"equal, not listed: {sorted(equal - listed)}")
    print(f"listed with prehide selectors: {len(prehide)}; without: {len(listed) - len(prehide)}")
    print(f"listed that look like a modal ({len(modal)}): {', '.join(modal)}")


if __name__ == "__main__":
    for package in sys.argv[1:]:
        report(package)
