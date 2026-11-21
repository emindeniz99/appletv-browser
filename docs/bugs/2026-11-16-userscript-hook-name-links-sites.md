# A page-world userscript leaves a name that is the same on every site in a launch

Status: fixed (451031fd)

Found on 2026-11-16 while going through everything the app's scripts put
into a page's DOM and the page's world
(docs/bugs/2026-11-16-page-sees-site-rules-style.md).

Seen in the code: a userscript that runs in the page's world gets its
replies through a non-enumerable property of `window` named
`__wbUSReply_<hookToken>_<script id>` (`UserscriptLibrary.channel`,
`UserscriptRuntime`). `hookToken` is random per launch, so the name is the
same on every site the script runs on until the app restarts, and
`Object.getOwnPropertyNames(window)` lists it. Two sites the user visits
in one launch can tell they saw the same browser, and every site learns
that a userscript is installed (for the built-in popup blocker the id is
readable).

The same class, found while fixing it (2026-11-21): a script that goes in
at document end (`document-end`, `document-idle`, the default) looked its
handler up after the page's scripts ran. WebKit lets a page replace the
getter of `webkit.messageHandlers` (measured in the Mac's WebKit; only
`window.webkit` itself cannot be replaced), so a page could watch the
handler's name, `__wbUS_<launch token>_<id>`, go by. That name too is the
same on every site in a launch. The page's replaced
`Object.defineProperty` was also handed the hook's name when the runtime
defined the hook.

Reproduced by `UserscriptRuntimeTests.pageFindsNoReplyHook` (BrowserCore):
two page loads with one channel, as the app gives a script for a whole
launch, each a page that ran first and replaced those built-ins. On main
both found `__wbUSReply_hook` on `window` and were handed `__wbUS_tok` and
`__wbUSReply_hook`. In WebKit,
`PageIsolationTests.testTwoSitesFindNoNameOfAPageWorldScript` opens the
test server's `/userscripts/hooks` on its two names in one launch with WB
Reply Hook Sample installed (docs/test-pages.md, row 20d).

## The fix

The hook is no longer on `window`. It lives in a top-level `let` binding
of the script's source, named `__wbUSHook<random>` (one per script and
launch), which also holds the handler (`UserscriptRuntime.binding`). A
`let` at the top level of a script is no property of the global object:
`Object.getOwnPropertyNames`, `Reflect.ownKeys` and `for…in` list nothing,
and only code that names it reaches it, which is the script's own source
and the app's answers (`UserscriptRuntime.deliver`). For a page-world
script at document end, the binding goes into the page's world at document
start, before the page's scripts, in the same frames
(`UserscriptRuntime.bindingInjection`), so the handler is looked up before
a page can watch. The secret stays, random per script and launch.

Checked in the Mac's WebKit before building it (2026-11-21, a small
`WKWebView` program): a `let` from a `WKUserScript` in the page's world is
callable by name from `evaluateJavaScript`, `'name' in window` is false,
and `Object.getOwnPropertyNames(window)` does not list it. WebKit does not
inject user scripts into a frame's initial empty document
(`ShouldInjectUserScriptsInInitialEmptyDocument` is off), which is the one
case where a document reuses a global and a second `let` of the same name
would throw.

## The ways compared

What a page can learn, whether it can forge or intercept the app's
answers, the 30 scripts of docs/userscript-compat.md, cost and risk:

| Way | The page still learns | Forge or intercept answers | The 30 scripts | Cost and risk |
| --- | --- | --- | --- | --- |
| A token per page load (this file's first idea) | the name, listed on `window`: that a userscript runs, and which when the id stays in the name; no longer that two visits are one launch | needs that load's secret; a page that ran first still sees the hook's name defined | unchanged | the app keeps a token per tab and load and answers with the right one; answers to the old document during a load go to the new token and are lost; per-load handler names would add and remove handlers on every navigation |
| **A top-level `let` binding (chosen)** | nothing of the bridge | it cannot name the binding, so it cannot call the hook; at document end it still takes the handler object (below) | unchanged: the API and the worlds are the same | small: the runtime's source, `deliver`, one extra document-start script for a page-world script at document end. A second `let` of the same name in one global would throw; the names are random and WebKit reuses no global for user scripts |
| A `CustomEvent` with a random name per page, sent from an isolated world (how Violentmonkey and Tampermonkey link a content script to a page) | nothing, unless it knows the event's name | needs the name; the page-world listener would read `detail` through getters a page that ran first may have replaced | unchanged | every answer to a page-world script would go through a relay world (or WebKit's client world), as text the page world parses: more parts for the same result |
| A symbol-keyed property | `Object.getOwnPropertySymbols(window)` lists it | — | — | the app's answer can only reach a registered symbol (`Symbol.for`), and a page reads its key with `Symbol.keyFor` |
| `WKScriptMessageHandlerWithReply` (the answer is the promise `postMessage` returns) | nothing for questions the script asks | a page that ran first can replace `Promise.prototype.then` | unchanged | menu commands and other tabs' value changes come unasked, so they still need a way in (a question held open); a new protocol through the WebKit runtime bridge on tvOS and every answer path rewritten |
| A closure or a `MessagePort` handed over once | — | — | — | the app reaches a page's world only through a script it evaluates, which starts from the global object: the port or closure has to be found by a name there, which is the binding or the event again |

Runner-up: the event. It hides as much, but needs a second world for
every answer and more code in the page's world that a page could have
undermined first. A token per page load was not added on top of the
binding: no page sees the names any more, so it would protect nothing
more and costs the bookkeeping above.

What the others do (read on 2026-11-21). Violentmonkey injects its page
part from the content script inside a closed shadow root, with ids made per
document and handed over in a handshake, and talks by `CustomEvent`s; while
a script runs, a `window.w<random>` setter exists, and those names are
cached per script. Tampermonkey's page mode uses "an event with a random
name", in its developer's words. Greasemonkey 4 has no page channel: its
scripts run in the content sandbox. FireMonkey and quoid/userscripts give a
page-mode script no GM API. ScriptCat's first event name is fixed when it is
built.

## What a page can still tell

That some userscript runs among its scripts, and of which kind:

- by what the script does to the page (its styles and elements, a window it
  stops);
- by `window.unsafeWindow`, which the runtime defines for a script that
  grants `unsafeWindow` (bundles test `this.unsafeWindow`), and
  `window.onurlchange` for one that grants it;
- for the built-in pop-up blocker, by the `__PB<number>__` it puts on
  `window` itself (its own code, kept as AdGuard ships it).

None of these carries anything of the launch, so two sites cannot tell
from them that they saw the same launch. A page that ran first still takes
a document-end script's handler object with its first message and its GM
functions when it starts; what it can do with them is the script's
page-safe grants, as before (docs/engine.md, Userscripts, The page's world).

Apart from userscripts, the browser's own bootstrap tells every page it is
this browser: `window.__wbSend` and `window.__wbInstalled` are on its
window, and it looks its handler `__wbBridge` up after the page's scripts
ran, so the first run of `PageIsolationTests` caught that name through the
replaced getter (the page now leaves it out). Those names are the same in
every launch, so they link no visits; they belong to `PageScripts.bootstrap`,
not to this bug.

## The 30 scripts

Not run again. The change moves the hook and, for page-world scripts at
document end, the handler lookup; the GM API, the worlds and the timing of
every script stay as they were. The answer paths were checked instead: every
userscript package test (calls, requests, menu commands, other tabs'
values, in the page's world and a script's own), a page-world script at
document end getting its answer in WebKit (`PageIsolationTests`), and a
script in its own world getting its request's answer in WebKit
(`InstallSheetTests.testUnsafeWindowWithRequestsRunsInItsOwnWorld`).
