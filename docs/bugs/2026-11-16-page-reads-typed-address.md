# The open page could read every address and search typed over it

Status: fixed (2751a149)

Found on 2026-11-16 while going through everything the app's scripts put
into a page's DOM and the page's world
(docs/bugs/2026-11-16-page-sees-site-rules-style.md).

Seen: while the search screen is open over a page, its Find on This Page
row counts the typed words on the page, 300 ms after the typing settles
(`AddressSearchView.countOnPage`). The count ran `PageScripts.findCount`
through `BrowserTab.evaluate`, in the page's own world, with the typed
text as a string in the script. The script calls `toLowerCase` and
`indexOf` on it, so a page that replaced `String.prototype.toLowerCase`
received the text: every address and search the user typed while the page
was open, whether or not it was meant for that page. Find on Page's own
scripts (`find`, `findStep`, `findClear`) ran there too, so the page could
also forge the counts the find bar shows.

Reproduced by `PageIsolationTests.testThePageCannotReadWhatIsTypedInTheAddressField`:
over `/typed-leak` (docs/test-pages.md, row 12d), typing `wbtypedsecret
words` in the address field handed the page that text through
`toLowerCase`.

Fixed: the count and Find on Page run in the main frame's client world
and nowhere else (`BrowserTab.evaluateClientWorld`), where the page's
replaced methods are not seen. A WebKit without content worlds counts
nothing rather than running them in the page's world.

Find on Page's highlights were `mark` elements in the page's DOM, so the
page saw what the user looked for on it; since 2026-11-21 WebKit draws them
and the page sees only its scroll
(docs/bugs/2026-11-16-find-on-page-shows-query.md).
