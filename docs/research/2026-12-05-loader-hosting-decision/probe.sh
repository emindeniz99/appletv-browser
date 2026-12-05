#!/usr/bin/env bash
# Read-only checks behind docs/research/2026-12-05-loader-hosting-decision.md.
# Every request is a GET (or a GraphQL read) against public gateways; nothing
# is uploaded. Sandbox host names are resolved through 1.1.1.1 because some
# local resolvers answer 0.0.0.0 for them (see the note).
set -uo pipefail

ua='Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.2 Mobile/15E148 Safari/604.1'

# Any public manifest and any public HTML transaction will do; these were the
# first ones the gateway's GraphQL returned on 2026-12-05.
manifest=mL8dPGtjwWCbIhYlGGfkD0qNuln4NLg9xsrd9T15eoI
html=rUkUTtia8Wsq5qvAsigJ2iI9_xv4NW_hFi6_aMfTEWo

# The sandbox label: base32 (RFC 4648, lower case, no padding) of the 32 ID bytes.
sandbox() {
  python3 -I -c 'import base64,sys; s=sys.argv[1]; b=base64.urlsafe_b64decode(s+"="*(-len(s)%4)); print(base64.b32encode(b).decode().lower().rstrip("="))' "$1"
}
sb=$(sandbox "$manifest")
echo "sandbox label for the manifest: $sb (${#sb} characters)"

status() { curl -s -m 30 -A "$ua" -o /dev/null -w '%{http_code} %{content_type} %{redirect_url}\n' "$@"; }

for gw in arweave.net ar-io.dev turbo-gateway.com ardrive.net; do
  ip=$(dig +short @1.1.1.1 "$sb.$gw" | tail -1)
  echo "== $gw (sandbox resolves to ${ip:-nothing}; local resolver: $(dig +short "$sb.$gw" | tail -1))"
  printf '  path request for the manifest:            '; status -H 'Accept: text/html' "https://$gw/$manifest/"
  [ -n "$ip" ] || continue
  r=(--resolve "$sb.$gw:443:$ip")
  printf '  the manifest on its own sandbox:          '; status "${r[@]}" "https://$sb.$gw/$manifest/"
  printf '  another ID on that sandbox:               '; status "${r[@]}" "https://$sb.$gw/$html"
  printf '  /raw/<another HTML ID> on that sandbox:   '; status "${r[@]}" "https://$sb.$gw/raw/$html"
  printf '  /local/farcaster/frame/<ID> on sandbox:   '; status "${r[@]}" "https://$sb.$gw/local/farcaster/frame/$html"
done

# IPFS subdomain gateways: a small public CID, and a second CID asked for on
# the first one's origin.
cid=bafybeigdyrzt5sfp7udm7hu76uh7y26nf3efuylqabf3oclgtqy55fbzdi
other=bafkreifjjcie6lypi6ny7amxnfftagclbuxndqonfipmb64f2km2devei4
for gw in inbrowser.link dweb.link 4everland.io w3s.link nftstorage.link; do
  h=$cid.ipfs.$gw
  printf '== %-16s own: ' "$gw"; status -H 'Accept: text/html' "https://$h/"
  printf '   %-16s /ipfs/<other> on it: ' ''; status "https://$h/ipfs/$other"
done

# Which hosting suffixes are on the Public Suffix List.
psl=$(curl -s -m 30 https://publicsuffix.org/list/public_suffix_list.dat)
for d in github.io pages.dev workers.dev vercel.app netlify.app codeberg.page arweave.net ar-io.dev dweb.link inbrowser.link 4everland.io; do
  if grep -qxF -e "$d" -e "*.$d" <<<"$psl"; then echo "PSL yes  $d"; else echo "PSL no   $d"; fi
done
