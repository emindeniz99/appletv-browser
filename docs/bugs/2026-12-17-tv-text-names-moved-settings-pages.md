# The TV's own text sends you to Settings pages that are now rows of General

Status: fixed (11a3f716)

Found in the tracked-sources check of 2026-12-17
([`research/2026-12-17-tracked-sources.md`](../research/2026-12-17-tracked-sources.md)),
while checking that the path lint added for the phone's text
([`2026-12-16-unpaired-page-names-a-removed-menu.md`](2026-12-16-unpaired-page-names-a-removed-menu.md))
covered the app's own strings. It did not: it read only the panel's and
the loader's tables.

## What happened

Settings became pages in `5d8670ee` (2026-11-14), and Userscripts and
Extensions became rows of General. The docs were renamed then
(`d32b5ab4`); four strings the TV shows were not, in any language:

- the toast after userscript updates: "See Settings > Userscripts."
- the alert after hiding an element: "Settings > Userscripts lists it."
- the alert when no more site rules fit: "Delete one in Settings >
  Userscripts."
- the extension install sheet's note on optional access: ", in Settings >
  Extensions"

A person following them finds no Userscripts or Extensions page on the
first screen of Settings.

## Fix

The four strings now name Settings > General > Userscripts and Settings >
General > Extensions, and each of the eleven translations adds that
language's own word for General from the catalog. Their keys changed with
the English, so the catalog entries were renamed with their translations.

`lint:strings` now checks the Localizable catalog's Settings paths too
([`localization.md`](../localization.md#what-the-lint-checks)), with two
rules the app's text needed: a name the app fills in (`%@`, an
extension's name) ends a path, and a path in the same sentence as "the
Apple TV's" is tvOS's own Settings app, which the app does not draw. Run
against the old catalog it reported these four strings and nothing else.

Four code comments, `docs/engine.md` and a page of the test server named
the old paths too; they name the new ones.
