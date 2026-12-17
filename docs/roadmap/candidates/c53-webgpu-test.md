# C53: WebGPU test

Area: Other. Row C53 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

Probe added on 2026-11-15 (`-WBWebGPU YES`, off by default): the
simulators give `navigator.gpu` but no adapter, so the TV decides
([`2026-11-15-idle-tabs-crash-reloads.md`](../done/2026-11-15-idle-tabs-crash-reloads.md),
[`engine.md`](../../engine.md#webgpu-a-probe)).

Done: the Apple TV has no WebGPU. With the flag on, its page still has no
`navigator.gpu` ([`device-checklist.md`](../../device-checklist.md), item
70, passed), so the probe stays a launch flag.
