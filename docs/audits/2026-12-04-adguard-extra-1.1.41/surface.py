"""List every place in a decoded build that could reach outside the page or the app.

Usage: python3 -I surface.py <old.pretty.js> <new.pretty.js> <out.txt>

Text only. For each pattern below, counts the hits in both builds and writes
every hit of the new build to <out.txt> with its line, marking `NEW` the
lines whose normalised text (`_0x..` -> V) does not occur in the old build.
The `domainsBlob` string is skipped: it is data, one host name per line.
"""
import re
import sys

PATTERNS = {
    'GM_ / GM.': r'\bGM[_.][A-Za-z]+',
    'fetch': r'\bfetch\b',
    'XMLHttpRequest': r'XMLHttpRequest',
    '.open(': r'\.open\(',
    '.send(': r'\.send\(',
    'WebSocket': r'WebSocket',
    'EventSource': r'EventSource',
    'sendBeacon': r'sendBeacon',
    'Image': r'\bnew Image\b|\bImage\(',
    'createElement': r'createElement\(',
    'src / href write': r'\.(src|href|action|data)\s*=[^=]',
    'setAttribute src/href': r'setAttribute\(\s*["\'](src|href|action|srcdoc)',
    'location write': r'location(\.href)?\s*=[^=]|location\.(assign|replace)\(',
    'window.open': r'\bopen\(',
    'import(': r'\bimport\(',
    'eval': r'\beval\b',
    'Function': r'\bFunction\b',
    'string timer': r'set(Timeout|Interval)\(\s*["\'`]',
    'Worker': r'\b(Shared)?Worker\b|serviceWorker',
    'createObjectURL': r'createObjectURL',
    'localStorage': r'localStorage',
    'sessionStorage': r'sessionStorage',
    'indexedDB': r'indexedDB',
    'cookie': r'\bcookie\b',
    'postMessage': r'postMessage',
    'BroadcastChannel': r'BroadcastChannel',
    'messageHandlers': r'messageHandlers|webkit\.',
    'navigator': r'\bnavigator\.',
    'innerHTML write': r'(inner|outer)HTML\s*=[^=]|insertAdjacentHTML|document\.write',
    'URL with scheme': r'["\'`]https?://',
    'console': r'\bconsole\.',
}


def lines(path):
    out, in_blob = [], False
    for n, line in enumerate(open(path, encoding='utf-8'), 1):
        if 'domainsBlob = `' in line:
            in_blob = line.count('`') == 1
            continue
        if in_blob:
            in_blob = '`' not in line
            continue
        out.append((n, line.rstrip('\n'), False))
    return out


def norm(s):
    return re.sub(r'_0x[0-9a-f]+', 'V', s).strip()


old, new = lines(sys.argv[1]), lines(sys.argv[2])
old_norm = {norm(l) for _, l, _ in old}
with open(sys.argv[3], 'w', encoding='utf-8') as out:
    for name, pat in PATTERNS.items():
        rx = re.compile(pat)
        co = sum(len(rx.findall(l)) for _, l, _ in old)
        hits = [(n, l) for n, l, _ in new if rx.search(l)]
        cn = sum(len(rx.findall(l)) for _, l in hits)
        fresh = [h for h in hits if norm(h[1]) not in old_norm]
        print(f'{name:22} old {co:4}  new {cn:4}  new-only lines {len(fresh)}')
        out.write(f'==== {name}: old {co}, new {cn}\n')
        for n, l in hits:
            mark = 'NEW ' if norm(l) not in old_norm else '    '
            out.write(f'{mark}{n}: {l.strip()[:300]}\n')
