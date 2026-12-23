# After a page played media, WebKit's GPU process outlives the profile switch

Status: fixed (14acf256)

Fixed in the simulator; the TV check at the end is still to run.

Found on the Apple TV (4K 2nd generation, tvOS 27.2.1) with device checklist
item 80 on 2026-12-22, main `70ccaf23` plus the mute flag (`-WBMuteMedia
YES`). A profile switch waits up to 5 s for WebKit's GPU process of the old
profile to end, so what the old profile's pages compiled cannot be timed by
the next one
([`2026-12-01-profile-switch-old-audio.md`](2026-12-01-profile-switch-old-audio.md),
Fixed). On the TV it does not end once a page has played media:

| In Guest, before the switch | GPU process | The same program in the next profile |
|---|---|---|
| `/shader-cache` only | ended within 77 ms | 71 ms (72 ms the first time) |
| `/shader-cache`, then `/audio?autoplay=1` | still ran after 5.0 s | 4 ms (108 ms the first time) |
| the same, `&session=1` | still ran after 5.0 s | 4 ms (188 ms the first time) |
| the same as row 2, watched from the Mac | same process, 45 s after the switch | not opened |

Three switches out of three with media, none of one without. The log says so
each time, as it was built to:

```text
WebKit's GPU process still ran 5.0 seconds after the old profile's pages; its folder was removed, and what it compiled stays in its memory until it ends
```

What follows from it: a site open in the next profile can tell by timing that
the old profile drew the same WebGL program, Guest and private pages
included. Nothing else of the old profile was seen: `Old profile's tabs: 0 of
3 web views still in memory 2 s later`, and the audio stopped under the
picker and did not move again.

## Cause

Read in WebKit's source at the tag of tvOS 27.2's WebKit
(`WebKit-7625.2.8.13.1`, under `Source/WebKit`) and in WebKit's own log from
simulator runs on 2026-12-23. Nothing in WebKit ends the GPU process because
its last page went. The end we counted on is a side effect with one chance:

1. The leave ends the web content processes. With none left, the app drops
   its last activity on the GPU process, and WebKit sends it
   `PrepareToSuspend` (`UIProcess/GPU/GPUProcessProxy.cpp`, lines 685-712 and
   759).
2. `GPUProcess::prepareToSuspend` runs the low memory handler, which calls
   `tryExitIfUnused` (`GPUProcess/GPUProcess.cpp`, lines 343, 214 and 188).
   That gives up while any web content process's connection is still open
   (line 169; each connection says no as long as pages draw in the GPU
   process, `GPUConnectionToWebProcess.cpp`, line 538).
3. When the connection closes a moment later, `removeGPUConnectionToWebProcess`
   (line 152) tries again only under real memory pressure. The process stays,
   and the next profile's pages use it.

The two messages come over different connections, so their order is a race.
In the simulator the connection closed first each time, 28 to 45 ms ahead,
with muted and with audible media. With the GPU process stopped (SIGSTOP)
across the switch the order turned round, and WebKit's log shows the bug:

```text
01:34:25.486 GPUProcess::prepareToSuspend(), isSuspensionImminent: 0
01:34:25.489 GPUProcess::lowMemoryHandler: critical=1, synchronous=1
01:34:25.566 GPUProcess::removeGPUConnectionToWebProcess: processIdentifier=4
01:34:29.332 GPUProcess::createGPUConnectionToWebProcess: processIdentifier=7
```

That run failed as the TV did: "still ran 5.0 seconds", and the next profile
compiled Guest's program in 107 ms against 1488 ms. That media makes the
connection close late on the TV is inferred: it fits (three of three with
media, none without), but the TV's own WebKit log was not read.

Other things that could keep the process, and what the source says:

| Candidate | Where | Verdict |
|---|---|---|
| An audio session left active: a web content process that ends while it plays is dropped without deactivating the session | `RemoteAudioSessionProxyManager::removeProxy`, line 79 | real, but `tryExitIfUnused` does not ask about it |
| The "WebKit Media Playback" assertion the app holds on the GPU process | `UIProcess/WebProcessPool.cpp`, line 2625 | keeps it from being suspended, not from exiting; it was held in the simulator too, where the process ended |
| Now Playing | `GPUConnectionToWebProcess::didClose`, line 419 | cleared when the connection closes |
| The minute WebKit keeps the process after a process pool goes | `keepProcessAliveTemporarily`, `GPUProcessProxy.cpp`, line 122 | real: without an exit in step 2 the process stays at least this long, and any new page keeps it for good. Fits "same process 45 s later" |
| The five seconds before a new process may exit | `minimumLifetimeBeforeIdleExit`, `GPUProcess.cpp`, line 94 | only for a process younger than that |

## Fix

The leave no longer waits for the race. After the web content processes it
ends the GPU process itself (`WebKitRuntime.endGPUProcess`), with WebKit's C
SPI `WKContextTerminateGPUProcess` (`UIProcess/API/C/WKContext.cpp`, line
530). That runs `processIsReadyToExit`, the path of WebKit's own idle exit:
the process is killed, no crash is counted, and the next page starts a new
one. The wait, its 5 s limit and the log lines stay as they were.

| Way | For | Against |
|---|---|---|
| `WKContextTerminateGPUProcess` at each leave (chosen) | does not depend on why the process stays; one path, run at every switch | C SPI meant for WebKit's tests; without it the leave does what it did before, and logs that |
| The same, only when the process still runs after a second | WebKit's own exit when it works | a path that runs only on the TV and a second's wait there |
| End the media, then wait before ending the web content processes | public API | the race stays, only longer |
| Signal the process | no WebKit call | a sandbox may refuse it, and WebKit counts a crash |

`ClosedPagesTests` covers the class: `testGuestMediaLeavesNoShaderCache`
plays audio before the switch, and `testGPUProcessThatStaysIsEndedAtASwitch`
stops the GPU process first, so only the leave can end it. The second failed
before the fix.

Ending the process does not leave its media in Now Playing: `mediaremoted`
removed the client within 5 ms of the process's end, also for the stopped
process, which could clear nothing itself (its log, simulator, 2026-12-23).
The test server's reader did not know that line, so two later tests failed
on the ended process until it did.

## To check on the TV

Not yet run there. About three minutes, silent, in Guest and a throwaway test
profile, with `-WBMuteMedia YES`:

1. In Guest open `/shader-cache?mark=<new>` and note the total.
2. In the same tab open `/audio?autoplay=1` and wait 5 s.
3. Switch to the test profile from the picker.
4. The log must say `WebKit's GPU process ended within N ms`. `still ran`
   means the call did not work there; `WKContextTerminateGPUProcess is
   missing` means the TV's WebKit does not have it.
5. Open the same `/shader-cache` address. The total must be near step 1's,
   not a tenth of it.
6. Open `/audio?autoplay=1` in the test profile: its position must move, so
   the new GPU process plays media.
