# The page menu button's glyph (2026-11-15)

Which symbol Safari draws today for its Page Menu button, and which one the
toolbar uses. Conclusion: three left-aligned lines, the last one shorter,
which is the public SF Symbol `text.menu` (tvOS 27). On tvOS 26 the toolbar
draws `text.alignleft`.

## What each Safari draws

| Platform | Page Menu button | Source |
| --- | --- | --- |
| iOS 15 to 17 | "AA" (`textformat.size`), called the Page Settings button | iPhone User Guide, iOS 17: <https://support.apple.com/guide/iphone/customize-your-safari-settings-iphb3100d149/17/ios/17> |
| iOS 18 and 26, iPadOS 26 | A rounded rectangle above two lines (`GlobalArt/IL_Options.png`); no public symbol draws it | iPhone User Guide, iOS 26: <https://support.apple.com/guide/iphone/customize-your-safari-settings-iphb3100d149/26/ios/26>; iPad User Guide, iPadOS 26: <https://support.apple.com/guide/ipad/customize-your-safari-settings-ipad54f3cde6/26/ipados/26> |
| iOS 26, compact layout | The "•••" left of the address field is the More button, not the page menu: "from left to right, are the Back button, Page menu button, search field, Reload button, and More button" | <https://support.apple.com/guide/iphone/browse-the-web-iph1fbef4daa/26/ios/26> |
| iOS 27, iPadOS 27 | Three lines, the last one shorter, "on the left side of the search field". Both guides use the same image | <https://support.apple.com/guide/iphone/customize-your-safari-settings-iphb3100d149/27/ios/27>; <https://support.apple.com/guide/ipad/customize-your-safari-settings-ipad54f3cde6/27/ipados/27> |
| visionOS 26 | A rectangle above two lines, called the Page Settings button | <https://support.apple.com/guide/apple-vision-pro/browse-the-web-tan714802d1a/26/visionos/26> |
| visionOS 27 | Three lines, the last one shorter, at the leading end of the address field in the guide's Safari window. The same page's small inline icon is still the older rectangle above two lines | <https://support.apple.com/guide/apple-vision-pro/browse-the-web-tan714802d1a/27/visionos/27> |

Two more checks agree with the guides:

- Safari's own asset catalog in the iOS 27.1 simulator runtime
  (`MobileSafari.framework/Assets.car`) holds the private glyph
  `actions.menu`, drawn as three lines with the last one shorter, and
  `actions.menu.with.accessory`, two lines with room above them. With an
  extension active, iOS 27 draws the extension's icon in that room: an
  iPhone screenshot from the owner shows a puzzle piece above two lines.
  With Reader on, the button is a page with lines.
- The public SF Symbol `text.menu`, added in 2026 (iOS and tvOS 27.0 in
  `/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources/name_availability.plist`),
  draws the same three lines as `actions.menu`.

## The choice

The page menu's button is `text.menu`. visionOS 27 and iPadOS 27, the
platforms nearest a TV, draw it, and it sits where this toolbar puts the
button, at the leading end of the address field. The accessibility label
stays "Page Menu".

The app supports tvOS 26, which has no `text.menu`. There the button draws
`text.alignleft` (tvOS 13), the nearest public symbol: left-aligned lines of
different lengths. `line.3.horizontal` has three lines of the same length
and reads as a hamburger menu. The older rectangle-above-lines glyph has no
public symbol at all.

Rejected:

- `textformat.size` ("AA"): Safari's until iOS 17.
- `ellipsis`: Safari's More button on iOS 26, not its page menu.
- `text.page`: what Safari 27 shows only while Reader is on.

Apple's images and renders of Safari's private glyphs are kept outside the
repository (third-party images), with their URLs in the design references'
`apple/safari-27/SOURCES.md`.
