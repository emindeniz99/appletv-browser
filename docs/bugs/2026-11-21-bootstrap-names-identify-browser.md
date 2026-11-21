# Every page can tell it is in this browser from the bootstrap's names

Status: open

Found on 2026-11-21 by the agent fixing
[`userscript-hook-name-links-sites`](2026-11-16-userscript-hook-name-links-sites.md):
its two-site test caught a name that was not the userscript channel's.

Seen in the code: `PageScripts.bootstrap` runs at document start in the
page's own world, so the page sees what it leaves behind:

- `window.__wbInstalled` and `window.__wbSend`, properties of `window`;
- `window.open` replaced by the browser's function;
- a `style` element holding the `.__wb-focus` rule;
- the script message handler `__wbBridge` in `window.webkit.messageHandlers`.

The names are the same in every launch and for every user, so they link
no visits, as a user agent string does not. But any page can tell that it
runs in this browser, which a fingerprinting script adds to what it
knows. The handler takes two commands (`BrowserTab`, `open` for an http
or https address in a new tab, and `changed`); a page reaches both
through `window.open` and its own DOM changes anyway, so posting to it
gains the page nothing.

A fix to compare: move what does not need the page's world (the click
capture, the mutation observer, the focus style) into the client world,
and keep only the `window.open` shim there, with its handler held in a
closure or a script-local binding, as the userscript fix did, instead of
on `window`.
