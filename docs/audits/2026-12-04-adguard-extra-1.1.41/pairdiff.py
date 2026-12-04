"""Pair the statements chunks.py found only in one build and diff each pair.

Usage: python3 -I pairdiff.py <cmp-dir>

Reads <cmp-dir>/added.js and removed.js (written by chunks.py). Each removed
statement is paired with the most similar added one (difflib ratio >= 0.6);
the pairs' line diffs go to <cmp-dir>/pairs.diff, and the added statements
left without a partner (new code) to <cmp-dir>/new-only.js. Text only.
"""
import difflib
import os
import re
import sys

d = sys.argv[1]


def read(name):
    text = open(os.path.join(d, name), encoding='utf-8').read()
    parts = re.split(r'^// ---- \[\d+\] \d+ bytes\n', text, flags=re.M)
    return [p for p in parts if p]


added, removed = read('added.js'), read('removed.js')
used = set()
with open(os.path.join(d, 'pairs.diff'), 'w', encoding='utf-8') as out:
    for ri, r in enumerate(removed):
        best, score = None, 0.0
        for ai, a in enumerate(added):
            if ai in used or not 0.5 < len(a) / max(len(r), 1) < 2:
                continue
            s = difflib.SequenceMatcher(None, r, a, autojunk=False).quick_ratio()
            if s > score:
                s = difflib.SequenceMatcher(None, r, a, autojunk=False).ratio()
                if s > score:
                    best, score = ai, s
        if best is None or score < 0.6:
            out.write(f'==== removed [{ri}] has no partner\n{r}\n')
            print(f'removed [{ri}] ({len(r)} bytes): no partner')
            continue
        used.add(best)
        diff = list(difflib.unified_diff(r.split('\n'), added[best].split('\n'), lineterm='', n=2))
        out.write(f'==== removed [{ri}] ~ added [{best}] ratio {score:.3f}\n' + '\n'.join(diff) + '\n')
        print(f'removed [{ri}] ~ added [{best}] ratio {score:.3f}, {sum(1 for l in diff if l[:1] in "+-") - 2} changed lines')
with open(os.path.join(d, 'new-only.js'), 'w', encoding='utf-8') as out:
    for ai, a in enumerate(added):
        if ai not in used:
            out.write(f'// ==== added [{ai}] {len(a)} bytes\n{a}\n')
print('added without partner:', [i for i in range(len(added)) if i not in used])
