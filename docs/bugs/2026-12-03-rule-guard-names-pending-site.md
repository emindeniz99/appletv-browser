# The rule guard's question names the site of a load that has not committed

Status: fixed (83ad8f9d)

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

## Fix

The rule the picker, the sign-in prompts and extensions already follow is
now one type, `ShownPage` in BrowserCore: the page the main frame last
committed, and WebKit's `url`. `BrowserTab.shownPage` gives it. A choice a
page's own request reaches is taken for the page on screen, and one that
lets the page do more must hold for the load waiting too.

- **The guard.** Its script reports `location.href`, read in the client
  world. The tab takes a report only when that address, the committed page
  and the load waiting are one site (`ShownPage.shows`), and checks again
  when the question's turn comes (`takeRuleQuestion`). The question and
  the answer are for the report's own address.
- **Pop-ups and `GM_openInTab`**: allowed only when the rule allows it
  under both sites' choices.
- **Autoplay**: media may start by itself only when both sites allow it.

### Tests

- `RuleGuardTests/testAPageLeavingForAnotherSiteGetsNoQuestion`: the
  steered page of `/rule-guard` with `leave=1` starts a load of the
  server's other name that answers 8 s later, before the guard measures
  it. The other site's own report is the barrier. On main (app built
  without the fix) it failed: "the TV asked while the page waited for
  another site: A block list rule may be breaking localhost". With the fix
  it passes, and so does `testKeepBlockingKeepsTheRuleOfAPageThatArrangesToLookBroken`,
  where no load waits and the TV still asks (tvOS simulator, 2026-12-04).
- `ShownPageTests` and `MediaRequestTests/pendingLoadLendsNoCookies`
  (package) hold the rule itself.

### The class

`mise run lint:pending-page` (`scripts/lint/pending-page.py`) fails on a
read of a site's choice for WebKit's or the tab's address, and on the
`webView.url ?? url` fallback the guard used, unless
`scripts/lint/pending-page.allow` says why the address is right there. Run
on main it finds each line this fix changed. Its test,
`scripts/lint/test_pending_page.py`, holds the four lines from main.

### The sweep

Every read of `webView.url`, the tab's `url` or the engine's page that
decides something for "this site", in `Browser`. The allow file has each
remaining line with its reason.

Fixed here (the page's own request, so the page on screen decides):

- the guard's report and question (above);
- This Site > Pop-ups for a page's window and for `GM_openInTab`;
- This Site > Autoplay;
- This Site > Full Screen Player for a page's full-screen request, and
  When You Start a Video (`videoStarted`, `opensStartedVideosNatively`):
  the page on screen's choice;
- the native player's request (`startNativePlayback`): the cookies of the
  video and its subtitles go only when both pages are the video's site
  (`MediaRequest.cookies(_:for:page:)`); the Referer, the remembered
  position and player choices, the subtitle delay and the site Now Playing
  names are the page on screen's. Before, a page could make Now Playing
  name another site;
- Keep Playing when the user switches tabs (`TabManager`).

Safe as they were:

- the sign-in prompt (`location.origin`, checked again by `PageFill`),
  Hide an Element (`Selection.site(inTabAt:)`), extensions' scripts and
  CSS (`ExtensionScripting.mayInject`), a page's `alert` (titled with the
  frame's own origin), Block Automatic Redirects (`committedPage`);
- the cookie banner messages: hiding needs a main frame whose own origin
  is the host of the load waiting; the rest only decides whether a banner
  is answered;
- the user's own changes in This Site, the page menu, Settings and the
  phone's This Site: each names the site it acts on;
- the commit (`webViewDidCommitLoad`), where WebKit's url is the new page;
- logs, the crash budget and the stopped screen's address;
- the "is it still the same page" checks after an await, which only drop
  stale work.

Left, in [`pending-load-reaches-old-page`](2026-12-04-pending-load-reaches-old-page.md):
the engine's page (`blockingPage`), which picks the block lists,
JavaScript and per-load choices for the old page's new requests and frames
while a load waits; extensions' view of a tab, which pairs the address
being loaded with the old page's title; and the end of the old page's
load, which may read the next page's address for the history, the site
icon, zoom, Dark Pages and Reader.
