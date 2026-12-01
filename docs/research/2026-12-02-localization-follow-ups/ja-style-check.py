# The Japanese translator's style check (2026-12-02): counts answers in l10n/ja.json that break
# the Japanese glossary's rules (brackets, full-width punctuation, spacing, word choices).
# Usage: python3 -I ja-style-check.py <checkout>/l10n/ja.json  (docs/research/2026-12-02-localization-follow-ups.md)
import json, re, sys
d = json.load(open(sys.argv[1]))['strings']
def texts(v):
    if isinstance(v, dict):
        for c in v['plural'].values(): yield c
    else: yield v
pats = {
 'kagi 「」': '[「」]', 'fullwidth ?!:': '[？！：]', 'Webサイト/Webページ': 'Web(サイト|ページ)', 'ウィンドウ': 'ウィンドウ',
 'プロファイル': 'プロファイル', 'ユーザー': 'ユーザー', 'サーバー': 'サーバー', 'フィルター': 'フィルター', 'ポインター': 'ポインター',
 'プレイヤー': 'プレイヤー', 'ascii > path': '”>“|”\\s>\\s“', 'ascii parens around JP': '\\([^)]*[\\u3040-\\u30ff\\u4e00-\\u9fff][^)]*\\)',
 'space before …': ' …', 'space JP-Latin': '[\\u3040-\\u30ff\\u4e00-\\u9fff] [A-Za-z0-9]|[A-Za-z0-9] [\\u3040-\\u30ff\\u4e00-\\u9fff]',
 '電話': '電話', 'あなた': 'あなた', 'TV alone': '(?<!Apple )(?<!on )TV(?!ボタン|アプリ)', 'テレビ': 'テレビ', 'ascii quotes': '"', 'ellipsis ...': '\\.\\.\\.',
 'half ? followed by JP no space': '\\?[\\u3040-\\u30ff\\u4e00-\\u9fff]', 'カラ': 'セーフ', 'Safari': 'Safari',
}
for name, p in pats.items():
    hits = [(s['id'], s['en'] if isinstance(s['en'], str) else '(plural)', t) for s in d for t in texts(s['ja']) if re.search(p, t)]
    if hits:
        print(f"== {name}: {len(hits)}")
        for h in hits[:12]: print("  ", h[0], '|', h[1][:50], '=>', h[2][:90])
