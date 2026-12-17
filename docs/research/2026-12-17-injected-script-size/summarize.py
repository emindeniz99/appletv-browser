#!/usr/bin/env python3
"""Summarises frames-server.py's results: per label, the median and quartiles of each frame's
first-script delay, of the time for all frames to load, and of the main frame's first-script delay.

usage: /usr/bin/python3 -I summarize.py <results.jsonl> [label-prefix ...]
"""
import json, statistics, sys


def quartiles(values):
    values = sorted(values)
    if len(values) < 4:
        return values[0], statistics.median(values), values[-1]
    q = statistics.quantiles(values, n=4)
    return q[0], q[1], q[2]


rows = {}
for line in open(sys.argv[1]):
    r = json.loads(line)
    if len(sys.argv) > 2 and not any(r['label'].startswith(p) for p in sys.argv[2:]):
        continue
    rows.setdefault(r['label'], []).append(r)

print(f"{'label':<16} {'runs':>4} {'frames':>6}  {'frame first script ms (q1/med/q3)':>34}  "
      f"{'all frames loaded ms (q1/med/q3)':>34}  {'main first script ms':>20}")
for label, runs in rows.items():
    frames = [v for r in runs for v in r['frameFirstScript']]
    loaded = [r['framesLoadedMs'] for r in runs]
    main = [r['mainFirstScript'] for r in runs]
    f = '/'.join(f'{v:.1f}' for v in quartiles(frames))
    l = '/'.join(f'{v:.0f}' for v in quartiles(loaded))
    print(f"{label:<16} {len(runs):>4} {len(frames):>6}  {f:>34}  {l:>34}  {statistics.median(main):>20.1f}")
