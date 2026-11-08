# During and after page full screen, the menu opened with nothing focused

Status: fixed (98415a8)

Found checking Site's Player in the simulator (tvOS 27.2): once a page had
gone full screen, the menu, This Site and every other screen opened over
the page (during the full screen, or after Menu brought the page back)
showed with no button focused, the focus guard logged `Focus was on a
covered view; handed back to …` to no effect, arrows did nothing, and Menu
sent the app to the background. `/page-fullscreen` shows it without any
video, so it was there before Site's Player; with Native Player the
player's own presentation moved focus off the page and hid it.

Cause, read with `UIFocusDebugger` and lldb: while WebKit's full-screen
window was key, UIKit had the browser's window remember its focused item,
the page's surface (`_rememberedFocusedItem`, nil before full screen), and
the window kept it after it was key again, since focus never left the
surface. Every later focus update from the window was sent there, so a
screen presented over the page left focus on the surface under it; the
guard's request from that screen was refused because it did not hold
focus ("This environment does not contain the currently focused item").
Making the surface refuse focus under a presented screen did not help (the
debugger still called it focusable) and broke focus after Find and the
search screen. Hiding the surface for one focus update did: focus moved
into the menu and the window forgot the item.

Fixed (`98415a8`): each time the browser's window takes the key status
back from WebKit's (going full screen, during it, and coming back),
`BrowserViewController.takeFocusBack` hides the surface for one focus
update, then hands focus to the screen on top. UI test
`testSitesPlayerKeepsThePageFullScreen` opens the menu during and after
full screen; it failed on the menu during full screen before the fix.
