# Every page can tell it is in this browser from the bootstrap's names

Status: fixed (7e07b313)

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

## Reproduced

`PageIsolationTests.testThePageFindsNoNameOfTheBrowsersStartScript`
(BrowserUITests) opens the test server's `/browser-names`
(docs/test-pages.md, row 12h). Its first script, before anything of its
own, lists the `__wb` names on `window`, asks `webkit.messageHandlers` for
the browser's handler names, checks `window.open` with
`Function.prototype.toString`, and replaces the getter of
`webkit.messageHandlers` to keep every name looked up through it. Then it
clicks a hidden `target=_blank` link of its own and notes whether
something cancelled the click before the link's own listener ran, changes
its DOM, and 3 s later counts the `__wb` style rules it can reach. On main
(deb807d3), in the tvOS 27.2 simulator on 2026-11-21, it reported:

- `names=["__wbInstalled","__wbSend","__wbVideo"]`;
- `handlers=["__wbBridge","__wbVideo"]`: both answer a page that asks by
  name, while `listed=0`: `webkit.messageHandlers` lists no names;
- `open=replaced`: `toString` gave the shim's source;
- `caught=["__wbBridge"]`: the bootstrap's `send` looked its handler up
  after the page's scripts ran, through the page's getter;
- `styles=2`: the `.__wb-focus` rule in `document.styleSheets` and its
  `style` element;
- `cancelled=yes`: the bootstrap's capturing listener cancelled the page's
  own `target=_blank` click before the link's listener saw it.

## The ways compared

Measured where it could run: the page above on main, which shows what any
page-world shim and click catcher leave, and the chosen way in the same
simulator with the same tests. What must keep working: a page's
`window.open` and `target=_blank` links open a tab after a click into the
page and never without one (`PopupPolicy`), This Site > Pop-ups Allow lets
a window through without a click, the `changed` notices that make the
hover test and smart focus's ring look again, and focus drawing.

| Way | What a page still learns | Forge a message to the browser | What keeps working | Cost and risk |
| --- | --- | --- | --- | --- |
| The bootstrap as it was | everything above (measured) | yes: `webkit.messageHandlers.__wbBridge` answers any page; `open` gains it nothing over `window.open`, but each `changed` makes the browser look at the page again | all | none |
| The shim kept in the page's world with its handler in a closure looked up at document start; the click catcher, the observer and the style in the client world | `window.open` is not WebKit's: `toString` gives its source, its `name` is `''` and its `length` 1 (measured as `open=replaced`). `__wbBridge` still answers a page that asks for it by name (measured: the namespace answers by name and lists nothing), unless the name is random per launch, which then links visits if it ever leaks. A click catcher still cancels the page's `target=_blank` clicks where the page can see it (measured in the page's world as `cancelled=yes`; from the client world not measured, but the cancelled flag belongs to the DOM event, which every world shares) | yes with a fixed name, as before; no with a random one | all | small |
| The same shim made to look native: a `Proxy` around WebKit's `open`, or `Function.prototype.toString` replaced | `Function.prototype.toString` gives a callable `Proxy` as `function ProxyObject() { [native code] }`, not `function open()` (measured in the Mac's JavaScriptCore with `osascript -l JavaScript`); a replaced `toString` is itself not native. The handler as above | as above | all | small, and a page has many ways to test a function |
| **No script of the browser's in the page's world for this: WebKit's own `window.open` and `target=_blank`, through the UI delegate, with `javaScriptCanOpenWindowsAutomatically` on; the notifier in the client world; the style removed (chosen)** | nothing of the bootstrap (measured with the fix, below) | no: the notices go to `__wbChanges`, a handler only the client world has | windows after a click, none without (measured); Pop-ups Allow (not tried: the toast shows the window reaches the rule that applies it); the notices (SmartFocusTests); focus drawing never used the style | small: one public preference behind the bridge check (`WebKitPopupPreference`), one client script. A subframe's window without a click now reaches `PopupPolicy`, which blocks it with its toast, where WebKit dropped it unseen before; `window.open(url, '_self')` or a named frame now loads there instead of in a new tab, as the standard says |
| The same, with `javaScriptCanOpenWindowsAutomatically` left off | nothing | no | windows after the browser's click (WebKit runs its scripts with a user gesture, docs/research/2026-11-09-trusted-click.md); a window without a click never reaches the browser: no toast, and Pop-ups Allow cannot let it through | none, and two features lost |
| The focus style as a WebKit user style sheet (`PageStyleSheet`) | nothing | — | — | needless: no script sets `__wb-focus` (dead code; the ring is the browser's own view over the page) |

Runner-up: the shim with its handler in a closure under a random name. It
keeps `window.open` working exactly as before on every WebKit, but a page
can still see that `window.open` is not WebKit's, which is the very thing
this bug is about, and the click catcher's cancelled click shows from any
world. The chosen way has no page-world part to give away, and the app
already had the UI delegate path for forms and subframes.

## The fix

- `PageScripts.bootstrap` and its `__wbBridge` handler are gone, and with
  them `window.__wbInstalled`, `window.__wbSend`, the `window.open`
  stand-in, the `target=_blank` click catcher and the `.__wb-focus` style.
- New windows are WebKit's own. `BrowserWebView` turns
  `javaScriptCanOpenWindowsAutomatically` on (`WebKitPopupPreference`,
  `WebKitRuntime.asksForEveryWindow`), so WebKit asks
  `webView:createWebViewWithConfiguration:…` for every window, which hands
  an http(s) address to `BrowserTab.webView(_:requestsNewTabWith:)` and
  `PopupPolicy`, as the bootstrap's `open` did.
- `PageScripts.pageChanges` watches the DOM and the page's scrolls in the
  client world of the main frame, with `PageFunctions.changeNotifier` as
  before, and posts to `__wbChanges`.

Measured with the fix, the same page and simulator, 2026-11-21:
`names=["__wbVideo"] handlers=["__wbVideo"] listed=0 open=native caught=[]
styles=0 cancelled=no`. `PageIsolationTests.testAPagesWindowsOpenTabsOnlyAfterAClick`
showed what keeps working: the window the page asks for from a timer, with
no click, reached the browser, which showed "Blocked a pop-up" and opened
nothing; Select on a button calling `window.open` opened one tab, and on a
`target=_blank` link one tab. Its tab checks passed on main too, through
the bootstrap (that run predates the toast check). With the fix, the
classes that lean on the windows and the change notices passed in the
same simulator: IdleTabsTests (a `target=_blank` link over the page),
TrustedClickTests, SmartFocusTests (22, among them a late popup taking
the ring and a poster replaced by its player) and TapToClickUITests.

## What a page can still tell

Nothing of the bootstrap. It can still tell that it runs in this browser
from the video bridge, which must run in the page's world to catch the
page's full-screen requests: `window.__wbVideo`, the handler `__wbVideo`
(and so `window.webkit`), the replaced video and full-screen methods, and
the wrapped `MediaSession.prototype.setActionHandler`
([`video-bridge-names-identify-browser`](2026-11-21-video-bridge-names-identify-browser.md),
docs/privacy.md, What a page can tell about the browser). The test fails
on any name beyond those.
