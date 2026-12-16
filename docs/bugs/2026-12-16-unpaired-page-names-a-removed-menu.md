# The phone's "Not paired" page sends you to a menu the TV no longer has

Status: fixed (080bf1ef)

Found in the first-time user's walkthrough
([`2026-12-16-first-time-walkthrough.md`](../research/2026-12-16-first-time-walkthrough.md)),
Debug build of `0fe82ec9`, the TV's own page opened on a phone-sized
browser.

## What happened

A phone that opens the TV's page without a pairing sees "Not paired" and:

> On the TV, open the menu, choose Phone Remote, and scan the code with
> your phone's camera.

The TV has no menu with a Phone Remote row. The old Play/Pause menu
(`BrowserMenuView`) went in design stage 6d
([`engine.md`](../engine.md#the-old-menu-and-where-its-buttons-went)).
Pairing now starts at Settings > Phone Remote > Pair a Phone, which is
what the TV's own search screen says ("To type on your phone, choose Pair
a Phone in Settings > Phone Remote."). A person following the phone's text
opens the toolbar and the page menu and finds nothing.

![The phone's Not paired page](../research/2026-12-16-first-time-walkthrough/p1-phone-not-paired.webp)

## Where the text lives

`unpairedText` in `Packages/BrowserCore/Loader/src/loader.ts` and in all
eleven tables under `Loader/src/languages/`, built into
`Sources/BrowserRemote/Panel/loader.html` and the public copy
`Loader/site/index.html` (`mise run loader`). The text dates from the
first loader (`35f79f1e`), when the menu still had the row.

## Possible fix

"On the TV, open Settings > Phone Remote > Pair a Phone, and scan the
code with your phone's camera." in every language, using each language's
own names for Settings and Pair a Phone from the app's String Catalog,
then `mise run loader` and `lint:loader`. A check that would have caught
it: a test that every Settings path the loader's strings name exists in
the app's catalog, as `lint:doc-refs` does for the docs.

## Fix

The loader's `unpairedText` now reads "On the TV, open Settings > Phone
Remote > Pair a Phone, and scan the code with your phone's camera.", and
each of the eleven languages names the same three places with the app's
own words for them from the String Catalog.

`lint:strings` now checks every place the panel and the loader name on the
TV ([`localization.md`](../localization.md#what-the-lint-checks)): a
Settings path starts at a page of `SettingsPage`, every later name is a
label the app shows, each translation holds that language's labels, and
"the menu" fails outright. Run against the old text, it reported this
string and nothing else.
