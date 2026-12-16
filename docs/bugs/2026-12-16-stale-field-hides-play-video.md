# After a search on YouTube the toolbar offers Send Enter instead of Play Video

Status: fixed (9524bc14)

Found in the first-time user's walkthrough
([`2026-12-16-first-time-walkthrough.md`](../research/2026-12-16-first-time-walkthrough.md)),
in a tvOS 27.2 simulator, Debug build of `0fe82ec9`.

## What happened

1. Open YouTube from the start page (the mobile site, `m.youtube.com`).
2. Click YouTube's search box, type a query in the app's text prompt and
   press Go.
3. Open a video from the results. It plays in the page.
4. Press Play/Pause for the toolbar.

The page's offer in the address field is Send Enter (the return arrow),
not Play Video. Raising the toolbar again does not change it. Choosing
Send Enter does nothing visible. Holding Play/Pause does not help either:
while page media plays, a hold only raises the toolbar
([`remote-controls.md`](../remote-controls.md), Play/Pause hold). So a new
user who searched YouTube has no visible way into the native player, which
the README describes as "Choose Play Video in the toolbar".

Reload the watch page and the same toolbar offers Play Video, and it
opens the native player.

![The toolbar over a YouTube watch page offers Send Enter](../research/2026-12-16-first-time-walkthrough/05-youtube-send-enter.webp)

Reproduced twice, once by remote presses and once with `wb click` on the
search box.

## The cause, read from the code

`refreshOffer` (`BrowserViewController.swift`) asks
`PageScripts.hasActiveField`, and `MenuContext.pick` puts a field ahead of
a video. `activeField` (`PageScripts.swift`) takes the first of
`window.__wbFocused`, `document.activeElement` and the sign-in form's
password field that is connected and is an `input`, `textarea` or
editable element.

`window.__wbFocused` is set when the user clicks a field
(`PageScripts.swift`, the field click) and is never cleared. YouTube is a
single-page app: the search navigates with the History API, so the window
and its pointer world survive, and the search `<input>` stays in the
document, connected. On the watch page the page world's
`document.activeElement` was the `<video>` and the page's own
`__wbFocused` was `null` (Web Inspector, `mise run inspect … eval`); the
pointer world's `__wbFocused`, which the inspector cannot read, is the one
left that can answer "a field". A reload makes a new window, which is why
Play Video comes back.

## Possible fix

Count the remembered field only while it is still the focused element
(`f === document.activeElement`, also inside its shadow root) or while
the text prompt for it is open, and clear `__wbFocused` on `blur` and on
History API navigation. Send Enter's own script (`PageScripts.sendEnter`)
can keep the remembered field, so Send Enter right after the prompt
closes still works. A test: a page that pushes a new history entry after
a field is filled, with a video, and expects Play Video.

## The fix

Clearing the record on `blur` would not do: WebKit blurs the focused
element when the web view loses focus, which is exactly when the text
prompt opens, so Send Enter after the prompt would lose its field. The
record is checked where it is read instead (`ActiveField` in BrowserCore,
which replaced `PageScripts.activeField`):

- A click on a field keeps the page's address with it
  (`window.__wbFocusedAt`). A kept field that is no longer in the document,
  or that was kept on another address (a History API move included), is
  dropped when it is read.
- The offer tells a field that has focus from one only remembered
  (`ActiveField.offer`: `focused` or `remembered`). `MenuContext.pick`
  lets a page video that plays win over a remembered field; a field that
  has focus still wins over a video.

Tests: `ActiveFieldTests` (JavaScriptCore with a stand-in DOM: a field
kept across a History API move, one taken out of the document, a filled
one the page took the focus from, one in a shadow root),
`MenuLayoutTests` (the offer's order), and
`PageFieldTests/testSearchThatPlaysAVideoOffersPlayVideo` on the test
server's `/fields?only=search` ([`test-pages.md`](../test-pages.md) row
10f), whose Enter moves the page with `pushState` and plays a video. That
UI test failed on the code before the fix with Send Enter where it expects
Play Video.
