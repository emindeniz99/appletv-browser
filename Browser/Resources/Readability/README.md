# Mozilla Readability (vendored)

Two files the app uses for Reader, copied unchanged from the npm registry's
tarball of [`@mozilla/readability`](https://github.com/mozilla/readability)
0.6.0 (Apache-2.0; the licence sits next to them). Do not reformat them:
their checksums are how a copy is checked against the registry.

Tarball `dist.integrity` (matched the registry on 2026-11-15):
`sha512-juG5VWh4qAivzTAeMzvY9xs9HY5rAcr2E4I7tiSSCokRFi7XIZCAu92ZkSTsIj1OPceCifL3cpfteP3pDT9/QQ==`

| File | From the package | SHA-256 |
| --- | --- | --- |
| `Readability.js` | `Readability.js` | `34dcab3d0832d0019f02990eed6b6124e029e8c32b9f0c6f2550544ff8dff174` |
| `Readability-readerable.js` | `Readability-readerable.js` | `a98d28805804c1986ceed470678a3f409f150ee7f1d227f8c8239c005d21de65` |
| `LICENSE.md` | `LICENSE.md` | `a5b1e8181751ce05b85b7bfaa832b785e87086250a5148e679d17ca9bdcfa958` |

- `Readability-readerable.js` defines `isProbablyReaderable(document)`. The
  app runs it in WebKit's client world after each page loads, to decide
  whether the page menu offers Show Reader (`ReaderScript.readerable` in
  BrowserCore).
- `Readability.js` defines `Readability`. The app runs it in the same world
  when Reader opens, on a copy of the document (`ReaderScript.show`), and
  draws the article it returns itself.
- 0.6.0 (2025-03-03) is the newest release on the registry. It is far older
  than the seven days a release waits before it is pinned.
- Not read line by line: the owner's rule of 2026-11-15 for a library this
  widely used (Firefox's Reader View is built on it). A search of both files
  found no `fetch`, `XMLHttpRequest`, `eval` or `new Function`. Readability
  reads and changes only the copy of the document it is given.

These notes and the licence are left out of the app bundle (membership
exceptions in the project).

To update, from a scratch folder on the external disk:

```bash
npm view @mozilla/readability@<version> dist.tarball dist.integrity
curl -sSfO <tarball>
echo "sha512-$(openssl dgst -sha512 -binary <file>.tgz | base64)"   # must equal dist.integrity
tar -xzf <file>.tgz
```

then copy `package/Readability.js`, `package/Readability-readerable.js` and
`package/LICENSE.md` here, update this table, `docs/SOURCES.md` and
`THIRD_PARTY_NOTICES.md`, and check Reader on the test server's `/reader`
pages (`ReaderTests`).
