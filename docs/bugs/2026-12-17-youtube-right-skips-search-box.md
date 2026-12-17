# On YouTube's home page Right from Explore skips the search box and rings the microphone

Status: open

Found in the new-user walkthrough
([`2026-12-17-new-user-walkthrough.md`](../research/2026-12-17-new-user-walkthrough.md)),
tvOS 27.2 simulator, Debug build of `037feb4a`, smart focus (the default).
Seen once.

## What happened

1. Open YouTube from the start page (`m.youtube.com`, no account).
2. Down: the ring shows on the Explore button, left of the search box.
3. Right: the ring goes to the microphone at the right end of the search
   box, past the box itself.
4. Select on the microphone opens YouTube's "Search with your voice"
   page, which says to allow the microphone in the browser's settings.
   The app has no such setting, so this is a dead end; Back closes it.
5. Left from the microphone does ring the search box.

The first walkthrough (2026-12-16, build `0fe82ec9`) reached the search
box with the same Down and Right, so this is either a change in smart
focus since then or a change in YouTube's page.

![Down rings Explore](../research/2026-12-17-new-user-walkthrough/05-youtube-down-explore.jpg)
![Right rings the microphone, not the box](../research/2026-12-17-new-user-walkthrough/06-youtube-right-skips-field.jpg)
![Left from the microphone rings the box](../research/2026-12-17-new-user-walkthrough/07-youtube-left-reaches-field.jpg)

## What we know

The search box is a wide target whose left edge touches Explore; the
microphone is a small one level with both. The cause is not known. Next
step: read the targets and their frames on that page
(`mise run inspect`), and add the layout (a small button, a wide field,
a small button in one row) to the smart-focus test pages.
