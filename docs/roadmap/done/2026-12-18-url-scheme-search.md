# Links into the app, with a search form (C51)

The comparison's row asked to document the `appletvbrowser://` scheme for
launchers and Shortcuts: open an address, search. The code had only the
open form, built for the Top Shelf.

- `appletvbrowser://search?q=<words>` searches with the engine of the
  profile in front when the link comes, through the same path as Siri. An
  empty or missing `q` opens nothing.
- The README's "Links into the app" lists both forms, how the page opens
  (the start page's tab, else a new tab; the profile picker and a PIN
  first) and simulator lines to try them. tvOS has no Shortcuts app; the
  section points at Siri's App Shortcuts and the phone's Open on TV
  Shortcut instead.

The approaches compared are in
[`c51-document-url-scheme.md`](../candidates/c51-document-url-scheme.md).

Checks: `ShelfLinkTests` (`searchLink`, `emptySearchOpensNothing`,
`openLinkIgnoresEngine`), a search link opened with `simctl openurl` in
the simulator, and device checklist item 108.

Commits: `1e1d3da8` and `5ccd46c2` (swift-format).
