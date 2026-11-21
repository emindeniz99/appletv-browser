# Dark Pages on WebKit's colour filter

The roadmap's first item under "Proven JavaScript in the page instead of
our own code" was Dark Reader's dynamic theme in place of the inversion.
Asked first to compare the alternatives (owner, 2026-11-16), the comparison
([`research/2026-11-16-dark-pages-alternatives.md`](../../research/2026-11-16-dark-pages-alternatives.md))
measured five engines in the simulator on four test pages and five
well-known sites. WebKit's colour filter, which Apple Mail uses, did better
than Dark Reader and the inversion. The owner chose it, with the inversion
as the fallback and no Dark Reader. Branch `feat/dark-reader`; the
comparison's spike is kept as a patch,
[`2026-11-16-dark-pages-engines-spike.diff`](../../research/2026-11-16-dark-pages-engines-spike.diff),
not for merging.
The rule is in [`engine.md`](../../engine.md#dark-pages).

- **The filter.** `-apple-color-filter: apple-invert-lightness()
  contrast(1.25)` on the root. WebKit inverts the lightness of each CSS
  colour as it paints and keeps its hue; pictures, video and canvases are
  painted as they are. White becomes `#202020`. Every tab's web view is
  made with the private `-[WKWebViewConfiguration _setColorFilterEnabled:]`
  (`WebKitColorFilterSwitch`, an optional bridge part); `WKPreferences`'
  own switch was not enough on tvOS 27.2.
- **Out of the page's reach.** The rule is a WebKit user style sheet at the
  user level, held the same way as the sites' rules. A second sheet, at
  the author level with no specificity, gives the root a white background,
  black text and blue links where the page sets none, since the filter
  leaves system colours alone (BBC News was white with light text without
  it; its logo, black blocks with white letters, now turns light with dark
  letters and reads, where the spike drew it dark on dark).
- **Which page.** Both sheets apply only under `data-wb-dark="on"` on the
  root, set from document start by a script in the client world, so the
  page is not drawn light first. When the document is parsed, a page dark
  by itself turns to `own` and is left alone, by the same test as before.
  Off, On, Automatic, the per-site choices, the live switch with the
  Appearance and private tabs work as before (`BrowserTab.applyDarkPages`
  sets or removes the attribute with no reload).
- **Fallback.** Where WebKit lacks the switch or user style sheets, or with
  `-WBTestNoColorFilter YES`, the inversion runs, now from document start,
  gated by the same attribute. Two bugs found in the comparison are fixed
  there: a picture in an inline `background:` shorthand, and pictures in
  open shadow roots (the Internet Archive's film pictures), came out as
  negatives. A picture from a style sheet still does.
- **Left alone.** Reader and the find highlight keep their colours; frames
  keep theirs, as before. A dark logo drawn as a picture stays dark: no
  engine compared could tell it apart.
- **What a page can see.** The attribute, so that Dark Pages is on; not the
  rule. Every web view parses `-apple-color-filter`, so a page can tell this
  browser from Safari with `CSS.supports`.

Code: `DarkPagesStyle` (BrowserCore); `WebKitColorFilterSwitch` and
`WebKitRuntime.canFilterColors` in `WebKitBridge.swift`;
`BrowserWebView.filtersColors` and its style sheets; `PageAddOns`' document
start script; `BrowserTab.applyDarkPages`. `PageScripts.darkPages` is gone.

Tests: package `DarkPagesStyleTests` (every rule gated by the attribute,
Reader and the find highlight left alone, the page's own colours winning
over the defaults, the turn-back list, the CSS intact in the script) and
`DarkPagesTests`; UI tests `DarkPagesTests` (colours sampled from the
screen on test page 13m: the filter darkens and keeps pictures exact, the
fallback darkens and turns pictures back, Off leaves the page, a page's
own dark theme is kept; test page 13n finds no trace of the rule), and,
run again, `FocusTransitions/testDarkPagesAutomaticFollowsTheAppearance`,
`testPrivateDarkPagesStayPrivate`, `testThisSiteChoicesAndReset`,
`testPageMenuChoicesStayPrivate`,
`ReaderTests/testTheThemeFollowsDarkPagesAndTheThemeRow` and
`PageIsolationTests`, all passing in the simulator.

Not on the Apple TV: [`device-checklist.md`](../../device-checklist.md)
24a to 24d (the filter is there, scrolling, memory, a slow page). The web
view's own white before a page's first paint remains, for every engine.

Commits: `8418765f` and `df801a68` (test page 13l), `be10b5cd` (the
comparison), `c5ae655d` (the colour filter), `8f6b7669` (the tests and
test pages 13m and 13n), and the docs commit after them.
