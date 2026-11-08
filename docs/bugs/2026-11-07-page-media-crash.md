# The app quit while page media played

Status: fixed (fc6de83)

The owner was thrown out of the app three times in 17 seconds (21:44,
build `05f2418`). The crash reports stop in `PageMediaCenter.artwork`'s
handler with Swift's isolation check (`_dispatch_assert_queue_fail` under
`swift_task_isCurrentExecutor`): MediaPlayer calls the artwork handler on
its own queue, and the handler, made inside the main actor (the module's
default isolation), was main-actor code. Fixed by building the artwork in
a `nonisolated` function. Checked the other callbacks Apple's frameworks
call: the player's time observer runs on the main queue, its status KVO
hops to the main actor, and the phone remote's server runs on its own
queue outside the main actor.
