"""The rule-set numbers of docs/audits/2026-12-04-autoconsent-18.13.0.md, from two unpacked npm tarballs.

    python3 -I docs/audits/2026-12-04-autoconsent-18.13.0/rules.py <old>/package <new>/package

Reads only JSON (rules/compact-rules.json and rules/rules.json); runs nothing from the packages.
It prints, for each version: whether the compact set the app ships says the same as rules.json
(comments aside), the rule counts the app's `CookieBannerRules` depends on, the frame rules that
hide, the eval snippets opt-outs use, and the rules whose opt-out is their opt-in and clicks: a
notice-only banner, answered with the button that accepts or acknowledges it. Then what changed.
"""

import json
import pathlib
import sys

COMPACT_KEYS = {"e": "exists", "v": "visible", "c": "waitForThenClick", "k": "click", "w": "waitFor",
                "wv": "waitForVisible", "h": "hide", "cc": "cookieContains"}
STEP_KEYS = ("detectCmp", "detectPopup", "optOut", "test")


def strip_comments(value):
    if isinstance(value, dict):
        return {k: strip_comments(v) for k, v in value.items() if k != "comment"}
    if isinstance(value, list):
        return [strip_comments(v) for v in value]
    return value


def decode_compact(path):
    """The compact set as {name: rule}, steps spelt out as in rules.json (encoding.ts in reverse)."""
    data = json.loads(path.read_text())
    strings = data["s"]

    def step(s):
        out = {}
        for key, value in s.items():
            if key in COMPACT_KEYS:
                out[COMPACT_KEYS[key]] = strings[value]
            elif key == "if":
                out[key] = step(value)
            elif key in ("then", "else", "any"):
                out[key] = [step(x) for x in value]
            else:
                out[key] = value
        return out

    rules = {}
    for r in data["r"]:
        rules[r[1]] = {"context": r[4], "urlPattern": r[3], "prehideSelectors": [strings[i] for i in r[5]],
                       **{k: [step(s) for s in r[6 + i]] for i, k in enumerate(STEP_KEYS)}}
    return data, rules


def walk(steps):
    for s in steps:
        yield s
        if "if" in s:
            yield from walk([s["if"]])
        for key in ("then", "else", "any"):
            yield from walk(s.get(key, []))


def clicks(steps):
    return [s for s in walk(steps) if "click" in s or "waitForThenClick" in s or "eval" in s]


def report(package):
    package = pathlib.Path(package)
    data, compact = decode_compact(package / "rules/compact-rules.json")
    full = {r["name"]: r for r in json.loads((package / "rules/rules.json").read_text())["autoconsent"]}
    mismatches = [n for n, r in full.items() for k in STEP_KEYS + ("prehideSelectors",)
                  if strip_comments(r.get(k, [])) != compact[n][k]]
    index = data["index"]
    frame = range(*index["frameRuleRange"])
    frame_names = [data["r"][i][1] for i in frame]
    hiding = [n for n in frame_names
              if any("hide" in s or "stylesheet" in s for k in STEP_KEYS for s in walk(compact[n][k]))]
    evals = sorted({s["eval"] for r in compact.values() for s in walk(r["optOut"]) if "eval" in s})
    notice = sorted(n for n, r in full.items()
                    if r.get("optOut") and strip_comments(r["optOut"]) == strip_comments(r.get("optIn"))
                    and clicks(r["optOut"]))
    print(f"== {package.parent.name}")
    print(f"rules {len(compact)}, compact = rules.json: {not mismatches and set(compact) == set(full)}")
    print(f"generic {index['genericRuleRange']}, frame {index['frameRuleRange']} ({len(frame)}), "
          f"specific {index['specificRuleRange']}")
    print(f"frame rules that hide: {hiding}")
    print(f"opt-out eval snippets ({len(evals)}): {', '.join(evals)}")
    print(f"opt-out = opt-in and clicks: {len(notice)}, "
          f"{sum(1 for n in notice if not full[n].get('runContext', {}).get('urlPattern'))} of them generic")
    return compact, full, set(notice)


def main(old, new):
    old_compact, _, old_notice = report(old)
    new_compact, new_full, new_notice = report(new)
    added = sorted(set(new_compact) - set(old_compact))
    removed = sorted(set(old_compact) - set(new_compact))
    changed = sorted(n for n in set(new_compact) & set(old_compact) if new_compact[n] != old_compact[n])
    print(f"== change: {len(added)} added, {len(removed)} removed, {len(changed)} changed")
    print(f"opt-out = opt-in and clicks, new: {len(new_notice - old_notice)}")
    for name in sorted(new_notice - old_notice):
        targets = []
        for s in clicks(new_full[name]["optOut"]):
            targets.append(s.get("eval") or s.get("waitForThenClick") or s.get("click"))
        print(f"  {name}: {' ; '.join(map(str, targets))[:160]}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
