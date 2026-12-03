"""Round 6's name check: round 1's checker plus each language's own dictionary.

    python3 -I docs/design/2026-12-03-name-round6-familiar-words/check-familiar.py \
        docs/design/2026-12-03-name-round6-familiar-words/forms.json > names.tsv
    python3 -I .../check-familiar.py forms.json caravan gondola   # only these names

It runs round 1's `check-names.py` unchanged (imported from its folder) for the store,
GitHub, pages.dev and English Wiktionary columns, and adds two:

- gh_top: the three most-starred GitHub repositories with the name in their name, with
  their stars. An organisation's repository shows as `org/repo`; a person's shows as
  `repo (a user's)`, so no person's login is written down.
- own_dictionaries: what each language's own Wiktionary (tr.wiktionary.org,
  de.wiktionary.org and so on) says the word means in that language, under the form that
  language writes (`forms.json`): up to six senses, shortened, with labels such as
  "(Brasil)" kept in brackets. "no entry" means that Wiktionary has no page for the form.

`forms.json` maps each name to its form in the twelve languages; the English Wiktionary
column looks up the name and every form that differs from it. The Chinese forms are
written in traditional characters, the titles zh.wiktionary keeps its entries under.

It reads public pages only and registers nothing. Needs `gh` signed in and the network.
"""

import importlib.util
import json
import pathlib
import re
import sys
import time
import urllib.parse

HERE = pathlib.Path(__file__).resolve().parent
ROUND1 = HERE.parent / "2026-11-21-name-and-icon" / "check-names.py"

spec = importlib.util.spec_from_file_location("check_names", ROUND1)
cn = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cn)

# Where each wiki's own-language section starts, where the next language starts,
# and how a sense line looks.
WIKIS = {
    "tr": (r"==\s*Türkçe\s*==", r"\n==[^=]", "hash"),
    "de": (r"\{\{Sprache\|Deutsch\}\}", r"\n==[^=]", "de"),
    "fr": (r"\{\{langue\|fr\}\}", r"\n==[^=]", "hash"),
    "es": (r"\{\{lengua\|es\}\}", r"\n==[^=]", "es"),
    "it": (r"\{\{-it-\}\}", r"\n==[^=]", "hash"),
    "pt": (r"\{\{-pt-\}\}", r"\n=[^=]", "hash"),
    "nl": (r"\{\{=nld=\}\}", r"\n\{\{=[a-z]{3}=\}\}", "hash"),
    "ru": (r"\{\{-ru-\}\}", r"\n=[^=]", "ru"),
    "ja": (r"==\s*(?:日本語|\{\{L\|ja\}\}|\{\{ja\}\})\s*==", r"\n==[^=]", "hash"),
    "ko": (r"==\s*한국어\s*==", r"\n==[^=]", "hash"),
    "zh": (r"==\s*(?:漢語|汉语|中文|\{\{zh\}\}|\{\{L\|zh\}\})\s*==", r"\n==[^=]", "hash"),
}
SENSE = {
    "hash": re.compile(r"^#[ \t]*(?![#:*])(.+)$", re.M),
    "ru": re.compile(r"^#[ \t]*(?![#:*])(.+)$", re.M),
    "es": re.compile(r"^;\d+[^:\n]*:[ \t]*(.+)$", re.M),
    "de": re.compile(r"^:\[\d+[a-z]?\][ \t]*(.+)$", re.M),
}


def unwiki(text):
    """Wikitext to a short plain line: a template becomes its last positional argument."""
    text = re.sub(r"<ref[^>]*/>|<ref.*?</ref>", "", text, flags=re.S)
    for _ in range(6):  # innermost templates first
        def template(m):
            args = [a.strip() for a in m.group(1).split("|")[1:] if "=" not in a and a.strip()]
            return f"({args[-1]})" if args else ""
        text, n = re.subn(r"\{\{([^{}]*)\}\}", template, text)
        if not n:
            break
    text = re.sub(r"\[\[(?:[^\]|]*\|)?([^\]]*)\]\]", r"\1", text)
    text = re.sub(r"'{2,}|<[^>]+>", "", text)
    text = re.sub(r"\s+", " ", text).strip()
    return text if len(text) <= 60 else text[:57] + "..."


def own_dictionary(lang, word):
    host, (start, end, kind) = f"https://{lang}.wiktionary.org", WIKIS[lang]
    q = urllib.parse.urlencode({"action": "parse", "page": word, "prop": "wikitext", "format": "json",
                                "formatversion": 2, "redirects": 1})
    for wait in (15, 30, 60, 0):  # the wikis answer 429 to quick runs; back off and retry
        status, body = cn.get(f"{host}/w/api.php?{q}", cn.WIKI_UA)
        time.sleep(3)
        if status != 429 or not wait:
            break
        time.sleep(wait)
    if status != 200:
        return f"{word} [{lang}] HTTP {status}"
    page = json.loads(body)
    if "parse" not in page:
        return f"{word} [{lang}] no entry"
    text = page["parse"]["wikitext"]
    m = re.search(start, text)
    if not m:
        return f"{word} [{lang}] no {lang} section"
    section = text[m.end():]
    e = re.search(end, section)
    section = section[: e.start()] if e else section
    if kind == "de":  # senses sit in the {{Bedeutungen}} blocks
        section = "\n".join(b.split("\n{{")[0] for b in section.split("{{Bedeutungen}}")[1:])
    if kind == "ru":  # senses sit under ==== Значение ====; synonyms below use "#" too
        section = "\n".join(re.split(r"\n====", b)[0] for b in re.split(r"====\s*Значение\s*====", section)[1:])
    senses = [unwiki(s) for s in SENSE[kind].findall(section)]
    senses = [s for s in senses if s.strip("—- ")][:6]
    return f"{word} [{lang}] " + ("; ".join(senses) if senses else "entry, no sense found")


def gh_top(name):
    q = urllib.parse.quote(f"{name} in:name")
    code, body, _ = cn.gh(f"search/repositories?q={q}&sort=stars&order=desc&per_page=3")
    time.sleep(2.5)
    if code != 0:
        return "unknown"
    out = []
    for r in json.loads(body).get("items", []):
        owner = r["owner"]
        label = f"{owner['login']}/{r['name']}" if owner.get("type") == "Organization" else f"{r['name']} (a user's)"
        out.append(f"{label} {r['stargazers_count']}★")
    return "; ".join(out) or "none"


def main(forms_path, only):
    forms = json.loads(pathlib.Path(forms_path).read_text(encoding="utf-8"))
    names = only or list(forms)
    print(f"# checked {time.strftime('%Y-%m-%d')}")
    print("\t".join(["name", "tv_store", "ios_store", "other_stores", "gh_login", "gh_login_browser",
                     "gh_repos", "gh_top", "pages_dev", "wiktionary", "own_dictionaries"]))
    for name in names:
        local = forms.get(name, {})
        extra = list(dict.fromkeys(f for f in local.values() if f.lower() != name))
        row = [
            name, cn.tv_store(name), cn.ios_store(name), cn.other_stores(name), cn.gh_login(name),
            cn.gh_login(f"{name}-browser"), cn.gh_repos(name), gh_top(name), cn.pages_dev(name),
            cn.wiktionary([name, *extra]),
            " | ".join(own_dictionary(lang, form) for lang, form in local.items() if lang in WIKIS),
        ]
        print("\t".join(row), flush=True)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2:])
