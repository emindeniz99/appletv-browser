"""Compare the metadata blocks of two userscript files.

Usage: python3 -I meta.py <old.user.js> <new.user.js>
Reads both files as text; runs nothing. Localized @name:xx and
@description:xx lines are counted, not printed.
"""
import re
import sys


def meta(path):
    text = open(path, encoding='utf-8').read()
    block = text.split('// ==/UserScript==', 1)[0]
    entries = []
    for line in block.splitlines():
        m = re.match(r'//\s*@(\S+)\s*(.*)$', line)
        if m:
            entries.append((m.group(1), m.group(2).strip()))
    return entries


def summary(entries):
    keys = {}
    for k, v in entries:
        keys.setdefault(k, []).append(v)
    return keys


old, new = (summary(meta(p)) for p in sys.argv[1:3])
for k in sorted(set(old) | set(new)):
    if re.match(r'(name|description):', k):
        continue
    a, b = old.get(k, []), new.get(k, [])
    if k in ('match', 'include', 'exclude', 'exclude-match'):
        print(f'@{k}: {len(a)} -> {len(b)}')
        for v in sorted(set(b) - set(a)):
            print(f'  + {v}')
        for v in sorted(set(a) - set(b)):
            print(f'  - {v}')
    elif a != b:
        print(f'@{k}: {a} -> {b}')
    else:
        print(f'@{k}: {b} (same)')
loc_old = sum(len(v) for k, v in old.items() if ':' in k)
loc_new = sum(len(v) for k, v in new.items() if ':' in k)
print(f'localized name/description lines: {loc_old} -> {loc_new}')
