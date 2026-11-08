# Next step 1, ad blocking

Next step 1, ad blocking, all but the on-device converter (2026-11-07;
details in [`engine.md`](../../engine.md#content-blocking)):
- Block lists built from their sources at build time (`024fc2c`):
  uBlock filters with its includes, quick fixes, unbreak, privacy and
  badware, EasyList, EasyPrivacy, Peter Lowe and AdGuard Turkish, in
  three groups of 75,897, 62,291 and 6,164 rules. Webby's 174 domains
  went.
- Compiled once by content digest, several lists per web view, a
  deduplicated counter and Settings > Ad Blocking with the uBlock and
  AdGuard catalogs (`29894cd`, `60d0aeb`). TV: first launch compiled the
  groups in 7.1, 3.7 and 0.8 s; the next launch found them in the store;
  `/trackers` counted 2, BBC 23, YouTube 11 and still played; the catalogs
  refreshed with `-WBBlocklistExpiry 1`.
- Blocking on This Site (`8395d09`). TV: `/trackers` loaded both scripts
  with it off and blocked both with it on again.
- localStorage and IndexedDB survive a relaunch on the TV (`5abe905`):
  WebKit's default store kept them in memory only; the app's store keeps
  them in `Caches/WebKit/WebsiteData`, since `Library` does not work.
