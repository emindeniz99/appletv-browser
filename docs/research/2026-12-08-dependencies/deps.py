"""Every pinned dependency of this repository, and with `check` the newest release of each.

    python -I docs/research/2026-12-08-dependencies/deps.py list              (no network)
    python -I docs/research/2026-12-08-dependencies/deps.py check [--today YYYY-MM-DD] [--days N]

`list` reads the pins from the files that hold them: mise.toml's [tools], .xcode-version,
.python-version, the workflows' `uses:` lines and the mise version they pass, every Package.swift
and Package.resolved, every package.json and bun.lock, the PEP 723 headers of the Python scripts
and their `*.py.lock` files, and the vendored files named in VENDORED below. A README under
Vendor/ or Browser/Resources/ that VENDORED does not name is listed as `unlisted`, so a library
vendored later shows up here instead of being missed.

`check` asks each package's own registry (npm, PyPI, GitHub releases, GitLab, xcodereleases.com,
endoflife.date) for its newest stable release and when it came out, applies the repository's rule
that a release waits seven days before it is pinned (AGENTS.md; `--days` shortens or lengthens the
wait for one round the owner chose), and asks OSV, and for a package
released on GitHub its repository's own advisories, which of them cover each pinned version. It
reads, never installs, and changes no file.

Nothing from a registry is run: versions and dates are compared as text and numbers.
"""

import argparse
import concurrent.futures
import dataclasses
import datetime
import json
import pathlib
import re
import subprocess
import sys
import tomllib
import urllib.parse
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[3]
WAIT = datetime.timedelta(days=7)

# Tools mise installs, by the name mise.toml gives them: where their releases are and the tag prefix.
MISE_TOOLS = {"bun": "gh:oven-sh/bun@bun-v", "uv": "gh:astral-sh/uv@"}

# A package that moved: the address the manifests name on purpose (docs/SOURCES.md) to the
# repository that now publishes it.
MOVED = {"gumob/punycodeswift": "futamura/PunycodeSwift"}

# Vendored code, by the file that records its version: (file, name, where to look it up, pattern
# whose first group is the pinned version). A README listed with no entries is covered elsewhere.
VENDORED = [
    ("Vendor/SafariConverterLib/README.md", "SafariConverterLib", "gh:AdguardTeam/SafariConverterLib@v",
     r"\(tag v(\d+\.\d+\.\d+)\)"),
    ("Vendor/pdfjs/README.md", None, None, None),  # pdfjs-dist, from Vendor/pdfjs/package.json
    ("Browser/Resources/AdGuard/README.md", "@adguard/scriptlets", "npm:@adguard/scriptlets",
     r"`@adguard/scriptlets`\]\([^)]*\)\s+(\d+\.\d+\.\d+)"),
    ("Browser/Resources/AdGuard/README.md", "@adguard/extended-css", "npm:@adguard/extended-css",
     r"`@adguard/extended-css`\]\([^)]*\)\s+(\d+\.\d+\.\d+)"),
    ("Browser/Resources/Autoconsent/README.md", "@duckduckgo/autoconsent", "npm:@duckduckgo/autoconsent",
     r"`@duckduckgo/autoconsent`\]\([^)]*\)\s+(\d+\.\d+\.\d+)"),
    ("Browser/Resources/Readability/README.md", "@mozilla/readability", "npm:@mozilla/readability",
     r"`@mozilla/readability`\]\([^)]*\)\s+(\d+\.\d+\.\d+)"),
    ("Browser/Resources/Userscripts/README.md", "PopupBlocker", "gh:AdguardTeam/PopupBlocker@v",
     r"tag `v(\d+\.\d+\.\d+)`"),
    ("Browser/Resources/ClearURLs/README.md", "ClearURLs rules", "gitlab:ClearURLs/rules@master",
     r"at commit `([0-9a-f]{7})"),
    ("Packages/BrowserCore/Package.swift", "tweetnacl", "npm:tweetnacl", r"tweetnacl-js (\d+\.\d+\.\d+)"),
    ("Browser/UI/UserscriptInstallView.swift", "AdGuard Extra (fetched on install)",
     "userscript:https://userscripts.adtidy.org/release/adguard-extra/1.0/adguard-extra.user.js",
     r'reviewedVersion: "([^"]+)"'),
]


@dataclasses.dataclass
class Dep:
    kind: str
    name: str
    pinned: str
    source: str | None
    where: list[str] = dataclasses.field(default_factory=list)
    direct: bool = True


def files(root, pattern):
    """Tracked files matching a git pathspec, so build folders and node_modules never count."""
    out = subprocess.run(["git", "-C", str(root), "ls-files", "--", pattern],
                         capture_output=True, text=True, check=True).stdout
    return sorted(root / line for line in out.splitlines() if line)


def rel(root, path):
    return str(path.relative_to(root))


def collect(root):
    deps = []
    add = deps.append

    mise = root / "mise.toml"
    if mise.exists():
        for name, version in tomllib.loads(mise.read_text())["tools"].items():
            add(Dep("tool", name, str(version), MISE_TOOLS.get(name), ["mise.toml"]))
    if (root / ".xcode-version").exists():
        add(Dep("tool", "Xcode", (root / ".xcode-version").read_text().strip(), "xcode", [".xcode-version"]))
    if (root / ".python-version").exists():
        version = (root / ".python-version").read_text().strip()
        add(Dep("tool", "Python", version, "python:" + ".".join(version.split(".")[:2]), [".python-version"]))

    for wf in files(root, ".github/workflows/*.yml"):
        text = wf.read_text()
        for owner_repo, tag in re.findall(r"uses:\s*([\w.-]+/[\w.-]+)[^@\s]*@[0-9a-f]{40}\s*#\s*(\S+)", text):
            add(Dep("action", owner_repo, tag.lstrip("v"), f"gh:{owner_repo}@v", [rel(root, wf)]))
        for version in re.findall(r"mise-action@.*\n\s*with:\s*\n\s*version:\s*(\S+)", text):
            add(Dep("tool", "mise (CI)", version, "gh:jdx/mise@v", [rel(root, wf)]))
        for runner in re.findall(r"runs-on:\s*(\S+)", text):
            add(Dep("runner", runner, "-", None, [rel(root, wf)]))

    for manifest in files(root, "*Package.swift"):
        for url, version in re.findall(r'\.package\(\s*url:\s*"([^"]+)",\s*exact:\s*"([^"]+)"', manifest.read_text()):
            add(Dep("swiftpm", github_path(url), version, github_source(url), [rel(root, manifest)]))
    for resolved in files(root, "*Package.resolved"):
        for pin in json.loads(resolved.read_text())["pins"]:
            url, version = pin["location"], pin["state"].get("version") or pin["state"]["revision"][:7]
            add(Dep("swiftpm", github_path(url), version, github_source(url), [rel(root, resolved)]))

    for package in files(root, "*package.json"):
        data = json.loads(package.read_text())
        for section in ("dependencies", "devDependencies"):
            for name, version in data.get(section, {}).items():
                add(Dep("npm", name, version, f"npm:{name}", [rel(root, package)]))
    for lock in files(root, "*bun.lock"):
        for name, version in re.findall(r'^    "[^"]+": \["((?:@[^/"]+/)?[^@"]+)@([^"]+)"', lock.read_text(), re.M):
            add(Dep("npm", name, version, f"npm:{name}", [rel(root, lock)], direct=False))

    for script in files(root, "*.py"):
        header = re.search(r"^# /// script\n(.*?)^# ///$", script.read_text(), re.M | re.S)
        if header:
            body = "\n".join(line[2:] for line in header.group(1).splitlines())
            for spec in tomllib.loads(body).get("dependencies", []):
                name, version = re.match(r"([A-Za-z0-9_.-]+)\s*(.*)", spec).groups()
                version = version.removeprefix("==")  # an exact pin is the lock's version: one row
                add(Dep("pypi", name.lower(), version or "*", f"pypi:{name.lower()}", [rel(root, script)]))
    for lock in files(root, "*.py.lock"):
        for package in tomllib.loads(lock.read_text()).get("package", []):
            add(Dep("pypi", package["name"], package["version"], f"pypi:{package['name']}",
                    [rel(root, lock)], direct=False))

    named = set()
    for path, name, source, pattern in VENDORED:
        named.add(path)
        if name is None or not (root / path).exists():
            continue
        found = re.search(pattern, (root / path).read_text())
        add(Dep("vendored", name, found.group(1) if found else "?", source, [path]))
    for readme in files(root, "Vendor/*/README.md") + files(root, "Browser/Resources/*/README.md"):
        if rel(root, readme) not in named:
            add(Dep("unlisted", rel(root, readme), "?", None, [rel(root, readme)]))
    return merge(deps)


def merge(deps):
    """One row per package and pinned version, naming every file that pins it there. A package that
    a manifest names directly stays direct even when a lock lists it too."""
    rows = {}
    for dep in deps:
        key = (dep.kind, dep.name.lower(), dep.pinned)
        if key in rows:
            row = rows[key]
            row.where += [w for w in dep.where if w not in row.where]
            row.direct = row.direct or dep.direct
        else:
            rows[key] = dep
    # An exact pin in package.json and the same version in bun.lock are one row; a range is its own.
    return sorted(rows.values(), key=lambda d: (d.kind, not d.direct, d.name.lower()))


def github_path(url):
    return re.sub(r"\.git$", "", urllib.parse.urlparse(url).path.strip("/"))


def github_source(url):
    path = github_path(url)
    return f"gh:{MOVED.get(path.lower(), path)}@"


# Looking up releases. Each returns a list of (version, published datetime or None, stable).

def get_json(url, data=None):
    request = urllib.request.Request(url, data=data, headers={
        "User-Agent": "deps-check", "Content-Type": "application/json"})
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.load(response)


def parse_time(text):
    return datetime.datetime.fromisoformat(text.replace("Z", "+00:00"))


def releases_npm(name):
    data = get_json("https://registry.npmjs.org/" + name.replace("/", "%2F"))
    times = data.get("time", {})
    return [(v, parse_time(times[v]) if v in times else None, "-" not in v) for v in data.get("versions", {})]


def releases_pypi(name):
    data = get_json(f"https://pypi.org/pypi/{name}/json")
    out = []
    for version, uploads in data["releases"].items():
        if uploads and not all(u.get("yanked") for u in uploads):
            first = min(parse_time(u["upload_time_iso_8601"]) for u in uploads)
            out.append((version, first, not re.search(r"[a-z]", version)))
    return out


def releases_github(spec):
    repo, prefix = spec.split("@", 1)
    raw = subprocess.run(["gh", "api", "--paginate", f"repos/{repo}/releases?per_page=100",
                          "--jq", ".[] | [.tag_name, .published_at, .prerelease] | @tsv"],
                         capture_output=True, text=True, check=True).stdout
    out = []
    for line in raw.splitlines():
        tag, published, prerelease = line.split("\t")
        version = tag[len(prefix):] if tag.startswith(prefix) else ""
        version = version.removeprefix("v") if not prefix else version  # SwiftPM tags come both ways
        if re.match(r"\d", version):
            out.append((version, parse_time(published), prerelease == "false" and "-" not in version))
    return out


def releases_gitlab(spec):
    project, branch = spec.split("@", 1)
    commits = get_json(f"https://gitlab.com/api/v4/projects/{urllib.parse.quote(project, safe='')}"
                       f"/repository/commits?ref_name={branch}&per_page=1")
    return [(c["short_id"], parse_time(c["committed_date"]), True) for c in commits]


def releases_xcode(_):
    out = []
    for entry in get_json("https://xcodereleases.com/data.json"):
        release, day = entry["version"]["release"], entry["date"]
        when = datetime.datetime(day["year"], day["month"], day["day"], tzinfo=datetime.UTC)
        out.append((entry["version"]["number"], when, release.get("release") is True))
    return out


def releases_python(cycle):
    for entry in get_json("https://endoflife.date/api/python.json"):
        if entry["cycle"] == cycle:
            when = datetime.datetime.fromisoformat(entry["latestReleaseDate"]).replace(tzinfo=datetime.UTC)
            return [(entry["latest"], when, True)]
    return []


def releases_userscript(url):
    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "deps-check"}), timeout=60) as r:
        modified = r.headers.get("Last-Modified")
        head = r.read(4096).decode("utf-8", "replace")
    version = re.search(r"//\s*@version\s+(\S+)", head)
    when = datetime.datetime.strptime(modified, "%a, %d %b %Y %H:%M:%S %Z").replace(tzinfo=datetime.UTC) if modified else None
    return [(version.group(1) if version else "?", when, True)]


LOOKUPS = {"npm": releases_npm, "pypi": releases_pypi, "gh": releases_github, "gitlab": releases_gitlab,
           "xcode": releases_xcode, "python": releases_python, "userscript": releases_userscript}


def version_key(version):
    return tuple(int(n) for n in re.findall(r"\d+", version))


def waits_until(release, wait=WAIT):
    """When a release passes the seven-day rule, as text; an undated one never does by itself."""
    return f"{release[1] + wait:%Y-%m-%d %H:%M}Z" if release[1] else "a date it does not carry (check by hand)"


def verdict(pinned, releases, now, wait=WAIT):
    """The newest stable release, the newest one at least seven days old, and what that means for
    the pin. A release with no date never counts as old enough."""
    stable = [r for r in releases if r[2]]
    if not stable:
        return None, None, "no stable release found"
    if all(re.fullmatch(r"[0-9a-f]{7,40}", r[0]) for r in stable):  # commits: newest by date
        newest = max(stable, key=lambda r: r[1] or datetime.datetime.min.replace(tzinfo=datetime.UTC))
        eligible = newest if newest[1] and newest[1] <= now - wait else None
        if newest[0].startswith(pinned) or pinned.startswith(newest[0]):
            return newest, eligible, "current"
        return newest, eligible, "behind" if eligible else f"behind; newest waits until {waits_until(newest, wait)}"
    newest = max(stable, key=lambda r: version_key(r[0]))
    old_enough = [r for r in stable if r[1] and r[1] <= now - wait]
    eligible = max(old_enough, key=lambda r: version_key(r[0])) if old_enough else None
    exact = re.fullmatch(r"[\d.]+", pinned)
    if not exact:
        return newest, eligible, "range"
    if version_key(newest[0]) <= version_key(pinned):
        return newest, eligible, "current"
    if eligible and version_key(eligible[0]) > version_key(pinned):
        if eligible[0] == newest[0]:
            return newest, eligible, "behind"
        return newest, eligible, f"behind; {eligible[0]} can be taken, {newest[0]} waits until {waits_until(newest, wait)}"
    return newest, eligible, f"newer release waits until {waits_until(newest, wait)}"


OSV_ECOSYSTEM = {"npm": "npm", "pypi": "PyPI", "action": "GitHub Actions", "swiftpm": "SwiftURL"}


def osv_package(dep):
    """OSV's ecosystem and name for a row, or None: by kind, and a vendored npm package as npm."""
    if dep.kind == "vendored" and dep.source and dep.source.startswith("npm:"):
        return "npm", dep.source[4:]
    if dep.kind == "swiftpm":
        return "SwiftURL", "github.com/" + dep.name
    if dep.kind in OSV_ECOSYSTEM:
        return OSV_ECOSYSTEM[dep.kind], dep.name
    return None


def advisories(deps):
    """OSV's advisories for each pinned version, by row; one batch request."""
    queries, rows = [], []
    for dep in deps:
        package = osv_package(dep)
        if package and re.fullmatch(r"[\d.]+", dep.pinned):
            ecosystem, name = package
            queries.append({"package": {"ecosystem": ecosystem, "name": name}, "version": dep.pinned})
            rows.append(dep)
    if not queries:
        return {}
    result = get_json("https://api.osv.dev/v1/querybatch", json.dumps({"queries": queries}).encode())
    return {id(dep): [v["id"] for v in r.get("vulns", [])] for dep, r in zip(rows, result["results"])}


def in_range(version, text):
    """Whether a version is in a GitHub advisory's vulnerable range (">= 1.3.14, < 1.4.5",
    "<= 2026.9.18", "v2026.9.6"); None when a part has another form, to be read by hand."""
    key = version_key(version)
    for part in text.split(","):
        found = re.fullmatch(r"\s*(>=|<=|>|<|=)?\s*v?(\d+(?:\.\d+)*)\s*", part)
        if not found:
            return None
        bound = version_key(found.group(2))
        op = found.group(1) or "="
        if not {"<": key < bound, "<=": key <= bound, ">": key > bound, ">=": key >= bound, "=": key == bound}[op]:
            return False
    return True


def repo_advisories(dep):
    """The advisories a GitHub repository published for the pinned version. OSV does not carry all
    of them: on 2026-12-08 it had none of uv's, mise's or Bun's. A trailing ? marks a range that
    in_range could not read."""
    repo = dep.source[3:].split("@")[0]
    raw = subprocess.run(["gh", "api", f"repos/{repo}/security-advisories?per_page=100"],
                         capture_output=True, text=True, check=True).stdout
    return [hit for hit in (advisory_hit(a, repo, dep.pinned) for a in json.loads(raw)) if hit]


def advisory_hit(advisory, repo, version):
    """The advisory's id when it covers this version of the repository's own package (one advisory
    can name a sibling package too); with a ? when a range could not be read; else None. Some
    advisories give only a lower bound and put the fix in patched_versions, which bounds it."""
    results = []
    for vuln in advisory.get("vulnerabilities") or []:
        package = ((vuln.get("package") or {}).get("name") or "").lower()
        if package and not package.endswith(repo.split("/")[-1].lower()):
            continue
        result = in_range(version, vuln.get("vulnerable_version_range") or "")
        fixed = re.search(r"\d+(?:\.\d+)*", vuln.get("patched_versions") or "")
        if result and fixed and version_key(version) >= version_key(fixed.group(0)):
            result = False
        results.append(result)
    if True in results:
        return advisory["ghsa_id"]
    if None in results:
        return advisory["ghsa_id"] + "?"
    return None


def check(deps, now, wait=WAIT):
    def one(dep):
        if not dep.source:
            return dep, None, None, "not looked up", None
        kind, _, spec = dep.source.partition(":")
        repo_hits = None
        if kind == "gh" and re.fullmatch(r"[\d.]+", dep.pinned):
            try:
                repo_hits = repo_advisories(dep)
            except subprocess.CalledProcessError as error:
                repo_hits = [f"repository advisories not read: {error.stderr.strip()}"]
        for _ in range(3):  # registries and gh fail now and then under eight lookups at once
            try:
                return dep, *verdict(dep.pinned, LOOKUPS[kind](spec), now, wait), repo_hits
            except Exception as error:  # a registry that fails is a row to check by hand, not a crash
                failure = getattr(error, "stderr", None) or error
        return dep, None, None, f"lookup failed: {str(failure).strip()}", repo_hits
    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        results = list(pool.map(one, deps))
    try:
        found = advisories(deps)
    except Exception as error:
        print(f"OSV query failed: {error}", file=sys.stderr)
        found = {}
    rows = []
    for dep, newest, eligible, status, repo_hits in results:
        vulns = found.get(id(dep))
        if repo_hits is not None:
            vulns = sorted(set(vulns or []) | set(repo_hits))
        rows.append((dep, newest, eligible, status, vulns))
    return rows


def show_release(release):
    if not release:
        return "-"
    return f"{release[0]} ({release[1]:%Y-%m-%d})" if release[1] else release[0]


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("command", choices=["list", "check"])
    parser.add_argument("--root", type=pathlib.Path, default=ROOT)
    parser.add_argument("--today", help="YYYY-MM-DD; the day the seven-day rule is applied on (default: now)")
    parser.add_argument("--direct", action="store_true", help="leave out packages only a lock file lists")
    parser.add_argument("--days", type=int, default=WAIT.days,
                        help="how old a release must be to count (default: 7, the rule in AGENTS.md)")
    args = parser.parse_args(argv)
    deps = collect(args.root.resolve())
    if args.direct:
        deps = [d for d in deps if d.direct]
    if args.command == "list":
        for d in deps:
            print("\t".join([d.kind, d.name, d.pinned, "direct" if d.direct else "lock", ", ".join(d.where)]))
        return 1 if any(d.kind == "unlisted" for d in deps) else 0
    now = (datetime.datetime.fromisoformat(args.today).replace(tzinfo=datetime.UTC) if args.today
           else datetime.datetime.now(datetime.UTC))
    print(f"| Kind | Name | Pinned | Newest | Newest {args.days}+ days old | Status | Advisories | Where |")
    print("| --- | --- | --- | --- | --- | --- | --- | --- |")
    for dep, newest, eligible, status, vulns in check(deps, now, datetime.timedelta(days=args.days)):
        where = ", ".join(dep.where) + ("" if dep.direct else " (lock only)")
        print(f"| {dep.kind} | {dep.name} | {dep.pinned} | {show_release(newest)} | {show_release(eligible)} "
              f"| {status} | {', '.join(vulns) if vulns else ('none' if vulns is not None else '-')} | {where} |")
    return 0


if __name__ == "__main__":
    sys.exit(main())
