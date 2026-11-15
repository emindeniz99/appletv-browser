# The ring starts behind a popup that appears after the page loads

Status: open

Found in the second round of the owner's site trial (2026-11-15, tvOS 27.2
simulator, main `0187620`). A page opens a modal popup a moment after it
loads. The ring has already landed on the site's logo, which the popup's
backdrop now covers. The first arrow moves the ring into the popup and the
popup rule then holds it there (the fix of
`docs/bugs/2026-11-14-smart-focus-behind-modal.md` works), but until that
arrow the ring sits on a covered element, and a Select there would hit the
backdrop.

Next: when a modal appears and the ring's element is outside it, move the
ring into the modal (its `autofocus` element, else its first target). A
fixture whose modal appears 1 s after load, and a test that the ring is
inside it without any arrow.
