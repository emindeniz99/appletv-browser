> **Read this first.** This is an outside survey the owner wrote with
> ChatGPT on 2026-11-07, kept as written except that links to this
> repository are now relative. It is a list of proposals, not decisions:
> what we decided lives in [`TARGET.md`](../TARGET.md) and
> [`ROADMAP.md`](../ROADMAP.md).
>
> Our triage the same day, against the code and the Apple TV results:
> about 45 of its items were already done, 16 were new and worth doing (now
> on the roadmap), 4 need an App ID, and the rest were dropped. Where it is
> wrong:
>
> 1. Storage: it describes UserDefaults shares that no longer exist. History
>    and the tab session now live in a SwiftData store in Caches
>    ([`storage.md`](../storage.md)).
> 2. The UserDefaults limit is not "about 500 KB": tvOS warns at 512 KB and
>    kills the app at 1 MB (`NSUserDefaults.h`).
> 3. AutoFill: an App ID does not make tvOS match passwords on any site;
>    Associated Domains only cover sites that name this app.
> 4. Picture in Picture: the TV already offers the button (device check 14).
> 5. The cookie-restore edge case is narrow (one site backed up, a crash
>    within 5 s), not a top priority.
> 6. A quality picker cannot be built (AVPlayer only caps the bit rate), and
>    AVKit already shows audio and subtitle choices.
> 7. Clipboard features are impossible: tvOS has no `UIPasteboard`.

# Apple TV Web Browser: Final Competitive Research, Foundation & License Audit, Architecture Review, and Implementation Plan

**Research date:** 2026-11-07  
**Primary project:** this repository (private)  
**Reviewed project revision (refreshed):** commit `622a333`, verified 2026-11-07 10:43 Europe/Istanbul. Initial detailed code audit was conducted at `2d08101`; later device-test and tab changes were refreshed from source/docs. Claude Code MUST inspect its own checkout HEAD.  
**Target:** tvOS 26+, Swift 6, tvOS 27.2 simulator and Apple TV 4K second generation hardware validation  
**Audience:** Repository owner, Claude Code, and future maintainers  
**Document status:** Research and audit brief. Device results are sourced from the project’s own documented hardware test run, not independently repeated by this report’s author. Commercial-app testing and exhaustive foreign-code review remain outstanding.

> **Primary decision:** Webby was the best practical original base among verified alternatives for a general-purpose Swift tvOS browser because its MIT license is explicit and it already had a complete couch-first browser workflow; its historical UIWebView engine was not the best engine. The current project has already addressed that engine deficit. Continue from the current Webby-derived application. Do not rebase the entire app on Nebula, tvOSBrowser, AeroTV, or an unknown commercial binary. The current architecture has already replaced Webby's old rendering layer with a runtime-loaded WKWebView, added native video, rebuilt UI/state, improved privacy, and constructed a meaningful test suite. The biggest additional opportunities are device verification, stronger content blocking, secure phone/computer control, better input interaction, media capabilities, and optional sync. Before implementing features, investigate and preserve the security properties already implemented.

---

## 0. How to use this document with Claude Code

1. Read this entire report, including the *not reviewed* registry and source limitations.
2. Inspect the repository's latest `HEAD`, not just the snapshot above. Do not assume findings remain true after subsequent commits.
3. Start with `README.md`, `docs/TARGET.md`, `docs/ROADMAP.md`, `docs/engine.md`, `docs/privacy.md`, `docs/storage.md`, `docs/device-checklist.md`, `docs/test-pages.md`, and `docs/SOURCES.md`.
4. Compare every candidate feature against the **actual implementation**. Do not create duplicate functionality merely because it is listed as an idea here.
5. Classify every issue as: **verified bug**, **verified limitation**, **plausible risk requiring reproduction**, **platform constraint**, **new feature**, or **explicitly out of scope**.
6. Conduct a mandatory file-level source/license and provenance audit before borrowing any code; inspect prior ports and copies already in THIS repository. Public GitHub access and private hosting are not substitutes for reuse rights.
7. Write an evidence-based implementation proposal and gap analysis. The repo already has a partial real-Apple-TV acceptance run dated 2026-11-07: ingest the recorded passes and only retest open/partial/regressed items. Do not propose an entire rewrite.
8. Break implementation into small conventional-commit-sized tasks, each with a test plan and rollback path.
9. Do not bypass DRM, CAPTCHA, protected content, or security controls. Improve compatibility through supported streams, safe user interactions, and appropriately authorized integrations.
10. Preserve existing design rules, English and Turkish localization, Swift Testing, UI accessibility, and private-tab guarantees.

### Evidence and certainty legend

- **C1, source-code inspected:** Relevant source file or current project docs directly read. May still require tests.
- **C2, first-party documentation:** Public project's own README, release, or site read; no independent device validation.
- **C3, App Store description:** Developer product claim; not independently reproduced.
- **C4, identified only:** Repository or product listing discovered, but no meaningful feature/code analysis yet.
- **H, hypothesis:** Proposed concern or improvement to validate; not asserted as an existing bug.
- **DEV:** Physical Apple TV verification pending, even where simulator checks passed.

**Time-sensitive warning:** Version numbers, repository activity, API availability, business models, and App Store listings can change. Recheck upstream metadata when work starts. Apple's older archived tvOS guide documents important storage policy, but should not be treated as a new 2026 platform guarantee without verifying against actual tvOS 26/27 behavior.

---

## 1. Executive conclusion

### 1.1 Was Webby the wrong foundation?

**No.** Webby was the strongest practical starting point of those checked for a couch-first, general-purpose Swift browser with a straightforward permissive license. This is an evidence-based engineering recommendation, not proof that no unknown repository is better. It supplies a user-facing browser workflow rather than only a technology demonstration: Siri Remote pointer, scroll mode, tabs, favorites, history, reader view, find-in-page, private browsing, dark pages, Top Shelf, and an Apple-friendly UI. Its upstream MIT license also provides materially clearer reuse rights than a number of other older tvOS browser repositories.

More importantly, the current project is no longer simply Webby. The core has been substantially re-engineered:

- Web rendering: dynamic loading of tvOS system WebKit, `WKWebView` wrapped behind typed `@objc` protocols.
- UI and state: SwiftUI panels, modern Observation, Swift 6 language mode, Liquid Glass where appropriate.
- Navigation: unlimited open tabs in the current implementation, up to 500 saved/restored tabs subject to a 112 KB session budget, up to four live web views, asynchronous script operations, popup gesture gating, and process crash recovery.
- Privacy: per-tab private sessions via a nonpersistent data store, private screenshot cover, no private history or suggestions or favicon fetch, no silent fallback to persistent storage.
- Form handling: native text/sign-in prompts, page-origin verification, client-world script execution, one-time-code content types, cautious AutoFill bridge.
- Video: native AVKit playback, time handoff, HLS/MP4, WebVTT subtitles, and a CSS fullscreen fallback for selected `blob:` scenarios.
- Blocking: compiled WebKit content rules for 174 preselected domains.
- Persistence: bounded UserDefaults, Keychain cookie backup, site icon cache, saved sessions, diagnostics.
- Engineering: local BrowserCore package, Swift Testing, JavaScriptCore page-script tests, simulator test pages, a device acceptance checklist, English/Turkish String Catalog.

**Replatforming costs** would include losing tested behavior, reintroducing private API casts and event swizzling, revisiting cookie/session isolation, and dealing with unclear upstream licensing. Instead, selectively port ideas or clean-room reimplement behavior.

### 1.2 Biggest genuine gaps

| Rank | Gap | Why it matters | Current confidence |
| --- | --- | --- | --- |
| Gate 0 | Finish **remaining** physical-device tests | A real Apple TV 4K (2nd gen), tvOS 27.2, has already passed WebKit, blocker, sessions and several video/input tests. Purge, full PiP, AutoFill matching, latency and partial tests remain | C1 + DEV |
| P0 | Cookie restoration logout edge case | A previously backed-up single-site cookie can be resurrected after logout/crash | C1, documented limitation |
| P0 | Validate origin/cookie handling and WebKit bridge ABI | Private API and naive registrable-domain logic can have security/compatibility consequences | C1 + H |
| P1 | Large, maintained content-blocking rules | 174 hardcoded domains cannot match curated filter-list coverage or exceptions | C1 + C2 |
| P1 | Secure iPhone/macOS browser remote | Much easier URL entry, input, pointer movement, and tab management | C2 |
| P1/P2 | Touch/drag/precision interaction modes | Maps, carousels, sliders, web games, complex player controls | C2; feasibility needs device tests |
| P1/P2 | Video quality/audio/subtitle/resume controls | Native playback is a major Apple TV usage scenario | C1 + C2 |
| P2 | Per-site settings and compatibility profiles | Avoid globally changing user agents/zoom/blocking for one problematic site | C1 + design proposal |
| P2 | iCloud sync and Top Shelf | Webby provided ideas/features; wildcard provisioning currently blocks entitlements | C1 + C2 |
| P2/P3 | Userscripts/site profiles | Controlled customization for difficult websites | C2, security design required |
| P3 | Optional remote rendering fallback | Different solution class for MSE-heavy sites | Architectural proposal, not native tvOS WebKit fix |

**Not every attractive feature belongs in the first release.** “Everything” in this document means catalog, research, prioritize, and evaluate everything, not turn on dozens of risky features before stability is established.

---

## 1A. Foundation choice and exact open-source licensing: new decisive review

**Decision:** Keeping Webby was the best *practical base choice* among the inspected repositories. It was **not** the strongest *original rendering implementation*. The distinction matters: a great application foundation can have a poor legacy engine, which this project has already replaced.

### 1A.1 GitHub fork lineage and code-origin map

The relationship below is verified from GitHub repository metadata where an actual fork parent is available. A textual "based on" statement is a weaker signal than GitHub's explicit `parent`/`source` fields.

```text
steventroughtonsmith/tvOSBrowser (2015, original repository; no LICENSE file located)
    |
    +-- jvanakker/tvOSBrowser (direct GitHub fork; no LICENSE file located)
    |     +-- eugenezimin/AppleTVBrowser (direct GitHub fork)
    |     |      LICENSE is MIT *only for Eugene Zimin's authored additions*;
    |     |      historical inherited code is explicitly excluded
    |     +-- stormychel/AeroTV (direct fork; Swift port, no LICENSE located)
    |     +-- Moballo-LLC/tvOS-Browser (direct fork, no LICENSE located)
    |     +-- johncapfull/tvbro (direct fork, no LICENSE located)
    |     +-- additional historical forks needing diff-only review
    |
    +-- other GitHub fork branches not exhaustively mapped

alan-maldonado/appletv-nebula-browser (GitHub independent, README says based on
    original tvOSBrowser; architecture/code-family relationship, no LICENSE found)
    +-- jacknjill1689/appletv-nebula-browser (direct GitHub fork; no LICENSE found)

jleybourne/Webby (GitHub independent, MIT LICENSE, Swift + SwiftUI UI,
    Objective-C wrapper around legacy UIWebView; no GitHub fork parent)
    +-- this repository (Webby *code base and git history* imported;
          GitHub repository is marked fork=false; significantly rewritten to WKWebView)

roto31/TV-Safari (GitHub independent, MIT LICENSE; browser-like shell but no
    general HTML renderer in the shipped TVSafari target)

never88gone/HSBTVBrowser (Tanghulu; closed-source application with public docs;
    cannot inspect or use its application source as a base)
```

**Caution:** GitHub `fork=false` establishes only repository metadata, *not* independently developed code, lawful chain of title, or absence of third-party assets. Webby's explicit MIT license provides a much better reuse position than the unlicensed alternatives, but prior copyrighted code reuse must still be traced where applicable.

### 1A.2 Verified license file audit, as of 2026-11-07

| Repository | LICENSE file in checked default-branch tree | Exact licensing conclusion | Direct code-reuse posture |
| --- | --- | --- | --- |
| [Webby](https://github.com/soitswxlfee/Webby/blob/main/LICENSE) | YES | Standard MIT, copyright Jayden Leybourne (2026). LICENSE text grants use/modify/distribute with retention of copyright and license notice | **Best base license** among actual general-purpose browser projects examined; still audit any third-party code/assets inside it |
| [Original tvOSBrowser](https://github.com/steventroughtonsmith/tvOSBrowser) | NO | No explicit general software license located | Do not assume copy/redistribution rights |
| [jvanakker/tvOSBrowser](https://github.com/jvanakker/tvOSBrowser) | NO | No explicit general software license located; inherits unlicensed ancestry | Treat as technical reference, not unrestricted source |
| [Nebula](https://github.com/alan-maldonado/appletv-nebula-browser) | NO | README says "free and open source" but does not establish a standard reuse grant; older source lineage may carry separate rights | Permission / author clarification before code copying or derivative port |
| [Eugene/AppleTVBrowser](https://github.com/eugenezimin/AppleTVBrowser/blob/master/LICENSE) | YES, **scope limited** | Explicit MIT *only for Eugene's additions/changes*. Its LICENSE says inherited Steven/Jip/other-author source is **not licensed by Eugene**. Filter files also have their own GPL/CC conditions | Cherry-picking a self-contained Eugene-authored file may be possible only after authorship/dependency audit; whole repo NOT MIT |
| [AeroTV](https://github.com/stormychel/AeroTV) | NO | README's "as-is/no warranty" wording is *not* an affirmative software reuse license | Study approach, avoid direct copying without permission |
| [Nebula fork (jacknjill1689)](https://github.com/jacknjill1689/appletv-nebula-browser) | NO | No explicit LICENSE, inherits Nebula's rights question | Diff for ideas, do not blindly merge patches |
| [Moballo](https://github.com/Moballo-LLC/tvOS-Browser) | NO | No explicit LICENSE; inherits tvOSBrowser ancestry | Historical reference only |
| [tvbro](https://github.com/johncapfull/tvbro) | NO | No explicit LICENSE; inherits tvOSBrowser ancestry | Historical reference only |
| [TV Safari](https://github.com/roto31/TV-Safari/blob/main/LICENSE) | YES | Standard MIT (TV Safari contributors). Vendored packages and nonstandard private interfaces have independent licensing/support considerations | Reuse subject to attribution and dependency audit, but unsuitable as a complete web-rendering browser base |
| [Tanghulu](https://github.com/never88gone/HSBTVBrowser) | NO source tree | README explicitly labels project "Closed Source" | UX reference only, no code-level comparison possible |

License conclusions come from direct `LICENSE` file reads and checked repository file trees, not README badge interpretation. **No-license is not the same as public domain.** A private derivative repository does not cure missing copyright permission. This is engineering/license due diligence, not a legal opinion.

**Eugene license evidence:** https://github.com/eugenezimin/AppleTVBrowser/blob/master/LICENSE includes a "Scope of this license" section limiting MIT to Eugene's contributions and explicitly excluding historic code rights. Treat this as an affirmative *counterexample* to the mistaken conclusion "Eugene is MIT, so the entire fork is freely reusable."

**Third-party filters:** Eugene identifies separate licenses for EasyList/EasyPrivacy, uBlock rules, and RU AdList; inspect the exact bundled list revision and each upstream source's present license. Do not confuse converter build-time execution, redistributed generated rule data, and bundling the converter library into the app; these can involve different obligations.

### 1A.3 Technical base comparison, separating original upstream from our rewrite

| Criterion | Original Webby | jvanakker family | Nebula | Eugene | AeroTV | TV Safari | Current app |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Web HTML engine | Legacy `UIWebView` via Objective-C runtime wrapper | Private `WKWebView` | Private `WKWebView` | Private `WKWebView` | Swift port, verify exact renderer in HEAD | No in-app arbitrary HTML renderer in `TVSafari` target | Private `WKWebView` via typed Swift `@objc` protocol bridge |
| Primary language | Swift 5 + small Obj-C wrapper | Mostly Objective-C | Mostly Objective-C | Mostly Objective-C | Swift | SwiftUI/Swift | Swift 6 + SwiftUI/Observation |
| Full browser workflow | Yes | Yes | Yes | Yes | Basic | No (media/files browser shell) | Yes |
| Native video | Historically constrained by legacy engine | Has AVPlayer-specific work | Extensive native player and remote controls | Player plus specific source-selection code | Needs source review | HLS URL playback | AVKit, time handoff, WebVTT, blob fallback |
| Input | Sirius Remote pointer and scroll | Legacy gesture handling | Extensive pointer/media/remote | Controls and video shortcuts | Remote input rewrite | Focus/navigation shell | Async page scripts + remote gestures |
| License clarity | **Clear MIT** | **Unknown** | **Unknown** | **Partial MIT only** | **Unknown** | **Clear MIT** | MIT base; third-party ports require provenance audit |
| Migration cost now | **Already imported** | Major rewrite | Major rewrite | Major rewrite | Major rewrite | Cannot replace web rendering | **Zero** |

**Engineering verdict:** For a totally new prototype prioritizing only immediate modern web rendering, `jvanakker` or `Nebula` would have started with the stronger `WKWebView` layer. For a **maintainable, Swift-first, legally clearer general-purpose product**, Webby was the better foundation. Our current application now combines Webby's original product foundation with a re-engineered modern WebKit layer. No inspected alternative establishes a convincing reason to rebase today.

**Do not oversell:** This is a reasoned *qualitative ranking*, not a benchmark of browser speed, memory consumption, video correctness or real-device stability under identical conditions. Those comparisons have not been completed.

### 1A.4 What the base decision means for the current repository

**Keep** the existing Swift/SwiftUI application and `BrowserCore` isolation. The original upstream's use of old `UIWebView` is no longer a reason to replace the project; our new bridge is the actual renderer. **Do not re-introduce** old `objc_msgSend` shims or `sendEvent:` swizzling simply to gain a feature from Nebula/Eugene.

**Perform a file-by-file provenance audit** because our docs state that some features were ported/adapted or rewritten after Nebula. Start with:

- `Browser/Engine/WebKitBridge.swift`: verify actual authorship of bridge declarations and whether they are direct restatements of Apple headers or borrowed code.
- `Browser/Video/NativeVideoPlayer.swift`: file header explicitly describes a rewrite after Nebula's native player; inspect commit ancestry, structural similarity and protectable code, not just the changed language.
- `Browser/Browser/PageScripts.swift` and any video bridge script: trace upstream concepts, wholesale snippets, copyright headers and content-world behavior.
- `Browser/Browser/BrowserViewController.swift` and UI files inspired by Nebula's favorites/theme implementation.
- `Browser/Engine/ContentBlocker.swift`, BrowserCore `ContentRuleList`, filter rule data and generator code.
- `LICENSE`, `docs/SOURCES.md`, and every commit that says 'copy', 'port', 'adapt', 'rewrite', 'Nebula', 'tvOSBrowser', or a source SHA.

**A comment citing a source is good provenance, not a legal license.** A translation from Objective-C to Swift can still be a derivative of protected original code. If source permissions are unclear, isolate the feature requirements and arrange permission or a genuinely independent implementation. Keep the original MIT notice from Webby and add a `THIRD_PARTY_NOTICES.md` with correctly scoped terms after auditing.

Suggested internal provenance classes: `WEBBY_MIT`, `NEW_ORIGINAL`, `APPLE_API_SIGNATURE`, `THIRD_PARTY_PERMISSION`, `THIRD_PARTY_LICENSED`, `IDEA_ONLY_INDEPENDENT_IMPLEMENTATION`, `UNRESOLVED_REVIEW_REQUIRED`.

Suggested evidence collection commands (run *inside a local clone* and verify the baseline):

```bash
git log --oneline --all --decorate --max-count=80
git log --all --regexp-ignore-case --grep='nebula\|webby\|port\|copy\|license\|source'
git log --follow -- Browser/Video/NativeVideoPlayer.swift
git blame Browser/Engine/WebKitBridge.swift
git remote -v
# Use clone-local copies to compare classes/files and preserve SHAs in a report.
# Do not assume GitHub fork metadata is a complete authorship or rights audit.
```

### 1A.5 Rebase / keep decision gate for Claude Code

Keep the current application by default. Consider a major architectural change **only** with all of the following documented:

1. A specific site-compatibility, security, performance or stability problem that the current architecture demonstrably cannot solve with a bounded change.
2. The alternative's **actual** tested renderer, tvOS availability, dependencies and memory behavior, on the same physical Apple TV and OS.
3. A complete legal code-provenance and licensing assessment, including inherited fork ancestry and assets.
4. Migration costs for tab/session format, cookies/private data, tests, localization, user input, native video and signing/entitlements.
5. A reversible spike or prototype, objective comparison, and user-visible gain that exceeds the risk.

Without that evidence: **NO REBASE.** Independently reimplement selected features or reuse appropriately licensed code where rights are clear.

---

## 2. Current repository baseline, refreshed through `622a333`

### 2.1 Files worth reading first

| Area | Current file(s) | Review focus |
| --- | --- | --- |
| Runtime bridge | [`Browser/Engine/WebKitBridge.swift`](../../Browser/Engine/WebKitBridge.swift) | `dlopen`, `NSClassFromString`, `class_addProtocol`, selector signatures, weak availability checks |
| Web page instance | [`Browser/Engine/BrowserWebView.swift`](../../Browser/Engine/BrowserWebView.swift) | navigation, content worlds, user-script handlers, config, process recovery |
| Tabs and session | `Browser/Browser/BrowserTab.swift`, `Browser/Browser/TabManager.swift` | private inheritance, page lifetimes, memory, popup limits, URL handling |
| Pointer/DOM scripts | `Browser/Browser/CursorView.swift`, `Browser/Browser/PageScripts.swift` | coordinate transforms, touch timing, frame selection, script-injection boundary |
| Video | [`Browser/Video/NativeVideoPlayer.swift`](../../Browser/Video/NativeVideoPlayer.swift), `Packages/BrowserCore/.../PageVideo.swift`, `MediaRequest.swift` | AVAsset headers/cookies, playlist resolution, subtitle lifecycle, PiP, handoff |
| Blocking | [`Browser/Engine/ContentBlocker.swift`](../../Browser/Engine/ContentBlocker.swift), [`Packages/BrowserCore/.../ContentRuleList.swift`](../../Packages/BrowserCore/Sources/BrowserCore/ContentRuleList.swift) | filter semantics, active rule list, compile path, exceptions, tests |
| Cookie storage | `Browser/Store/CookieVault.swift`, `Packages/BrowserCore/.../CookieBackup.swift`, `Browser/Engine/WebsiteData.swift` | logout, restore, limits, purge assumptions |
| Preferences | `Browser/Store/BrowserSettings.swift`, `Browser/Store/LibraryStore.swift`, `Browser/Store/FaviconStore.swift` | size budgets, private leakage, per-site exceptions |
| UI | `Browser/UI/*.swift`, `Browser/Resources/Localizable.xcstrings` | accessibility, Remote behavior, dynamic type, focus stability |
| Tests | `Packages/BrowserCore/Tests`, `docs/test-pages.md`, `scripts/test-server.py` | deterministic regression suite |
| Platform acceptance | `docs/device-checklist.md` | physical TV versus simulator claims |

### 2.2 Core architecture

```text
                 Siri Remote / optional future paired phone
                                  |
                     tvOS UIKit input + SwiftUI UI
                                  |
                     BrowserViewController / TabManager
                       |            |           |
                 BrowserTab   Library/Settings  NativeVideoPlayer
                       |                        AVKit / AVPlayer
                  BrowserWebView                     ^
                       |                            |
               typed @objc WebKit bridge <------ page video metadata
                       |
                dynamically loaded WKWebView
                  /           |             \
           JS DOM bridge   WK data stores    WK content rule lists
              |             |                |
      input / Find /      normal, private     compiled blocker
      page features       cookie data         (Caches store)
```

**Important correction to older reports:** The earlier `2d08101` commit changed content rule-list compilation to use a custom `Caches/ContentRuleLists` store, because the default store could fail to compile on a physical tvOS 27.2 Apple TV even though it worked in the simulator. Do not propose merely moving the store to `Caches`: this has already been done. The next step is measuring performance, caching/lookup, updating rules, and verifying outcomes on the device.

### 2.3 Already implemented versus waiting

**Current implementation, with varying levels of test confidence:** tabs, private tabs, favorites and history, per-site zoom, Dark Pages, reader mode, Find, local page scripts, 7 search engines, user-agent options, native player with VTT, content rules, diagnostics, localization, secure prompt-origin handling, bounded persistence.

**Known pending device validation after the real-device test run:** measured Siri Remote input latency; complete private-tab multi-tab lifecycle; full PiP start/end handback; AutoFill site matching (blocked by wildcard App ID); storage-pressure purge; subtitle readability from couch; real VoiceOver and dictation; tvOS 26 compatibility; crash-recovery injection. WKWebView rendering and content blocking already passed on the physical device.

**Intentionally deferred:** Top Shelf and iCloud sync because the app currently uses a wildcard development profile without the necessary explicit App ID / App Group / iCloud entitlements.

**Platform limitations observed on tvOS 27.2 simulator:** desktop YouTube cannot play using the current browser settings, progressive mobile YouTube was observed at 360p, MSE/ManagedMediaSource unavailable, web full-screen APIs fail, and cross-origin iframe interaction remains constrained. Re-test on the actual device and subsequent OS releases. Do not claim that every possible implementation of higher-quality video is impossible.

---

### 2.4 2026-11-07 HEAD refresh: real-device acceptance and tab scaling

**Critical freshness correction:** The original research snapshot at `2d08101` preceded a series of **actual physical Apple TV runs** and tab scaling changes. The HEAD checked for this final report is `622a333c2aedead34e14bc9f7b654a23cd55f5ab` (commit timestamp 2026-11-07 07:41:57 UTC). The source of device status is `docs/device-checklist.md` under that HEAD; the test results were recorded by the project, not independently repeated in this report.

**Physical hardware reported:** Apple TV 4K (2nd generation), tvOS 27.2 (24K122), using command-driven Siri Remote/touch harnesses and a 3440x1440 display. Its exported screenshots may appear cropped; the owner documented that the screen itself is not cropped.

| Area | Most recent evidence | Still missing / caveat |
| --- | --- | --- |
| Runtime WebKit | Page rendering passed on device | tvOS 26 OS path remains untested |
| Ad blocker | Caches-backed rule-list compiled; tracker blocks verified; BBC capsule reported 26 blocked | Larger filter sets, update/cache benchmarks and exceptions not implemented |
| Private data | Normal tab isolated from private; private switcher snapshot black | Second private tab and store teardown not fully tested |
| Memory/tabs | 24 heavy/background tabs tried; memory warnings, suspended background tabs, no crashes | Crash-reload test, 100/500-tab restoration and pressure measurement |
| Cookies/session | Login survived restart and 2-second kill; Clear Cookies remained signed out; navigation session restored | Real storage-pressure purge and logout-resurrection edge case remain |
| Native video | Player works, Referer/cookie/agent verified, touch scrubbing worked, mobile YouTube playable | Some test pages, page-frame state after handback, actual PiP handback, couch readability |
| Fullscreen fallback | Repeated in-page fullscreen now works after fixes `dbf0372` and `28b9b4d` | Different cross-origin frame cases |
| AutoFill | Origin-labelled prompt renders | Saved-login site matching is **blocked** under current wildcard App ID; verify with appropriate entitlement and profile |
| Input/localization | Touch movement and clicking pass; Enter semantics and Turkish UI pass | Quantified input latency, iPhone typed text/dictation, complete VoiceOver run |
| UI/accessibility | Menu and native player accessibility audit reported 0 issues | Settings, VoiceOver itself, contrast/toast edge cases |
| Windows/dialogs | Burst popup policy and one native dialog tested | Full dialog variants, high-tab-count navigation behavior |

**Tab architecture changed after the first report:**

- **No imposed count limit on open tabs**. New tabs/popups/outside links should not silently evict old tabs.
- **Up to four live `WKWebView` instances** remain the memory-control strategy.
- **Saved/restored tabs:** most recent **500** subject to `112 KB` UserDefaults budget and per-entry size constraints, prioritizing the selected tab. The bookmarks allocation is now `112 KB`, not `128 KB`.
- Added corresponding `BrowserCore` budget tests in commit `622a333`; no claim of a 500-tab physical stress test yet.
- **Do not** propose simply lifting a 24-tab cap or adding a 500-tab restore allowance as new work. Those features are present at HEAD. Instead test 25, 100, 500, 520+ open/restored tabs, memory warnings, eviction, UX navigation and persistence degradation.

Sources: [HEAD commit](commit 622a333), [device checklist](../device-checklist.md), [testing guide](../testing.md), [storage](../storage.md), [roadmap](../ROADMAP.md).

---

## 3. Alternative-product inventory and review coverage

This section deliberately differentiates source-code review from a README/app-listing review. This is the answer to **“Which apps have we NOT actually reviewed?”**

### 3.1 Review-status matrix

| Candidate / URL | Category | Relationship | Status **in this research** | Significant novelty | Follow-up |
| --- | --- | --- | --- | --- | --- |
| [jleybourne/Webby](https://github.com/soitswxlfee/Webby) | Legacy UIWebView-based browser upstream; modern WKWebView only in our rewrite | Our base | **C1/C2:** our imported architecture/history and current upstream product docs; not every upstream commit audited | General browsing UX, profiles, bookmarks, reader, Top Shelf | Review upstream diff after last merge |
| [alan-maldonado/appletv-nebula-browser](https://github.com/alan-maldonado/appletv-nebula-browser) | Private WKWebView browser | Independent code lineage from jvanakker | **C1/C2:** selected architectural paths and README, NOT all 400+ repository files | Nebula Remote, video UX, themes | Deep review Remote server and security model |
| [eugenezimin/AppleTVBrowser](https://github.com/eugenezimin/AppleTVBrowser) | Private WKWebView browser | tvOSBrowser fork lineage | **C1/C2:** content blocker, rule-generation script, selected video coordinator and README; NOT exhaustive code audit | 100k+ curated content rules, video source selection | Highest-priority comparative code study |
| [jvanakker/tvOSBrowser](https://github.com/jvanakker/tvOSBrowser) | Private WKWebView browser | Fork of original Steven sample | **C2 + selected lineage inspection**; no comprehensive independent audit | Liquid Glass, experimental video and tabs | Compare newest commits only |
| [jacknjill1689/appletv-nebula-browser](https://github.com/jacknjill1689/appletv-nebula-browser) | Nebula fork | Direct fork | **C4/C2** metadata/source list, **not deep-reviewed** | Video patch claims | Compare commits to parent, inspect changed files |
| [stormychel/AeroTV](https://github.com/stormychel/AeroTV) | Swift modernization | Fork of jvanakker | **C2:** README/metadata only, **not deep-reviewed** | Input handling without some swizzling | Diff input code against current app |
| [steventroughtonsmith/tvOSBrowser](https://github.com/steventroughtonsmith/tvOSBrowser) | Historical sample | Root ancestor | **C2**, no modern feature audit | Historical UIWebView/private API context | No reason to rebase |
| [Moballo-LLC/tvOS-Browser](https://github.com/Moballo-LLC/tvOS-Browser) | Historical fork | Fork of jvanakker | **C2/C4:** README/metadata only, **NOT inspected comprehensively** | Historical UI/browser controls | Inspect any meaningful fork-only patches |
| [johncapfull/tvbro](https://github.com/johncapfull/tvbro) | Fork | Fork of jvanakker | **C2/C4:** README/metadata only, **NOT deep-reviewed** | No confirmed independent engine | Diff against parent; low priority |
| [roto31/TV-Safari](https://github.com/roto31/TV-Safari) | Browser shell + file manager | Independent | **C2:** README only, **NOT code-reviewed** | File manager, Internet Archive, HLS pickers | Examine HLS catalog UX; not a browser-engine replacement |
| [never88gone/HSBTVBrowser](https://github.com/never88gone/HSBTVBrowser) (Tanghulu) | Closed-source tvOS browser | Independent | **C2:** product README only, binary behavior **NOT verified** | Click/Scroll/Touch/Drag, userscripts, specialized video, localization | Manual hands-on and security review, no untrusted APK/IPA installs |
| [kasimok/tvOS-Browser](https://github.com/kasimok/tvOS-Browser) | Old fork | Moballo lineage | **C4:** listing/README found, **NOT code-reviewed** | Unknown | Only diff if unique commits |
| [npwski/tvOSBrowser](https://github.com/npwski/tvOSBrowser) | Old fork | Historical lineage | **C4:** listing/README found, **NOT code-reviewed** | Unknown | Same |
| [DsafLove/tvos-browser](https://github.com/DsafLove/tvos-browser) | Old fork | Historical lineage | **C4:** listing/README found, **NOT code-reviewed** | Unknown | Same |
| [hypery2k/tvOS-Browser](https://github.com/hypery2k/tvOS-Browser) | Old fork | Moballo lineage | **C4:** listing/README found, **NOT code-reviewed** | Unknown | Same |
| [MichelLopez/tvOS-Browser](https://github.com/MichelLopez/tvOS-Browser) | Old fork | Historical lineage | **C4:** listing/README found, **NOT code-reviewed** | Unknown | Same |
| [Galactic: Web Browser for TV](https://apps.apple.com/us/app/galactic-web-browser-for-tv/id1639687057) | App Store companion/browser preview | Independent product | **C3:** App Store only, **not installed/tested** | Companion iPhone presentation, QR pairing, search previews | UI inspiration, not local browser engine |
| [AirWeb](https://apps.apple.com/us/app/airweb-web-browser-for-apple-tv/id770893993) | iOS browser mirroring | Independent product | **C3:** listing only, **not tested** | Phone touchscreen as trackpad, TV optimized layout | Remote UX inspiration |
| [AirBrowser](https://apps.apple.com/us/app/airbrowser-airplay-browser/id876356250) | iOS AirPlay browser | Independent product | **C3:** listing only, **not tested** | Multi-tabs, bookmarks, desktop-ish TV layout | Inspiration for fallback architecture |
| [TV Browser: Web Search & AI](https://apps.apple.com/us/app/tv-browser-web-search-ai/id6770346643) | API search/AI reader on tvOS | Independent product | **C3:** App Store only, **not tested** | AI search, voice replies, QR handoff, readable articles | Discovery UX; NOT arbitrary URL-rendering browser |
| [Easy TV Browser: Web Search](https://apps.apple.com/us/app/easy-tv-browser-web-search/id1203200994) | Search/API aggregator | Independent product | **C3:** App Store only, **not tested** | Curated news/images/video search | Discovery UX only |
| [Browser: Web Search via Google](https://apps.apple.com/us/app/browser-web-search-via-google/id6511250859) | TV search + phone handoff | Independent product | **C3:** App Store only; not installed; negative reviews exist | TV/phone handoff | Not a replacement for a local browser |
| [CastBrowser](https://castbrowser.tv/guides/web-browser-on-apple-tv) | iOS-side video browser + AirPlay | Independent product | **C2:** first-party guide only, **not tested** | Video stream detection and direct AirPlay | Optional media-only workflow |
| [Moonlight iOS/tvOS](https://github.com/moonlight-stream/moonlight-ios) + [Sunshine](https://github.com/LizardByte/Sunshine) | Remote desktop/streaming | Separate rendering architecture | **C2:** project-purpose reference only, **NOT integration-tested here** | Full desktop browser on host; streamed frames to TV | Long-term optional fallback |
| [Lume](https://github.com/bilipp/Lume) | Native media player, not general web browser | Independent | **C2:** README only, **not code-reviewed** | Playback-engine fallback, AVPlayer/VLC/FFmpeg, media UX | Optional player ideas, beware complex licensing |
| [Rivulet](https://github.com/l984-451/Rivulet) | Native Plex/Jellyfin/live TV player | Independent | **C4:** listing only, **not reviewed** | Fast tvOS media UI | Optional UI inspiration |
| iWebTV / Web Video Cast / TV Cast / Tubio | iOS-side web video casting | Multiple vendors | **C4:** family identified, **NOT individually reviewed** | Stream discovery, direct playback | Separate casting research if desired |

**Coverage statement:** We have NOT downloaded or manually operated the commercial apps; NOT compared every commit of the many historical forks; NOT inspected the complete Nebula or Eugene codebases line by line; NOT measured head-to-head frame time, FPS, crashes, RAM or site compatibility on the same physical Apple TV. This document must not be presented as such a benchmark.

### 3.2 What remains explicitly unreviewed and should be audited next

**High-value unreviewed work**

1. Tanghulu actual tvOS binary and UX, including Touch/Drag semantics, JavaScript script manager, video source quality, app permissions, privacy behavior and update distribution. Its public repo does not expose the full browser code. Do not automatically trust claims about “uncompressed” video or AI features under development.
2. Nebula Remote implementation, especially `BrowserRemoteHTTP`, `BrowserRemoteWebSocket`, `BrowserRemoteServer`, its `RemotePanel`, and request authorization. Source available; inspect full request/event surface before reuse.
3. Eugene's content-rule JSON generation: measure generated rule counts, grouping, exception order, caching, first-party breakages, filter licenses, and tvOS hardware compile time. Inspect both `ads.json` and `privacy.json` in addition to the generation script.
4. Eugene's video extraction modules (`BrowserYouTubeExtractor`, `BrowserRezkaExtractor`, `BrowserNativeVideoAssetLoader`) and whether the relevant code paths are actually **enabled**. In inspected `BrowserVideoPlaybackCoordinator.m`, `kBrowserYouTubeNativeExtractionEnabled` is `NO`; existence is not proof of usable YouTube HD support.
5. `jacknjill1689/appletv-nebula-browser` compared with `alan-maldonado` parent, particularly video changes; validate the license/permissions.
6. AeroTV input diffs. Its README advertises Swift modernization, but the code was not systematically inspected.
7. Actual physical-device side-by-side trial of Webby, your app, Nebula and Eugene on an equal site and network matrix. Don't blindly install others' signed builds: prefer audited source and your own development signing.
8. Explicit App ID/CloudKit and Top Shelf entitlement feasibility under your actual Apple Developer team, including iCloud containers and user-account switching.

**Low-value but still unreviewed**

- Moballo, kasimok, npwski, DsafLove, hypery2k, MichelLopez, and tvbro forks: run parent/child compare, inspect only independent changes, and do not treat copied README as proof of new functionality.
- Commercial API-based App Store “browser” apps: hands-on UX testing is optional, because they do not offer a substitute for arbitrary local web rendering.
- Other less indexed 2026 releases: re-run GitHub and App Store discovery before declaring the landscape exhaustive. Absence from this report is not proof that a product does not exist.

### 3.3 Public activity snapshots, not quality scores

- `jleybourne/Webby`: product site describes tvOS 17+ support and an MIT license. This is broader than the **current fork's** chosen tvOS 26+ floor.
- `jvanakker/tvOSBrowser`: GitHub metadata showed most recent push on 2026-03-08, 1209 stars. Popularity and age do not imply the best architecture today.
- `alan-maldonado/appletv-nebula-browser`: push 2026-11-03, six stars at inspection. A newer small project may still contain valuable technology.
- `jacknjill1689/appletv-nebula-browser`: push 2026-11-02. Fresh, but not proof of safe fixes.
- `eugenezimin/AppleTVBrowser`: push 2026-10-21. Its README describes native AVPlayer playback and large curated blocker lists.
- `never88gone/HSBTVBrowser`: push 2026-10-01; its public README advertises localization and four touch modes.
- `Moballo-LLC/tvOS-Browser`: push 2024-04-11. Do not confuse GitHub search snippets/release pages with a 2026 newly developed codebase.
- `stormychel/AeroTV`: push 2026-02-04.
- `roto31/TV-Safari`: push 2026-03-23; explicitly **not** a local arbitrary HTML browser.

These timestamps were fetched from repository metadata on 2026-11-07 and should be refreshed later.

---

## 4. Competitor deep-dive and ideas worth taking

### 4.1 Webby

**Strength:** Balanced general browser product, Siri Remote UX, installability, history/tabs/favorites, reader/dark/find, user-friendly start page, user-oriented privacy and Apple ecosystem integration. Original website describes Top Shelf and iCloud bookmark sync. The current repository already uses its history and much of its UX.

**Preserve:** the established navigation metaphor, good remote behavior, reader mode, safe default privacy, familiar tab overview and focus management.

**Check against upstream:** per-user tvOS profile storage, current Top Shelf publication flow, iCloud sync merge/conflicts, keyboard/AutoFill improvements, any modern rendering fixes. Review diff after your fork's last upstream merge, not the entire tree blindly.

**Do not bring back:** obsolete `UIWebView`, global private browsing settings, blocking synchronous run-loop mechanisms, or unreviewed telemetry/suggestion defaults.

References: https://github.com/soitswxlfee/Webby ; https://leybourne.au/webby/ .

### 4.2 Nebula Browser

**Strength:** Browser + native media interaction + remote companion-like web panel. Public README mentions 7 search engines, 10 accent themes, home favorites grid, private/privacy choices, and rich video controls. Its Remote panel lets a phone or desktop manage browsing and act as a trackpad.

**Already adopted:** favorites grid concepts, accent theme selection, additional search engines, player ideas, CSS blob fullscreen fallback.

**Big opportunity:** a *new* authenticated browser remote. The public Nebula README says the remote can be used by anyone on the same Wi-Fi. That is not acceptable as a default for a browser containing logins and private data. The current fork's earlier decision to leave this feature out was security-conscious.

**Build a new secure protocol:** initial TV-displayed one-time pairing secret, cryptographically random credentials, per-client revocation, local-network opt-in, origin checks, DNS-rebinding protection, binding to safe interfaces, no raw arbitrary JS execution through HTTP, and separate permission scopes for open URL / input / tabs / favorites / clipboard. Consider WSS or an authenticated encrypted channel; do not assume LAN traffic is inherently trusted.

**UX idea:** QR code opens the remote at a `.local` address when available, with IP fallback; pairing flow works without an iOS app. iPhone web UI has touchpad, keyboard, video transport, tab carousel, send-to-TV and disconnect. Prove pairing/revocation on the actual TV.

References: https://github.com/alan-maldonado/appletv-nebula-browser ; https://github.com/alan-maldonado/appletv-nebula-browser/tree/main/_Project/Browser/RemotePanel .

### 4.3 Eugene Zimin's AppleTVBrowser

**Strength:** Maintained compiled content filter lists from EasyList, EasyPrivacy and uBlock assets, plus dedicated native playback controls and source/quality handling. Its filter generation script uses AdGuard `SafariConverterLib` with pinned converter tag `v4.3.1` as inspected. Lists are split to remain under per-list limits. The implementation hashes rule content and caches the compiled WebKit output instead of recompiling blindly on every launch.

**Your current app versus Eugene:** your `ContentRuleList` represents 174 domains as one third-party block rule each. This is simple and low overhead but does not capture path-based rules, exceptions, and many other curated rules. Eugene's README claims around 150k blocker rules; treat its ad-block test screenshots as a self-reported result, not an independently reproduced benchmark. Other lists can introduce site breakage.

**Import strategy:**

1. Convert filter lists at **build/update time**, not on every launch.
2. Pin converter version/commit, record hashes of downloaded lists, and check the converter's license implications.
3. Generate deterministic JSON, validate rule syntax and rule-limit budgets, document list provenance and timestamp.
4. Content-hash each rule group and look up compiled output in `Caches/ContentRuleLists`, with a recompile fallback after purge.
5. Preserve correct cross-list exception semantics. SafariConverterLib warns that exceptions in one list do not necessarily override blocking in another.
6. Add per-site disable/allowlist with transparent UI. If per-site exceptions require recompilation, quantify time/memory and use a compact per-site override list.
7. Test logins, payments, single-sign-on flows, first-party CDNs and video sites for regressions.
8. Measure physical TV compile time, startup latency, app CPU/memory and blocked request rate. Do not assume maximum rule count gives maximum quality.

**Video:** inspect `BrowserNativeVideoAssetLoader`, source pickers, coordinator and site extractors. Do not blindly copy private/undocumented AVPlayer behavior. In inspected code, YouTube extraction is disabled by a constant (`NO`), so never promise HD YouTube based on an unused extractor class.

References: https://github.com/eugenezimin/AppleTVBrowser ; https://tvos-browser.com/ ; https://github.com/eugenezimin/AppleTVBrowser/blob/master/_Project/Browser/BrowserContentBlocker.m ; https://github.com/eugenezimin/AppleTVBrowser/blob/master/_Project/Scripts/update-content-blockers.sh ; https://github.com/eugenezimin/AppleTVBrowser/blob/master/_Project/Browser/BrowserVideoPlaybackCoordinator.m .

### 4.4 Tanghulu Browser

**Strength claimed:** video-oriented Apple TV browser with Click, Scroll, Touch, Drag, user JavaScript scripts, specialized platform compatibility, and multiple UI translations. Its README additionally discusses future AI voice navigation and subtitle translation. Those future-facing items are **not** verified delivered features.

**Novelty:** Four explicit interaction modes and user-defined actions are stronger product ideas than another theme picker. A TV browser must support pointer, inertial page scrolling, JS-friendly gestures and touch-like manipulation of maps/sliders/carousels.

**Caution:** Public code is unavailable for an audit of browser internals. Claims of “uncompressed” video, YouTube compatibility or advanced WebKit customization require independent measurement. No assurance about credential isolation, update integrity or request handling without source or forensic review. Do not import unknown closed binaries into the development pipeline.

**Additional first-party behavior details worth testing (README, not a hands-on result):**

- Double-clicking the remote touch surface cycles through Click, Scroll, Touch and Drag. Long-pressing an iframe area reportedly opens that frame in a new window, potentially a practical workaround for some otherwise inaccessible embedded pages. Evaluate carefully: opening an external frame in a first-class tab changes both origin context and user expectations.
- In Touch mode, the documentation explicitly says it synthesizes `mousedown`/`mouseup` for click-like actions and `mousemove` while scrolling. That is a clue for a limited compatibility enhancement, not evidence of trusted system touch input.
- In Drag mode, a remote long press selects a draggable element and subsequent movement drags it. Preserve gesture cancelation on navigation and focus changes.
- Its script-manager documentation names three per-site triggers: *after page loading*, *on entering custom fullscreen*, and *on exiting fullscreen*. It also documents user-defined menu buttons that invoke named scripts.
- It describes video navigation with up/down presses and player timeline seeking with left/right presses, plus a remote key conflict when page video playback captures Play/Pause. Design an explicit discoverable control-state machine in our app instead of overloading gestures with invisible behavior.
- The README lists known unsolved MSE video limitations and iframe input limitations. Tanghulu is **not** evidence that a proprietary tvOS browser has solved MSE or universal iframe interaction.
- Its repository advertises a TestFlight invitation URL, but availability, actual App Store review status and current signed binary behavior have **not** been checked. Its own documentation discusses a clock home screen in connection with App Review. Do not treat that as a distribution strategy to emulate or as a guarantee of policy compliance.

Reference: https://github.com/never88gone/HSBTVBrowser/blob/main/README.md ; Turkish version: https://github.com/never88gone/HSBTVBrowser/blob/main/README_TR.md .


**Experimental implementation:** a clean-room input abstraction with `cursor`, `scroll`, `drag`, and perhaps an alternative gesture mode. JS-dispatched events have `isTrusted=false` and will not satisfy everything a site expects from a real touch, so show compatibility indicators and fallback controls rather than promising universal gesture/CAPTCHA support.

References: https://github.com/never88gone/HSBTVBrowser .

### 4.5 jvanakker, AeroTV and historical tvOSBrowser forks

jvanakker moved the original UIWebView project toward WKWebView, tabbing, Liquid Glass and an experimental player. AeroTV claims a Swift modernization. These are useful for algorithmic and input-handling comparisons, but there is no evidence they offer a better present-day whole architecture than the fork already assembled.

Do a **fork differential audit**, not 10 redundant full codebase reviews:

```bash
# Example when the relevant fork is cloned locally:
git remote add parent https://github.com/jvanakker/tvOSBrowser.git
git fetch parent --tags
git log --oneline --no-merges parent/master..HEAD
git diff --stat parent/master...HEAD
```

This example is intentionally generic. GitHub histories may have unrelated branches, rewrites, different default branches or missing merge bases. Verify remotes/branches before using it.

Special research item: `Moballo-LLC/tvOS-Browser` public history is old and its README still centers on `UIWebView`. It was overgenerous to treat it as a modern alternative because of a release listing alone. Verify the actual default branch and commits. The same goes for the many forks containing copy-pasted READMEs.

References: https://github.com/jvanakker/tvOSBrowser ; https://github.com/stormychel/AeroTV ; https://github.com/steventroughtonsmith/tvOSBrowser ; https://github.com/Moballo-LLC/tvOS-Browser .

### 4.6 TV Safari

A noteworthy alternative **not previously reviewed deeply**: TV Safari by `roto31` has a browser-style shell, file manager, Internet Archive navigation, live stream lists and HLS playback. Its own README explicitly states that there is **no general in-app HTML rendering engine** on tvOS and the browser canvas is a SwiftUI status screen.

Potential ideas: HLS link import, local-file preview, Archive.org discovery, robust 10-foot file manager, favorite streams, externally supplied media URL player.

Why not use as base: it does not solve actual website rendering. Parts of the file manager target assume nonstandard/elevated filesystem access and will not all work within a normal Apple TV sandbox.

Reference: https://github.com/roto31/TV-Safari .

### 4.7 App Store “browser” offerings

**Galactic:** Apple TV listing describes preview images, web search, and full-screen browsing controlled by an iPhone/iPad companion. It is not equivalent to an arbitrary on-device WKWebView browser. QR pairing and search UI could inspire UX.

**AirWeb / AirBrowser:** browser execution and touch input on iPhone/iPad; AirPlay sends display to Apple TV. Useful remote-control/second-screen inspirations, not replacement tvOS engines.

**TV Browser: Web Search & AI:** developer explicitly says API-based search, readable previews, search/media APIs, an AI chat/voice interface, QR continue-on-phone; **not** open arbitrary URL-address browsing. Its product model might inspire a non-invasive discovery sidebar, but is not an engine competitor.

**Easy TV Browser: Web Search:** search aggregator using Google/Bing/Wikipedia/Flickr/Dailymotion/YouTube/Vimeo APIs. Not proven local arbitrary HTML rendering. Feature novelty is in discovery rather than browser compatibility.

**Browser: Web Search via Google:** App Store description and reviews indicate search/phone handoff rather than true arbitrary-page interaction; this is a reason to validate claims before paying, not a basis for engineering claims about its unpublished source.

All above are **listing-only studies**, not installed tests. Avoid inferring a proprietary app's implementation beyond its first-party description.

References:

- https://apps.apple.com/us/app/galactic-web-browser-for-tv/id1639687057
- https://apps.apple.com/us/app/airweb-web-browser-for-apple-tv/id770893993
- https://apps.apple.com/us/app/airbrowser-airplay-browser/id876356250
- https://apps.apple.com/us/app/tv-browser-web-search-ai/id6770346643
- https://apps.apple.com/us/app/easy-tv-browser-web-search/id1203200994
- https://apps.apple.com/us/app/browser-web-search-via-google/id6511250859

### 4.8 Remote browser and media-player alternative architectures

**Full remote browser:** run a conventional desktop browser on a trusted Mac/PC/Linux host, stream pixels and input to Apple TV. Moonlight + Sunshine are examples of mature remote-screen infrastructure to evaluate, although they are not drop-in web browser APIs. This can handle sites that depend on browser features absent from tvOS's WebKit, with network/latency/DRM tradeoffs. Treat protected content capture limits as hard limits.

**iPhone-side browsing + AirPlay:** fastest for occasional non-DRM websites. Direct media AirPlay may outperform full screen mirroring, but websites may disable AirPlay or restrict streams. CastBrowser is an example of an iOS-side video workflow.

**Native AVPlayer / VLC / FFmpeg:** better codec/player coverage for direct legal media URLs, not a replacement for DOM/JS/browser engine. Lume's documented multi-engine fallback and subtitle/playlist UI are useful product references, but license/dependency complexity is substantial.

**Backend-mediated reading:** a server fetches, sanitizes and transforms article content into a TV-native reader. Works for articles/search, cannot preserve arbitrary authenticated interactive web functionality and raises privacy/SSRF concerns.

**Alternative engines like Servo/Ladybird/Blink/Gecko:** research-only. BrowserEngineKit availability on tvOS was explicitly not present in the SDK used by this project. Porting an entire engine confronts JIT/entitlement, GPU, memory, DRM, updates and maintenance barriers. Do not claim a workable drop-in renderer without a concrete, tested proof of concept.

---

## 5. Full product feature inventory and recommended disposition

**Legend:** `HAVE` = current code/docs indicate implemented, `TEST` = needs device/compatibility test, `BUILD` = attractive implementable feature, `RESEARCH` = feasibility unknown, `LATER` = defer, `NO` = reject for security/platform reasons. Claude should reclassify from actual HEAD.

### 5.1 Navigation and tabs

| Feature | Status | Details / acceptance criterion |
| --- | --- | --- |
| Address bar, URL and search resolver | HAVE | Validate IDN, scheme normalization, localhost/private host cases, Unicode and punctuation |
| 7 search engines | HAVE | Verify endpoint availability and privacy policy of optional suggestions |
| Search suggestions opt-in | HAVE | No suggestions on private tabs, no cookie-bearing requests |
| Back/forward/reload/stop | HAVE | Includes redirect and POST confirmation semantics |
| Tab grid with thumbnails | HAVE | Check memory on hardware and no private snapshot leaks |
| Unlimited open tabs, up to 500 restored within 112 KB share, 4 live engines | HAVE | Stress-test 25, 100, 500 and 520+ tabs, eviction, session trimming, crash recovery and memory |
| Recently closed | HAVE | Excludes private tabs, cleared by Clear History |
| Session restore | HAVE | Bound long URL sizes and stale/unsafe schemes |
| URL deep links | HAVE | Restrict allowed schemes/host; no unexpected tab replacement |
| Search term / clipboard quick open | BUILD | Avoid silent clipboard reads and malicious URL handling |
| Tab groups, pinned tabs, duplication | LATER | Useful for power users, probably not first TV priorities |
| Custom homepage/quick favorites | HAVE | Revisit frequent-sites row and remote focus logic |
| Per-site user agent and settings | BUILD | Domain-specific preferred UA, zoom, autoplay, blocker exception, page brightness |
| QR share current URL to phone | BUILD | Local QR, privacy confirmation on private tabs |
| Open from iPhone/macOS browser | BUILD | Share extension, deep link or paired remote, URL allowlist |

### 5.2 Input and accessibility

| Feature | Status | Details / acceptance criterion |
| --- | --- | --- |
| Siri Remote pointer and scroll | HAVE + TEST | Measure hover/click latency and acceleration from couch |
| Edge scrolling | HAVE | Avoid accidental scroll for dialogs, fixed navigation elements |
| Keyboard / iPhone Continuity input | HAVE + TEST | Real devices and password manager matching |
| Click vs Scroll mode | HAVE | Preserve current gesture muscle memory |
| Drag mode | BUILD | Mouse drag events, thresholds, cancel, focus, selection, cleanup |
| Touch-like gesture mode | RESEARCH | `isTrusted` limitations; cannot emulate all real touch events |
| Game controller/physical keyboard | RESEARCH | Check `GCController` behavior, key repeat and focus, device availability |
| Scroll-to-top/bottom, page jumps | BUILD | One-click long-page productivity |
| Select all/copy/paste in input fields | BUILD | Safe local clipboard behavior; privacy prompts where needed |
| Web `<select>`, checkboxes, form submit | HAVE + TEST | Complex pages, multiple forms and frames |
| Cross-origin iframe interaction | RESEARCH | Own origin/permission boundaries; do not weaken isolated-world safety |
| VoiceOver and spoken focus hints | HAVE + TEST | Real accessibility audit with remote |
| Larger text, Reduce Motion, contrast | TEST/BUILD | Dynamic Type not fully validated; fixed font sizes identified |
| Remote shortcut customization | BUILD | Conflict detection and discoverable help |

### 5.3 Media and video

| Feature | Status | Details / acceptance criterion |
| --- | --- | --- |
| Native AVPlayer handoff | HAVE + TEST | Seek/time handoff, fallback, errors, background state |
| MP4 progressive playback | HAVE | Verify codecs and native playback error UI |
| HLS direct playback | HAVE | Detect master playlist versus single rendition |
| WebVTT captions | HAVE | Multi-language, cue positioning, timing and encoding tests |
| Native PiP | HAVE API path + TEST | Simulator reported unsupported; physical TV result required |
| `blob:` in-page fullscreen | HAVE with limits | Verify CSS fallback and frame/zoom interactions |
| Resume playback across sessions | BUILD | Site + media ID + duration guard; privacy-aware retention |
| Quality/rendition selector | BUILD | Only where HLS playlist/source lists expose variants; no invented HD source |
| Playback speeds | BUILD | Check AVPlayer support/seek quality on live and VOD |
| Audio track/language selector | BUILD | Prefer AVMediaSelectionGroup when available |
| Subtitle style customization | BUILD | Scale, shadow, backdrop, vertical offset, safe area, 4K viewing distance |
| External subtitle import | LATER | URL/file support; security and encoding |
| Auto-skip intro/credits | LATER | Requires user/provider-specific metadata, no invasive scraping |
| Auto-next episode | LATER | Site-specific, consent and reliability |
| DRM/EME bypass | NO | No circumvention or promise of DRM compatibility |
| YouTube quality >360p | RESEARCH | Current simulator observed progressive mobile source only; extraction availability not proven |
| Alternative local media player | RESEARCH | Add only after real codec requirement, licensing audit and perf tests |
| Multi-view / picture grid | LATER | Very high video/memory cost, not general browser core |

### 5.4 Privacy, storage, profiles

| Feature | Status | Details / acceptance criterion |
| --- | --- | --- |
| Per-tab private mode | HAVE | Shared nonpersistent private store; fail closed |
| App-switcher private screenshot cover | HAVE + TEST | Verify every app lifecycle transition |
| Search/icon requests excluded in private tabs | HAVE | Check DNS/HTTP request logs from device |
| Cookie backup in Keychain | HAVE with known edge case | Address single-site logout resurrection and purge detection |
| Website data clearing | HAVE | Clear backup, cookies, icons, per-site state consistently |
| Same-site media request handling | HAVE with PSL approximation | Replace handrolled registrable-domain logic |
| Per-site site-data dashboard | BUILD | Storage size when available, clear site only, revoke custom permissions |
| Per-site blocker exceptions | BUILD | Bound scope and explicit user choice |
| Tracker-blocking metrics | BUILD | Aggregate counts; avoid private URL logging |
| iCloud bookmark/history sync | LATER/BUILD | Needs explicit App ID, conflict semantics, privacy UX |
| tvOS user-separated profiles | RESEARCH | Separate history, cookies, session and shortcuts correctly |
| Export/import bookmarks | BUILD | JSON or Netscape HTML via secure local pairing or share workflow |
| Automatic sensitive-data logs | NO | Do not collect full cookies, passwords, tokens, private URLs |
| Network proxy/VPN support | LATER | Needs real use case; avoid handling credentials unsafely |
| Clear data on exit | BUILD | Optional for normal tabs; never silently erase bookmarks |

### 5.5 UI, discovery, automation

| Feature | Status | Details / acceptance criterion |
| --- | --- | --- |
| SwiftUI and Liquid Glass chrome | HAVE | Contrast and material performance on TV |
| Home favorites grid, themes | HAVE | Focus-order tests and VoiceOver |
| Reader mode and Find | HAVE | Long-form article, shadow DOM, dynamic sites tests |
| Dark Pages | HAVE | Site-scoped opt-out where breaking images/controls |
| Frequently visited start row | HAVE | Consider grid or configurable sections |
| Top Shelf favorites | LATER/BUILD | Requires explicit App ID and App Group |
| QR send/receive links | BUILD | Secure pairing and private-tab prompts |
| Browser remote web panel | BUILD | Authenticated/local-only, no unauthorized HTTP control |
| Userscripts per site | BUILD later | Sandboxed permissions, no secret auto-fill by default, opt-in |
| User-script marketplace/auto install | NO for now | Supply chain/security/unsigned third-party code |
| Gesture macros | RESEARCH | Test site fidelity, no hidden background browser automation |
| Built-in AI search/summary | LATER | Opt-in privacy, provider disclosures; TV browsing core first |
| Voice navigation | LATER | Use available dictation first; device/API feasibility |
| Live subtitle translation | LATER | Audio/source permission, compute, latency and privacy |
| Reading list/offline articles | LATER | tvOS purgeable-storage and sync constraints |
| Internationalization | HAVE EN/TR | Keep all new UI in String Catalog, RTL awareness if expanding |

### 5.6 Reliability and observability

| Feature | Status | Details / acceptance criterion |
| --- | --- | --- |
| BrowserCore Swift Testing | HAVE | Expand tests for security edge cases |
| Deterministic local HTML test pages | HAVE | Add security/popup/video/persistence fixtures |
| Diagnostics log, capped to 256 KB | HAVE | Ensure no URLs with secrets, private history, cookie values |
| Device smoke test + memory baseline | TEST | Every meaningful engine/input/blocker release |
| Content-blocking compiled-rule cache | BUILD/IMPROVE | `Caches` store already fixed at `2d08101`; add deterministic hash/lookup |
| Crash recovery | HAVE logic, TEST process termination | Test active/background tabs under actual process kills |
| Performance counters | BUILD | Cold launch, first paint, navigation, hover p50/p95, video start, peak RAM |
| Xcode CI runner | LATER | SDK/toolchain pinning and signing constraints |
| Accessibility snapshot regression | BUILD | Test focus order, labels, contrasts and device usage |
| Release & rollback procedure | BUILD | Track known-good `.app`, entitlement state, config migration |

---

## 6. Security and correctness review: verified limits vs hypotheses

### 6.1 Confirmed from current docs: cookie restore can resurrect a logout

Current `docs/storage.md` explicitly says: with one site's backed-up cookies, logging out and losing the app before the delayed backup can look like a purge. At next launch, the old cookie may be restored and the user signed back in.

**Threat:** Login state should not unexpectedly return after the user intentionally signs out. This is a correctness/privacy issue, even if the app is personal.

**Suggested research:**

- Review `CookieVault.swift`, `CookieBackup.swift`, and restore scheduling in detail.
- Distinguish full-store purge from explicit cookie deletion and token rotation. Current “fewer than a quarter of cookies” heuristic is not enough for a one-site backup.
- Investigate a backup generation/tombstone strategy, cookie-store change notification, explicit user-confirmed restore, or a policy of **no automatic restoration** when uncertainty is high.
- Consider the user-experience tradeoff: preventing surprise re-login is more important than preserving every session after purges.
- Tests: logged-out single cookie, multiple cookies, backups pending, app killed within debounce window, full `Library/Cookies` deletion, failed Keychain deletion, partial chunk, expired cookies, private store unaffected, no duplicate cookie writes.

**Classification:** Verified current documented edge case. It is NOT hypothetical.

### 6.2 Hypothesis: approximated Public Suffix List may misclassify sites

Current `docs/ROADMAP.md` and `docs/engine.md` acknowledge approximate registrable-domain matching when determining media request Referer and cookies. Naively taking the last two labels can be incorrect for `co.uk`, `github.io`, private suffixes and other policies.

**Action:** Test public/private suffix cases, punycode/IDN, host ports, IP addresses, localhost, redirects, cross-scheme requests, subdomains, and cookies scoped by URL. Adopt a maintained PSL-backed solution if feasible on tvOS without excessive weight, or fail closed to **same-origin only** for sensitive request decoration until correctness is proven.

**Classification:** Verified approximation; exact exploitability remains unproven.

### 6.3 Hypothesis: runtime class/protocol bridge ABI assumptions

`WebKitBridge.swift` calls `class_addProtocol` to provide a typed cast for runtime-found WebKit classes and then invokes Objective-C selectors. This reduces hand-written `objc_msgSend` casts but does not prove that a class implements every method with exactly the expected return/argument ABI.

**Action:**

- Create a method/selector availability table for every required bridge protocol call.
- Compare selector/type signatures to the iOS SDK and runtime where legitimately inspectable.
- Guard optional/fragile methods with `responds(to:)`, `methodSignature(for:)`, or appropriate runtime checks.
- Avoid repeatedly mutating shared classes if the behavior can be made less invasive.
- Maintain a known-good compatibility table for tvOS 26 and 27, simulator and hardware.
- Ensure complete fallback UI when engine is absent, not a boot crash.

**Classification:** Platform/ABI fragility, no crash asserted in current code.

### 6.4 Native AVPlayer HTTP header keys and cookies

`NativeVideoPlayer.swift` sets `AVURLAssetHTTPHeaderFieldsKey` (undocumented header option), `AVURLAssetHTTPCookiesKey`, and `AVURLAssetHTTPUserAgentKey`. Some source URLs may redirect across origins; a static header/cookie decoration may accidentally be inappropriate at the final host.

**Action:** test cross-origin redirect chains, same-site/third-party CDN streams, HTTPS downgrade, HTTP authorization, range requests, VTT subtitle retrieval and AVPlayer lifecycle. Prefer documented API where possible and avoid forwarding secrets to unrelated hosts. A failing media stream must fail safely, not retry with broader cookie leakage.

**Classification:** Undocumented interface and risk hypothesis; verify real behavior.

### 6.5 DOM injection and click integrity

Current code uses WebKit user scripts and a client content world for sensitive click/fill paths. This is an improvement. However, synthetic DOM events do not generally become trusted physical input. The fallback when content-world support is absent must receive special review.

**Action:** audit navigation invalidation, page `location.origin` binding, nested frames, stale async replies, JS `window.open`, popup windows, malicious title/host spoofing, form submission semantics and timeouts. Test a page that intentionally navigates between click and prompt completion. Never inject a credential into a different current origin than where the prompt began. Limit script messages to recognized commands/frames and validate payload lengths.

**Classification:** Existing protections observed; future input additions are likely to reopen these risks.

### 6.6 Content blocker overblocking and missing exceptions

174-domain list can underblock ads but also break useful tools when broad third-party hostnames are included. A larger ruleset increases both protection and potential breakage.

**Action:** a two-level system: globally enabled list plus per-site exception; test sign-in, payment, captcha, anti-bot, analytics-dependent applications, embeds, video playback and required CDNs. Make exact blocker state and reason observable without revealing private URLs.

**Classification:** Expected product tradeoff, not a demonstrated bug.

### 6.7 User scripts as a high-risk feature

A site-matched script has the potential to read page content, manipulate input elements and exfiltrate secrets via network calls. It can also break page functionality.

**Minimum policy:**

- Disabled by default, explicit per-script and per-domain consent.
- No remote code auto-update/execution, no marketplace, and no hidden scripts.
- Show source and checksum on import; edit/delete/disable UI.
- Match patterns limited to specific `https` origins unless deliberately overridden.
- Script execution lifecycle defined, e.g. document-start/end/manual.
- Separate normal/private-tab policy, private off by default.
- Never bundle passwords, cookies or login tokens inside scripts.
- Strong test fixtures for script failure, infinite loops, navigation, and pages with strict CSP.

**Classification:** Security requirements for a proposed feature.

### 6.8 Remote companion attack surface

This needs a written threat model **before** writing the HTTP server.

Adversaries include malicious hosts on the LAN, captive portal/guest Wi-Fi users, malicious websites creating browser requests toward a local server, DNS rebinding, stolen pairing tokens, other local apps and passive network observers.

Design controls: pairing only on TV after user initiation, random secret, authentication for every state-changing endpoint, request origin/Host validation, network binding policy, CSRF protection, strict URL scheme validation, rate limits, browser action allowlist, token expiry and revocation, privacy-mode restrictions, no server activation without user opt-in, and optional TLS. Assume HTML page origin is untrusted, even if the request originates on the local network.

Do **not** port Nebula's unauthenticated remote as-is.

---

## 7. tvOS platform feasibility and constraints

### 7.1 Web view support is not publicly exposed to tvOS apps

Apple's Human Interface Guidelines explicitly list web views as not supported on tvOS. This project knowingly uses runtime-loaded system WebKit and private/undocumented behavior to render pages. Apple App Review distribution of a general browser using those APIs is not a viable assumption. Sideloading for personal development is a different distribution model, but not an assurance against future OS changes.

Source: https://developer.apple.com/design/human-interface-guidelines/web-views .

### 7.2 `WKWebView` is a better engine than historical `UIWebView`

Apple's historical developer guidance favors WKWebView for security and reliability. The project already moved to WKWebView. Going back to old UIWebView because another project uses it would be a regression. On tvOS, both are private/unavailable in the SDK, so test the actual runtime.

Source: https://developer.apple.com/news/?id=12232019b .

### 7.3 Media Source Extensions and web fullscreen

The project's own simulator testing found undefined `MediaSource`, `ManagedMediaSource` and ineffective private preference toggles. Current mobile YouTube played a progressive MP4 around 360p. Different user agent or extracting a page element does not magically add browser MSE. A direct HLS master playlist can permit AVPlayer adaptive quality without web MSE if the site legitimately makes one available.

**Do not promise:** arbitrary 4K YouTube, DRM playback, full streaming service support, bypassing protected media, or Chrome-equivalent compatibility.

### 7.4 tvOS persistence and purge behavior

Apple's archived tvOS programming guide documented an approximately 500 KB UserDefaults persistent-storage allowance and purgeable caches. The current project budgets history/tabs/bookmarks/zoom accordingly, and observed cookie/localStorage files outside `Caches` in the simulator. This is useful evidence, but **not proof** those files are guaranteed intact under real tvOS 27 storage pressure. Continue hardware testing and distinguish official guarantees from observed behavior.

Source: https://developer.apple.com/library/archive/documentation/General/Conceptual/AppleTV_PG/index.html .

### 7.5 Alternative browsers require alternative assumptions

- Backend text extraction: useful for articles, not interactive websites.
- Companion iPhone browser: feasible but phone dependent.
- Remote Mac/PC: supports desktop browser features, introduces host/network dependence.
- Native media player: useful for HLS/MP4 and subtitles, not arbitrary DOM/JavaScript.
- Entire alternative engine: high effort, platform/JIT/entitlements must be proven first.

---

## 8. Prioritized engineering roadmap with acceptance criteria

### Phase G0: Establish an evidence-based baseline (release blocker)

**G0.1 Freeze reproducible baseline**

- Capture current `HEAD`, Xcode/Swift/tvOS versions, signing and entitlements, current known-good screenshot/video.
- Verify `swift test --package-path Packages/BrowserCore` works.
- Run simulator project build and acceptance suite.
- Record changes since `622a333` (and preserve the older `2d08101` audit reference).
- Maintain source provenance and source license table in `docs/SOURCES.md`.

**G0.2 Close remaining physical Apple TV checks**

- DO NOT describe hardware verification as nonexistent. The repository records a real Apple TV 4K (2nd-generation) tvOS 27.2 (24K122) run on 2026-11-07. Reuse recorded results, reproduce only suspect outcomes, and finish all open/partial items in `docs/device-checklist.md` with device evidence, logs and dates.
- Already confirmed by the repository’s device log: WKWebView render, blocker in Caches, cookie survival after relaunch, session restore, native player Referer, touch scrubbing, mobile YouTube playback, private app switcher snapshot, Turkish UI and parts of popup/input tests. Remaining: full PiP, purge, credential matching, subtitle sizing, VoiceOver, dictation, latency and crash-recovery under real process termination.
- Use a local test server on controlled test pages, not a personal bank account or sensitive production login.
- Mark all failures with reproducible steps and simulator vs hardware divergence.

**Exit:** No claim of “working on hardware” without recorded device outcome. No unclassified crash.

### Phase P0: License and origin review, before further external feature ports

**P0.L1: Repository source provenance inventory**

- Enumerate every `Browser/`, `Shared/`, `TopShelf/`, `Packages/` and bundled resource source file. Record first-appearance commit, author, license assertion and upstream resemblance where identifiable.
- Compare Webby MIT import against any subsequent contributions based on Nebula, Eugene, jvanakker, AeroTV or third-party snippets.
- Identify **direct copy**, **language translation**, **adaptation**, **independent implementation**, **API/signature restatement**, and **unresolved** distinctly. Do not infer clean-room status solely from a comment that says "rewritten".
- For copied/adapted unlicensed code, do not silently delete functionality. Record risk, isolate the component and propose permission or independent replacement with an implementation plan.
- Keep Webby MIT copyright notice, document all known contributors, and distinguish the current application's license from the rights to each embedded component.
- Produce `docs/SOURCE_PROVENANCE_AUDIT.md`, a versioned license/asset table, and when appropriate `THIRD_PARTY_NOTICES.md`.
- **Acceptance:** No unresolved borrowed-code classification is misrepresented as freely MIT-licensed. Each adopted external patch is traceable to source URL, immutable commit, actual scope of license, tests and reviewer sign-off.

**P0.L2: Reconfirm foundation choice using same-device evidence**

- Compare Webby, Nebula, Eugene and the current app with the *same* 10-20 test pages, tvOS version, cache state and user-input scripts if installing them is permissible.
- Evaluate rendering, site login, long pages, iframe input, navigation, video, memory and crash recovery. Prioritize tangible user wins rather than repository stars.
- Separate upstream engine performance from Swift UI design, browser features, license rights and test maturity.
- **Acceptance:** A short written `KEEP / LIMITED PORT / REBASE` architectural decision record; default is KEEP, and a rebase needs quantified proof of benefit and rights clearance.

### Phase P0: Security and core correctness

**P0.1 Fix cookie backup logout resurrection**

- Reproduce documented one-site logout edge case.
- Define restore policy: when in doubt, do not restore potentially deleted authentication cookies.
- Cover tombstones/generations or explicit opt-in restore tradeoffs.
- Tests: single-site logout, app-kill windows, full purge, partial backup, concurrent restore/backup, private tabs, explicit clear data.
- Exit: user logout is never silently reversed in tested cases.

**P0.2 Harden media request origin policy**

- Audit `MediaRequest` and native player HTTP header decoration.
- Use PSL or conservative same-origin rule, test redirects and cookies.
- Exit: no cross-site authentication header/cookie leak in integration fixtures.

**P0.3 Audit runtime bridge and navigation**

- Selector/ABI availability matrix, delegated callbacks, popup gating, origin-based forms, content-world fallback.
- Exit: no crashes on supported OS versions in test matrix and no known cross-origin form-fill bypass.

### Phase P1: Stronger blocker

**P1.1 Filter pipeline**

- Compare Eugene's `update-content-blockers.sh` and `BrowserContentBlocker.m`, AdGuard converter license, EasyList/EasyPrivacy/uBlock source licenses.
- Implement an explicit, reproducible build-time filter conversion script.
- Define split/grouping so exceptions remain correct.
- Include `manifest.json` listing source URL, fetched date, pinned versions, input/output SHA-256 and rule counts.
- Do not download filters at app runtime unless explicitly designed and approved.

**P1.2 Runtime compiled-list cache**

- Reuse existing `Caches/ContentRuleLists` fix.
- Add content-hash identifiers, lookup before compile, cleanup obsolete compiled lists, graceful fallback on corruption/purge, cancellation-safe state updates.
- Loading is asynchronous and never blocks the main thread.
- Exit: warm start avoids needless recompilation, cold compile bounded, no crashes.

**P1.3 Per-site controls**

- Global on/off, site-specific off, optional disable for a session, show current state and count.
- Avoid logging private URLs or query strings.
- Measure request reduction and false positives.
- Exit: previously broken sites can be unblocked predictably with one user action.

### Phase P1: Secure remote

**P1.4 Protocol and threat model first**

- Define commands: pointer, scroll, click, text input, send URL, tabs, transport, clipboard with explicit consent, disconnect.
- All state-changing commands authenticated; no raw JS commands by default.
- TV-generated one-time pairing secret, QR bootstrap, client-specific keys, revoke, allowlist, rate limiting.
- Unit test message parsing and authorization; integrate with existing UIKit events rather than rewriting browser engine.

**P1.5 Remote web UI**

- Responsive phone/macOS page, touchpad, keyboard, URL share, playback and tabs.
- Host is opt-in, only discoverable while enabled/foregrounded; include network privacy notice.
- Test malicious websites attempting to send commands to the local server.
- Exit: unauthorized LAN clients cannot inspect or control browsing.

### Phase P1/P2: Better video

**P1.6 Native player enhancements**

- Make quality selection conditional on exposed HLS/source variants.
- Add speed selection, preferred audio language, VTT style controls, resume policy (normal only by default), better no-source errors, video-domain-specific debug metadata.
- Test VOD/live HLS, MP4, redirects, subtitle cues, background/pause and PiP.
- Exit: no regression on existing MP4/HLS and clear compatibility feedback.

**P2.1 Site video adapters (optional)**

- Only after generic native player works; isolate adapters behind protocol and compatibility tests.
- Avoid unauthorized access to proprietary endpoints and DRM circumvention.
- Have a registry and automatic disable/fallback when adapter fails.
- Do not enable YouTube extractor without source audit and actual behavior tests.

### Phase P2: Input modes and per-site compatibility

**P2.2 Input mode abstraction**

- Shared semantic events: cursor move, scroll, gesture drag start/move/end/cancel, activate, long press.
- Introduce `Drag` mode first. Investigate `Touch` mode with proof-of-concept.
- Verify `isTrusted` constraints and maintain event cancellation on tab changes and overlays.
- Exit: maps/sliders/carousels improve; ordinary links/forms do not regress.

**P2.3 Site preferences**

- User-agent, zoom, light/dark, blocker, desktop/mobile rendering and optional auto-play preferences per domain/origin.
- Persist within tvOS UserDefaults budgets. Provide reset/override UI.
- Exit: site exceptions are explicit and reversible.

**P2.4 Userscripts**

- Include only if there is a clear user demand and security review.
- Per-site matching, visible source/checksum, manual import and disable, private mode off by default.
- Exit: execution cannot cross requested site boundaries unexpectedly, no credential leakage.

### Phase P2: Apple integration

**P2.5 Explicit App ID / App Group / Cloud sync**

- Revisit wildcard signing decision intentionally, not silently.
- Add Top Shelf favorites if the team can provision an App Group.
- Add optional iCloud bookmark sync only after data schema/conflict/deletion tests.
- Consider profiles and their effect on CloudKit, Keychain and session isolation.
- Exit: existing installs migrate without losing favorites/history; sync has conflict tests.

### Phase P3: Advanced experiences

- Optional remote-rendered desktop browser mode, with clearly disclosed remote host dependence.
- File/HLS URL import and a native media-library view (TV Safari-inspired).
- Share sheet / QR handoff / import-export browser bookmarks.
- Keyboard shortcuts and controller mappings.
- AI-generated summaries, speech navigation, real-time subtitles, and translation only if user wants them and privacy/CPU/cost are documented.
- Optional tab groups and reading list only if performance and storage permit.

---

## 9. Test strategy, fixtures, and measurable outcomes

### 9.1 Test environments

| Environment | Purpose | Limitation |
| --- | --- | --- |
| macOS Swift Testing | Pure `BrowserCore` logic, URL/origin/popup/rule generators | No actual tvOS WebKit behavior |
| tvOS 27.2 simulator | WKWebView render, scripts, navigation, AVKit simulation, persistence | Remote, PiP, device purge differ |
| Physical Apple TV 4K (second generation), tvOS 27.2 | Real touch, WebKit private API, memory, media and Keychain | Only one device/OS generation |
| tvOS 26 simulator/device if available | Deployment floor compatibility | Not available at project snapshot |
| Controlled local test HTTP server | Deterministic cross-origin/auth/video/redirect tests | Does not substitute for public websites |

### 9.2 Site and behavior matrix

**Baseline navigation:** simple HTML, Wikipedia article, Google results, search providers, long dynamic page, redirect chain, history back/forward, `target=_blank`, `window.open` with/without genuine browser-sent click, unlimited in-memory tabs and 500-tab capped restoration.

**Input:** all HTML input types, autocomplete, select/multiple select, contenteditable, password/OTP prompt, form submit Enter, mixed fixed/sticky overlays, sliders, HTML drag-and-drop, SVG canvas, map gestures, cross-origin iframe, off-screen fields, zoomed page with transform.

**Security:** malicious origin swap while prompt open, iframe host spoofing, popup storm, script handler payload injection, navigation to `file:` / `javascript:` / `data:` / custom schemes, session cookie changes during backgrounding, private-to-normal link, resume after app switcher, DNS rebinding against future remote server.

**Video:** progressive MP4, test HLS VOD, HLS live, master playlist variants, expired signed URLs, redirect to third-party CDN, allowed same-site cookie, disallowed cross-site cookie, VTT subtitle cues and malformed VTT, playback seeking, end-of-stream, background tab, paused tab resume, native fullscreen via button, `blob:` fallback, unplayable DRM source.

**Privacy/storage:** no private URL in logs/recents/session/Top Shelf; no private requests for suggestions or icons; first-launch, kill/relaunch, cache purge, cookie purge, Keychain partial chunk, backup delay, single-site explicit logout, Reset Everything, multiple site cookies.

**Accessibility:** VoiceOver, focus ring, larger text, Reduce Motion, Increase Contrast, Turkish locale, remote click/hold/double click, iPhone keyboard and dictation.

**Real-world cross-checks** (non-binding and may change): GitHub sign-in page, mobile YouTube, Apple sample HLS, Wikipedia and representative news sites, login pages with controlled test credentials. Avoid overgeneralizing from one service.

### 9.3 Benchmark plan

Record medians and p95 across repeated trials on the same OS/device/network:

- Cold launch to interactive start page.
- First visible page paint after URL submission.
- Navigation delay / main-thread hitch time.
- Pointer event-to-hover response, event-to-click visible result.
- Memory footprint at 1, 4, 12, 24, 100 and 500 tabs (4 live engine limit remains); exercise session restoration, memory warnings and snapshot eviction.
- Web content process exits/recovery events.
- First and subsequent content-rule compilation time, artifact cache hit/miss.
- Blocker effectiveness: blocked known requests, allowed functional requests, site-breakage percentage, per-site exception tests.
- Video startup latency, initial bitrate/quality, stalls, peak memory, subtitle synchronization, scrub response.
- Remote latency and pairing/revocation response.

Measure before and after each phase. No absolute performance claims without device traces.

### 9.4 Test-command examples

```bash
# Run BrowserCore unit tests
swift test --package-path Packages/BrowserCore

# Inspect project toolchain and selected build settings
cat .xcode-version
xcodebuild -list -project Browser.xcodeproj

# Use a simulator identifier verified on this Mac
xcrun simctl list devices available
xcodebuild -project Browser.xcodeproj -scheme Browser \
  -destination 'platform=tvOS Simulator,id=<sim-udid>' build

# Fixed HTTP page fixtures documented in docs/test-pages.md
/usr/bin/python3 scripts/test-server.py

# Format/lint after relevant changes
xcrun swift-format lint --recursive Browser Shared TopShelf Packages scripts
```

Do not invent exact simulator names or assume an Apple TV device is paired. Adapt commands to the available Xcode and development team.

---

## 10. Source control, licensing, dependency and safety requirements

### 10.1 Code reuse categories

- **Webby MIT**: explicitly verified `LICENSE` (Jayden Leybourne, 2026), permissive grant with required notice retention; still verify imported source and asset provenance.
- **Nebula, jvanakker, AeroTV, original sample, historical forks:** missing explicit license in inspected metadata/source list. Do not copy arbitrary files or patches without permission/license review. Deriving product ideas or independently implementing a feature is different from copying code.
- **Eugene's MIT license is expressly scope-limited:** it covers Eugene-authored changes/additions only, and its `LICENSE` expressly declines to license code inherited from Steven/Jip and other authors. The whole repository is NOT MIT. Separate filters and converter licensing.
- **TV Safari MIT:** valid MIT license for its own code but the TVSafari application does NOT render arbitrary HTML pages; an unrelated `Spartan` target imports `WebKit`, so do not assume that target builds/renders on retail tvOS without testing.
- **Tanghulu closed source:** do not reuse binary or proprietary assets. Only independently implement ideas that do not require copying protected expression.
- **SafariConverterLib:** check current license and the distinction between using its executable at build time and incorporating GPL code in the distributed app. Verify current source and third-party licenses.
- **Lists such as EasyList and EasyPrivacy:** track list licenses, attribution, integrity and update schedules.
- **Video player libraries:** evaluate their native dependencies, LGPL/GPL conditions, binary size, tvOS SDK support and security update burden before adding.

Reference: https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/licensing-a-repository ; https://github.com/AdguardTeam/SafariConverterLib .

### 10.2 Software supply chain

- Pin exact upstream commit SHA or tagged version for every external converter/dependency.
- Maintain hash and source URL manifests for generated filter artifacts.
- Review upstream diffs, do not auto-merge unaudited repo updates.
- Never install third-party IPA binaries from unknown maintainers on a device containing sensitive sessions.
- Apply static analysis, Swift formatter, compiler warnings and existing tests.
- Keep signing credentials and team IDs in ignored local config; never commit tokens or private Apple IDs.
- Use conventional commits with **kebab-case scope**, e.g. `fix(cookie-vault): prevent logout cookie resurrection`, `feat(content-blocking): add versioned filter lists`, `feat(remote-control): add authenticated device pairing`, `test(media-request): cover public suffix redirects`.

### 10.3 Maintain a reproducible Source Provenance document

For every borrowed idea or code patch, log:

| Field | Example |
| --- | --- |
| Upstream | `owner/repository` and canonical URL |
| Revision | Immutable commit SHA |
| File range | Path and relevant methods/lines |
| License | SPDX ID or **UNKNOWN, no copying** |
| License file | URL and verification date |
| Feature | Reason and exact subset adopted |
| Method | Direct reuse under license, adaptation, or independent rewrite |
| Audit | Reviewer, risk decisions, tests |
| Updates | How to detect upstream fixes and when to revisit |

---

## 11. Suggested GitHub issue breakdown

Use labels appropriate to the actual repo, but avoid creating duplicate issues without searching existing ones. These are proposals, not issues already created.

1. `test(device): validate browser on Apple TV 4K tvOS 27.2`
2. `fix(cookie-vault): prevent silent logout session restoration`
3. `fix(media-request): harden same-site cookie and referer handling`
4. `test(webkit-bridge): add ABI and selector compatibility probes`
5. `feat(content-blocking): generate curated WebKit filter lists`
6. `perf(content-blocking): cache compiled rule lists by content hash`
7. `feat(content-blocking): implement per-site blocker exceptions`
8. `design(remote-control): document paired companion threat model and protocol`
9. `feat(remote-control): implement authenticated pairing and revocation`
10. `feat(remote-control): add touchpad, keyboard and tab controls`
11. `feat(media-player): support exposed quality and audio-track selection`
12. `feat(media-player): add playback speed, subtitles and resume positions`
13. `feat(remote-input): implement and test drag interaction mode`
14. `spike(remote-input): test touch-like interactions against real web pages`
15. `feat(site-settings): add per-site compatibility preferences`
16. `design(userscripts): specify origin-scoped manual scripts and sandboxing`
17. `feat(apple-integration): enable explicit App ID and Top Shelf`
18. `feat(sync): implement optional iCloud bookmark sync`
19. `research(competitors): audit Tanghulu hands-on without untrusted binaries`
20. `research(competitors): compare Nebula, Eugene, AeroTV and historical forks`
21. `research(remote-browser): evaluate full-browser host fallback`
22. `test(performance): establish tvOS device metrics and regression budgets`
23. `docs(source-provenance): document licenses, hashes and upstream origin`
24. `docs(compatibility): build tested site and platform capability matrix`

### Proposed order and dependencies

```text
Device baseline ---------------------> Core correctness fixes
       |                                        |
       |                                        +---> Retest sessions/forms/video
       |
       +----> Blocker baseline -> filter pipeline -> cache -> site exceptions
       |
       +----> Remote input baseline -> drag spike -> input mode improvements
       |
       +----> Native video baseline -> quality/audio/subtitle -> optional adapters
       |
       +----> Signing/entitlements decision -> Top Shelf -> iCloud sync

Remote threat model -> pairing protocol -> authorization tests -> remote UI
License audit ------> any foreign code reuse or generated filter redistribution
```

---

## 12. Exact research tasks still owed to the project

These are explicitly **not claimed complete** by this report. Claude should attempt them and record evidence:

- [ ] Audit all imported code and license rights; produce `docs/SOURCE_PROVENANCE_AUDIT.md` with file-by-file evidence, paying particular attention to Swift ports/rewrites of Nebula code.
- [ ] Read full newest upstream Webby changes relative to this repository.
- [ ] Audit entire Nebula Remote networking stack; enumerate endpoints, WebSocket commands, auth, URL/Host checks, private data exposure, TLS possibilities and threat model.
- [ ] Count Eugene blocker JSON entries and measure compile time on the **actual Apple TV**.
- [ ] Verify Eugene's filter inputs, converter pin, artifact freshness and whether `RU AdList` is in the exact inspected generation script versus documentation claims.
- [ ] Verify actual browser functionality and media quality in Tanghulu on a trusted test device; inspect privacy and entitlements where lawful and feasible. No untrusted app installation on a device containing sensitive accounts.
- [ ] Compare `jacknjill1689` fork changes against its Nebula parent with commit/file diff.
- [ ] Compare AeroTV's Swift input handling with existing current `BrowserViewController` and gestures.
- [ ] Run parent-child commit differential for Moballo and five older forks; look for unique functional patches rather than cloned docs.
- [ ] Inspect TV Safari media file/import UX and sandbox-specific assumptions; its shipped TVSafari browser shell has no HTML renderer, despite the separate Spartan target having WebKit references.
- [ ] Optionally test Galactic, AirWeb, AirBrowser and API search apps on a sacrificial profile/device to benchmark companion UX, not rendering quality of your WKWebView.
- [ ] Verify exact current API availability of `WebPage`/SwiftUI `WebView`, BrowserEngineKit, AVKit and WKContentRuleList APIs in the actual installed tvOS 26/27 SDK; do not assume one platform's availability implies tvOS availability.
- [ ] Verify every item of the physical `docs/device-checklist.md` and attach run logs.
- [ ] Revisit tvOS `UserDefaults`/Keychain persistence under simulated and real storage pressure.
- [ ] Validate per-site `MediaRequest` registrable-domain handling with PSL cases and cross-origin redirect fixtures.
- [ ] Prove Keychain cookie backup will not unintentionally reverse logout.
- [ ] Verify AVURLAsset header forwarding and redirect behavior.
- [ ] Validate remote protocols against LAN attacker, CSRF, DNS rebinding and stolen-token scenarios before shipping a companion.
- [ ] Recheck official app listings and GitHub repositories for post-2026-11-07 releases when implementing.

---

## 13. Ready-to-paste Claude Code investigation brief

The following instruction is written to stand alone if copied into Claude Code alongside this Markdown file.

> We are building a private, high-quality, general-purpose Apple TV browser in this repository, originally based on Webby, but now extensively rewritten in Swift 6 with a runtime-loaded `WKWebView`, SwiftUI/Observation, private tabs, native AVPlayer video, WebVTT, a content blocker, Keychain cookie backups and a substantial BrowserCore test suite. Read `APPLE_TV_BROWSER_FINAL_RESEARCH_AND_CLAUDE_CODE_PLAN_2026-11-07.md` and all existing `docs/` architecture and testing files. Review HEAD rather than relying on the report's snapshot SHA. Do not rebase us onto another browser unless the evidence overwhelmingly shows it is necessary. Investigate our code, locate actual bugs or platform limits, and re-evaluate Webby, Nebula, Eugene's AppleTVBrowser, Tanghulu, jvanakker, AeroTV, historical forks, TV Safari, App Store search/mirroring apps, and media/remote-browser architectures. Be unusually explicit about the candidates NOT reviewed: Tanghulu binary, full Nebula/Eugene code, the Nebula video fork, AeroTV input code, older forks and commercial apps. Obtain current upstream docs and exact commit SHAs, review security and licenses, and classify each finding by evidence confidence. Start by reconciling the already-recorded 2026-11-07 hardware test results (do not claim no device tests have been done), complete open/partial cases, run a **file-level licensing/provenance audit**, and investigate the documented cookie logout-resurrection edge case, then content blocking, secure phone remote, input modes, video enhancements, per-site settings and Apple integration. Provide an evidence-backed gap matrix, concrete impacted files, risks, dependencies, reproducible tests, conventional commit-sized tasks, acceptance criteria, migration and rollback plan. Do not copy unlicensed code. Critically, Eugene's LICENSE applies MIT only to his additions, not the inherited tvOSBrowser code; Webby is explicitly MIT; Tanghulu is closed source; TV Safari is MIT but the TVSafari target does not render arbitrary web HTML. Do not enable unauthenticated remote controls, automatic external userscripts, DRM circumvention or unsafe cookie forwarding. Prefer small verified changes, preserve all functioning features and Turkish/English localization, and never claim simulator tests imply hardware success. Before coding, produce a short prioritized proposal and clearly list unknowns; then proceed with low-risk independently testable improvements. Maintain `docs/SOURCES.md`, create `docs/SOURCE_PROVENANCE_AUDIT.md`, and add a formal test record. The current HEAD snapshot checked is `622a333c2aedead34e14bc9f7b654a23cd55f5ab`, which includes unlimited open tabs, up to 500 session-restored tabs and actual hardware test reports. Do not file duplicate 24-tab-cap work.

---

## 14. Primary source registry and citations

Sources below are canonical URLs, intended to work outside this conversation. Repository links to the private app require authenticated access. Statements in this report were derived from the specific project files and first-party pages identified above. This is not a substitute for verifying current code at implementation time.

### Current application

- (this repository)
- commit 2d08101 (initial audit baseline)
- commit 622a333 (updated baseline)
- ../TARGET.md
- ../ROADMAP.md
- ../engine.md
- ../privacy.md
- ../storage.md
- ../device-checklist.md
- ../testing.md
- ../SOURCES.md
- ../../Browser/Engine/ContentBlocker.swift
- ../../Packages/BrowserCore/Sources/BrowserCore/ContentRuleList.swift
- ../../Browser/Engine/WebKitBridge.swift
- ../../Browser/Video/NativeVideoPlayer.swift

### Native-browser competitors

- https://github.com/soitswxlfee/Webby
- https://github.com/soitswxlfee/Webby/blob/main/LICENSE
- https://leybourne.au/webby/
- https://github.com/alan-maldonado/appletv-nebula-browser
- https://github.com/jacknjill1689/appletv-nebula-browser
- https://github.com/eugenezimin/AppleTVBrowser
- https://github.com/eugenezimin/AppleTVBrowser/blob/master/LICENSE
- https://tvos-browser.com/
- https://github.com/jvanakker/tvOSBrowser
- https://github.com/stormychel/AeroTV
- https://github.com/steventroughtonsmith/tvOSBrowser
- https://github.com/Moballo-LLC/tvOS-Browser
- https://github.com/johncapfull/tvbro
- https://github.com/never88gone/HSBTVBrowser
- https://github.com/roto31/TV-Safari
- https://github.com/roto31/TV-Safari/blob/main/LICENSE
- https://github.com/roto31/TV-Safari/blob/main/TVSafari/Browser/WebViewRepresentable.swift
- https://github.com/kasimok/tvOS-Browser
- https://github.com/npwski/tvOSBrowser
- https://github.com/DsafLove/tvos-browser
- https://github.com/hypery2k/tvOS-Browser
- https://github.com/MichelLopez/tvOS-Browser

### App Store and alternative architectures

- https://apps.apple.com/us/app/galactic-web-browser-for-tv/id1639687057
- https://apps.apple.com/us/app/airweb-web-browser-for-apple-tv/id770893993
- https://apps.apple.com/us/app/airbrowser-airplay-browser/id876356250
- https://apps.apple.com/us/app/tv-browser-web-search-ai/id6770346643
- https://apps.apple.com/us/app/easy-tv-browser-web-search/id1203200994
- https://apps.apple.com/us/app/browser-web-search-via-google/id6511250859
- https://castbrowser.tv/guides/web-browser-on-apple-tv
- https://github.com/moonlight-stream/moonlight-ios
- https://github.com/LizardByte/Sunshine
- https://github.com/bilipp/Lume
- https://github.com/l984-451/Rivulet

### Apple and filter references

- https://developer.apple.com/design/human-interface-guidelines/web-views
- https://developer.apple.com/news/?id=12232019b
- https://developer.apple.com/documentation/webkit/wkcontentruleliststore
- https://developer.apple.com/documentation/webkit/wkcontentrulelist
- https://developer.apple.com/library/archive/documentation/General/Conceptual/AppleTV_PG/index.html
- https://github.com/AdguardTeam/SafariConverterLib
- https://easylist.to/
- https://github.com/uBlockOrigin/uAssets
- https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/licensing-a-repository

---

## Final decision record

- **Keep:** Existing Webby-derived Swift/SwiftUI application and typed WKWebView wrapper. Webby was the best practical permitted base among the checked general-purpose browsers despite its legacy original UIWebView renderer.
- **Do first:** Close open or partial Apple TV acceptance items (some hardware tests already passed), cookie logout protection, source provenance audit, origin/media request validation, and private API compatibility testing.
- **Do next:** Reproducible large-filter content blocking, secure iPhone/Mac remote, quality-of-life input and native video features.
- **Then:** Per-site preferences, optional userscripts with strong boundaries, Top Shelf and iCloud synchronization if entitlements are intentionally enabled.
- **Investigate separately:** Tanghulu closed-source behavior, full competitor code diffs, media source extraction, remote browser fallback.
- **Do not do:** Rebase from scratch, assume Eugene is wholly MIT, mistake a README saying "open source" for a license, blindly merge unlicensed files, promise arbitrary 4K YouTube/DRM, ship unauthenticated LAN control or auto-install third-party scripts.
- **Evidence:** Every feature must have an exact upstream reference, implementation status, physical-device acceptance criterion where appropriate, and migration/rollback strategy.

**This is a research-driven product and engineering plan, not an automatic order to ship every candidate feature at once.**
