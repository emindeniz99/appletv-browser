# C51: document the URL scheme

Area: Other. Row C51 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

Done on 2026-12-18 ([`2026-12-18-url-scheme-search.md`](../done/2026-12-18-url-scheme-search.md)).

**What the code had.** `SceneDelegate` took one form,
`appletvbrowser://open?url=<address>` with an optional `resume=1`
(`ShelfLink.target(of:)`, built for the Top Shelf). The row asks for
"open an address, search", and there was no search form to document.

## Approaches compared

| | A: document `open` only | B: add `search?q=` beside `open` | C: App Intents for Shortcuts |
| --- | --- | --- | --- |
| A launcher can search | no: it must build the engine's URL itself, and the user's engine is unknown to it | yes, with the engine of the profile in front | no: tvOS has no Shortcuts app |
| New code | none | one parser and its tests (`ShelfLink.query(of:)`) | none on tvOS |
| Same as Siri | | yes: `SpokenInput.search`, the engine of the profile in front when the link comes | |

Chosen: **B**. The README's "Links into the app" lists both forms, how the
page opens (start page tab, else a new tab; the picker and a PIN first),
and simulator lines to try them. A link with an empty or missing `q`
opens nothing, as an `open` link with no web address does. Siri's App
Shortcuts and the phone's Open on TV Shortcut stay where they are
documented; the README points at both.
