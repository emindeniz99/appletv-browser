# The phone's Menu raised the toolbar, but focus stayed on the page

Status: fixed (8302971)

Found by e2e-secure's quick tier (2026-11-15, tvOS 27.2 simulator), on
main at `e4ee5bc` as on `feat/design-stage6b`: the check "a press in the
panel reaches the TV over the WebSocket (Menu raises the toolbar)"
failed in about two runs of three on one pool simulator. The coordinator
had seen it fail in two of four quick-tier runs after stage 6c merged.

What happened, from a run with diagnostics in the focus guard:

- The phone's Menu reached the TV and raised the toolbar: its state was
  expanded and its view shown.
- Focus stayed on the page's surface (`RemoteSurfaceView`), which may not
  take focus while the toolbar is raised over the page
  (`isUnderToolbar`).
- The focus guard logged "Focus was on a covered view" and asked the
  toolbar's controller for focus twice a second until the check gave up;
  no request moved it. The browser's window was the key window, alone,
  and the toolbar's view was shown, interactive and opaque.

Cause: the window held on to the surface as its focused item. It is the
behaviour `takeFocusBack` already works around for a window that lost
the key status (docs/bugs/2026-11-08-menu-unfocused-after-full-screen.md):
the window keeps sending focus updates to the item it remembers. What
made it remember the surface this time was not found; the run before it
opened and closed the old menu and the Phone Remote screen.

Fix: when focus is left on a surface that cannot take it, the browser
hides the surface for one focus update, which makes the window let go
(`releaseFocusFromSurface`), both when the toolbar comes up and when the
focus guard recovers. Four e2e-secure quick runs in a row then passed on
that simulator, and the diagnostics log showed the release once
("Focus held on the page's surface; released it").

The test that reproduces it is e2e-secure's own check; no UI test made
the window hold the surface on demand.
