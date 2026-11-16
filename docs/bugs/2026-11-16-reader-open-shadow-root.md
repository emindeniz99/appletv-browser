# The page can read and rewrite the Reader view, and what Read Aloud speaks

Status: open

Found on 2026-11-16 while going through everything the app's scripts put
into a page's DOM (docs/bugs/2026-11-16-page-sees-site-rules-style.md).

Seen in the code: Reader puts the cleaned article in a `wb-reader`
element under `html` with an open shadow root
(`Reader.swift`, `attachShadow({mode: 'open'})`). The client world runs
the script, but the page shares the DOM, so its scripts reach
`host.shadowRoot`:

- They read the Reader style sheet, which holds the Reader theme's
  colours, the profile's accent colour, the reader text size and the
  system's Larger Text factor (`ReaderStyle.css`).
- They can change the article after Readability cleaned it: add text,
  links or a fake sign-in form to the view the user chose for being
  clean.
- Read Aloud reads its paragraphs from the same shadow root
  (`Reader.paragraphs`), so it speaks what the page put there.

A closed shadow root would stop the page's `host.shadowRoot`, but the
client world that builds the view would then need its own reference to
the root (it keeps `window.__wbReader`, which is per world, so that
works). The host element stays visible in the DOM, and the page can
still remove it; the script puts it back.

Not fixed here: Reader and Read Aloud need their own tests for it.
