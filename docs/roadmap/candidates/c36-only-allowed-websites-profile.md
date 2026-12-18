# C36: only allowed websites per profile

Area: Profiles. Row C36 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

Done on 2026-12-18: Settings > Privacy > Allowed Websites Only, behind
the profile's PIN or the owner's
([`2026-12-18-allowed-websites-only.md`](../done/2026-12-18-allowed-websites-only.md)).
The comparison and the choice are under [Ways compared](#ways-compared).

## Ways compared

The question: where should a profile's fence stop a website, so that
listed sites keep their own resources and nothing else opens?

- **A content rule list** that blocks `document` loads except
  `if-top-url` the listed sites, as the comparison's row suggested. It
  would catch frames as well as pages, which is wrong for a site whose
  player sits in another host's frame. A blocked page would come back as
  WebKit's error 104, which the error screen turns into "This Website
  Was Blocked" with Allow This Website, a way past the fence that skips
  the PIN. Each change of the list is a compile, and the list would be a
  fourth one beside the block lists ([C26](c26-block-third-party-requests.md)
  shows what that costs).
- **A check in the navigation path**, chosen. WebKit asks about every
  main-frame navigation, a redirect included, before its first request
  (`BrowserTab.webView(_:shouldStartLoad:…)`), and the phone's Open, a
  bookmark and a new window all go through it. Only top-level documents
  are judged, so a listed site's frames, CDN pictures and scripts load.
  The check is a few string comparisons and costs no compile. Its refusal
  is the app's own screen, "This Website Isn't Allowed", without an
  Allow button.

C26 judges subresources and needs a rule list; C36 judges only top-level
documents and needs none. They share one decision point, a main-frame
navigation: `SiteRules.swift` in BrowserCore holds both answers,
`NavigationRules.admission(of:)` for the fence and
`ThirdPartyRules.pageLists` for which rule lists the page turns on, and
the app asks them in that order for the same navigation
(`shouldStartLoad`, then `ruleListsFor(url)`).

**Matching.** A line is a host, with an optional scheme and port:
`example.com` admits `http` and `https` on any port for the host and its
subdomains; `https://example.com` admits only `https`;
`example.com:8080` only that port. `www.` is dropped on both sides. Only
`http` and `https` are checked; `data:` and `file:` are refused; `about:`,
`blob:` and the app's own schemes load no website and pass.

**The lock.** The profile PIN pad, with a new purpose `confirm` that
only checks the PIN (title "Change Allowed Websites"). The owner
profile's PIN whenever the owner has one, the profile's own only while
the owner has none (`AllowedSitesGate.lockProfile`); the footer names
whose. The first build asked for the profile's own PIN first, which let a
child who knew their own PIN take the fence down, the case the setting
exists for; the order was turned round before merge. Accepting either
PIN has the same hole, so it was not taken either. The phone goes through the profiles' PIN
round trip and its five-minute grant ([`remote.md`](../../remote.md#settings-on-the-phone)).

**Left open.** Guest has its own settings and no PIN, and the picker
always offers it, so it is outside every profile's fence. Closing that
needs a way to turn Guest off, which is a separate change. The locked
bookmark list of the comparison's row was not built.
