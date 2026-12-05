#!/usr/bin/env bash
# Read-only checks behind docs/research/2026-12-05-loader-pages-and-gaps.md.
# GET requests to public pages only; nothing is uploaded or changed.
# Usage: bash probe.sh   (needs curl and python3)
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

echo "== 1. Response headers GitHub Pages sends (no custom headers possible)"
for u in https://pages.github.com/ https://octocat.github.io/; do
  echo "-- $u"
  curl -sS -o /dev/null -D - --max-time 15 "$u" |
    grep -i -E '^(HTTP|cache-control|access-control|strict-transport|content-security|x-frame|cross-origin|server)' || true
done

echo "== 2. A project site with a custom domain answers 301 on the github.io path"
for u in https://jekyll.github.io/jekyll/ https://twbs.github.io/bootstrap/; do
  echo "-- $u"
  curl -sS -o /dev/null -D - --max-time 15 "$u" | grep -i -E '^(HTTP|location)' || true
done

echo "== 3. HSTS preload status of the host suffixes"
for d in github.io workers.dev pages.dev; do
  curl -sS --max-time 15 "https://hstspreload.org/api/v2/status?domain=$d" |
    python3 -I -c 'import json,sys; d=json.load(sys.stdin); print(d["name"], d["status"], d.get("preloadedDomain",""))'
done

echo "== 4. Browser support from MDN browser-compat-data (main branch)"
for f in html/elements/iframe.json http/headers/Permissions-Policy.json http/headers/Clear-Site-Data.json \
         http/headers/Origin-Agent-Cluster.json api/StorageBucketManager.json http/headers/Content-Security-Policy.json; do
  curl -sS --max-time 20 -o "$work/$(echo "$f" | tr / _)" "https://raw.githubusercontent.com/mdn/browser-compat-data/main/$f"
done
python3 -I - "$work" <<'PY'
import json, os, re, sys
want = re.compile(r'sandbox|web-share|clipboard-write|local-network$|Clear-Site-Data(\.storage|\.executionContexts)?$|Origin-Agent-Cluster$|StorageBucketManager$|Content-Security-Policy\.(sandbox|frame-ancestors)$')
def ver(s, b):
    x = s.get(b)
    if isinstance(x, list): x = x[0]
    if isinstance(x, str) or x is None: return str(x)
    r = str(x.get('version_added'))
    if x.get('version_removed'): r += '-' + str(x['version_removed'])
    return r
def walk(node, path):
    for k, v in node.items():
        if k == '__compat':
            p = '.'.join(path)
            if want.search(p):
                s = v['support']
                print(f"{p}: chrome {ver(s,'chrome')}, safari {ver(s,'safari')}, safari_ios {ver(s,'safari_ios')}")
        elif isinstance(v, dict):
            walk(v, path + [k])
for name in sorted(os.listdir(sys.argv[1])):
    walk(json.load(open(os.path.join(sys.argv[1], name))), [])
PY
echo "-- Suborigin header in compat data (404 = no browser entry):"
curl -sS -o /dev/null -w '%{http_code}\n' https://raw.githubusercontent.com/mdn/browser-compat-data/main/http/headers/Suborigin.json

echo "== 5. Permissions-policy tokens WebKit knows (main branch)"
curl -sS --max-time 20 https://raw.githubusercontent.com/WebKit/WebKit/main/Source/WebCore/html/PermissionsPolicy.cpp |
  grep -o -E 'constexpr auto [a-zA-Z]+Token \{ "[a-z-]+"_s' | sed -E 's/.*"([a-z-]+)".*/\1/' | tr '\n' ' '
echo
