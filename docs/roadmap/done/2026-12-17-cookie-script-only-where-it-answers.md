# The cookie banner script only where it answers

Every frame of every page got Answer Cookie Banners' script, autoconsent
and its sender: 205,797 of the 266,397 characters the browser injects,
about two thirds of the injection cost, even with the setting Off or the
site switched off, where it waits for an answer that never comes. The
measurement that found it:
[`2026-12-17-injected-script-size.md`](../../research/2026-12-17-injected-script-size.md).
The owner asked for the change on 2026-12-17, if it could be done safely and
simply.

- The script is a page add-on (`PageAddOns`), decided at each main-frame
  load by `CookieBanners.answers`, the rule that already answered its
  `init`: the setting is not Off and the site is not switched off (a
  private tab's own choice first). A site's switch only turns it off, so
  with the setting Off no page gets it.
- Its handler stays a base one, as Let Clicks Through's and the advanced
  rule guard's do: a web view's handlers are added once, when it is made.
- A change reaches a page with its next load. This Site and the phone's
  switch reload the page; Settings waits for the next load. `init` is still
  checked, for a page loaded before the change.
- The frame probe's `dom` report says whether a frame got the script
  (`consent=yes` or `no`).

With the setting Off, a frame now gets 60,615 characters. In the simulator
that saved about 4 ms a frame one after another, 2 ms at once and 24 ms in
the main frame against On.

## Checked

- `FrameProbeTests` (9) in BrowserCore, one new: the `dom` report's
  `consent` field.
- `CookieBannerTests` (3) in the tvOS 27.2 simulator, one new:
  `/cookie-notice` with the setting Off has no script; Reject or Dismiss
  set from the phone brings it back with the next load, which answers the
  notice; This Site's switch off leaves it out again and the notice stays.
  The new test failed on the app code of `origin/main` ("Off gave the page
  the script: … consent=yes").
- `PageIsolationTests`' three cookie banner tests (the prehide, the hidden
  banner, back from another site), passing on the branch.
- `mise run lint` and a Debug simulator build.

Not checked: the Apple TV, and a private tab's switch (it goes through the
same `CookieBanners.answers` as before).

Commits:

- `de794904` test(cookie-banners): check which frames get the cookie banner script
- `eb046dae` perf(cookie-banners): inject autoconsent only into pages it answers on
- `1e4e271f` docs(research): measure pages with Answer Cookie Banners Off
