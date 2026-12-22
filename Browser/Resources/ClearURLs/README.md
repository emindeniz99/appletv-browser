# ClearURLs rules (vendored)

`data.min.json` from [ClearURLs/rules](https://gitlab.com/ClearURLs/rules)
at commit `dd46755c39562a13725c5b226cf41e47720b545b` (2026-12-12),
unchanged, with its licence (LGPL-3.0). The app reads it with
`TrackingParameters` (BrowserCore) to take tracking parameters out of
addresses before they load.

| File | SHA-256 |
| --- | --- |
| `data.min.json` | `91877cce581f2cc7926c3ef944d4cebc22b14cf2635ea2d8148a3c1caaf02203` |
| `LICENSE` | `da7eabb7bafdf7d3ae5e9f223aa5bdc1eece45ac569dc21b3b037520b4464768` |

It is data only: 206 providers, each a URL pattern with parameter-name
rules, exceptions, redirections and raw rules. The app skips the ten
"complete providers" (blocking is the block lists' job), the referral
marketing rules, and fragments; see the header of
`TrackingParameters.swift`.

These notes and the licence are left out of the app bundle (membership
exceptions in the project).

To update, from a scratch folder on the external disk:

```bash
curl -sS "https://gitlab.com/api/v4/projects/ClearURLs%2Frules/repository/commits?per_page=5"
curl -sSfo data.min.json "https://gitlab.com/ClearURLs/rules/-/raw/<commit>/data.min.json"
curl -sSfo LICENSE "https://gitlab.com/ClearURLs/rules/-/raw/<commit>/LICENSE"
```

then copy both here, run the BrowserCore tests (`TrackingParametersTests`
reads this file), and update this table and `docs/SOURCES.md`.
