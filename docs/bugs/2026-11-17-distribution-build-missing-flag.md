# The distribution build stopped at Dark Pages' test flag

Status: fixed (c10dd4d0)

Found on 2026-11-17 by the milestone check on main `f6920523`: lint,
package tests, UI tests, e2e and e2e-secure passed; the distribution step
failed after 84 s.

Seen: `BrowserWebView.filtersColors` reads `TestMode.noColorFilter`
(`-WBTestNoColorFilter`, the Dark Pages colour filter merge, 9d078513).
The flag went into `TestMode.swift` and not into
`TestModeDistribution.swift`, which the distribution build compiles in its
place, so that build failed with "type 'TestMode' has no member
'noColorFilter'". The merge gate builds Release with `TestMode.swift`, so
it passed; only `lint:distribution`, a few minutes long and run by the
milestone check alone, compiles the stand-in.

Fixed: the stand-in gives `noColorFilter` its normal value, `false`. And
`lint:launch-flags`, part of `mise run lint` and so of every merge, now
fails when a file the distribution build leaves out gives `TestMode` a
non-private `static` member the stand-in does not declare
(`test_a_member_the_stand_in_lacks_is_a_finding`). On main before the fix it
named exactly this member.
