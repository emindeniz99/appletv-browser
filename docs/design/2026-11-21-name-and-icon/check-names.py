"""Looks up name candidates where a clash would show: the App Store and GitHub.

    python3 -I docs/design/2026-11-21-name-and-icon/check-names.py sofa divan tenfoot > names.tsv

For each name, one tab-separated row:
- tv_store: App Store search on the web, Apple TV apps (US store): the result titles whose
  words include the name, and how many results came back.
- ios_store: the iTunes Search API, iPhone and iPad apps, US and Turkish stores: titles
  whose words include the name.
- gh_login, gh_login_browser: `gh api users/<login>` for `<name>` and `<name>-browser`
  ("free" on a 404, else the account type). A free login can become an organisation
  and with it `<login>.github.io`.
- gh_repos: GitHub repositories with the name in their name (search count).
- pages_dev: whether `<name>.pages.dev` answers with a site (Cloudflare Pages names are
  global; "none" means no project answered, not that the name can be had).

It reads public pages only and registers nothing. Needs `gh` signed in (for the API's
rate limit) and the network. Results change over time; the date is in the output.
"""

import datetime
import html
import json
import re
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko)"


def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, ""
    except (urllib.error.URLError, TimeoutError):
        return 0, ""


def has_word(title, name):
    return re.search(rf"(?<![a-z]){re.escape(name.lower())}(?![a-z])", title.lower()) is not None


def shown(title):
    """A title that names a website is not written out (AGENTS.md: no obscure site names)."""
    return "(a title naming a website)" if re.search(r"\w\.[a-z]{2,}\b", title.lower()) else title


def tv_store(name):
    status, page = get(f"https://apps.apple.com/us/tv/search?term={urllib.parse.quote(name)}")
    titles = [html.unescape(t) for t in re.findall(r'aria-label="([^"]+)" href="https://apps\.apple\.com/us/app/[^"]*platform=tv"', page)]
    hits = [shown(t) for t in titles if has_word(t, name)]
    return f"{len(titles)} results; " + ("; ".join(hits[:4]) if hits else "none with the word") if status == 200 else f"HTTP {status}"


def ios_store(name):
    hits = []
    for country in ("us", "tr"):
        q = urllib.parse.urlencode({"term": name, "media": "software", "entity": "software", "country": country, "limit": 50})
        status, body = get(f"https://itunes.apple.com/search?{q}")
        if status != 200:
            hits.append(f"{country}: HTTP {status}")
            continue
        for r in json.loads(body).get("results", []):
            t = r.get("trackName", "")
            if has_word(t, name) and shown(t) not in hits:
                hits.append(shown(t))
    return "; ".join(hits[:5]) if hits else "none with the word"


def gh(path):
    out = subprocess.run(["gh", "api", path], capture_output=True, text=True)
    return out.returncode, out.stdout, out.stderr


def gh_login(login):
    code, body, err = gh(f"users/{login}")
    if code == 0:
        return json.loads(body).get("type", "taken").lower()
    return "free" if "404" in err else "unknown"


def gh_repos(name):
    code, body, _ = gh(f"search/repositories?q={urllib.parse.quote(name)}+in:name&per_page=1")
    time.sleep(2.5)  # the search API allows 30 requests a minute
    return str(json.loads(body).get("total_count")) if code == 0 else "unknown"


def pages_dev(name):
    status, _ = get(f"https://{name}.pages.dev/")
    return "none" if status == 0 or status == 404 else f"site (HTTP {status})"


def main(names):
    print(f"# checked {datetime.date.today().isoformat()}")
    print("\t".join(["name", "tv_store", "ios_store", "gh_login", "gh_login_browser", "gh_repos", "pages_dev"]))
    for raw in names:
        name = raw.lower()
        row = [name, tv_store(name), ios_store(name), gh_login(name), gh_login(f"{name}-browser"), gh_repos(name), pages_dev(name)]
        print("\t".join(row), flush=True)


if __name__ == "__main__":
    main(sys.argv[1:])
