# Built-in userscripts (vendored)

Userscripts that ship with the app, off until the user turns them on in
Settings > General > Userscripts. Copied unchanged; do not reformat them, their
checksums are how a copy is checked.

| File | From | Licence | SHA-256 |
| --- | --- | --- | --- |
| `popupblocker.user.js` | [AdguardTeam/PopupBlocker](https://github.com/AdguardTeam/PopupBlocker) tag `v2.5.117` (commit `482cefe`), the release's userscript, byte for byte the file at `https://userscripts.adtidy.org/release/popup-blocker/2.5/popupblocker.user.js` on 2026-11-07 | LGPL-3.0 (`popupblocker.LICENSE`, the repository's `LICENSE` at that commit) | `892ebe701e929c267b10d5ad0700ec3e8112cd91bf90250ef004c2d9f3a82870` |

What was read before it came in (2026-11-07):

- Grants `GM_getValue`, `GM_setValue`, `GM_deleteValue`, `GM_listValues`,
  `GM_getResourceURL` and `unsafeWindow`, so it runs in the page's world with
  the GM bridge (docs/engine.md, Userscripts). It stores `allowed` and
  `silenced` (comma-separated domains), `ver` and `#id`.
- `GM_getResourceURL` builds the `@font-face` rules of its alert from six
  `@resource` fonts on `userscripts.adtidy.org`. The browser fetches no
  `@resource`, gives an empty address, and the alert uses a system font.
- Network: `flushPageCache()` sends one `GET` of the page's own address with
  `no-cache` headers when its instance id or its lists change. Its alert's
  Options menu has Manage preferences, which opens
  `https://popupblocker.adguard.com/release/v1/options.html` with
  `window.open`. The alert takes only trusted events, so none of its
  controls answers the remote yet
  (`docs/bugs/2026-12-17-popup-blocker-notice-ignores-remote.md`). On that options page (and its two mirrors) it
  blocks nothing and hands the page an `optionsApi` with its lists.
- No `eval`, `new Function`, `GM_xmlhttpRequest` or script elements in the
  code path that runs on WebKit (the `<script>` path is for Firefox's
  `InstallTrigger` only).

AdGuard Extra is not here: its repository has no licence and its script is
obfuscated, so the app lists it in Settings and installs it from AdGuard's
server through the install sheet, which says whether the file is the one
reviewed (`CuratedUserscript`).

These notes and the licence are left out of the app bundle (membership
exceptions in the project).

To update: download the release's userscript, compare it with the file on
`userscripts.adtidy.org`, read the diff for new grants, network calls and
`eval`, replace the file, and update this table, `docs/SOURCES.md` and
`THIRD_PARTY_NOTICES.md`.
