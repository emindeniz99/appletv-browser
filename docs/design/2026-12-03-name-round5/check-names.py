"""Round 5's name check: round 1's look-ups, and what a project's name needs on top of them.

    python3 -I docs/design/2026-12-03-name-round5/check-names.py paseo tabi:旅 dira:дыра > names.tsv

It loads round 1's script (docs/design/2026-11-21-name-and-icon/check-names.py) for the
iPhone and iPad stores, the GitHub logins and Wiktionary, and adds, for each name:
- words: the name and the other words looked up with it, as typed.
- tv_stores: the App Store's Apple TV search on the web in all twelve storefronts (rounds 1
  and 2 looked at the US one only): the titles whose words include the name.
- gh_login_joined: `gh api users/<name>browser`, beside round 1's `<name>` and
  `<name>-browser`.
- gh_repos: how many repositories carry the name in their name, and those with 500 stars
  or more that have it as a whole word, the ones a search for the project lands on first,
  each with its own description and without its owner's login.
- pages_dev_browser: whether `<name>-browser.pages.dev` answers, beside `<name>.pages.dev`.
- rdap: whether a registry has a record for `<name>.app`, `<name>.dev` and `<name>.tv`
  ("taken" on a record, "no record" on a 404). No record is not proof the name can be had:
  registries hold names back and price some high.
- wikipedia: what English Wikipedia files under the name: the words in brackets of each
  title "<Name> (...)", so "debit card", "software", never a person's name.
- tdk: the first senses in the Turkish Language Association's dictionary, and the language
  it says the word came from.
- wordlist: whether the name is in this Mac's /usr/share/dict/words, a rough sign that an
  English speech recogniser knows the word.
- wiktionary_other: the first sense English Wiktionary gives in languages outside the
  twelve (Swahili, Hausa, Latin), since a name like "safari" comes from one of those.
- mac_store: the Mac App Store (US), which round 1's search of iPhone and iPad apps leaves
  out: the titles whose words include the name.

Words after the name, separated by colons, go to Wiktionary too, as in round 1: the name in
another script, or a word it could be taken for. A name typed with its accents (`temaşa`)
is looked up in the dictionaries as typed and everywhere else without them (`temasa`).
A `!` at the end (`sinan!`) says the word is also a person's name: the store columns then
count the titles and do not list them, since such titles name people (AGENTS.md, Privacy).

`--column <column> <names.tsv> [<name> ...]` reads a finished file and prints it with that
one column looked up again, for the names given or for every row.

It reads public pages only and registers nothing. Needs `gh` signed in and the network.
Results change over time; the date is in the output.
"""

import concurrent.futures
import datetime
import importlib.util
import json
import pathlib
import re
import sys
import time
import unicodedata
import urllib.parse

sys.dont_write_bytecode = True  # loading round 1's script would leave a __pycache__ folder beside it
HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("round1", HERE.parent / "2026-11-21-name-and-icon" / "check-names.py")
round1 = importlib.util.module_from_spec(spec)
spec.loader.exec_module(round1)

TV_STORES = ("us", "tr", "de", "fr", "es", "it", "br", "jp", "nl", "kr", "cn", "ru")
RDAP = {"app": "https://pubapi.registry.google/rdap/", "dev": "https://pubapi.registry.google/rdap/", "tv": "https://rdap.nic.tv/"}
WORDLIST = pathlib.Path("/usr/share/dict/words")
HEAD = [
    "name", "words", "ios_store", "other_stores", "tv_stores", "gh_login", "gh_login_browser", "gh_login_joined", "gh_repos",
    "pages_dev", "pages_dev_browser", "rdap", "wikipedia", "tdk", "wordlist", "wiktionary", "wiktionary_other", "mac_store",
]

PEOPLE = set()  # names that are also a person's name: their store titles are counted, not listed

fetch = round1.get


def get(url, ua=round1.UA):
    """Round 1's fetch, tried again when a site answers 429, too many requests: Wikipedia and Wiktionary do."""
    for wait in (0, 10, 30):
        time.sleep(wait)
        status, body = fetch(url, ua)
        if status != 429:
            break
    return status, body


def has_word(title, name):
    """Round 1's test, with the letters of every alphabet: "Alcor" is not in "Alcorão"."""
    return re.search(rf"(?<![^\W\d_]){re.escape(name.lower())}(?![^\W\d_])", title.lower()) is not None


round1.get = get  # so round 1's Wiktionary look-up waits too, and "no entry" means no entry
round1.has_word = has_word


def counted(name, hits, listed):
    if name in PEOPLE and hits:
        return f"{len(hits)} titles, not listed: they name people"
    return listed


def ios_store(name, words=None):
    return counted(name, round1.store_titles(name, ("us", "tr")), None) if name in PEOPLE else round1.ios_store(name)


def other_stores(name, words=None):
    return counted(name, round1.store_titles(name, round1.STORES), None) if name in PEOPLE else round1.other_stores(name)


def tv_stores(name, words=None):
    hits, results = {}, 0
    for country in TV_STORES:
        status, page = get(f"https://apps.apple.com/{country}/tv/search?term={urllib.parse.quote(name)}")
        time.sleep(1)
        if status != 200:
            hits.setdefault(f"HTTP {status}", []).append(country)
            continue
        found = re.findall(rf'aria-label="([^"]+)" href="https://apps\.apple\.com/{country}/app/[^"]*platform=tv"', page)
        results += len(found)
        for title in found:
            title = round1.html.unescape(title)
            if round1.has_word(title, name):
                hits.setdefault(round1.shown(title), []).append(country)
    if not hits:
        return f"none with the word in 12 stores ({results} results)"
    listed = [f"{t} ({', '.join(cs)})" for t, cs in sorted(hits.items(), key=lambda kv: -len(kv[1]))]
    return counted(name, hits, f"{len(hits)} titles; " + "; ".join(listed[:5]))


def gh_repos(name, words=None):
    q = urllib.parse.quote(name)
    code, body, _ = round1.gh(f"search/repositories?q={q}+in:name&sort=stars&order=desc&per_page=50")
    time.sleep(2.5)  # the search API allows 30 requests a minute
    if code != 0:
        return "unknown"
    found = json.loads(body)
    noted = [
        f"{r['name']} ({r['stargazers_count']} stars: {round1.plain(r.get('description') or 'no description')[:70]})"
        for r in found.get("items", [])
        if r["stargazers_count"] >= 500 and round1.has_word(r["name"], name)  # "tabi", not "tabix"
    ]
    return f"{found.get('total_count')}; " + ("; ".join(noted[:5]) if noted else "none with 500 stars")


def mac_store(name, words=None):
    q = urllib.parse.urlencode({"term": name, "media": "software", "entity": "macSoftware", "country": "us", "limit": 50})
    status, body = get(f"https://itunes.apple.com/search?{q}")
    time.sleep(3)  # the Search API allows about 20 requests a minute
    if status != 200:
        return f"HTTP {status}"
    hits = [round1.shown(r.get("trackName", "")) for r in json.loads(body).get("results", []) if round1.has_word(r.get("trackName", ""), name)]
    return counted(name, hits, "; ".join(hits[:5])) if hits else "none with the word"


def rdap(name, words=None):
    found = []
    for tld, server in RDAP.items():
        status, _ = get(f"{server}domain/{name}.{tld}")
        found.append(f".{tld} " + {200: "taken", 404: "no record"}.get(status, f"HTTP {status}"))
    return "; ".join(found)


def wikipedia(name, words=None):
    q = urllib.parse.urlencode({"action": "query", "list": "prefixsearch", "pssearch": f"{name.capitalize()} (", "pslimit": 20, "format": "json"})
    status, body = get(f"https://en.wikipedia.org/w/api.php?{q}", round1.WIKI_UA)
    time.sleep(1)
    if status != 200:
        return f"HTTP {status}"
    titled = re.compile(rf"{re.escape(name)} \(([^()]+)\)", re.I)  # the search is loose: "Etak (" also finds "ETA (...)"
    kinds = [kind(m.group(1)) for r in json.loads(body)["query"]["prefixsearch"] if (m := titled.fullmatch(r["title"]))]
    return "; ".join(dict.fromkeys(kinds)) if kinds else "no title with brackets"


def kind(bracket):
    """ "song" for "<artist> song": what the thing is, without who made it."""
    made = re.fullmatch(r"(.+) (song|album|EP|single|soundtrack|novel)", bracket)
    return made.group(2) if made and not made.group(1).isdigit() else bracket


def tdk(name, words):
    status, body = get(f"https://sozluk.gov.tr/gts?ara={urllib.parse.quote(words[0])}")
    if status != 200:
        return f"HTTP {status}"
    entries = json.loads(body)
    if not isinstance(entries, list):
        return "no entry"
    found = []
    for e in entries[:2]:
        senses = [round1.plain(a.get("anlam", "")) for a in e.get("anlamlarListe", [])[:2]]
        found.append(f"{e.get('madde')} ({e.get('lisan') or 'Turkish'}): " + "; ".join(senses))
    return " | ".join(found)


def wiktionary(name, words):
    time.sleep(1)
    return round1.wiktionary(words)


def wiktionary_other(name, words):
    """Where the word comes from when that is none of the twelve: Swahili, Hausa, Latin and so on."""
    found = []
    for word in words:
        status, body = get(f"https://en.wiktionary.org/api/rest_v1/page/definition/{urllib.parse.quote(word)}", round1.WIKI_UA)
        time.sleep(1)
        if status != 200:
            continue
        for lang, entries in json.loads(body).items():
            senses = [round1.plain(d.get("definition", "")) for e in entries for d in e.get("definitions", [])]
            senses = [x for x in senses if x]
            if lang not in round1.LANGUAGES and senses:
                found.append(f"{word} [{entries[0].get('language', lang)}] {senses[0][:60]}")
    return " | ".join(found[:20]) if found else "no entry in another language"


def wordlist(name, words=None, known=[]):
    if not known:
        known.extend(w.lower() for w in WORDLIST.read_text().split())
    return "yes" if name in known else "no"


def gh_login(suffix):
    return lambda name, words=None: round1.gh_login(name + suffix)


def pages_dev(suffix):
    return lambda name, words=None: round1.pages_dev(name + suffix)


COLUMNS = {
    "ios_store": ios_store, "other_stores": other_stores,
    "tv_stores": tv_stores, "gh_login": gh_login(""), "gh_login_browser": gh_login("-browser"), "gh_login_joined": gh_login("browser"),
    "gh_repos": gh_repos, "pages_dev": pages_dev(""), "pages_dev_browser": pages_dev("-browser"), "rdap": rdap,
    "wikipedia": wikipedia, "tdk": tdk, "wordlist": wordlist, "wiktionary": wiktionary, "wiktionary_other": wiktionary_other,
    "mac_store": mac_store,
}
SEARCH_API = ("ios_store", "other_stores")  # its limit sets the pace, so these two run beside the rest


def plain_letters(word):
    """The name as a login or an address spells it: lower case, accents dropped, dotless i dotted."""
    folded = unicodedata.normalize("NFKD", word.lower().replace("ı", "i"))
    return "".join(c for c in folded if c.isascii() and c.isalnum())


def refresh(column, path, only):
    lines = pathlib.Path(path).read_text().splitlines()
    head = lines[1].split("\t")
    at = head.index(column) if column in head else len(head)
    print(lines[0] if f"{column} " in lines[0] else f"{lines[0]}; {column} {datetime.date.today().isoformat()}")
    print("\t".join(head[:at] + [column] + head[at + 1:]))
    for line in lines[2:]:
        row = line.split("\t")
        if not only or row[0] in only:
            if row[1].endswith("!"):
                PEOPLE.add(row[0])
            row[at:at + 1] = [COLUMNS[column](row[0], row[1].rstrip("!").split(":"))]
        print("\t".join(row), flush=True)


def main(args):
    if args[:1] == ["--column"]:
        return refresh(args[1], args[2], args[3:])
    print(f"# checked {datetime.date.today().isoformat()}")
    print("\t".join(HEAD))
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        for raw in args:
            words = [w.lower() for w in raw.rstrip("!").split(":")]
            name = plain_letters(words[0])
            if raw.endswith("!"):
                PEOPLE.add(name)
            stores = pool.submit(lambda: {c: COLUMNS[c](name, words) for c in SEARCH_API})
            others = pool.submit(lambda: {c: COLUMNS[c](name, words) for c in HEAD[2:] if c not in SEARCH_API})
            found = {"name": name, "words": ":".join(words) + "!" * (name in PEOPLE), **stores.result(), **others.result()}
            print("\t".join(found[c] for c in HEAD), flush=True)


if __name__ == "__main__":
    main(sys.argv[1:])
