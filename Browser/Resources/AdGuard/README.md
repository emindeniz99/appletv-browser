# AdGuard's JavaScript libraries (vendored)

Two files the app injects into pages for the advanced block-list rules,
copied unchanged from the npm registry's tarballs. Both are GPL-3.0; each
licence sits next to its file. Do not reformat them: their checksums are
how a copy is checked against the registry.

| File | Package | Tarball (`dist.integrity` matched the registry) | File SHA-256 |
| --- | --- | --- | --- |
| `scriptlets/scriptlets.corelibs.json` | [`@adguard/scriptlets`](https://github.com/AdguardTeam/Scriptlets) 3.0.1, `dist/scriptlets.corelibs.json` | `sha512-ZvOEuqAFGZP2ajcTUHxpO52apmG1VNebb43Qp0eYXukw0jnbCe8fK61cf/LEY0gqLZkjruCIut1RRRIAQiMmew==` | `de987bd6133f6cf6840d555ac655cef299e75b24885ab78ed4f4cdfd7eed782b` |
| `extended-css/extended-css.min.js` | [`@adguard/extended-css`](https://github.com/AdguardTeam/ExtendedCss) 2.3.0, `dist/extended-css.min.js` | `sha512-NK4py7MZQiVmhObTfsGdLaIwpcnGoWGz6aAivuN8vntR0MtOrBhRnv/jVUUl+C20D+xOr9gfY6ZlzMWEP1PPsQ==` | `8ca30a10c31f48b3a383de91d9ce440de7e6880eb98107a5f0edd301a50be7d1` |

- The scriptlets file holds each scriptlet's function source under all of
  its names; the app composes the call for the scriptlets a page needs
  (`ScriptletLibrary` in BrowserCore), so a page gets only those. It leaves
  out `google-ima3-dai` and `cxense`, the scriptlets that contact hosts of
  their own; `ScriptletNetworkTests` fails when a kept one names `fetch`,
  `XMLHttpRequest`, `sendBeacon`, `WebSocket` or `EventSource` without a
  reviewed reason.
- Extended CSS is injected only into pages with an extended CSS rule.
- What was checked: [`docs/audits/2026-11-07-safariconverterlib.md`](../../../docs/audits/2026-11-07-safariconverterlib.md),
  for Scriptlets 2.6.0 [`docs/audits/2026-12-04-scriptlets-2.6.0.md`](../../../docs/audits/2026-12-04-scriptlets-2.6.0.md),
  and for 3.0.0 and 3.0.1 [`docs/audits/2026-12-16-scriptlets-3.0.0.md`](../../../docs/audits/2026-12-16-scriptlets-3.0.0.md).

The licences and this file are left out of the app bundle (membership
exceptions in the project).

To update, from a scratch folder on the external disk:

```bash
npm view @adguard/scriptlets@<version> dist.tarball dist.integrity
curl -sSfO <tarball>
echo "sha512-$(openssl dgst -sha512 -binary <file>.tgz | base64)"   # must equal dist.integrity
tar -xzf <file>.tgz
```

then read the new files for network calls and `eval` as the audit did, copy
`package/dist/…` and `package/LICENSE` here, and update this table and
`docs/SOURCES.md`.
