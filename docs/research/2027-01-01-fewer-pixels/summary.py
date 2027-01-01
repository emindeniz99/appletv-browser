#!/usr/bin/env python3
"""The table of docs/research/2027-01-01-fewer-pixels.md from measure.mts's files.

  python3 summary.py <results folder> [--runs]

Per page and scale: the median of the runs, lowest to highest in brackets, in MB. Looks is how many samples a
run has (ten a second in a simulator, one in about eight seconds on the TV); peak the highest of the page's
process, settled its last 8 s, after 7 s back at the top; then the most of the GPU process and the app. From
tvOS's own reports (REPORT=1) there is only the most each process ever held. Changes are against scale 2.
"""
import json
import sys
from collections import defaultdict
from pathlib import Path
from statistics import median


def read(path):
    run = {"samples": [], "marks": {}, "pages": {}, "layers": [], "most": None}
    kernel, launch = [], 0
    for line in path.read_text().splitlines():
        kind, *rest = line.split("\t")
        if kind == "s":
            run["samples"].append((float(rest[0]), max([int(p.split(":")[1]) for p in rest[4:]], default=0), int(rest[3]), int(rest[2])))
        elif kind == "m":
            kernel.append((float(rest[0]), max([int(p.split(":")[1]) for p in rest[4:]], default=0), int(rest[2]), int(rest[1])))
        elif kind == "j":
            run["most"] = [int(x) for x in rest]
        elif kind == "page":
            run["pages"][rest[0]] = json.loads(rest[1]) if rest[1].startswith("{") else rest[1]
        elif kind == "layers":
            run["layers"].append(rest[0])
        elif kind == "screen":
            launch = int(rest[1])
        else:
            run["marks"][kind] = float(rest[0])
    if kernel:
        # Of the TV's clock and the Mac's: they agree to a second, and so does the launch's own time.
        run["samples"] = [(s[0] - launch, *s[1:]) for s in kernel if s[0] - launch <= run["marks"]["end"] + 1]
    return run


def numbers(run):
    if run["most"]:
        return dict(zip(["peak", "", "gpu", "app"], run["most"][:4]))
    samples, marks = run["samples"], run["marks"]
    return {
        "looks": len(samples),
        "peak": max(s[1] for s in samples),
        "settled": median(s[1] for s in samples if s[0] >= marks["end"] - 8),
        "gpu": max(s[2] for s in samples),
        "app": max(s[3] for s in samples),
    }


runs = defaultdict(list)
for path in sorted(Path(sys.argv[1]).glob("*.tsv")):
    name, rest = path.stem.rsplit("@", 1)
    scale, number = rest.split("#")
    run = read(path)
    times = [s[0] for s in run["samples"]]
    if not run["most"] and (len(times) < 6 or max(b - a for a, b in zip(times, times[1:])) > 15 or times[-1] < run["marks"]["end"] - 8):
        print(f"too few looks, not counted: {path.name}")
        continue
    runs[name, float(scale)].append((number, numbers(run), run))

found = {field for these in runs.values() for _, n, _ in these for field in n}
fields = [f for f in ["looks", "peak", "settled", "gpu", "app"] if f in found]
judged = "peak" if "peak" in found else "settled"
print("| Page | Scale | Runs | " + " | ".join(fields) + f" | {judged} against 2 |\n|" + " --- |" * (len(fields) + 4))
for name, scale in sorted(runs, key=lambda k: (k[0], -k[1])):
    these = runs[name, scale]
    cells = []
    for field in fields:
        values = [n[field] for _, n, _ in these]
        cells.append(f"{median(values):.0f} ({min(values):.0f}–{max(values):.0f})")
    here = median(n[judged] for _, n, _ in these)
    whole = [n[judged] for _, n, _ in runs.get((name, 2.0), [])]
    change = f"{(here / median(whole) - 1) * 100:+.0f}%" if whole else "–"
    print(f"| {name} | {scale:g} | {len(these)} | " + " | ".join(cells) + f" | {change} |")
    if "--runs" in sys.argv:
        for number, n, run in these:
            print(f"    #{number} {n}\n       {run['pages']}\n       {run['layers']}")
