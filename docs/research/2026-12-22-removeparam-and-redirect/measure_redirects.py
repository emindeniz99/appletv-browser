"""How many `$redirect=` rules name an address the other rules already block, and what is left.

Usage: python3 -I measure_redirects.py <lists-dir> <blocklists-dir> [--left <file>]

<lists-dir> is the builder's work folder ($WB_WORK_ROOT/blocklists/lists: one text per list),
<blocklists-dir> the JSON it made from the same texts (Browser/Resources/Blocklists). The JSON must
come from a build that leaves `$redirect=` rules out, so it holds only the *other* rules.

For each rule this makes one sample request the rule matches: an address from its pattern (`*` as
"x", `^` as "/"), a page from its first positive domain (page.example without one, the address's own
site for a first-party rule), and each resource type it names. Every group's JSON is then read as
WebKit reads it: a block counts unless a later ignore-previous-rules in the same group matches.
Rules and samples are data; nothing is fetched. Prints counts only, no site names; --left writes the
rules that are not covered to a file outside the repository, for reading. Our own code.
"""

import collections
import json
import pathlib
import re
import sys

TYPES = {
    "script": "script", "image": "image", "stylesheet": "style-sheet", "css": "style-sheet",
    "xmlhttprequest": "fetch", "xhr": "fetch", "media": "media", "font": "font", "object": "other",
    "subdocument": "child-frame", "frame": "child-frame", "other": "other", "ping": "ping", "websocket": "websocket",
}
TWO_PART = re.compile(r"\.(co|com|org|net|gov|ac|edu)\.[a-z]{2}$")
EMPTY = {
    "script": ("noopjs", "noop.js"),
    "image": ("1x1.gif", "2x2.png", "3x2.png", "32x32.png", "1x1-transparent.gif"),
    "media": ("noopmp3-0.1s", "noop-0.1s.mp3", "noop-0.5s.mp3", "noop-1s.mp4", "noopmp4-1s", "blank-mp3", "blank-mp4"),
    "text, css, json": ("noop.txt", "nooptext", "noopcss", "noop.css", "noopjson", "noop.json", "blank-text", "blank-css"),
    "frame": ("noopframe", "noop.html", "blank-html"),
    "ad playlist (VAST, VMAP)": ("noopvast-2.0", "noopvast-3.0", "noopvast-4.0", "noop-vast2.xml", "noop-vast3.xml", "noop-vast4.xml", "noop-vmap1.xml"),
    "empty": ("empty", "none"),
}


def kind_of(token):
    token = re.sub(r":-?\d+$", "", token.removeprefix("abp-resource:"))
    for kind, names in EMPTY.items():
        if token in names or (kind == "image" and token.endswith("-transparent-gif")):
            return "empty " + kind if kind != "empty" else "empty"
    if token.startswith("google-ima"):
        return "surrogate: Google IMA (video ads SDK)"
    if token.startswith(("google", "doubleclick", "amazon")):
        return "surrogate: Google/Amazon ads and analytics"
    return "surrogate: other"


def site(host):
    parts = host.split(".")
    return ".".join(parts[-3:] if TWO_PART.search("." + host) else parts[-2:])


def split_rule(line):
    body, _, options = line.rpartition("$")
    return body, options.split(",")


def sample(body, options):
    """(address, page host, types, token) or None when no sample can be made."""
    types, excluded, token, page, first, third, target = [], [], None, None, False, False, None
    for option in options:
        name, _, value = option.partition("=")
        if name in ("redirect", "rewrite"):
            token = value
        elif name in ("domain", "from"):
            named = [d for d in value.split("|") if not d.startswith("~") and not d.startswith("/")]
            page = named[0].replace("*", "com") if named else None
        elif name == "to":
            named = [d for d in value.split("|") if not d.startswith("~")]
            target = named[0].replace("*", "com") if named else None
        elif name in TYPES:
            types.append(TYPES[name])
        elif name.startswith("~") and name[1:] in TYPES:
            excluded.append(TYPES[name[1:]])
        elif name in ("1p", "first-party", "~third-party", "~3p", "strict1p"):
            first = True
        elif name in ("3p", "third-party", "~first-party", "~1p", "strict3p"):
            third = True
    if body.startswith("/") and body.endswith("/") and len(body) > 1:
        return None
    host_anchored, start_anchored = body.startswith("||"), body.startswith("|") and not body.startswith("||")
    text = body.strip("|")
    text = re.sub(r"\^$", "/", text).replace("*", "x").replace("^", "/")
    if host_anchored:
        host, slash, rest = text.partition("/")
        host = host.strip(".")
        if host.startswith("x."):
            host = "sub." + host[2:]
        if "." not in host:
            host += ".com"
        address = f"https://{host}/{rest}"
    elif start_anchored or "://" in text:
        address = text if text.startswith("http") else "https" + text[text.index("://"):] if "://" in text else None
    else:
        base = target or (page if first and page else "ads-host.example")
        address = f"https://{base}/" + text.lstrip("/")
    if address is None:
        return None
    host = re.match(r"https?://([^/?:]+)", address)
    if not host:
        return None
    host = host.group(1).lower()
    if first and not page:
        page = host
    if not types:
        fallback = kind_of(token or "")
        types = ["script"]
        for word, kind in (("image", "image"), ("media", "media"), ("text", "fetch"), ("frame", "child-frame"), ("playlist", "fetch")):
            if word in fallback:
                types = [kind]
    return address, host, page or "page.example", types, token


class Group:
    """One compiled list's rules, with a literal from each url-filter to skip most without a regex."""

    def __init__(self, path):
        self.blocks, self.allows = [], []
        with open(path, encoding="utf-8") as f:
            for index, rule in enumerate(json.load(f)):
                action = rule["action"]["type"]
                if action not in ("block", "ignore-previous-rules"):
                    continue
                trigger = rule["trigger"]
                literal = max(re.split(r"\\.|\[[^\]]*\]|\([^)]*\)\??|[.*+?^$|{}]", trigger["url-filter"]), key=len).lower()
                (self.blocks if action == "block" else self.allows).append((index, literal, trigger))

    def matches(self, rules, address, host, page, kind, after=-1):
        lowered = address.lower()
        for index, literal, trigger in rules:
            if index <= after or literal not in lowered:
                continue
            types = trigger.get("resource-type")
            if types and kind not in types and not (kind == "child-frame" and "document" in types) \
                    and not (kind == "fetch" and "raw" in types):
                continue
            context = trigger.get("load-context")
            if context and ("child-frame" if kind == "child-frame" else "top-frame") not in context:
                continue
            party = trigger.get("load-type")
            if party and ("first-party" if site(host) == site(page) else "third-party") not in party:
                continue
            if "if-domain" in trigger and not in_domains(page, trigger["if-domain"]):
                continue
            if "unless-domain" in trigger and in_domains(page, trigger["unless-domain"]):
                continue
            top = trigger.get("if-frame-url") or trigger.get("if-top-url")
            if top and not any(search(p, f"https://{page}/") for p in top):
                continue
            unless = trigger.get("unless-frame-url") or trigger.get("unless-top-url")
            if unless and any(search(p, f"https://{page}/") for p in unless):
                continue
            if trigger.get("request-method", "get") != "get":
                continue
            if search(trigger["url-filter"], address, trigger.get("url-filter-is-case-sensitive")):
                yield index

    def blocked(self, *request):
        """(blocked, a rule blocked it but an exception let it through)."""
        last = max(self.matches(self.blocks, *request), default=None)
        if last is None:
            return False, False
        excepted = next(self.matches(self.allows, *request, after=last), None) is not None
        return not excepted, excepted


CACHE = {}


def search(pattern, text, case=False):
    key = (pattern, case)
    if key not in CACHE:
        CACHE[key] = re.compile(pattern, 0 if case else re.IGNORECASE)
    return CACHE[key].search(text)


def in_domains(page, domains):
    return any(page == d.lstrip("*") or (d.startswith("*") and page.endswith("." + d[1:])) for d in domains)


def main():
    lists, built = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    rules, seen, rule_only, exceptions, bad = [], set(), 0, 0, 0
    for path in sorted(lists.glob("*.txt")):
        if path.name.startswith("group-"):
            continue
        for line in path.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if line.startswith("!") or "#" in line.split("$")[0] or "$" not in line:
                continue
            body, options = split_rule(line)
            names = {o.partition("=")[0] for o in options}
            if "redirect-rule" in names:
                rule_only += 1
            if not names & {"redirect", "rewrite"}:
                continue
            if "badfilter" in names:
                bad += 1
            elif line.startswith("@@"):
                exceptions += 1
            elif line not in seen:
                seen.add(line)
                rules.append((path.stem, line, sample(body, options)))
    groups = {p.stem.removeprefix("blocklist-"): Group(p) for p in sorted(built.glob("blocklist-*.json"))
              if "catalog" not in p.name and "manifest" not in p.name}
    print(f"$redirect= rules: {len(rules)} distinct, {exceptions} exceptions, {bad} badfilter; $redirect-rule=: {rule_only}")
    table, left, by_group = collections.defaultdict(collections.Counter), [], collections.Counter()
    for name, line, request in rules:
        if request is None:
            table["no sample (regex)"]["rules"] += 1
            continue
        address, host, page, types, token = request
        kind = kind_of(token or "")
        verdicts = []
        for wanted in types:
            results = {g: group.blocked(address, host, page, wanted) for g, group in groups.items()}
            by = [g for g, (hit, _) in results.items() if hit]
            verdicts.append("blocked" if by else "excepted" if any(e for _, e in results.values()) else "open")
            for g in by:
                by_group[g] += 1
        verdict = "open" if "open" in verdicts else "excepted" if "excepted" in verdicts else "blocked"
        table[kind]["rules"] += 1
        table[kind][verdict] += 1
        generic = "any page" if page == "page.example" or page == host else "named sites"
        table[kind][verdict + ", " + generic] += 1
        if verdict != "blocked":
            left.append(f"{verdict}\t{kind}\t{generic}\t{name}\t{line}\t{address}\t{page}\t{','.join(types)}")
    print("kind\trules\tblocked\texcepted\topen\topen any page\topen named sites")
    total = collections.Counter()
    for kind, row in sorted(table.items(), key=lambda item: -item[1]["rules"]):
        total.update(row)
        print("\t".join(map(str, (kind, row["rules"], row["blocked"], row["excepted"], row["open"],
                                  row["open, any page"], row["open, named sites"]))))
    print("\t".join(map(str, ("all", total["rules"], total["blocked"], total["excepted"], total["open"],
                              total["open, any page"], total["open, named sites"]))))
    print("blocked by group:", dict(by_group.most_common()))
    if "--left" in sys.argv:
        pathlib.Path(sys.argv[sys.argv.index("--left") + 1]).write_text("\n".join(left) + "\n", encoding="utf-8")


main()
