# Fast iteration for agents

Fast iteration (owner, 2026-11-08, branch `chore/fast-iteration`): agents
ran every test on every round of a change. While iterating they now run
only the change's own tests: `mise run test:only`, `mise run ui:only` and,
for the remote, `mise run e2e:quick`, with a Debug build for one simulator
(`mise run build:sim`); the hand-back bar is lint, those tests and that
build (`9b0412a`). Everything else runs in the merge gate and in
`mise run full-check`, the milestone check for the end of a batch and
before the repository goes public. Simulators come from a pool of two
Apple TVs and an iPhone that agents claim and release (`mise run sim`);
one idle Apple TV simulator stays booted while memory allows, which brings
a launched app from 11 to 12 s down to 2 s (`1cf85ad`). The merge gate runs
the Release build and the package tests side by side, 61 to 70 s instead
of 94 to 95 s (`3c427d9`). Timings:
[`testing.md`](../../testing.md#iterating-on-a-change),
[the pool](../../testing.md#the-simulator-pool),
[the gate](../../testing.md#merging-a-branch).
