"""Compare two pretty-printed, string-decoded builds top-level statement by statement.

Usage: python3 -I chunks.py <old.pretty.js> <new.pretty.js> <out-dir>

Reads text only. Splits each file at lines that start in column 0 (Bun's
printer puts every top-level statement there), drops javascript-obfuscator's
own machinery (string arrays, their decoders and rotators, `const _0x.. =
_0x..;` aliases), renames every `_0x..` identifier to `V` and every
rollup suffix `$12` to `$N`, then reports which statements are only in the
old build, only in the new one, and in both. Writes the new-only and
old-only statements to <out-dir>/added.js and <out-dir>/removed.js, with a
`// ---- [n] bytes` line before each.
"""
import collections
import os
import re
import sys


def chunks(path):
    lines = open(path, encoding='utf-8').read().split('\n')
    out, cur = [], []
    in_template = False  # Bun prints a long string with newlines as a template literal
    for line in lines:
        if line and not in_template and not line[0].isspace() and line[0] not in '})]' and cur:
            out.append('\n'.join(cur))
            cur = []
        cur.append(line)
        if len(re.findall(r'(?<!\\)`', line)) % 2:
            in_template = not in_template
    if cur:
        out.append('\n'.join(cur))
    return out


B64 = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789+/='


def machinery(c):
    if B64 in c and 'decodeURIComponent' in c:
        return 'decoder'
    if re.match(r'function _0x[0-9a-f]+\(\) \{\n  (const|var|let) _0x[0-9a-f]+ = \[', c):
        return 'array'
    if 'while (!![])' in c and 'parseInt(' in c and ".push(" in c and ".shift())" in c:
        return 'rotator'
    if re.fullmatch(r'(const|var|let) _0x[0-9a-f]+ = _0x[0-9a-f]+;\s*', c):
        return 'alias'
    return None


def norm(c):
    c = re.sub(r'_0x[0-9a-f]+', 'V', c)
    c = re.sub(r'\$\d+\b', '$N', c)
    # drop inner aliases left by the string decoder: `const V = V;`, `var V = V, ...`
    c = re.sub(r'\n\s*(const|var|let) V = V;', '', c)
    return c


def load(path):
    kept, dropped = [], collections.Counter()
    for c in chunks(path):
        kind = machinery(c)
        if kind:
            dropped[kind] += 1
        else:
            kept.append(norm(c))
    return kept, dropped


old, dold = load(sys.argv[1])
new, dnew = load(sys.argv[2])
co, cn = collections.Counter(old), collections.Counter(new)
added = [c for c in new if cn[c] > co.get(c, 0)]
removed = [c for c in old if co[c] > cn.get(c, 0)]
same = sum((co & cn).values())
print(f'old: {len(old)} statements kept, machinery dropped {dict(dold)}')
print(f'new: {len(new)} statements kept, machinery dropped {dict(dnew)}')
print(f'in both: {same}; only old: {len(removed)} ({sum(map(len, removed))} bytes); '
      f'only new: {len(added)} ({sum(map(len, added))} bytes)')
os.makedirs(sys.argv[3], exist_ok=True)
for name, items in (('added.js', added), ('removed.js', removed)):
    with open(os.path.join(sys.argv[3], name), 'w', encoding='utf-8') as f:
        for i, c in enumerate(items):
            f.write(f'// ---- [{i}] {len(c)} bytes\n{c}\n')
