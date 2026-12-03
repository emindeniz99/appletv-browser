# The rule guard's question names the site of a load that has not committed

Status: open

Found on 2026-12-03 by the security review of everything since `603f6ef`
([audit](../audits/2026-12-03-review-since-1116.md), L2), low. Read from
the code at main `00282b28`; not run.

## What happens

The advanced-rule guard's report comes from the document on screen, two
seconds after its load, and carries no address
(`AdvancedRuleGuard.script`). The tab pairs it with the web view's address
(`Browser/Browser/BrowserTab.swift:2228-2230`, `webView.url ?? url`).
While a load is pending WebKit reports the next page's address although
the old page is still on screen ([`privacy.md`](../privacy.md), Sign-in
prompts and AutoFill). So the question, its title and its answer go to
the site being loaded
(`Packages/BrowserCore/Sources/BrowserCore/AdvancedRuleGuard.swift:112-117`,
`Browser/Browser/BrowserViewController.swift:5208-5246`,
`BrowserTab.swift:780-791`).

## The scenario

Page A arranges to look broken, as
[`rule-guard-steered-by-page`](2026-11-16-rule-guard-steered-by-page.md)
describes, with an element one of the lists' generic hiding rules
matches. Just before the check runs it starts a load of another site's
address that does not answer, such as `https://b.example:81/`. The TV then
asks, over A's page: "A block list rule may be breaking b.example".

- Turn Off on This Site turns that generic rule off on b.example and its
  subdomains, for good.
- Keep Blocking stops the guard from asking about b.example until the app
  quits.

A borrows a name the user trusts for a question about A's own page, and
the answer lands on a site that was never measured. The cost is small: one
cosmetic rule on one site. The question is dropped only when a document
commits (`ruleQuestion = nil` in `webViewDidCommitLoad`), and this load
never does.

The picker had the same mistake and now takes the site from the page's own
answer ([`picker-rule-for-pending-site`](2026-11-16-picker-rule-for-pending-site.md));
sign-in prompts read `location.origin` in the page.

The same reading decides two older choices in `BrowserTab.swift`: This
Site > Pop-ups (`:2160`, `:2196`) and Autoplay (`:2276`). A page that
starts a load to a site whose Pop-ups is Allow opens windows without a
click while it waits.

## Suggested fix (small)

The guard's script adds `location.href`, read in the client world, to its
report, or the tab takes the frame's own address as the stream capture
does (`frame.documentURL`). A report whose document is not the committed
page is dropped. The pop-up and autoplay choices read `committedPage`. A
test on the test server's `/rule-guard` starts a slow load before the
check and expects no question.
