# The rule that hides cookie banners in advance keeps a new page busy

Status: fixed (35f6cdd0)

Found on 2026-12-24 while looking for what Answer Cookie Banners still cost
after [the text scan](2026-12-23-cookie-text-scan-keeps-the-page-busy.md) was
off. It does not delay when a page is seen; it keeps the page busy right after.

## Cause

autoconsent hides the banners it knows until it has answered them. It sends
one rule, `:is(<1,042 selectors>) { opacity: 0 … }`. WebKit files a rule under
the id, class or tag its selector ends in, and tries it only on elements that
have it. An `:is()` list has no such end, so WebKit tried all 1,042 selectors
on every element of the page, 178 of them with `:has()`.

The `:is()` is ours: it keeps one selector WebKit cannot parse from taking the
whole list with it ([README](../../Browser/Resources/Autoconsent/README.md)).

## Fix

The app writes the rule out as one rule for each selector before it gives it
to WebKit (`CookieBannerPrehide.ruleForEachSelector`). The same elements are
hidden, a selector WebKit cannot parse still drops only itself, and the
vendored bundle is unchanged. WebKit parses all 1,042.

What stays the same, and why:

- **Which elements are hidden.** A list in `:is()` matches what its selectors
  match one by one.
- **How strongly.** The list took the weight of its strongest selector for all
  of them; each has its own now. That decides nothing here: the sheet is the
  user's, whose `!important` beats the page's whatever the weight. Of the
  browser's other sheets at that level only the text viewer's sets one of the
  same three properties, on a button of its own.
- **For how long.** The rules are still one sheet, put in and taken out by the
  same calls.

## Measured

tvOS simulator, Release, quiet Mac, a page built like a site's, the median of
22 loads, each on another host name than the last: ms until the main thread is
free after the first frame callback
([research note](../research/2026-12-24-when-a-page-is-seen.md)).

| | 1,000 elements | 5,000 elements |
|---|---|---|
| setting off | 20 | 65 |
| before | 68 | 204 |
| after | 59 | 151 |

When the page is seen does not change, or by one display frame. On a large
page sent in two parts its top is painted 25 ms sooner. Not measured on the
Apple TV.

## Tests

- `CookieBannerPrehideWebKitTests`: in the Mac's WebKit both forms hide the
  same elements of a page with an element for every selector, all of them show
  again once the sheet is out, and a selector WebKit cannot parse drops only
  itself.
- `PageIsolationTests.testThePageCannotSeeTheCookieBannerPrehide`: the banner
  is hidden until it is answered and no longer, over a page rule of two ids
  with `!important`.
- `CookieBannerMessageTests.prehideRules`: the rules, with commas and brackets
  inside selectors, and CSS of another form left as it is.
- `CookieBannerMessageTests.vendoredPrehideRules`: every selector of the
  vendored rules gets its own rule, none lost or cut.
