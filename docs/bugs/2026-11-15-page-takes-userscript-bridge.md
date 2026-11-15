# A page could take a userscript's GM bridge, with requests and cookies

Status: fixed (a3f7690d)

Found by the publishing checks before the repository goes public, by
reading the code, and confirmed in `UserscriptTests`.

Seen: a userscript that granted `unsafeWindow` together with
`GM_xmlhttpRequest`, `GM_cookie` or `GM_openInTab`, with the default
`@inject-into auto`, ran in the page's world; so did any script with
`@inject-into page`, whatever it granted. At the default `@run-at`
(`document-idle`) and at `document-end` the script is injected after the
page's own scripts ran. `pageTakesTheHandlerAtDocumentEnd` shows what a
page can then do: it replaces `Reflect.apply` before the script arrives,
and the runtime, which takes its references when it is injected, hands the
page the handler object with its first message. The page can then post as
the script, and wrap the reply hook to get the per-launch secret and every
answer. With `GM_xmlhttpRequest` that is a request to any host the script
may reach, with the user's cookies for it; with `GM_cookie`, the site's
`HttpOnly` cookies.

Cause: `UserscriptRuntime.runsInPageWorld` put `unsafeWindow` (and
`@inject-into page`) in the page's world before looking at the other
grants. `docs/privacy.md` said the runtime found the handler before the
page's scripts ran, which holds only at document start.

Fix: the page's world only when every function the script grants is in
`pageSafeFunctions` (its own values, styles, elements, menu commands,
resources, notifications, tab objects), with or without `unsafeWindow`,
for `auto` and `page` alike. A script with any other function runs in its
own content world (`wb-userscript-<id>`), where its handler exists only
in that world. There `unsafeWindow` is that world's window: the page's
document, not the page's own variables. WebKit cannot hand one world
another's objects, so this is the sound choice here; Violentmonkey and
Tampermonkey likewise keep the privileged API out of the page's context,
and Chrome's content scripts see the page the same way. The install sheet
says when a script that asked for the page's world gets its own.

What a page can still take from a page-world script at document end is
what its page-safe grants allow: write its values, add its menu commands
and notices, read its tab objects. The app checks every message against
the script's grants (`UserscriptHost.handle`).

Not measured again: the 30 Greasy Fork scripts of
[`userscript-compat.md`](../userscript-compat.md). Those that grant
`unsafeWindow` with one of the three functions now run in their own world
and see the page's document but not its variables.
