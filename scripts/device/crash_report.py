#!/usr/bin/python3 -I
"""Prints Apple TV crash reports (.ips) of the app readably, for scripts/device/crashes.sh.

For each file: when, which build (the commit, from the record install.sh keeps, else from a
build in DerivedData with the same binary UUID; for a build it cannot name, the newest commit on
main before the crash), the engine when it was not WKWebView, the exception and termination, and
the crashing thread's frames with image and symbol. Release builds carry symbols in the report; frames of the
app without one are symbolicated with atos against the dSYM whose UUID matches.

Usage: crash_report.py [--builds FILE] [--derived DIR]... FILE.ips...
       crash_report.py --after EPOCH FILE.ips...   (prints the files whose crash came later)
"""

import glob
import json
import os
import subprocess
import sys
from datetime import datetime

MAX_FRAMES = 30
REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def read_ips(path):
    with open(path, encoding="utf-8", errors="replace") as handle:
        text = handle.read()
    header, _, body = text.partition("\n")
    return json.loads(header), json.loads(body)


def binary_uuid(path):
    """The UUIDs dwarfdump reports for a Mach-O file or a dSYM, lowercased."""
    try:
        out = subprocess.run(["xcrun", "dwarfdump", "--uuid", path], capture_output=True, text=True, timeout=30)
    except (OSError, subprocess.TimeoutExpired):
        return set()
    return {line.split()[1].lower() for line in out.stdout.splitlines() if line.startswith("UUID:")}


def find_build(uuid, builds_file, derived_dirs):
    """(build info text, dSYM path or None) for the app binary with `uuid`."""
    info = None
    if builds_file and os.path.exists(builds_file):
        with open(builds_file, encoding="utf-8") as handle:
            for line in handle:
                parts = line.strip().split(" ", 1)
                if len(parts) == 2 and parts[0].lower() == uuid:
                    info = parts[1]
    dsym = None
    for root in derived_dirs:
        for app in glob.glob(os.path.join(root, "Build/Products/*-appletvos/Browser.app")):
            if uuid not in binary_uuid(os.path.join(app, "Browser")):
                continue
            candidate = app + ".dSYM"
            if os.path.isdir(candidate):
                dsym = candidate
            if info is None and os.path.exists(os.path.join(app, "build-info.json")):
                with open(os.path.join(app, "build-info.json"), encoding="utf-8") as handle:
                    info = handle.read().strip()
            if dsym:
                return info, dsym
    return info, dsym


def describe_build(info):
    if not info:
        return "build unknown (no install record or DerivedData build with this UUID)"
    try:
        data = json.loads(info)
        return f"build {data.get('commit', '?')} ({data.get('branch', '?')}, built {data.get('built', '?')})"
    except json.JSONDecodeError:
        return f"build {info}"


def main_before(timestamp, repo):
    """The newest commit on main before the crash, as "<hash> <date> <subject>", or None. A build
    the reader cannot name contains that commit or older ones (a branch build may hold more)."""
    try:
        when = datetime.strptime(timestamp, "%Y-%m-%d %H:%M:%S.%f %z").isoformat()
        out = subprocess.run(
            ["git", "-C", repo, "log", "-1", "--first-parent", f"--before={when}",
             "--format=%h %cd %s", "--date=format:%Y-%m-%d %H:%M", "main"],
            capture_output=True, text=True, timeout=30)
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return None
    return out.stdout.strip() or None


def legacy_engine(threads):
    """WebKitLegacy (the UIWebView engine) runs pages in the app process on its WebThread;
    WKWebView never starts one, its pages live in the web content process."""
    return any(thread.get("name") == "WebThread" for thread in threads)


def symbolicate(dsym, image, addresses):
    """atos names for `addresses` in `image` (a usedImages entry), or {}."""
    dwarf = glob.glob(os.path.join(dsym, "Contents/Resources/DWARF/*"))
    if not dwarf or not addresses:
        return {}
    command = ["xcrun", "atos", "-o", dwarf[0], "-arch", image.get("arch", "arm64"), "-l", hex(image["base"])]
    try:
        out = subprocess.run(command + [hex(a) for a in addresses], capture_output=True, text=True, timeout=60)
    except (OSError, subprocess.TimeoutExpired):
        return {}
    names = out.stdout.splitlines()
    return dict(zip(addresses, names)) if len(names) == len(addresses) else {}


def report(path, builds_file, derived_dirs, repo=REPO):
    header, body = read_ips(path)
    images = body.get("usedImages", [])
    main_uuid = (header.get("slice_uuid") or (images[0].get("uuid") if images else "") or "").lower()
    info, dsym = find_build(main_uuid, builds_file, derived_dirs)
    lines = [
        f"{os.path.basename(path)}  {header.get('timestamp', '?')}  {header.get('os_version', '?')}",
        f"  {describe_build(info)}; app {header.get('app_version', '?')} ({header.get('build_version', '?')}), "
        f"binary {main_uuid or '?'}, {body.get('procRole', '?')}",
    ]
    if not info and repo:
        before = main_before(header.get("timestamp", ""), repo)
        if before:
            lines.append(f"  main before the crash: {before}")
    threads = body.get("threads", [])
    if legacy_engine(threads):
        lines.append("  engine: WebKitLegacy, pages in the app process (a WebThread runs), not WKWebView")
    exception = body.get("exception", {})
    termination = body.get("termination", {})
    lines.append(
        f"  {exception.get('type', '?')} ({exception.get('signal', '?')}) {exception.get('codes', '')}".rstrip())
    if termination:
        lines.append(f"  terminated: {termination.get('indicator', termination.get('code', '?'))}"
                     f" by {termination.get('byProc', '?')}")
    for key in ("asi", "ktriageinfo"):
        if body.get(key):
            lines.append(f"  {key}: {json.dumps(body[key])[:300]}")
    reason = (body.get("exception", {}) or {}).get("message") or body.get("crashReason")
    if reason:
        lines.append(f"  reason: {reason}")
    index = body.get("faultingThread", next((i for i, t in enumerate(threads) if t.get("triggered")), 0))
    if index >= len(threads):
        lines.append("  (no thread list)")
        return "\n".join(lines)
    thread = threads[index]
    where = thread.get("queue") or thread.get("name") or ""
    lines.append(f"  crashed thread {index}{f' ({where})' if where else ''}:")
    frames = thread.get("frames", [])[:MAX_FRAMES]
    missing = [f for f in frames if "symbol" not in f and f.get("imageIndex") == 0]
    names = {}
    if missing and dsym and images:
        names = symbolicate(dsym, images[0], [images[0]["base"] + f["imageOffset"] for f in missing])
    for number, frame in enumerate(frames):
        image = images[frame["imageIndex"]] if frame.get("imageIndex", -1) < len(images) else {}
        name = image.get("name", "???")
        symbol = frame.get("symbol")
        if symbol:
            symbol = f"{symbol} + {frame.get('symbolLocation', 0)}"
        else:
            address = image.get("base", 0) + frame.get("imageOffset", 0)
            symbol = names.get(address) or f"{hex(address)} (offset {frame.get('imageOffset', 0)})"
        source = f"  {frame['sourceFile']}:{frame.get('sourceLine', '?')}" if frame.get("sourceFile") else ""
        lines.append(f"    {number:2} {name:28} {symbol}{source}")
    if missing and not names:
        lines.append("    (frames of the app without a symbol: no dSYM with this binary's UUID was found)")
    return "\n".join(lines)


def crash_time(path):
    """The crash's time from the report's header ("2026-11-07 21:44:11.00 +0300"), as epoch
    seconds; the TV's clock and zone, not the file's date, which a copy may change."""
    header, _ = read_ips(path)
    return datetime.strptime(header["timestamp"], "%Y-%m-%d %H:%M:%S.%f %z").timestamp()


def main(argv):
    if argv[:1] == ["--after"]:
        after = float(argv[1])
        for path in argv[2:]:
            try:
                if crash_time(path) > after:
                    print(path)
            except (OSError, ValueError, KeyError):
                print(path)
        return 0
    builds_file = None
    derived = []
    files = []
    args = iter(argv)
    for arg in args:
        if arg == "--builds":
            builds_file = next(args)
        elif arg == "--derived":
            derived.append(next(args))
        else:
            files.append(arg)
    status = 0
    for path in files:
        try:
            print(report(path, builds_file, derived))
        except (OSError, ValueError, KeyError) as error:
            print(f"{os.path.basename(path)}: could not be read: {error}")
            status = 1
        print()
    return status


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
