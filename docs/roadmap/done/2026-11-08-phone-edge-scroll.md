# Edge scrolling from the phone's touchpad

Scroll at Screen Edges for the phone (owner, 2026-11-08: "like the
remote"; branch `feat/phone-edge-scroll`). Pointer moves from the phone
that push the pointer against a screen edge scroll the page that way,
faster the further it is pushed, up to the Siri Remote's edge speed; a
move away from the edge or a pause of 0.3 s stops it (`EdgePush` in
BrowserCore, tested). It follows the profile's existing input setting
Scroll at Screen Edges (on by default, Turkish string already there),
which now covers both remotes; nothing changes on the phone
([`remote.md`](../../remote.md)). `e2e.mts` checks, in the quick tier too,
that a push past the bottom edge scrolls the test page and that moving away
stops it: passed in the simulator on 2026-11-08. Not tried on the Apple TV
with a real phone. Commit: `d8583ad`.
