# A page can read and drop the CSS an extension inserts

Status: open

Found on 2026-11-16 while going through everything the app's scripts put
into a page's DOM (docs/bugs/2026-11-16-page-sees-site-rules-style.md).

Seen in the code: an extension's `tabs.insertCSS` and
`scripting.insertCSS` adopt a constructed style sheet from the
extension's content world (`ExtensionScripting.styleScript`), and its
content scripts' `css` files go in as `style` elements
(`ExtensionRuntime`). `adoptedStyleSheets` is one list per document:
measured on the Mac's WebKit on 2026-11-16, a sheet adopted from the
client world was in the page world's `document.adoptedStyleSheets`, its
`cssRules` readable, and `document.adoptedStyleSheets = []` from the page
showed the element it hid again.

What a site learns: the CSS of the user's extensions on it, so which
extensions are installed. What it can do: undo it.

In Safari and Chrome, `insertCSS` is a user or extension style sheet the
page cannot reach. The same WebKit user style sheets the site rules now
use (`PageStyleSheet`; `cssOrigin` maps to the level) would do that here,
with `removeCSS` removing one sheet; WebKit has no call to remove one
user style sheet, so the web view would put back the rest, as
`BrowserWebView.applyStyleSheets` does. Not fixed with the site rules:
the extension runtime keeps the sheets per frame and per extension, and
its tests drive the scripts.

The blocker comparison
([`research/2026-11-21-ready-made-blockers.md`](../research/2026-11-21-ready-made-blockers.md#what-to-take),
2026-11-21) picks the same fix: `insertCSS` as user style sheets, like the
advanced rules' CSS
([`page-sees-advanced-css`](2026-11-16-page-sees-advanced-css.md)). It
found that uBlock Origin Lite, the comparison's runner-up, has exactly this
bug in our extension host, and the fix would hide its CSS from the page as
Safari does.
