# After the agent-access relaunch, the quick tier gets no answers

Status: open

In a merge gate's quick tier on 2026-11-16, every check after the relaunch
with `-WBAgentAccess YES` failed: "with agent access, ui describes the
screen" after 15 s, then each key and press "(no answer)", then the
private-tab checks. The check just before, "the TV serves the panel again
after the relaunch", passed. The rerun passed 62/62, and the failing log
was overwritten.

Not the cause: the app dropping requests before it is ready. The server
starts only after the browser attaches (`PhoneRemote.attach`), and agent
requests need nothing more. A request in that state would be answered.

The likeliest cause, not confirmed: the relaunch race of
`docs/bugs/2026-11-08-e2e-failed-under-load.md`. When tvOS opens its Home
screen over the new copy after the launch, the app goes to the background
and its server stops. The hello and the panel came before that, and
everything after it waited for answers that could not come.
`scripts/sim/relaunch.mts` waits up to 10 s for that Home screen request
and launches anyway when none came. e2e.mts never said which case it
was.

Now e2e.mts prints `NOTE  relaunch: tvOS asked for no Home screen…` when
the launch went ahead without one. The first agent-access check's detail
now says whether the socket was still open. The next failure will tell
the two causes apart.
