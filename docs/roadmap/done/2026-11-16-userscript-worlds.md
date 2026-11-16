# Userscripts get their features back without handing the page their bridge

Since `a3f7690d` a userscript that grants `GM_xmlhttpRequest`, `GM_cookie`
or `GM_openInTab` runs in its own world, so a page cannot take its bridge
([bug](../../bugs/2026-11-15-page-takes-userscript-bridge.md)). Four of the
30 Greasy Fork scripts lost part of what they do: RU AdList JS Fixes,
AutoPager, AdsBypasser and h5player
([`userscript-compat.md`](../../userscript-compat.md#since-the-world-rule-changed-2026-11-15)).
The owner chose all three ways back; built on 2026-11-16, branch
`feat/userscript-worlds`. The rules are in [`engine.md`](../../engine.md#userscripts)
(World) and [`privacy.md`](../../privacy.md#userscripts-and-extensions).

- **`GM_openInTab` is page-safe.** A page that takes it gets what its own
  `window.open` gets: one tab right after a click into the page or a
  script command. Checked for anything more: a script's tab ignored This
  Site > Pop-ups Block, which it now honours (`PopupPolicy.allowsScriptTab`);
  Allow does not let it through without a click. `active: false` opens a
  background tab that does not load until shown, with a toast; the tab has
  no `opener`; only http and https. h5player runs in the page's world again.
- **Run Among the Page's Scripts**, a switch on the install sheet and in
  the script's settings, off by default, offered only for a script that asks
  for the page's world and is kept out of it. Its warning lists what every
  site the script runs on could then do with its grants: the hosts its
  requests reach with your cookies, `@connect *` and `self`, asking you in
  the script's name for other hosts, the site's `HttpOnly` cookies, tabs.
  The switch lives in the record, apart from the code; its controls are
  `tvOnly.` (agent access answered "only the Siri Remote answers this" to
  both). An update or a phone edit keeps it only when the patterns, grants
  and `@connect` hosts stay the same; a look-alike from another source, a
  restore, a profile copy and iCloud bring the script back with it off.
- **A read-only view of page values.** In its own world a script's
  `unsafeWindow` reads names its world lacks from a helper in the page's
  world (document start, no handler, hook or secret), as a JSON copy sent
  back by a DOM event. Page functions and DOM nodes are left out; writes
  stay in the script's world. A page that takes the helper can only lie
  about its own variables.

Decided by the coordinator on 2026-11-16, while the owner was away, for the
owner to revisit:

- The switch survives an update or a phone edit only when the patterns,
  grants and `@connect` hosts are unchanged; any change to them turns it
  off.
- A script with `@inject-into content` gets no view of page values: it
  asked for its own world.
- A script installed before this change that grants only `GM_openInTab`
  and value or style functions moves into the page's world without a new
  sheet, though its install sheet said "Its own space" (found by the
  security review of 2026-11-16, accepted). On its `@match` sites a page
  that takes its handler can read and change its stored values and open
  tabs under the click and pop-up rule above; it cannot send a request or
  read a cookie ([`privacy.md`](../../privacy.md#userscripts-and-extensions)).
- A script's tab ignores Settings' choice to open pop-ups in the same tab,
  so a page that takes `GM_openInTab` can open a new tab where its own
  window would have replaced the page. Accepted for now; a possible
  follow-up.

Tests: `UserscriptWorldTests` (12: the tab rule, `GM_openInTab` in the
page-safe set, no handler for a reaching grant in the page's world without
the switch across every shape and run-at, the helper carrying no handler,
hook or secret, the switch's offer and world, the warning's hosts, the
switch across updates and arrivals, and three two-world tests in which the
page replaces the built-ins and the helper before or after it ran and
answers out of turn); `ProfileBackupTests.restoreTurnsThePageWorldSwitchOff`;
`ICloudSyncTests.pageWorldSwitchStaysOnItsTV`; the world tests of
`UserscriptMetadataTests` updated for `GM_openInTab`. The UI test
`InstallSheetTests.testUnsafeWindowWithRequestsRunsInItsOwnWorld` now
expects copies of the page's values on `/userscripts/unsafe`, which became
a hostile page that wraps every built-in a bridge would pass through.

Measured in the simulator: with the new defaults h5player has its hooks in
the page again and AutoPager finds gitea.com; with the switch on, RU AdList's
`videojs` accessor and AdsBypasser's settings form are back; of the six
other scripts that changed world, the four checked kept their effects
(Picviewer CE+ and Hide youtube google ad were not checked); the hostile
test page saw
no hook, no write and no bridge name, and with the switch on the page world
and the hook
([`userscript-compat.md`](../../userscript-compat.md#2026-11-16-three-ways-back)).
Not on the Apple TV.

Commits:

- `5c9c9665` feat(userscripts): give scripts kept out of the page safe ways back
- `4c132d3a` test(userscripts): make the unsafeWindow page hostile to the bridge
- docs(userscripts): describe the ways back and measure the scripts
