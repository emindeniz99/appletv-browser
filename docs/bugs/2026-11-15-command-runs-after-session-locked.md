# A phone's command could run after its session locked

Status: fixed (aa739091)

Found by reading the code before the repository goes public
(2026-11-15). The server checked a session's PIN lock when a message
arrived on its queue (`RemoteServer.receive`), then queued the command for
the main thread. A switch to a profile with a PIN, Lock After or the TV's
sleep locks the sessions on the main thread, through an async hop to the
server's queue. A command already waiting for the main thread ran after
the lock, against the profile that now needed the PIN.

**Reproduced** with a package test that holds the main thread's delivery,
locks every session, then lets the command run:
`RemoteServerTests.commandLockedBeforeItRuns` failed on main (the command
reached the app, and the phone heard nothing).

**Fix.** The session locks sit behind a lock of their own (`Mutex`), set at
once from the main thread, and the delivery checks each command again just
before the app runs it (`RemoteServer.enqueue`): a session that locked
meanwhile gets `locked`, and only its own PIN keys and the keepalive run
(`SessionLocks.runsWhileLocked`).

Tests: `RemoteServerTests.commandLockedBeforeItRuns`, and the session
lock tests around it.
