# Next step 1, ad blocking stage 2

Next step 1, ad blocking stage 2 (2026-11-07; details in
[`engine.md`](../../engine.md#content-blocking), audit in
[`audits/2026-11-07-safariconverterlib.md`](../../audits/2026-11-07-safariconverterlib.md)):
- SafariConverterLib v4.3.1 audited (`28356fa`), linked (`6352ad8`), then
  vendored without its build plugin, which Xcode refused to run untrusted
  (`458d2ff`), with `scripts/vendor/update-safariconverter.sh` to move it
  (`8214bcf`). The builder and the app run the same converter.
- Lists convert on the TV (`af67cd8`). TV, forced: ads 4.0 s (at most
  100 MB), privacy 1.7 s, badware 0.4 s; the old lists stayed attached
  until the new ones compiled. Turning a list off converted and
  swapped its group, with progress in Settings.
- Sites by the Public Suffix List (`77632dc`): `a.github.io` and
  `b.github.io` are two sites for the player's cookies and Referer.
- Advanced rules (`3a1e789`, `dbd9522`): scriptlets in the page world,
  CSS and Extended CSS in the client world, per host. TV: on YouTube,
  `adPlacements` and `playerAds` were gone from the player response with
  blocking on and present with it off (`-WBPageProbe`, `c72aa2c`).
- AdGuard DNS filter (pruned to 117,405 rules in a "hosts" group) and
  Mobile Ads filter as defaults (`91c7941`). adblock.turtlecute.org on
  the TV: 88 of 132 before (hosts 87 of 128, cosmetic 1 of 2, scripts 0
  of 2), the same with the advanced rules, 117 with the host lists
  (hosts 116). AdGuard on the owner's iPhone scores 98%, much of it from
  rules AdGuard Base writes for the test page itself (it blocks every
  third-party request there). d3ward's tester is archived and runs no
  test any more.
- AdGuard Base, Tracking Protection and Social Media and the EasyList
  Cookie List as defaults (`51e1369`, `03da5f5`), in six groups of
  354,116 rules; `$badfilter` applied before conversion (`8800fc1`), which
  brings back uBlock's third-party blocks for 46 hosts such as
  `ads.pinterest.com`. TV: 132 of 132 on
  adblock.turtlecute.org, cold compile 27.5 s (19.7 s before), NTV's
  "OKUDUM" notice hidden, autoconsent still rejecting on The Guardian.
