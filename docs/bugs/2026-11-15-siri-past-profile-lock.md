# Siri got past the profile lock

Status: fixed (6e0c3431)

Found by reading the code before the repository goes public
(2026-11-15). `SiriRouter.run` handed every command to the browser at
once. `BrowserViewController.perform` closes whatever is presented first,
the locked picker included, so "Go to the start page" or "Open YouTube"
while the profile waited for its PIN showed its pages. `FavoriteQuery`
gave Siri the favourite names of whatever profile was active, a locked one
too. The URL scheme (`SceneDelegate.open`) and the phone already waited for
the PIN. `ProfileSwitch.show` also opened a waiting link and ran a waiting
Siri command right after presenting a locked profile's picker.

**Reproduced** with the new UI test `ProfileTests.testSiriWaitsForThePIN`
on the old `SiriRouter.run`: a profile with a PIN locks after the app was
away, and a second after the return Go to Start Page runs as an intent
would (`-WBTestSiriOnReturn start`); the locked picker closed.

**Fix.** `SiriRouter.run` asks `SiriAccess.decide` (BrowserCore): with no
browser or a locked profile the command waits, and the picker stays. It
runs once a profile is open and unlocked (`SiriRouter.profileDidOpen`, from
`ProfileSwitch.show` and `ProfileActions.unlock`). `ProfileSwitch.show`
runs neither a waiting link nor a waiting command behind a locked picker.
`FavoriteQuery` lists nothing while the profile is locked, nor for a
profile with a PIN that is not open (`SiriAccess.mayListFavorites`).

Tests: `SiriAccessTests` (2), `ProfileTests.testSiriWaitsForThePIN`.
