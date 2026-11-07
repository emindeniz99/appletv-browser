# Sources we track

This browser starts from Webby and keeps its full git history. The `upstream`
remote points at Webby; pushing to it is disabled.

Every repository below is public. We review new code line by line before we
take it, then copy pieces as they are or rewrite them, whichever fits. A copied
file notes its source path and commit in a header comment.

| Repository | License | How we use it |
| --- | --- | --- |
| [jleybourne/Webby](https://github.com/jleybourne/Webby) | MIT | **Base.** We merge its updates after review. Its copyright notice stays in `LICENSE`. |
| [alan-maldonado/appletv-nebula-browser](https://github.com/alan-maldonado/appletv-nebula-browser) | none | WKWebView engine, video player, favorites grid, themes. |
| [jvanakker/tvOSBrowser](https://github.com/jvanakker/tvOSBrowser) | none | The WKWebView line Nebula grew from. |
| [jacknjill1689/appletv-nebula-browser](https://github.com/jacknjill1689/appletv-nebula-browser) | none | A public Nebula fork with video playback changes. We don't install its prebuilt builds. |
| [stormychel/AeroTV](https://github.com/stormychel/AeroTV) | none | A Swift port of tvOSBrowser; its remote-input handling avoids swizzling. |
| [steventroughtonsmith/tvOSBrowser](https://github.com/steventroughtonsmith/tvOSBrowser) | none | The original 2015 project. |

Several of these have no license, so this repository stays private.

## Also looked at

Checked on 2026-11-07 from GitHub alone (nothing cloned or run), after a
survey named them. None is a source yet; a row moves up when we take
something from it.

| Repository | License | What it is | Worth a look |
| --- | --- | --- | --- |
| [eugenezimin/AppleTVBrowser](https://github.com/eugenezimin/AppleTVBrowser) | MIT for its own changes; the tvOSBrowser code under it has none | Objective-C WKWebView browser for tvOS 26 (a tvOSBrowser fork) | Its `Scripts/update-content-blockers.sh` builds EasyList, EasyPrivacy and uBO lists into content rules with a pinned SafariConverterLib; also its native player hand-off and pointer acceleration. |
| [johncapfull/tvbro](https://github.com/johncapfull/tvbro) | none | WKWebView browser (a tvOSBrowser fork) with Liquid Glass | Its focus-driven top bar and tab overview, as ideas. |
| [never88gone/HSBTVBrowser](https://github.com/never88gone/HSBTVBrowser) | closed source | Docs for a TestFlight browser ("Tanghulu"); no code | Ideas only: a native click mode for CAPTCHAs, a script manager, a drag mode. We don't install its builds. |
| [AdguardTeam/SafariConverterLib](https://github.com/AdguardTeam/SafariConverterLib) | GPL-3.0 | Converts AdGuard/Adblock Plus rules to WebKit content rules; has a `ConverterTool` command | As a build-time tool only, so nothing GPL is linked into the app. |
| [uBlockOrigin/uAssets](https://github.com/uBlockOrigin/uAssets) | GPL-3.0 (uBO lists); EasyList and EasyPrivacy under their own licence | uBlock Origin's filter lists, with copies of EasyList and EasyPrivacy | Filter lists for the block list. Converted rules carry the lists' licences, so they need a NOTICE. |
| [Moballo-LLC/tvOS-Browser](https://github.com/Moballo-LLC/tvOS-Browser) | none | The old UIWebView browser | Nothing: UIWebView is gone. Its forks [DsafLove](https://github.com/DsafLove/tvos-browser), [MichelLopez](https://github.com/MichelLopez/tvOS-Browser), [hypery2k](https://github.com/hypery2k/tvOS-Browser) and [kasimok](https://github.com/kasimok/tvOS-Browser), and the copy [npwski/tvOSBrowser](https://github.com/npwski/tvOSBrowser), add nothing. |
| [roto31/TV-Safari](https://github.com/roto31/TV-Safari) | MIT | A file manager with a browser shell and no web engine; jailbreak-style helpers | Nothing. |
| [bilipp/Lume](https://github.com/bilipp/Lume), [l984-451/Rivulet](https://github.com/l984-451/Rivulet) | AGPL-3.0; PolyForm Noncommercial | Video players (IPTV; Plex and Jellyfin), not browsers | Nothing for a browser. |
| [LizardByte/Sunshine](https://github.com/LizardByte/Sunshine), [moonlight-stream/moonlight-ios](https://github.com/moonlight-stream/moonlight-ios) | GPL-3.0 | Game and desktop streaming | A different product: streaming a desktop browser to the TV. |
