# Where a string's English appears in the code, by its work-file id: the Spanish translator's way to
# tell what a short key labels (2026-12-02, docs/research/2026-12-02-localization-follow-ups.md).
# Usage: python3 -I where.py <checkout> <lang> <id> [<id>...]   (reads <checkout>/l10n/<lang>.json)
import json, re, subprocess, sys
wt = sys.argv[1]
lang = sys.argv[2]
d = {s['id']: s for s in json.load(open(f'{wt}/l10n/{lang}.json'))['strings']}
for i in sys.argv[3:]:
    s = d[i]
    key = s.get('key') or s['en']
    if isinstance(key, dict):
        key = key.get('plural', {}).get('other', '')
    parts = [p for p in re.split(r'%(?:\d\$)?(?:lld|@|s|%)|\{0\}|\$\{\w+\}', key)]
    k = max(parts, key=len)[:60]
    print(f"== [{i}] {json.dumps(s['en'], ensure_ascii=False)[:140]}  | {s.get('comment','')[:80]}")
    if len(k.strip()) < 2:
        print('    (no literal)'); continue
    r = subprocess.run(['git', '-C', wt, 'grep', '-n', '-F', k, '--', 'Browser', 'Packages/BrowserCore/PhonePanel/src', 'Packages/BrowserCore/Loader/src', 'TopShelf', ':!*.xcstrings', ':!*/languages/*'], capture_output=True, text=True)
    for line in r.stdout.splitlines()[:3]:
        print('   ', line[:240])
