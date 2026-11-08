# Advanced rules: arguments keep their backslashes, and a runtime guard

Advanced rules: arguments keep their backslashes, and a runtime guard
(2026-11-08; [`2026-11-08-scriptlet-backslash.md`](../../bugs/2026-11-08-scriptlet-backslash.md),
[`engine.md`](../../engine.md#the-advanced-rule-guard)). The vendored converter
reads uBO's and AdGuard's scriptlet arguments as each syntax means them
(149 of 776 shipped rules with a backslash change, 73 of them dropped
before). The guard stops, per site, a remove-node-text rule that empties
more than 30% of the inline scripts or a hiding rule that leaves a page
scroll-locked or blurred, and reloads once; simulator, `/rule-guard`.
