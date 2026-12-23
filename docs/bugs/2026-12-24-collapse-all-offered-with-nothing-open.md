# Collapse All shows while every row is folded

Status: fixed (99a668d5)

Found on 2026-12-23 in the
[0.9.0 walkthrough](../research/2026-12-23-walkthrough-0.9.0.md), in the JSON
viewer, one of one.

## Cause

The button is there when the answer has something that folds, and an answer
of more than 100 rows opens folded.

## Fix

The button is dimmed while no row on screen is open, and smart focus skips it.
Hiding it was the alternative. It would have moved the highlight off the
button that was just pressed, onto Raw, where a second Select changes the
view; and the browser dims what does not apply rather than take it away
([DESIGN.md](../../DESIGN.md#focus-selected-and-the-other-states)).

## Tests

- `scripts/text-viewer`: "Collapse All is dimmed while every row is folded,
  and keeps its place".
- `TextViewerTests`: dimmed as `data.json` opens, not after a row opens, and
  dimmed with the highlight still on it after it folded `small.json`.
