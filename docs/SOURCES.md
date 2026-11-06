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
