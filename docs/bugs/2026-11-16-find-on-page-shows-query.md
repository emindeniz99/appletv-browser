# Find on Page shows the page what the user looks for

Status: open

Found on 2026-11-16 while going through everything the app's scripts put
into a page's DOM (docs/bugs/2026-11-16-page-sees-site-rules-style.md).

Seen in the code: Find on Page wraps every match in a `mark` element
(`PageScripts.find`), so the page's scripts can read what the user looks
for from the marks, and which match is current from its class. Its
scripts no longer run in the page's world (they used to, so the page
could also replace `String.prototype.toLowerCase` and read the query as
it was typed, or forge the counts), but the marks are in the DOM.

The words typed in the address field were also counted on the page by a
page-world script, so the page could read every address and search typed
while it was open; that part is fixed with this bug's sibling
(docs/bugs/2026-11-16-page-reads-typed-address.md).

A fix needs a highlight that is not in the DOM: WebKit's own find
(`WKWebView.find(_:configuration:completionHandler:)` selects the match,
which the page sees through `getSelection()`; the private
`_findString:options:maxCount:` draws WebKit's find overlay). Both need
measuring on tvOS.
