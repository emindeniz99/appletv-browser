# After a search on YouTube the toolbar offers Send Enter instead of Play Video

Status: open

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
