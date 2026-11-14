# Smart focus never reaches a page's content after a large hidden menu

Status: fixed (7fa95f0)

Found in the owner's site trial (2026-11-14, tvOS 27.2 simulator, main
`2648f83`). On one site, on its home page and on every content page, the
ring lands on two header items. After that, Down only scrolls the page and
no tile, episode card or player ever gets the ring.

What we know:

- The page has about 15,900 elements. The content tiles are plain
  `<a href>` cards, but the first of them is element 14,910 in document
  order. Before it sits a hidden (`display: none`) navigation menu of about
  4,900 `<li>` items.
- `linkTargets` (`Packages/BrowserCore/Sources/BrowserCore/PageLinks.swift`)
  walks `querySelectorAll('*')` in document order and stops after 6,000
  elements (`limit = 6000`). Hidden markup uses up the budget, so the scan
  never reaches the tiles.

Next: spend the budget on elements that can be drawn (skip subtrees with no
box), keep the cost bound the scanner's comment promises, and test it with a
fixture that puts a large hidden menu before a grid of links.

## Cause and fix

Confirmed: the walk was `querySelectorAll('*')`, so the hidden menu's
elements counted against the budget one by one. The scanner now walks the
tree itself and skips a subtree whose root has no box and whose style is
`display: none`, so such a subtree counts as one element however large.
`display: contents` has no box either but draws its children, so it is
still walked. The bound stays 6,000 elements looked at.

Tests: `LinkTargetsTrialTests` `hiddenMenuBudget` (failed before) and
`drawnBudget` (the bound still holds for drawn elements);
`LinkModeTests.testRingReachesContentAfterALargeHiddenMenu` on
`/links?kind=hidden-menu` (failed before: the ring stayed on the logo).
Not checked on the trial's site itself.
