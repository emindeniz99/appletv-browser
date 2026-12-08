# The app's own requests to an http site fail App Transport Security

Status: fixed (16356a75)

Found in the audit of what came from Webby
([`2026-12-07-webby-audit-ui.md`](../research/2026-12-07-webby-audit-ui.md), M1).

## What happens

Pages load over http, but every request the app makes itself to a named
http host fails with `NSURLErrorDomain` -1022 ("The resource could not be
loaded because the App Transport Security policy requires the use of a
secure connection"). That covers an http site's icon (`FaviconStore`), a
block list, userscript or extension served over http, and the native
player's streams through `PlaybackLoader`. AVFoundation's own loads fall
under ATS as well. IP addresses, `localhost` and `.local` names are exempt,
so the test server never showed it.

## The cause

`Browser/Resources/Info.plist` sets `NSAllowsArbitraryLoads` and
`NSAllowsArbitraryLoadsInWebContent` together, as Webby did. Apple
documents that `NSAllowsArbitraryLoads` is ignored when
`…InWebContent`, `…ForMedia` or `NSAllowsLocalNetworking` is present.

## Evidence

[`ats-probe.sh`](../research/2026-12-07-webby-audit-ui/ats-probe.sh) builds
one small app per ATS dictionary and requests `http://example.com/`. On
macOS 27.2 and in a tvOS 27.2 simulator: no keys and the app's two keys
fail with -1022; `NSAllowsArbitraryLoads` alone gets 200. An http video in
the native player was not played; that failure is inferred.

## Fix

Keep `NSAllowsArbitraryLoads` alone, which also covers web content and
media. Add a test that reads Info.plist and fails when a key that turns it
off is present.

## Fixed

Info.plist keeps `NSAllowsArbitraryLoads` alone.
`AppTransportSecurityTests` reads both targets' Info.plist and fails when
`NSAllowsArbitraryLoadsInWebContent`, `NSAllowsArbitraryLoadsForMedia` or
`NSAllowsLocalNetworking` sits beside it; it failed on the old plist.

`ats-probe.sh` now takes a built app and adds a variant with the ATS
dictionary the build wrote into that app's Info.plist. With the Debug
simulator build of the fix (2026-12-08), on macOS 27.2 and in a tvOS 27.2
simulator alike, `none` and `both` fail with -1022 and `arbitraryOnly`
and `built` get 200 from `http://example.com/`. Not checked: an http
icon, list or video through the app itself, and the Apple TV.
