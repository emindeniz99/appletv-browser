# AdGuard's JavaScript libraries (vendored)

Two files the app injects into pages for the advanced block-list rules,
copied unchanged from the npm registry's tarballs. Both are GPL-3.0; each
licence sits next to its file. Do not reformat them: their checksums are
how a copy is checked against the registry.

| File | Package | Tarball (`dist.integrity` matched the registry) | File SHA-256 |
| --- | --- | --- | --- |
| `scriptlets/scriptlets.corelibs.json` | [`@adguard/scriptlets`](https://github.com/AdguardTeam/Scriptlets) 2.6.0, `dist/scriptlets.corelibs.json` | `sha512-XPvhyooHC3MqQG7NZS/NZYHnneAFHGnmxo5KxK3ec1AJHHCrODZ4fjhFDqSC22aKyDTqJBQ0E0I2r2SSb+Vi2g==` | `3dd0edf57584801cef2992c21feaf9ba3a7b6c7500b5dbac510369553f98fb27` |
| `extended-css/extended-css.min.js` | [`@adguard/extended-css`](https://github.com/AdguardTeam/ExtendedCss) 2.3.0, `dist/extended-css.min.js` | `sha512-NK4py7MZQiVmhObTfsGdLaIwpcnGoWGz6aAivuN8vntR0MtOrBhRnv/jVUUl+C20D+xOr9gfY6ZlzMWEP1PPsQ==` | `8ca30a10c31f48b3a383de91d9ce440de7e6880eb98107a5f0edd301a50be7d1` |

- The scriptlets file holds each scriptlet's function source under all of
  its names; the app composes the call for the scriptlets a page needs
  (`ScriptletLibrary` in BrowserCore), so a page gets only those. It leaves
  out `google-ima3-dai`, the one scriptlet that contacts hosts of its own.
- Extended CSS is injected only into pages with an extended CSS rule.
- What was checked: [`docs/audits/2026-11-07-safariconverterlib.md`](../../../docs/audits/2026-11-07-safariconverterlib.md),
  and for Scriptlets 2.6.0 [`docs/audits/2026-12-04-scriptlets-2.6.0.md`](../../../docs/audits/2026-12-04-scriptlets-2.6.0.md).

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
