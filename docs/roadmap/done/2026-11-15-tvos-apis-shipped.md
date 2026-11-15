# tvOS 26 and 27 APIs that touch what already ships

The "now" part of roadmap item 6h, from
[`2026-11-14-tvos-26-27-apis.md`](../../research/2026-11-14-tvos-26-27-apis.md),
built on 2026-11-14 and 15 on `feat/tvos-apis-shipped`. Described in
[`engine.md`](../../engine.md). The app's floor stays tvOS 26.

- **Generated subtitles (#1):** while one of the native player's page
  tracks shows, a legible option marked machine generated is turned off
  (`GeneratedSubtitles`); otherwise the system's choice stands. In the
  simulator Show Generated Subtitles is on by default, but a locally served
  MP4 of English speech did not play in the native player (its clock
  stayed at 00:00) and no generated option appeared. The TV decides in
  stage 7.
- **Reduced resource usage (#9):** while tvOS 27 prefers it, no tab
  snapshots, idle extension pages stop after 30 s, Let Clicks Through
  sweeps every 6 s, and block-list conversions wait until it ends
  (`ReducedResourceUse`, `SystemResources`, `-WBReducedResourceUsage YES`).
  The snapshot guard is one line in `BrowserTab.captureSnapshot`, the
  producer the sidebar reads.
- **TLS 1.2 for our own downloads:** a server that offers only TLS 1.0 or
  1.1 is now named as such on the install sheets, in Settings and on the
  phone for a list added by address (`TLSFloor`). Seen in the simulator
  against local TLS 1.0 and TLS 1.1 servers for a userscript and an
  extension.
- **`AVPlayer.networkResourcePriority`:** not set. The header says it
  ranks a player only among the other players in the same process, and
  the app has one; it does nothing against URLSession's block-list
  downloads. The lever that does is `networkServiceType = .background` on
  those downloads; it is set for refreshes the app starts by itself, and a
  refresh the owner starts keeps the default lane
  ([`engine.md`](../../engine.md#which-network-lane-a-refresh-uses)).
- **Scroll edge effect (#2, added by the coordinator):** probed behind
  `-WBScrollEdgeEffect YES`, off by default. It draws over WebKit's tiles
  and looks right on a white and a dark page, but washes out a page's fixed
  header and shows its words through the toolbar. It does not let
  `chrome-tint` go lighter. Stage 7 decides whether it ships.
- **Accent colour (27 SDK):** the asset catalog has none. The start page,
  the menu and Settings showed white and grey labels in the 27.2
  simulator; nothing to fix.

Tests: `GeneratedSubtitlesTests`, `ReducedResourceUseTests`,
`TLSFloorTests`, with `ClickCatchersTests` and `BlocklistRefreshTests`
(37 tests). Not checked: the TV, a real change of the system preference
(only the launch flag), and the held conversion running on the change
notification rather than at the next launch.

Commits: `ae449d6`, `a81fe4d`, `3ce9d44`, the docs commit that adds this
file (`6234983`), and after main was merged in, `356f846` and its docs commit.
