"""Prints one probe run: the page's timings and the web content process's
peak footprint in each phase (between the worker's marks).

Usage: python3 -I summarize.py <out-dir> <run-name>
"""
import json
import os
import sys

out, run = sys.argv[1], sys.argv[2]
rows = [json.loads(l) for l in open(os.path.join(out, "results.jsonl"))]
rows = [r for r in rows if r.get("run") == run]
result = next((r["result"] for r in rows if "result" in r), None)
marks = [(r["at"] / 1000, r["mark"]) for r in rows if "mark" in r]
samples = []
mem = os.path.join(out, run + ".mem.tsv")  # absent for a run on the TV
for line in open(mem) if os.path.exists(mem) else []:
    t, pid, kb = line.split("\t")
    samples.append((float(t), int(pid), int(kb)))
# The probe's process is the one with the largest footprint.
by_pid = {}
for t, pid, kb in samples:
    by_pid[pid] = max(by_pid.get(pid, 0), kb)
pid = max(by_pid, key=by_pid.get) if by_pid else None
mine = [(t, kb) for t, p, kb in samples if p == pid]
print(f"run {run}: web content pid {pid}, {len(mine)} samples")
edges = marks + [(float("inf"), "end")]
for (t0, name), (t1, _) in zip(edges, edges[1:]):
    peak = max((kb for t, kb in mine if t0 <= t < t1), default=0)
    print(f"  after {name:8s} peak {peak / 1024:7.1f} MB")
print(f"  whole run peak {max((kb for _, kb in mine), default=0) / 1024:.1f} MB")
if result:
    article = result.pop("article", None)
    print(json.dumps(result, ensure_ascii=False, indent=1))
    if article:
        with open(os.path.join(out, run + ".article.txt"), "w") as f:
            f.write("\n\n".join(article) + "\n")
