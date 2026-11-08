# Step 2, engine

Step 2, engine (details in [`engine.md`](../../engine.md)): WKWebView loaded at
run time through typed `@objc` protocols, proven in the simulator first
(`d4b42d4`); page scripts made async, with coalesced hover queries
(`95141ce`); tabs on `BrowserWebView` with KVO progress, async snapshots and
`customUserAgent` per view (`ff23977`); bootstrap as a document-start
`WKUserScript` with a script message handler instead of the `appbridge://`
iframe (`c18c4c5`); Private Browsing on one shared non-persistent data store
that fails closed, and data clearing through `WKWebsiteDataStore`
(`dbe52c1`); ad blocking with a compiled content rule list (`e785530`);
WebKit's broken video full screen blocked (`324867f`); UIWebView and the
bridging header deleted (`f575647`).
