# The phone missed presses while the native player was full screen

Status: fixed (f57c5c3)

`PhoneScreen.start` attached its press watcher to `browser.view.window`,
which is nil while the native player is presented full screen (the
browser's view leaves its window, as the privacy cover found). A phone
that connected then never had its screen list refreshed by a Siri Remote
press. Fixed on `feat/profiles`: the watcher goes on the scene's window
(`SceneDelegate.window`), which also stays the same across a profile
switch. The concurrency lint now refuses `.view.window?.addGestureRecognizer`,
`addSubview` and `insertSubview` (rule `view-window`).
