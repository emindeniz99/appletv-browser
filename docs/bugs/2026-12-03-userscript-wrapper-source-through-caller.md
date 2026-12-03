# A page reads a page-world userscript's secret through `caller`

Status: fixed (4e797c0b)

Found on 2026-12-03 by the sweep of
[`prepared-frame-reads-launch-names`](2026-12-03-prepared-frame-reads-launch-names.md),
which looked at every script the app puts into a page's own world.

## What happens

A userscript among the page's scripts is wrapped by
`UserscriptRuntime.wrap`: a function that first runs the script's address
check (`ScriptMatcher.javaScriptTest`), then the runtime, with the script's
configuration written into the source as a literal. That literal holds the
secret the app's answers carry, and the wrapper names the binding of the
reply hook. The wrapper and the address check were sloppy-mode functions.

In sloppy mode a function's `caller` is the function that called it. The
address check calls `String.prototype.split`, `RegExp.prototype.test` and
`Array.prototype.some`. A page that replaced one of them reads
`arguments.callee.caller` there (the address check), then its `caller` (the
wrapper), and `String()` of the wrapper is its whole source: the secret
and the hook's name.

A script that goes in at document end (the default) comes after the
page's scripts, so this needs no prepared frame: any page the script runs
on can do it. A script that goes in at document start is open to it in a
frame the page prepared before its first document.

## What the page gets

- **Names that link visits.** The secret and the hook's name were made once
  per launch for each script, so two sites in one launch read the same two
  values, also from a private tab.
- **The app's voice.** With the hook's name the page reaches the binding
  (a top-level `let`, which any script that knows the name can read) and
  calls the hook with the secret: it answers the script's calls as the app
  would, gives it any stored value, and runs its menu commands. It cannot
  reach the app through it.

## Reproduced

`/userscripts/hooks` ([`test-pages.md`](../test-pages.md), row 20d) now
also replaces those three built-ins and walks `caller` up from them,
keeping any channel name or `"secret"` it finds in a source.
`PageIsolationTests.testTwoSitesFindNoNameOfAPageWorldScript` failed on
main in the tvOS 27.2 simulator on 2026-12-03: both sites read
`"secret":"<hex>"` and `__wbUSHook<hex>`. In a prepared frame
`testAPreparedFrameGetsNoLaunchNameOfAUserscript` read them too (`hook=2`).
JavaScriptCore on the Mac showed the same with a page-free script
(`jsc`, 2026-12-03): the walk gave the wrapper's source with its literal.

## Fixed

The address check is strict mode. A sloppy function's `caller` is `null`
when its caller is strict, so a page's built-in called from the check
learns nothing past it; the runtime was strict already. The wrapper stays
sloppy, as the script's own code inside it must be, and calls nothing but
strict functions. The script's own functions are not the wrapper: their
source is the script's code, and their `caller` stops at the strict
runtime that calls them.

`UserscriptWorldTests.noCallerPastTheAddressCheck` runs a page-world
script after a page that replaced the three built-ins: the check calls
them and the page reaches no function of the browser's. With the fix, on
2026-12-03, it passed with the other userscript suites (113 package tests
in 15 suites), and in the tvOS 27.2 simulator
`testTwoSitesFindNoNameOfAPageWorldScript` and
`testAPreparedFrameGetsNoLaunchNameOfAUserscript` passed: neither site
read the hook or the secret. The secret and
the hook stay per launch: no page reaches them any more.
`scripts/lint/page-world.py` lists every page-world script with its test.
