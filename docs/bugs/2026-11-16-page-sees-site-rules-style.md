# A page can see and remove the style element with its site's hidden elements

Status: open

Found on 2026-11-16 while checking Hide an Element against uBlock
Origin's advisory
[GHSA-cmqw-9r2w-6wv2](https://github.com/gorhill/uBlock/security/advisories/GHSA-cmqw-9r2w-6wv2).
The test server's `/picker-attack` reports it as `box=` and `rules=`
(docs/test-pages.md, row 12c).

Seen: the site's hidden elements and CSS go into the page as a `style`
element marked `data-wb-site-rules`, made by a script in WebKit's client
world. The client world has its own JavaScript and shares the page's DOM,
so the page's scripts find the element with `querySelector`, read its
text and can remove it. The picker's red outline, a `div` under `html`,
is in the DOM the same way while the picker is up. The code and
docs/engine.md said the page could not see or remove the style sheet.

What a site learns: that this browser hides something on it, and which
selectors and CSS the user keeps for that site. It learns nothing about
another site. What it can do: show its hidden elements again, and notice
the picker and change its markup under it (which changes only a rule for
its own site).

The advanced block-list rules' CSS goes in the same way
(docs/engine.md says the page cannot see or undo it); not checked here.

Not fixed: a style sheet the page cannot reach needs WebKit's user style
sheets (`_WKUserStyleSheet`, private) or another way in, to be chosen and
measured on tvOS first.
