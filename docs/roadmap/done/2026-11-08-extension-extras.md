# Extension extras, step 3d

Extension extras, step 3d (2026-11-08, branch `feat/extension-extras`;
`be0d6de`, `75c9410`; details in
[`engine.md`](../../engine.md#extensions)): `runtime.connect`/`onConnect` and
`tabs.connect` ports between content scripts, the background and the
extension's pages, closed with `onDisconnect` when a page goes, its tab
closes, the background stops or a panel closes; `runtime.sendMessage`
to and from the popup and options pages; declarativeNetRequest static
rulesets, dynamic and session rules as one WebKit content rule list per
extension (block, allow, allowAllRequests for whole sites,
upgradeScheme; redirect and modifyHeaders compile in WebKit but are not
applied there, so they are skipped and logged); popup and options pages
in a panel from Settings > Extensions, driven with the pointer.
Simulator (tvOS 27.2): the WB Extras test extension's ports, block,
allow-over-block, dynamic and persisted rules, options page (Save, then
read back by the content script) and popup (`tabs.query`) all worked;
Dark Reader 4.9.135 still darkens `/article`, and its popup, which hung
before a fix to the shim (docs/bugs/2026-11-08-dark-reader-popup-loading.md), now opens and switched the page to
Light. Not checked on the Apple TV.
