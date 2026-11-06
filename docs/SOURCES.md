# Sources we track

This browser starts from Webby and keeps its full git history. The `upstream`
remote points at Webby; pushing to it is disabled.

Every repository below is public. We read each one line by line before we
take anything from it, and we read new commits again before every merge.

| Repository | License | How we use it |
| --- | --- | --- |
| [jleybourne/Webby](https://github.com/jleybourne/Webby) | MIT | **Base.** We merge its updates after review. Its copyright notice stays in `LICENSE`. |
| [alan-maldonado/appletv-nebula-browser](https://github.com/alan-maldonado/appletv-nebula-browser) | none | Reference for WKWebView behaviour on tvOS. **The owner allows copying its code (2026-11-06).** Each copied file names its Nebula source path and commit in a header comment. |
| [jvanakker/tvOSBrowser](https://github.com/jvanakker/tvOSBrowser) | none | Reference; the WKWebView line Nebula grew from. Ideas only. |
| [jacknjill1689/appletv-nebula-browser](https://github.com/jacknjill1689/appletv-nebula-browser) | none | A public Nebula fork with video playback changes. Reference only; we copy no code and install none of its prebuilt builds. |
| [stormychel/AeroTV](https://github.com/stormychel/AeroTV) | none | A Swift port of tvOSBrowser. Reference only. |
| [steventroughtonsmith/tvOSBrowser](https://github.com/steventroughtonsmith/tvOSBrowser) | none | The original 2015 project. History only. |

Code without a license stays with its authors. Nebula is the one exception
we take code from, by the owner's choice; while Nebula has no license, this
repository stays private, and it can only go public (or MIT) after the
Nebula-derived files are removed or Nebula grants a license. From the other
unlicensed repositories we take ideas only and write the code ourselves.
