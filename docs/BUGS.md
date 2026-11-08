# Bugs

Problems the owner hit while using the browser, and the ones tests and
crash reports found. Planned features live in [`ROADMAP.md`](ROADMAP.md);
bugs are only for things that misbehave.

Each bug is one file in [`bugs/`](bugs/), so branches that record or fix
different bugs never edit the same file:

```text
docs/bugs/2026-11-08-menu-flash.md
```

- **Name:** the day it was found, then a short slug:
  `YYYY-MM-DD-<slug>.md`, lowercase words joined by `-`.
- **First line:** `# <what happened>`.
- **Third line:** the status, one of
  - `Status: open`
  - `Status: fixed (<commit>)`, or several commits: `fixed (<a>, <b>)`
  - `Status: closed` (not a bug in the shipped app; the file says why)
- **Then:** what happened, what we know, the cause, and how it was fixed.
  A fixed bug keeps its file.

List them, newest first:

```bash
mise run bugs              # every bug
mise run bugs -- --open    # open ones only
```

`mise run lint` (`lint:docs`) checks the names and the status lines, that
every fixed commit exists, that no bug is written into this page, and that
every `docs/bugs/…` path named anywhere in the repository exists. Refer to a
bug by its path, for example `docs/bugs/2026-11-08-menu-flash.md`.
