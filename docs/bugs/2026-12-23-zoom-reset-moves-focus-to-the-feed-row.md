# Resetting the zoom in the page menu leaves the focus on another row

Status: open

Found on 2026-12-23 in the
[0.9.0 walkthrough](../research/2026-12-23-walkthrough-0.9.0.md), tvOS 27.2
simulator, Debug build of main `3bf48350`. Two of two tries, on two
Wikipedia articles.

## What happened

On a site with a zoom of its own, the page menu's middle zoom button reads
"200%" over "This Site", and Select on it goes back to the default. The
button then has nothing left to do, and the focus jumps up to Latest from
This Site, the first row on a page with a feed. A second Select opens the
site's feed in Reader in place of the page. That happened on the first try.

While that button has focus, its second line ("This Site") is nearly white
on white and cannot be read.

![The zoom button in focus](../research/2026-12-23-walkthrough-0.9.0/zoom-button-focus.jpg)

A page without a feed was not tried.
