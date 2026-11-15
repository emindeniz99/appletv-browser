# Design research, 2026-11-12

The research behind [`../../design/2026-11-12-safari-for-tvos.md`](../../design/2026-11-12-safari-for-tvos.md):
how Apple designs Safari on visionOS and iPadOS, what the current app
looks like, and two takes on vertical tabs. Recovered on 2026-11-15 from
the Claude Code session transcripts after a Mac restart cleared the
scratchpad they were written to. They are a historical record, kept as
written; the only edit is that nothing here points into `/private/tmp`.
Image names inside the reports (for example `design-research/visionos/01`)
refer to the lost reference images; see `image-sources.md`.

All five reports were written to the scratchpad by the main session
(transcript `bdf45c6f-d3ba-4f25-9885-8ef9002300ab.jsonl`, `Write` calls),
from the replies of the named research agents. The text is the last
version written; no later edit to any of them exists in the transcript.

| File | What it is | Written by / transcript line |
|---|---|---|
| `report-visionos.md` | visionOS Safari: toolbar ornament, tabs, sidebar, spatial browsing, input model | agent `visionsafari` (`agent-a2b89b1edb9b5a108`); main-session line 35430, 2026-11-12 |
| `report-ipados-tvos.md` | iPadOS/iOS/macOS Safari and the tvOS HIG, tvOS 26 UI | agent `ipadsafari` (`agent-a2d91fd930038bfe5`); line 35462 |
| `report-current-ui.md` | audit of the app's UI at 9005b28 (98 screenshots, not kept) | agent `uiaudit` (`agent-a4efb2b833360ddca`); line 35732 |
| `vertical-tabs-fable.md` | proposal: tabs as a vertical list in the sidebar | agent `designsynth` (`agent-a74e23b1d60aeb03a`); line 36504, 2026-11-13 |
| `vertical-tabs-critic.md` | independent second opinion on tabs on the TV | agent `tabscritic` (`agent-a7b26a35311c2ed32`); line 36537 |
| `image-sources.md` | where each reference image came from, so it can be fetched again | rebuilt from the `curl` and caption commands of `agent-a2b89b1edb9b5a108` and `agent-a2d91fd930038bfe5` |

The transcripts live under
`~/.claude/projects/<claude-project>/bdf45c6f-d3ba-4f25-9885-8ef9002300ab/`
(`subagents/agent-*.jsonl` for the agents).

The reference images are third-party and are not in this repository.
`design-references/appletv-browser/` next to the repositories holds them
locally. The 98 screenshots of the old app were not recovered on purpose:
they show a UI that has since been replaced.
