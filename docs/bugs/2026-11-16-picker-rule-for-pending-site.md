# A page under the picker could have its element hidden on another site

Status: fixed (5b69e46e)

Found on 2026-11-16 by reading the code against uBlock Origin's advisory
[GHSA-cmqw-9r2w-6wv2](https://github.com/gorhill/uBlock/security/advisories/GHSA-cmqw-9r2w-6wv2).
Reproduced by `SiteStyleRulesTests.ruleIsForThePickedDocumentsSite` and
with the test server's `/picker-attack?nav=1` (docs/test-pages.md, row
12c).

Seen: Hide an Element kept its rule for the site of the tab's address.
The tab's address moves to a load's target when the load is allowed,
before the new document is there. A page can see the picker's outline
appear in its DOM, start a load of another site that answers slowly, and
stay on screen meanwhile. A click then asked "Hide This Element?" about
the page's own element and named the other site, and Hide kept the rule
for that site and its subdomains. With an element built to give the
selector `main` or `#content`, the other site's main content stayed hidden
on every later visit.

Cause: the site came from `tab.url`, not from the document the picker
read. The sign-in prompt had the same problem and takes its host from the
page (docs/privacy.md, Sign-in prompts and AutoFill).

Fix: the picker's answer carries `location.href` of the document it read,
taken in the client world, and `ElementPicker.Selection.site(inTabAt:)`
gives a site only when the tab's address is on the same one. Otherwise
the click answers "Point at an element first" and nothing is kept.

Seen in the simulator afterwards: with `/picker-attack?nav=1` the address
read the server's other name while the page was still shown, and the
click gave that toast and no question.
