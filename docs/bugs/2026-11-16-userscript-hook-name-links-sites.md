# A page-world userscript leaves a name that is the same on every site in a launch

Status: open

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

A fix: a token per page load, written into the script's source when the
page's scripts are made (the secret is per launch too).
