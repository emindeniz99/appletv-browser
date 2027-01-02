# The page just chosen is dropped when the old page's process ends

Status: fixed (6cf05896)

Found on 2027-01-02 in the [review of what was merged](../audits/2027-01-02-review-since-1223.md)
(L1), and seen in the simulator: the process of the page on screen was killed
while a page on another site was loading. The old page came back, and the link
had to be chosen again. The log named the next page as the one that ended.

**Cause.** The tab always reloaded. WebKit drops the load that waits as soon as
the process of the page on screen ends, on the same site and on another alike
(measured: no address and no load 0.1 s later, and nothing came in the 9 s after),
so leaving out the reload is not enough.

**Fix.** The tab remembers the page the viewer chose until it is there
(`ChosenLoad` in BrowserCore) and loads it again in place of the old one, once.
A load the page started by itself does not count, and a form that was sent is not
sent twice: then the old page comes back as before. The log and the reload
budget name the page that ended. In a tab nobody sees, the chosen page loads
when the tab is next shown. One chosen with Back or Forward comes as a new page in
the tab's history.

**Not proven: what ends the process there.** A page that ran out of memory is
drawn with one pixel a point, and goes back to two as soon as a page of another
site is allowed to load, while the old one is still on screen. That may be enough
to end it again. A simulator has no such limit, so this needs the Apple TV. The
fix holds whatever ends the process.

`ChosenLoadTests` has the rules;
`PagePixelsUITests/testTheChosenPageOpensWhenTheOldOneEnds` ends the old page
during the load.
