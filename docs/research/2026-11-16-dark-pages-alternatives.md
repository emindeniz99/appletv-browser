# Dark Pages: which way to darken a page (2026-11-16)

Dark Pages inverts a light page today: `html{filter:invert(1) hue-rotate(180deg)}`
with pictures, video, canvases and frames inverted back, added when the page
has finished loading, and left off a page whose body is already dark
([`engine.md`](../engine.md#dark-pages)). The roadmap's next item swaps that
for Dark Reader's dynamic theme. The owner asked on 2026-11-16 for the
alternatives to be compared first: Dark Reader was named only because the
extension host had been proved with it.

Measured in the Apple TV 4K (2nd generation) simulator, tvOS 27.2, with a
Debug build of `feat/dark-reader` plus a throwaway switch, `-WBDarkEngine`,
that picks the engine for one launch. The switch and the harness
(`scripts/research/dark-compare.mts`) are kept as
[`2026-11-16-dark-pages-engines-spike.diff`](2026-11-16-dark-pages-engines-spike.diff),
a patch on `df801a6` that is not for merging. It leaves out the unchanged
copy of Dark Reader 4.9.135 (MIT) the spike loaded from
`Browser/Resources/DarkReader/darkreader.js`; put that file back from the
`darkreader` npm package at the same version to run it again. Each
page loaded in a fresh launch of the app, drawn Dark, three times per
engine. Test pages: `/article` (light text), `/heavy` (5,000 rows and a long
script), `/dark-mix?images=40` (test page 13l: the hard cases, with 40
pictures) and `/demo/home?site=sky` (a page with its own dark theme). Then
five well-known sites once per engine: Wikipedia, BBC News, Hacker News,
GitHub and the Internet Archive.

## The recommendation

**Decided (owner, 2026-11-16): the colour filter, with today's inversion
from document start where WebKit has no filter; no Dark Reader.** Built on
`feat/dark-reader` ([`engine.md`](../engine.md#dark-pages)). With the
browser's default colours in place, BBC News's logo (black blocks, white
letters) turns light with dark letters and reads, where the spike below drew
it dark on dark.

As handed to the owner, before the decision:

1. **WebKit's colour filter**, the way Apple Mail darkens light mail:
   `:root{-apple-color-filter: apple-invert-lightness() contrast(1.25)}` from
   document start, with the private switch
   `-[WKWebViewConfiguration _setColorFilterEnabled:]` set on every web view.
   WebKit inverts the lightness of each CSS colour as it paints and keeps its
   hue; pictures, video and canvases are painted as they are. It reads no
   style sheet, adds no library to the page, and cost nothing measurable.
   It was right on every test case and site but two: a dark logo drawn as a
   picture stays dark, as with every candidate, and BBC's logo, an inline
   SVG, turned dark too. It needs three things of ours: a white background
   on the root, set before the page's own styles (a page that sets none
   shows the canvas's system white, which the filter leaves alone: BBC News
   came out white with light text before this); the dark-page test, so a
   page with its own dark theme is left alone; and today's invert as the
   fallback where the switch is missing.
2. **Dark Reader's dynamic theme** (MIT), if the owner prefers its palette
   and its per-site fixes list. Its colours were the best where it could
   read the page's styles. It failed three cases the colour filter got
   right: a card styled from another origin without CORS (white, with light
   text), the Internet Archive's header (the same), and Wikipedia's icons
   (dark on dark). The first needs a fetch by the app to fix, a new way for
   any page to read `text/css` from any address the TV reaches; it patches
   prototypes in the page's own world; and it took 3 to 8 MB more per page.
3. **Today's invert from document start**: the fallback for either. Moving
   it to document start removes the light page shown while a slow page
   loads (6.2 s of light on a page held 4 s, against 2.5 s), and Dark
   Reader's broader turn-back list fixes the CSS background picture it
   inverted. It turns every hue around and inverted the Internet Archive's
   film pictures into negatives.

WebKit's own Adaptive Dark Mode, in Safari 27.3, would beat all three, but
tvOS 27.2 does not have it. Check again with each tvOS release.

## Measured

Median of three launches. Simulator figures on the local test server, so
loads are fast, and differences between engines of less than about 200 ms
are within the spread between launches of the same engine.

| `load` event, ms | Off | Invert (today) | Invert from start | Colour filter | Dark Reader |
| --- | --- | --- | --- | --- | --- |
| `/article` | 98 | 164 | 142 | 176 | 142 |
| `/heavy` | 493 | 391 | 453 | 598 | 626 |
| `/dark-mix?images=40` | 371 | 867 | 479 | 431 | 700 (466 to 1,095) |
| `/demo/home` (own dark theme) | 381 | 286 | 294 | 132 | 253 |

| Web content process footprint, MB | Off | Invert | Invert from start | Colour filter | Dark Reader |
| --- | --- | --- | --- | --- | --- |
| `/article` | 58 | 58 | 58 | 61 | 61 |
| `/heavy` | 88 | 92 | 97 | 89 | 96 |
| `/dark-mix?images=40` | 70 | 71 | 71 | 71 | 74 |
| `/demo/home` | 63 | 63 | 63 | 64 | 67 |

The flash: the screen was recorded from launch to the probe, and each frame
whose middle of the screen averaged light (luma over 140 of 255) counted.

| Light on screen, ms | Off | Invert | Invert from start | Colour filter | Dark Reader |
| --- | --- | --- | --- | --- | --- |
| `/article` | 5,100 | 767 | 533 | 500 | 600 |
| `/heavy` | 6,500 | 1,000 | 1,067 | 1,467 | 1,200 |
| `/dark-mix?images=40` | 6,767 | 1,400 | 667 | 733 | 867 |
| `/dark-mix?slow=4` (`load` held 4 s by a slow picture; 2 runs) | — | 6,150 | 2,550 | 2,384 | 1,534 |

Every recording, whatever the engine, has 0.4 to 2.8 s of pure white (luma
235) before the page's first paint: the web view's own background, which no
engine touches. A web view that is not opaque over the browser's dark
backdrop should remove it for all of them; not tried. Beyond that, an
engine that works from document start shows no light page, while today's
invert shows the whole page light until the `load` event. CPU time of the
web content process on the slow page was 0.8 to 0.95 s for every engine.

What each engine did (screenshots kept outside the repository):

| Case | Invert | Invert from start | Colour filter | Dark Reader |
| --- | --- | --- | --- | --- |
| Text, the page's own boxes | Light on pure black; hues turned 180° | The same | Light on `#202020`; hues kept | Light on `#181a1b`; hues kept |
| Box from an inline style (pale yellow) | Dark brown | Dark brown | Dark olive, yellow text | Dark olive |
| Card from another origin, no CORS | Dark | Dark | Dark | **White, light text** |
| Pictures, video | Kept (inverted twice) | Kept | Kept (untouched) | Kept (untouched) |
| CSS background picture (`background:` shorthand) | **Negative** | Kept | Kept | Kept |
| Canvas | As drawn (white) | As drawn | As drawn | As drawn |
| Dark logo picture, transparent background | Dark on black | Dark on black | Dark on dark grey | Invisible |
| Page with its own dark theme | Kept | Kept; inverted until `DOMContentLoaded`, too short to see on the test page | The same | Re-coloured, still dark |
| Wikipedia | Good; wordmark invisible | — | Good; wordmark dark | **Icons dark on dark**; wordmark dark |
| BBC News | Good | — | Good with the root's white; logo letters dark | Good |
| Hacker News | Good | — | Good | Good |
| GitHub (own dark theme) | Kept | — | Kept | Kept |
| Internet Archive | **Film pictures as negatives** | — | Good | **Header white, light text** |

## The candidates

### Today's invert

A CSS `filter` on the root, with pictures and media inverted back. Dark
Reader's Filter and Filter+ modes are the same idea (a CSS filter, or an SVG
`feColorMatrix`, with `inversion-fixes.config`, 44 KB, listing what to turn
back). So is Orion's: Kagi's `OrionBrowser/DarkMode` (MIT, 1 KB, last commit
2026-02-16) is `:root{filter:invert(90%) hue-rotate(180deg)}` with the same
kind of list; Kagi's staff call it "not comprehensive".

It reads no style sheet, so nothing styled from another origin escapes it.
Every colour turns to its opposite hue and lightness, pictures are drawn
twice through a filter, and what the turn-back list misses comes out as a
negative: today's selector misses a picture set with the `background:`
shorthand, and the Internet Archive's film pictures. It is added when the
page has loaded, so a page shows light until then.

### Today's invert from document start

The same CSS from document start, with Dark Reader's broader turn-back list
(any inline `url(`), and the dark-page test moved to `DOMContentLoaded`
(`invert-early` in the spike). A page with its own dark theme is inverted to
light until then, so such a page flashes light instead.

### WebKit's colour filter (`-apple-color-filter`)

A non-standard, inherited CSS property behind a WebKit setting that is off
by default (`ColorFilterEnabled`). Apple Mail uses
`apple-invert-lightness()` to darken light mail (WebKit commit
`e11b028d2a`), and since iOS 26 drops it for mail that has dark styles of
its own (`4a42bf61df`). Values are CSS filter functions plus
`apple-invert-lightness()`, which flips lightness and keeps hue. It changes
CSS colours as they are painted: text, backgrounds, borders, shadows,
gradients, and icons drawn with a CSS colour through a mask (Wikipedia's).
System colours are left alone, which is why a page with no background of
its own stays white without the root's white. Pictures, video and canvases
are not touched. Computed styles do not show it.

On tvOS 27.2 the switch that counts is the configuration's private
`_setColorFilterEnabled:`, set before the web view is made. With only
`WKPreferences`' setter and the `ColorFilterEnabled` feature switch on, the
property was dropped as the page's style sheet was parsed (`:root { }`,
`CSS.supports` false). With the configuration's setter as well it parsed and
painted.

- Plain `apple-invert-lightness()` makes white `#333333`; followed by
  `contrast(1.25)` it is `#202020`, with text still light.
- The app's own marks in the page are CSS colours too (the find highlight,
  focus outlines), so they need `-apple-color-filter: none`.
- The page can see the `style` element that carries it, and once the switch
  is on any page may use the property, so `CSS.supports('-apple-color-filter',
  'none')` tells this browser from Safari: one more bit for fingerprinting.
  Where the style goes should follow the fix for the site rules' `style`
  element that a page can read (being done on another branch).
- Private API, like most of what the app calls in WebKit: an optional bridge
  part ([`engine.md`](../engine.md#checking-the-bridge)), with today's invert
  where it is missing.

### WebKit's Adaptive Dark Mode

WebKit's own forced dark mode, internally AXCustomColorMode, which Safari
27.3 (beta since early November) ships as Adaptive Dark Mode: it keeps
sites with their own dark theme, reclassifies pictures as it paints, and
leaves computed styles alone so a page cannot detect it. Its classification
code is in Apple's closed WebKitAdditions. tvOS 27.2's `WKPreferences` has no
`_setAXCustomColorModeEnabled:` and no `AXCustomColorModeEnabled` feature
switch (measured). Six Colors reported that on iOS 27.3 it does not reach
apps' web views yet.

### Dark Reader's dynamic theme (MIT)

The npm package `darkreader` 4.9.135 (2026-11-06; `darkreader.js`, 362 KB,
SHA-256 `6bc5cb7bc3dd4014902a73898cfad95e07474755d64abbfe9e7bac02c2f59937`;
the tarball matched the registry's integrity), the release the extension
host was proved with. Released about monthly. Its per-site fixes list
(`dynamic-theme-fixes.config`, MIT, 843 KB, about 2,950 sites) took 83
commits in the 30 days before 2026-11-16; the repository has 1,462 open
issues and pull requests.

It reads every style sheet, writes a dark copy of each colour rule into its
own `style` elements, rewrites inline styles, analyses CSS background
pictures, and watches the DOM and the CSSOM. Not read line by line; the file
was searched for network, storage, code from strings, messaging and
`navigator`, and the parts found were read:

- **Network.** `fetch` only: same-origin style sheets and pictures, and
  `data:` addresses. A cross-origin style sheet or picture goes through the
  fetch method, which by default refuses. `setFetchMethod(window.fetch)` from
  its own content world is still the page's request, so CORS still applies.
  No `XMLHttpRequest`, `WebSocket`, `sendBeacon` or `EventSource`, no
  telemetry.
- **Code from strings.** No `eval`, no `new Function`.
- **Storage.** The page's `sessionStorage`: analysed picture details and the
  text of same-origin style sheets, keyed by address. The page can read and
  change both (changing them alters only its own look). They ride along
  with the session storage the app saves for a normal tab
  ([`storage.md`](../storage.md#tab-history)).
- **The page's own world.** To see rules a page adds through the CSSOM (as
  CSS-in-JS libraries do), it adds an inline `<script>` that replaces, in the
  page's world, `CSSStyleSheet`'s `insertRule`, `deleteRule`, `addRule`,
  `removeRule`, `replace` and `replaceSync`, `Element.attachShadow`,
  `Element.getElementsByTagName`, `Node.childNodes` and
  `Document.styleSheets` (filtered to hide its own sheets). The halves talk
  through `__darkreader__*` events on the document, which the page can send
  too. A page whose `script-src` refuses inline script blocks it, and Dark
  Reader then misses those rules.
- **Marks.** `<meta name="darkreader">`, `data-darkreader-mode` and
  `data-darkreader-scheme` on the root, `.darkreader` style elements; a page
  can turn it off with `<meta name="darkreader-lock">`.

Fixing the other-origin case means a fetch by the app. Limited to `text/css`
answers, without cookies, with size and time caps, it would still let any
page read any style sheet the TV can reach, on the local network included,
by naming it in a `<link>`.

### The page's own dark theme

What the app already does: the web view follows the app's appearance, so a
page with `prefers-color-scheme` styles is dark while the app is drawn Dark
(`/demo/home` with Dark Pages off; GitHub). It is the best result where it
exists and costs nothing, and every candidate above keeps it. It exists on
few sites: `prefers-color-scheme` was on about 8% of pages in the HTTP
Archive's 2022 Web Almanac and on 5.11% of about 100,000 home pages in
Project Wallace's 2026 survey (style sheets only). Among the sites people use
most it is more common (GitHub and X follow it; YouTube has "Use device
theme"), but Wikipedia is light for a reader who is not logged in, and BBC
News declares `color-scheme: only light`.

### Hand-made per-site styles

Dark Reader's fixes list is the largest maintained set of per-site
corrections, and it works only with Dark Reader's engine. Stylus styles on
UserStyles.world each carry their own licence, often none (all rights
reserved). catppuccin's userstyles (MIT, 136 styles) cover YouTube,
Wikipedia, GitHub, Google, Reddit and X, and no news site. They look best
where they exist, cost upkeep per site, and mostly cover sites that already
have a dark theme.

### What other browsers do

| Browser | What it does | Here? |
| --- | --- | --- |
| Chrome, Edge, Opera ("Force dark pages"), Vivaldi, Samsung Internet, Android WebView (`setAlgorithmicDarkeningAllowed`) | Blink's Auto Dark Mode (BSD): inverts CSS colours in CIELAB lightness as it paints; pictures of 64 by 64 or less go through a classifier and may be inverted, larger ones are left alone; `color-scheme: only light` opts a page out | No, it is in the rendering engine. The colour filter is WebKit's nearest equivalent, without the classifier |
| Safari 27.3 (beta) on iOS, iPadOS, macOS | Adaptive Dark Mode (above) | Not in tvOS 27.2 |
| Safari to 27.2 | Nothing; iOS's Smart Invert is system-wide | No |
| Orion (Kagi) | A per-site Dark mode in Page Tweaks, Mac only; its script is a CSS invert | Yes; it is what we have |
| Firefox, Firefox for Android | No forced dark; Website appearance sets `prefers-color-scheme`; Override Colours is a high-contrast mode; Mozilla's community points to Dark Reader | Only the `prefers-color-scheme` part, which we have |

### Other extensions and libraries

| Project | How | Licence | Maintained | Here? |
| --- | --- | --- | --- | --- |
| Midnight Lizard | Its own colour engine, like Dark Reader's dynamic theme | MIT | Last commit 2025-12-24, 73 open issues and pull requests | As an extension; the same limits as Dark Reader, a smaller community |
| Dark Background and Light Text | A style sheet processor, simple CSS, or invert | MPL-2.0 | 2026-09-10, 147 open | Its processor needs readable style sheets, as Dark Reader does |
| Night Eye | Converts colours and small pictures | Proprietary, paid | — | No (licence) |
| Noir (Safari) | A dark style per site from the page's colours | Proprietary, paid | — | No (licence) |
| Darkmode.js | A `mix-blend-mode: difference` layer | MIT | Last commit 2022-05-29 | It inverts pictures and video too, and is dormant |
| Turn Off the Lights | A dimming layer | GPL-2.0 | Active | Not a darkening engine |

## What the TV must check

Whichever is chosen, on the Apple TV, in a private tab:

- That the configuration's `_setColorFilterEnabled:` exists and the property
  paints there.
- Scrolling: frame drops on a long page (`/heavy`, Wikipedia) with each
  engine against Off. Invert filters the whole page as one layer; the colour
  filter changes colours, not layers; Dark Reader rewrites styles while the
  page changes.
- The web content process's memory on `/dark-mix?images=40` and on a large
  news site, against Off: Dark Reader's 3 to 8 MB in the simulator matters
  more under the TV's memory limit.
- Time from the start of a load to a dark first paint on a real site over
  the network, and how long the web view's white shows before it.

## Sources

- Measurements: the spike branch's harness; screenshots and screen
  recordings were kept outside the repository.
- WebKit (github.com/WebKit/WebKit, read 2026-11-16):
  `Source/WebCore/css/CSSProperties.json` (`-apple-color-filter`),
  `Source/WTF/Scripts/Preferences/UnifiedWebPreferences.yaml`
  (`ColorFilterEnabled`, `AXCustomColorModeEnabled`),
  `Source/WebKit/UIProcess/API/Cocoa/WKPreferencesPrivate.h` and
  `WKWebViewConfigurationPrivate.h`, commits `e11b028d2a`, `4a42bf61df`,
  `d6f958d63e` and `bab63831f8`.
- Chromium: `third_party/blink/renderer/platform/graphics/dark_mode_filter.cc`
  and `dark_mode_image_classifier.cc`;
  <https://developer.chrome.com/blog/auto-dark-theme>;
  <https://developer.android.com/develop/ui/views/layout/webapps/dark-theme>.
- Safari 27.3:
  <https://sixcolors.com/post/2026/11/safari-update-brings-vertical-tabs-adaptive-dark-mode-ai-integration/>.
- Orion: <https://github.com/OrionBrowser/DarkMode>,
  <https://help.kagi.com/orion/features/page-tweaks.html>.
- Dark Reader: <https://github.com/darkreader/darkreader> and the npm
  tarball of 4.9.135.
- Adoption: <https://almanac.httparchive.org/en/2022/css>,
  <https://www.projectwallace.com/the-css-selection/2026>.
- Extensions: the repositories Midnight-Lizard/Midnight-Lizard,
  m-khvoinitsky/dark-background-light-text-extension, sandoche/Darkmode.js,
  turnoffthelights/Turn-Off-the-Lights-browser-extension and
  catppuccin/userstyles on GitHub.
