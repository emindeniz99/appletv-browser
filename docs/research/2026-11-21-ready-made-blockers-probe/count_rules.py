"""Counts rule kinds in filter list text, to compare what each engine can apply.

Usage: python3 -I count_rules.py <corelibs.json> <ubo-resources-dir> <list.txt>...

<corelibs.json> is Browser/Resources/AdGuard/scriptlets/scriptlets.corelibs.json (AdGuard's
scriptlet names); <ubo-resources-dir> is src/js/resources in a clone of gorhill/uBlock (uBO's
scriptlet names and aliases). Reads every file as data. Prints one TSV row per file and a total.
A list in several groups (uBlock Unbreak) must be passed once. Our own code; see
docs/research/2026-11-21-ready-made-blockers.md for what each column means.
"""

import json
import os
import re
import sys

COSMETIC = re.compile(r"^(\[\$[^\]]*\])?[^\s/|]*?(#@?\$\?#|#@?\$#|#@?\?#|#@?%#|#@?#|\$@?\$)")
UBO_UNSUPPORTED = {
    "if", "if-not", "matches-media", "matches-path", "matches-prop", "min-text-length", "others",
    "remove-attr", "remove-class", "shadow", "spath", "watch-attr", "-abp-properties",
}
NETWORK_GROUPS = {
    "redirect": {"redirect", "rewrite"},
    "redirect-rule": {"redirect-rule"},
    "removeparam": {"removeparam", "queryprune"},
    "csp/permissions": {"csp", "permissions"},
    "header": {"header", "removeheader", "responseheader"},
    "replace/transform": {"replace", "urltransform", "uritransform", "hls", "jsonprune", "xmlprune"},
    "denyallow": {"denyallow"},
    "to/strict": {"to", "strict1p", "strict3p", "strict-first-party", "strict-third-party"},
    "cookie/stealth": {"cookie", "stealth", "referrerpolicy"},
}


def adguard_names(path):
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    return {n for e in data["scriptlets"] for n in e["names"]}


def ubo_names(folder):
    names = set()
    for name in os.listdir(folder):
        if not name.endswith(".js"):
            continue
        with open(os.path.join(folder, name), encoding="utf-8") as f:
            text = f.read()
        names.update(re.findall(r"name:\s*'([^']+\.js)'", text))
        for block in re.findall(r"aliases:\s*\[([^\]]*)\]", text):
            names.update(re.findall(r"'([^']+\.js)'", block))
    return names


def network_options(line):
    if line.startswith("@@"):
        line = line[2:]
    if line.startswith("/") and "/$" in line:
        opts = line[line.rindex("/$") + 2:]
    elif "$" in line:
        opts = line[line.rindex("$") + 1:]
    else:
        return set()
    out = set()
    for opt in opts.split(","):
        name = opt.split("=", 1)[0].strip().lstrip("~").lower()
        if name:
            out.add(name)
    return out


def ubo_call_name(content):
    inner = content[len("+js("):]
    return inner.split(",", 1)[0].strip().rstrip(")").strip()


def count(path, ag, ubo):
    c = dict.fromkeys([
        "rules", "network", *NETWORK_GROUPS, "hide", "hide-exception", "extended", "css-inject",
        "ubo-procedural-unsupported", "ubo-style", "html-filter", "ubo-js",
        "ubo-js-not-in-adguard", "ubo-js-not-in-adguard-in-ubo", "adg-scriptlet", "raw-js",
        "scriptlet-exception",
    ], 0)
    with open(path, encoding="utf-8", errors="replace") as f:
        for raw in f:
            line = raw.strip()
            if not line or line.startswith("!") or (line.startswith("[") and not line.startswith("[$")):
                continue
            if line.startswith("#") and not line.startswith("##") and not line.startswith("#@") \
                    and not line.startswith("#?") and not line.startswith("#$") and not line.startswith("#%"):
                continue  # hosts-file comment
            c["rules"] += 1
            m = COSMETIC.match(line)
            if not m:
                c["network"] += 1
                opts = network_options(line)
                for group, names in NETWORK_GROUPS.items():
                    if opts & names:
                        c[group] += 1
                continue
            marker = m.group(2)
            content = line[m.end():]
            exception = "@" in marker
            if marker in ("$$", "$@$"):
                c["html-filter"] += 1
            elif marker in ("#%#", "#@%#"):
                if content.startswith("//scriptlet("):
                    c["scriptlet-exception" if exception else "adg-scriptlet"] += 1
                else:
                    c["raw-js"] += 1
            elif marker in ("#$#", "#@$#", "#$?#", "#@$?#"):
                c["css-inject"] += 1
            elif marker in ("#?#", "#@?#"):
                c["extended"] += 1
            else:  # ## or #@#
                if content.startswith("+js("):
                    if exception:
                        c["scriptlet-exception"] += 1
                        continue
                    c["ubo-js"] += 1
                    name = ubo_call_name(content)
                    if not name:
                        continue  # `##+js()` turns off all scriptlets
                    known = ("ubo-" + name) in ag or (not name.endswith(".js") and ("ubo-" + name + ".js") in ag)
                    if not known:
                        c["ubo-js-not-in-adguard"] += 1
                        if name in ubo or (name + ".js") in ubo:
                            c["ubo-js-not-in-adguard-in-ubo"] += 1
                elif content.startswith("^"):
                    c["html-filter"] += 1
                else:
                    ops = set(re.findall(r":([a-z-]+)\(", content))
                    if ops & UBO_UNSUPPORTED:
                        c["ubo-procedural-unsupported"] += 1
                    elif "style" in ops or "remove" in ops:
                        c["ubo-style"] += 1
                    elif exception:
                        c["hide-exception"] += 1
                    else:
                        c["hide"] += 1
    return c


def main():
    ag = adguard_names(sys.argv[1])
    ubo = ubo_names(sys.argv[2])
    print(f"# AdGuard scriptlet names: {len(ag)}; uBO scriptlet names and aliases: {len(ubo)}")
    rows = []
    for path in sys.argv[3:]:
        rows.append((os.path.basename(path), count(path, ag, ubo)))
    keys = list(rows[0][1])
    print("file\t" + "\t".join(keys))
    total = dict.fromkeys(keys, 0)
    for name, c in rows:
        print(name + "\t" + "\t".join(str(c[k]) for k in keys))
        for k in keys:
            total[k] += c[k]
    print("total\t" + "\t".join(str(total[k]) for k in keys))


if __name__ == "__main__":
    main()
