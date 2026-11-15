# Reference image sources

The 2026-11-12 design research collected 25 reference images. They are
third-party (Apple, MacStories, 9to5Mac) and are not in this repository.
This file lists where each came from so they can be fetched again. The
originals were fetched on 2026-11-12 and lost with the scratchpad on
2026-11-14. Local copies belong in
`<home>/<projects>/design-references/appletv-browser/apple/`
(outside every repo); the same list is in that folder's `SOURCES.md`.

Only the Apple-hosted images (ipcdn-web.apple.com, help.apple.com) are
meant to be fetched again. The rest are listed so the research stays
traceable; do not store or republish them.

## Apple-hosted (fetch again)

All from visionOS and iPadOS pages on support.apple.com. Fetch with
`curl -sL -A "Mozilla/5.0" -o <name> <URL>`. Files without an extension
in the source are PNG (`ipcdn-web.apple.com` assets: convert with
`sips -s format png` where the download is not already PNG).

| Local name | Image URL | Page it came from |
|---|---|---|
| visionos/01-apple-support-safari-window.png | https://ipcdn-web.apple.com/assets/v2/web/8306f91f-973a-4be1-a601-3294578fd1aa | https://support.apple.com/guide/apple-vision-pro/browse-the-web-tan714802d1a/visionos (visionOS 27 guide: curved Safari window with the glass toolbar ornament above it) |
| visionos/zz-toolbar-crop.png | derived from 01: `sips -c 50 520 --cropOffset 75 380`, then `sips -Z 1560` | same as 01 |
| visionos/icons-icon-page-settings.png | https://ipcdn-web.apple.com/assets/v2/web/7196f5eb-ac08-4665-9a57-6095cd0436f3 | https://support.apple.com/guide/apple-vision-pro/browse-the-web-tan714802d1a/visionos |
| visionos/icons-icon-share.png | https://ipcdn-web.apple.com/assets/v2/web/437a826a-84ac-466b-bb86-a7b963adda9e | https://support.apple.com/guide/apple-vision-pro/browse-the-web-tan714802d1a/visionos |
| visionos/icons-icon-refresh.png | https://ipcdn-web.apple.com/assets/v2/web/7b3cd8bb-3411-42c4-bae3-4398e96e6ba5 | https://support.apple.com/guide/apple-vision-pro/browse-the-web-tan714802d1a/visionos |
| visionos/icons-icon-spatial-browsing.png | https://ipcdn-web.apple.com/assets/v2/web/2c805728-fd6a-41ba-914a-13370e4c2215 | https://support.apple.com/guide/apple-vision-pro/use-spatial-browsing-tan2d245b30e/visionos |
| visionos/icons-icon-multitab.png | https://ipcdn-web.apple.com/assets/v2/web/91f0bb5c-7a39-4a52-bba3-b74e49a9a082 | https://support.apple.com/guide/apple-vision-pro/open-and-close-tabs-tan235ccba1e/27/visionos/27 |
| visionos/icons-icon-tabs.png | https://ipcdn-web.apple.com/assets/v2/web/72d30f3b-726c-415b-a832-c7f776893f4b | https://support.apple.com/guide/apple-vision-pro/open-and-close-tabs-tan235ccba1e/27/visionos/27 |
| visionos/05-apple-support-v1-tab-overview.png | https://help.apple.com/assets/668828474A82D3F2590EBFEB/6688284CC43A4765190027C1/en_US/f0517656fa1d6ec64aa913ab0afaeeb5.png | https://support.apple.com/guide/apple-vision-pro/open-and-close-tabs-tan235ccba1e/1.0/visionos/1.0 (visionOS 1.0 guide: tabs wrapping around the view) |
| visionos/06-apple-support-v1-sidebar.png | https://help.apple.com/assets/668828474A82D3F2590EBFEB/6688284CC43A4765190027C1/en_US/05bdeba66f9dcbb1cd9ec6df4b93eedc.png | https://support.apple.com/guide/apple-vision-pro/browse-the-web-tan714802d1a/1.0/visionos/1.0 (Safari window with the sidebar open) |
| visionos/07-apple-support-v1-link-preview.png | https://help.apple.com/assets/668828474A82D3F2590EBFEB/6688284CC43A4765190027C1/en_US/3975e494c97fb0ec2c35593f60736d94.png | https://support.apple.com/guide/apple-vision-pro/browse-the-web-tan714802d1a/1.0/visionos/1.0 (link preview popover) |
| ipados-tvos/ipados27-safari-tab-overview.png | https://ipcdn-web.apple.com/assets/v2/web/47c41251-b03c-4ddb-9a76-f51fe074a990 | https://support.apple.com/guide/ipad/organize-your-tabs-ipadf5a4dd79/ipados (glass sidebar, group switcher, 3-column thumbnail grid) |
| ipados-tvos/ipados27-safari-profile-menu.png | https://ipcdn-web.apple.com/assets/v2/web/2bb94c39-be17-452e-ae17-6709fc0cfff8 | https://support.apple.com/guide/ipad/create-multiple-safari-profiles-ipadb24579ee/ipados (Separate Tab Bar layout, profile menu) |
| ipados-tvos/ipados27-safari-address-suggestions.png | https://ipcdn-web.apple.com/assets/v2/web/58d2d060-b80a-4f13-abf7-cc422ae00403 | https://support.apple.com/guide/ipad/search-for-websites-ipadb180ef4b/ipados (address field expanded into a suggestions panel) |

## Not Apple-hosted (not re-fetched; listed for traceability)

| Local name | Image URL | Page it illustrated |
|---|---|---|
| visionos/02-macstories-spatial-browsing-article.png | https://cdn.macstories.net/spatial-browsing-1757825323283.png | https://www.macstories.net/stories/visionos-26-the-macstories-review/4/ |
| visionos/03-macstories-spatial-browsing-video.png | https://cdn.macstories.net/spatial-browsing-video-1757825397479.png | same |
| visionos/04-macstories-web-environment.png | https://cdn.macstories.net/web-environment-1757825435865.png | same |
| ipados-tvos/tvos26-tv-app.jpg | https://9to5mac.com/wp-content/uploads/sites/6/2025/07/tvos-26-apple-tv-app.jpg?quality=82&strip=all&w=1600 | https://9to5mac.com/2025/09/15/apple-releases-tvos-26-software-update-for-apple-tv-heres-whats-new/ |
| ipados-tvos/tvos26-player-transport.jpeg | https://cdn.macstories.net/img_2384-1749649916183.jpeg | https://www.macstories.net/news/tvos-26-the-macstories-overview/ |
| ipados-tvos/tvos26-control-center.jpeg | https://cdn.macstories.net/img_2385-1749649975231.jpeg | https://www.macstories.net/news/tvos-26-the-macstories-overview/ |
| ipados-tvos/ipados264-safari-compact-a.jpg | https://9to5mac.com/wp-content/uploads/sites/6/2026/02/ipados-26-4-safari-compact-tab-bar.jpg?quality=82&strip=all&w=1600 | https://9to5mac.com/2026/03/26/macos-tahoe-26-4-and-ipados-26-4-add-compact-tab-bar-in-safari/ |
| ipados-tvos/ipados264-safari-compact-b.jpg | https://9to5mac.com/wp-content/uploads/sites/6/2026/02/ipados-26-4-compact-tab-bar-safari.jpg?quality=82&strip=all&w=1600 | same |
| ipados-tvos/macos264-safari-compact.jpg | https://9to5mac.com/wp-content/uploads/sites/6/2026/03/macos-26-4-compact-tab-bar-safari.jpg?quality=82&strip=all&w=1600 | same |
| ipados-tvos/ios26-safari-compact-layout.png | https://cdn.macstories.net/sat-01-jan-0001-10-12-16-1757751158672.png | https://www.macstories.net/stories/ios-and-ipados-26-the-macstories-review/16 |
| ipados-tvos/ios26-safari-minimized-address-bar.png | https://cdn.macstories.net/saturday-13-sep-2025-10-17-08-1757751445740.png | same |

The 9to5Mac and MacStories URLs above are the ones the research agents
used; the 9to5Mac `wp-content` paths were not re-checked.
