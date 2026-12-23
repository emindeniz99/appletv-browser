# Find on Page closes away from the match it found

Status: fixed (ed93ab07)

Found on 2026-12-23 in the
[0.9.0 walkthrough](../research/2026-12-23-walkthrough-0.9.0.md) ("After Done
in the find bar the focus is on Page Menu and the highlight starts near the top
of the screen, not at the match"), on a JSON answer and on Wikipedia, two of two.

## Cause

The find bar is a screen, and a screen closes onto the control that opened
it: the toolbar's page menu. The smart focus highlight was still where it had
been before the search, or, when that had scrolled away, on what was nearest
the pointer there. Nothing told either of them about the match.

## Fix

The bar knows the match its ring is on (`PageFindBar.match`). Closed with one,
by Done, Menu or the phone's Back, the focus goes to the page: the toolbar goes
down, the pointer goes onto the match, and smart focus's highlight to what is
nearest it (`BrowserViewController.goToMatch`). Without a match the bar closes
onto its control as before. Over the PDF reader the focus goes to the document,
which shows the match's page.

## Tests

- `TextViewerTests.testFindOpensTheFoldedRowItLandsOn`: the highlight is on
  the row found.
- `PDFReaderTests.testFindOnPageSearchesTheDocument`: the arrows turn the
  pages after Menu.
