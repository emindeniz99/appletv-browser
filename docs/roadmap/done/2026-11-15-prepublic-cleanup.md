# Cleanup before the repository goes public

Done on 2026-11-15, branch `chore/prepublic-cleanup`, from the publishing
checks the roadmap's "Before the repository goes public" asks for (the
scan's report stays outside the repository). The history rewrite and the
re-created GitHub repository are not part of it.

- **Licence texts** (`144b920a`). `THIRD_PARTY_NOTICES.md` carries each
  bundled MIT, ISC and Apache-2.0 component's copyright notice and licence
  text, copied from the package's own licence file at the pinned version:
  React, React DOM, scheduler and use-sync-external-store; Lucide with
  Feather; clsx; PunycodeSwift; swift-psl; the Apache-2.0 terms for React
  Aria, PDF.js and Readability. `QPACKTables.swift` and its generator
  carry the IETF Trust's Revised BSD notice; `WebKitBridge.swift` cites
  WebKit's BSD-licensed headers, with a row in
  [`SOURCES.md`](../../SOURCES.md). `scripts/remote/loader.mts` names
  every package with code in `app.js` in a banner at its top and fails
  when the notices lack one of them or its version; that check showed
  @internationalized/number is no longer bundled.
- **Why the source can be public** (`c95ae7d3`).
  [`SOURCES.md`](../../SOURCES.md#filter-lists) no longer says the
  repository stays private: the block lists are git-ignored and built on
  the build machine. A distributed build would bundle Peter Lowe's list
  and AdGuard's catalog, which state no licence, so a build handed to
  others needs that decision first.
- **The update check** (`14ee5b73`). The answer's `html_url` must be a
  release page of the feed's own repository on `https://github.com/`;
  tag, page, ETag and publication time have caps; a stored release that
  fails the checks is dropped at launch; a Release build asks only an
  https feed, a Debug build also the http mock
  ([`engine.md`](../../engine.md#updates)). A Release build on the TV can
  no longer ask the mock.
- **Launch flags from the arguments only** (`aa587fa2`). `LaunchArguments`
  in BrowserCore reads the `-WB…` flags from the process's arguments with
  the semantics `UserDefaults` had, so a value written into the app's
  container changes nothing; they stay compiled into Release.
  `-WBRemotePortBase` still comes from a pool simulator's global defaults.
  [`testing.md`](../../testing.md#launch-flags-in-release-builds) lists
  the eight flags it missed, and `mise run lint:launch-flags` fails on a
  flag read through defaults or missing from the table.
- **Test values** (`c47c5d91`). The home-network address in
  `SiteMonogramTests` is `192.0.2.146`; `scripts/sim/ports.test.mts` uses
  made-up UDIDs. The owner's first name stays as a sample profile name
  (owner's decision).
- **Userscripts** (`0e695cd8`, `8ecb8d90`). `GM_cookie.list` decides by
  the asking frame's host, not the main frame's; `GM_getTab` needs its
  grant. In a private tab the log names no host and no page error text.
- **Redirects the app follows** (`a55dec47`). A hop from https to plain
  http is never the same host (`RedirectRule`): a userscript request
  refuses it, and a media request treats it as another host, without the
  Referer or the cookie.
- **iCloud in privacy.md** (`ee048611`). The website settings unit names
  up to 200 sites per list; [`privacy.md`](../../privacy.md#icloud) says
  so instead of listing history as never sent.

Checked: `mise run lint`, `mise run test:scripts`, every package test
(`mise run test`: 2,162 passed; the two benchmark and golden-file writers
skip as always), the Debug simulator build, and `mise run e2e:quick` (66
of 66, with its launch flags read through `LaunchArguments`). The UI test
classes were not run.
