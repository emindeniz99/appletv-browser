# A block list could run trusted scriptlets by putting a comma before the name

Status: fixed (a7bcd144)

Found by the publishing checks before the repository goes public, by
reading the code, then reproduced by `ScriptletTrustTests` in
BrowserBlocking: a list nobody vouched for could run
`trusted-create-element`, which is arbitrary JavaScript on every site the
rule names.

Seen: `example.com#%#//scriptlet(,'trusted-create-element', 'body',
'script', '', 'window.wbPwned = 1')` from an untrusted list reached the
page's scriptlets, and so did `,,'trusted-set-cookie'`, `( , 'trusted-…'`,
the same with `[$path=…]` options, and the exception form `#@%#`. From a
trusted list the same lines run, so the shape is one the converter and the
engine accept.

Cause: `ScriptletTrust` decided with a substring test on the raw line
(`//scriptlet('trusted-` and two other spellings, with spaces removed),
while the vendored `ScriptletParser.extractArguments` skips commas and
spaces outside quotes, so the name the engine calls is the first quoted
argument after any number of them. The gate also missed uBO's form with a
quoted name (`##+js('trusted-…')`), which the converter names
`ubo-trusted-…`, and Adblock Plus snippets (`#$#trusted-…`, converted to
`abp-trusted-…`). Today's scriptlet library has no function under those
names, so they did not run, but a library update that added one would
have let them through.

Tabs are not a bypass: a tab outside quotes makes the parser refuse the
line, so it never runs from any list.

Fix: `ScriptletTrust` moved to BrowserBlocking and judges each line that
contains the word "trusted" the way the conversion reads it:
`ConverterInput.lines` (which also splits on `\r` and U+2028),
`RuleFactory.createRules` (the converter's own path, which converts uBO
and Adblock Plus syntax), then `ScriptletParser.parse` on each scriptlet
rule's content. A line goes when a call is named `trusted-…` in any case,
or `ubo-`/`abp-` followed by that. `GroupConversion.prepare` and `text`
moved with it, as an extension in BrowserBlocking. A test fails when a
library update adds an alias without the word to a trusted scriptlet,
since the engine runs a rule under its entry's first name
(`ScriptletNames`).
