#!/usr/bin/env python3
"""Asks a media address for byte ranges the way WebKit's <video> does and the way the native
player's loader does, and says where the server's answers break what a loader relies on.

Usage:
  python3 -I probe.py URL [--profile webkit|loader|both] [--referer R] [--cookie C]
                          [--user-agent UA] [--seeks N] [--seed S] [--pattern] [--json]

Run it only against the test servers (scripts/test-server.py, hostile_server.py here) or public
sample media; never against a site's tokenised address, since every request may use the token
up. It prints one line per request: the profile, the range asked, the status, the headers that
matter and the problems found. Addresses are printed as host plus a hash of path and query,
never in full. Exit status 1 when any problem was found.

The two profiles (docs/research/2026-12-13-native-player-loading.md, "What each side sends"):
- webkit: AVFoundation inside WebKit. A closed `bytes=0-1` first, closed ranges after,
  `Accept-Encoding: identity`, an `X-Playback-Session-Id`.
- loader: Browser/Video/PlaybackLoader.swift at v0.5.1. The hand-off's first-hop check
  (`MediaRedirects.crossHostTarget`, `bytes=0-0`, only with a Referer), the playlist sniff
  (`bytes=0-1023`), then open-ended `bytes=N-` streams; URLSession's default Accept-Encoding,
  which offers gzip.
"""

import argparse
import hashlib
import http.client
import json
import random
import sys
import threading
import uuid
from urllib.parse import urljoin, urlparse

READ_LIMIT = 64 * 1024
TIMEOUT = 10


def redact(url):
    """host plus 8 hex characters of the path and query: enough to tell addresses apart."""
    parts = urlparse(url)
    digest = hashlib.sha256((parts.path + "?" + parts.query).encode()).hexdigest()[:8]
    return f"{parts.hostname}/{digest}"


def profile_headers(profile, referer, cookie, user_agent, session):
    headers = {"Accept": "*/*"}
    if profile == "webkit":
        headers["Accept-Encoding"] = "identity"
        headers["X-Playback-Session-Id"] = session
    else:
        # URLSession's own defaults; the loader sets none of these itself.
        headers["Accept-Encoding"] = "gzip, deflate, br"
        headers["Accept-Language"] = "en-US,en;q=0.9"
    if referer:
        headers["Referer"] = referer
    if cookie:
        headers["Cookie"] = cookie
    if user_agent:
        headers["User-Agent"] = user_agent
    return headers


def fetch(url, headers, start, end, read_all):
    """One GET with `Range: bytes=start-end` (end None: to the end; start None: no Range),
    following up to five redirects as the loader does (Referer and Cookie dropped on a hop to
    another host). Returns a record of what came back."""
    headers = dict(headers)
    if start is not None:
        headers["Range"] = f"bytes={start}-" + ("" if end is None else str(end))
    hops = []
    for _ in range(6):
        parts = urlparse(url)
        connection_class = http.client.HTTPSConnection if parts.scheme == "https" else http.client.HTTPConnection
        connection = connection_class(parts.hostname, parts.port, timeout=TIMEOUT)
        target = parts.path or "/"
        if parts.query:
            target += "?" + parts.query
        try:
            connection.request("GET", target, headers=headers)
            response = connection.getresponse()
        except OSError as error:
            return {"url": url, "hops": hops, "status": None, "error": type(error).__name__, "headers": {}, "data": b""}
        if response.status in (301, 302, 303, 307, 308) and response.getheader("Location"):
            following = urljoin(url, response.getheader("Location"))
            hops.append({"from": redact(url), "status": response.status, "to": redact(following)})
            if urlparse(following).hostname != parts.hostname:
                headers.pop("Referer", None)
                headers.pop("Cookie", None)
            response.read()
            connection.close()
            url = following
            continue
        wanted = None if read_all else READ_LIMIT
        error = None
        try:
            data = response.read() if wanted is None else response.read(wanted)
        except (http.client.IncompleteRead, OSError) as failure:
            data = getattr(failure, "partial", b"")
            error = type(failure).__name__
        record = {
            "url": url,
            "hops": hops,
            "status": response.status,
            "error": error,
            "headers": {name.lower(): value for name, value in response.getheaders()},
            "data": data,
        }
        connection.close()
        return record
    return {"url": url, "hops": hops, "status": None, "error": "TooManyRedirects", "headers": {}, "data": b""}


def content_range(value):
    """(start, end, total) from `bytes a-b/c`; total None for `*`; None when unreadable."""
    if not value or not value.lower().startswith("bytes "):
        return None
    try:
        span, total = value[6:].split("/", 1)
        first, last = span.split("-", 1)
        return int(first), int(last), None if total.strip() == "*" else int(total)
    except ValueError:
        return None


def check(record, start, end, read_all, seen, pattern):
    """The problems a loader meets in this answer. `seen` keeps the total and ETag of the first
    answer, to compare later ones with."""
    problems = []
    status = record["status"]
    headers = record["headers"]
    data = record["data"]
    if status is None:
        return [f"no-answer:{record['error']}"]
    if status not in (200, 206):
        return [f"status-{status}"]
    encoding = headers.get("content-encoding", "identity").lower()
    if encoding != "identity":
        problems.append(f"encoded-{encoding}")
    total = None
    first_byte = 0
    if status == 200:
        if start is not None:
            problems.append("range-ignored")
        if headers.get("accept-ranges", "").lower() != "bytes":
            problems.append("no-accept-ranges")
        if headers.get("content-length", "").isdigit():
            total = int(headers["content-length"])
    else:
        parsed = content_range(headers.get("content-range"))
        if parsed is None:
            problems.append("no-content-range")
        else:
            first_byte, last, total = parsed
            if first_byte != (start or 0):
                problems.append("wrong-start")
            # Fewer bytes than asked, a range to the end included: a loader that finishes the
            # request there tells AVFoundation the file ends there.
            wanted = end if end is not None else (total - 1 if total is not None else None)
            if wanted is not None and last < wanted and (total is None or last < total - 1):
                problems.append("short")
            if total is None:
                problems.append("unknown-total")
    if total is not None:
        if seen.setdefault("total", total) != total:
            problems.append("total-changed")
    etag = headers.get("etag")
    if etag and seen.setdefault("etag", etag) != etag:
        problems.append("etag-changed")
    if read_all and headers.get("content-length", "").isdigit() and len(data) != int(headers["content-length"]):
        problems.append("body-short")
    if record["error"]:
        problems.append(f"cut:{record['error']}")
    if pattern and status == 206 and encoding == "identity":
        expected = bytes((first_byte + i) % 251 for i in range(len(data)))
        if data != expected:
            problems.append("bytes-wrong")
    return problems


def plan(profile, referer, seeks, seed):
    """The requests a profile makes: (label, start, end, read_all). end None is to the end."""
    random.seed(seed)
    steps = []
    if profile == "webkit":
        steps.append(("open", 0, 1, True))
        steps.append(("first", 0, READ_LIMIT - 1, True))
    else:
        if referer:
            steps.append(("hop-check", 0, 0, True))
        steps.append(("sniff", 0, 1023, True))
        steps.append(("stream", 0, None, False))
    steps.append(("tail", None, None, True))  # filled in once the total is known
    for _ in range(seeks):
        steps.append(("seek", random.random(), None, profile == "webkit"))
    return steps


def run(url, profile, referer=None, cookie=None, user_agent=None, seeks=4, seed=1, pattern=False, out=None):
    """Runs one profile's requests against `url`; returns the list of result lines (dicts)."""
    session = str(uuid.uuid4()).upper()
    headers = profile_headers(profile, referer, cookie, user_agent, session)
    seen = {}
    results = []
    for label, start, end, read_all in plan(profile, referer, seeks, seed):
        total = seen.get("total")
        if label == "tail":
            if not total:
                continue
            start, end = max(0, total - READ_LIMIT), total - 1
        elif label == "seek":
            if not total:
                continue
            start = int(start * max(1, total - READ_LIMIT))
            # WebKit asks closed ranges; the loader streams to the end and reads what it needs.
            end = start + READ_LIMIT - 1 if profile == "webkit" else None
        record = fetch(url, headers, start, end, read_all)
        problems = check(record, start, end, read_all, seen, pattern)
        line = {
            "profile": profile,
            "step": label,
            "asked": f"bytes={start}-{'' if end is None else end}",
            "status": record["status"],
            "content_range": record["headers"].get("content-range", ""),
            "content_length": record["headers"].get("content-length", ""),
            "encoding": record["headers"].get("content-encoding", ""),
            "accept_ranges": record["headers"].get("accept-ranges", ""),
            "bytes": len(record["data"]),
            "address": redact(record["url"]),
            "hops": record["hops"],
            "problems": problems,
        }
        results.append(line)
        if out:
            print(format_line(line), file=out)
    if profile == "loader" or profile == "webkit":
        results.extend(parallel(url, headers, seen, pattern, profile, out))
    return results


def parallel(url, headers, seen, pattern, profile, out):
    """Three ranges at once, as AVFoundation asks for the start, the middle and the tail."""
    total = seen.get("total")
    if not total:
        return []
    starts = [0, total // 2, max(0, total - READ_LIMIT)]
    records = [None] * len(starts)

    def one(index):
        start = starts[index]
        records[index] = fetch(url, headers, start, start + READ_LIMIT - 1, True)

    threads = [threading.Thread(target=one, args=(i,)) for i in range(len(starts))]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()
    lines = []
    for start, record in zip(starts, records):
        problems = check(record, start, start + READ_LIMIT - 1, True, seen, pattern)
        line = {
            "profile": profile,
            "step": "parallel",
            "asked": f"bytes={start}-{start + READ_LIMIT - 1}",
            "status": record["status"],
            "content_range": record["headers"].get("content-range", ""),
            "content_length": record["headers"].get("content-length", ""),
            "encoding": record["headers"].get("content-encoding", ""),
            "accept_ranges": record["headers"].get("accept-ranges", ""),
            "bytes": len(record["data"]),
            "address": redact(record["url"]),
            "hops": record["hops"],
            "problems": problems,
        }
        lines.append(line)
        if out:
            print(format_line(line), file=out)
    return lines


def format_line(line):
    hops = "".join(f" [{hop['status']} -> {hop['to']}]" for hop in line["hops"])
    return (
        f"{line['profile']:6} {line['step']:9} {line['asked']:24} {line['status']} "
        f"range={line['content_range'] or '-'} length={line['content_length'] or '-'} "
        f"encoding={line['encoding'] or '-'} accept-ranges={line['accept_ranges'] or '-'} "
        f"read={line['bytes']} {line['address']}{hops}"
        + (f"  PROBLEMS: {', '.join(line['problems'])}" if line["problems"] else "")
    )


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("url")
    parser.add_argument("--profile", choices=["webkit", "loader", "both"], default="both")
    parser.add_argument("--referer")
    parser.add_argument("--cookie")
    parser.add_argument("--user-agent")
    parser.add_argument("--seeks", type=int, default=4)
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--pattern", action="store_true", help="check bytes against hostile_server.py's pattern")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args(argv)
    profiles = ["webkit", "loader"] if args.profile == "both" else [args.profile]
    results = []
    for profile in profiles:
        results += run(
            args.url, profile, args.referer, args.cookie, args.user_agent, args.seeks, args.seed, args.pattern,
            out=None if args.json else sys.stdout,
        )
    if args.json:
        print(json.dumps(results, indent=1))
    return 1 if any(line["problems"] for line in results) else 0


if __name__ == "__main__":
    sys.exit(main())
