# Our own subtitles, Turkish too (2026-11-16)

Item 4 of [`2026-11-14-tvos-26-27-apis.md`](2026-11-14-tvos-26-27-apis.md).
The idea: when a video in the native player has no subtitles in the
viewer's language, transcribe its audio on the device with `SpeechAnalyzer`
and `SpeechTranscriber` (tvOS 26) and draw the lines with the cue code the
player already uses (`NativeVideoPlayer.showSubtitles`, `SubtitleTimeline`).

Answer: **not for Turkish, so not now.** Getting the audio works: an HLS
item hands over decoded PCM about 100 s ahead of the picture, and a
progressive MP4 hands it over at play time through an audio tap. But
`SpeechTranscriber` has no Turkish on any Apple platform as of 27.2: the
Mac lists 45 locales and Turkish is not one of them. The two Speech APIs
that do know Turkish (`DictationTranscriber`, `SFSpeechRecognizer`) are
unavailable on tvOS. English audio tvOS 27 already subtitles by itself
(item 1), and Turkish lines for English audio need a translator tvOS does
not have.

## How it was measured

- A throwaway one-file tvOS app,
  [`2026-11-16-own-subtitles-probe/Probe.swift`](2026-11-16-own-subtitles-probe/Probe.swift)
  (built and installed by `build.sh` next to it, outside the Xcode
  project, bundle `dev.example.ownsubsprobe`). The browser's own code is
  untouched: the audio capture and the transcription work on any
  `AVPlayerItem`, so the browser adds nothing a measurement needs. Its
  launch arguments pick the mode (`-mode locales | install | hls | mp4 |
  mp4-sbo | ahead`, `-url`, `-locale`, `-fast 1`, `-captureOnly 1`,
  `-noOutput 1`). Every result is logged with the play time it arrived at;
  every 5 s the log has the process's CPU time and physical footprint.
- Apple TV 4K (2nd generation) simulator, tvOS 27.2 (24K150), Xcode 27.2,
  on a Mac with Apple silicon.
- The same file built as a macOS 27.2 command-line tool, for the
  transcription numbers the simulator cannot give (below). A Mac's
  processor and Neural Engine outrun an A12 or an A15, so the
  Mac's numbers are a best case, not the TV's.
- Test media made here, so no licence question: `say` with the system's
  Turkish voice (Yelda) and an English one (Samantha) reading ten
  sentences each with 0.7 s pauses, looped four times (Turkish 179 s,
  English 149 s), under an `ffmpeg` test pattern: H.264 720p, AAC stereo
  48 kHz. Each as a progressive MP4 (`movflags +faststart`) and as a
  VOD HLS playlist of 6 s MPEG-TS segments, served from 127.0.0.1 by a
  small server with byte ranges (AVFoundation refuses a progressive file
  from a server without them: `-12939 byte range length mismatch`).

## 1. Turkish on the device

| Check | tvOS 27.2 simulator | macOS 27.2 |
|---|---|---|
| `SpeechTranscriber.isAvailable` | **false** | true |
| `SpeechTranscriber.supportedLocales` | **0** | 45 (below); no `tr` |
| `supportedLocale(equivalentTo: tr-TR)` | nil | nil |
| `AssetInventory.status`, tr-TR | unsupported | unsupported |
| `AssetInventory.status`, en-US | unsupported | installed |
| `AssetInventory.maximumReservedLocales` | 1 | 5 |
| `DictationTranscriber` | unavailable on tvOS (SDK) | 54 locales, tr-TR among them |
| `SFSpeechRecognizer` | unavailable on tvOS (SDK) | 62 locales; tr-TR on device |

The Mac's 45: bn-IN, de-AT, de-CH, de-DE, en (AU, CA, GB, IE, IN, NZ, SG,
US, ZA), es (CL, ES, MX, US), fr (BE, CA, CH, FR), gu-IN, hi-IN, it-CH,
it-IT, ja-JP, kn-IN, ko-KR, ks-IN, mai-IN, ml-IN, mr-IN, mul-IN, ne-IN,
or-IN, pa-IN, pt-BR, pt-PT, ta-IN, te-IN, ur-IN, yue-CN, zh-CN, zh-HK,
zh-TW. Apple's documentation page for `SpeechTranscriber` names fewer
(de, en, es, fr, it, ja, ko, pt, zh) and says to ask `supportedLocales`.

- **Turkish is not a `SpeechTranscriber` language.** The list comes from
  Apple's speech asset catalog, and nothing suggests a TV's has a language
  the Mac's lacks; Apple's own page lists fewer. Not confirmed on a TV.
- **Nothing installs in the simulator.** `-mode install` asked
  `AssetInventory.assetInstallationRequest` for en-US and tr-TR: both
  threw `SFSpeechErrorDomain` 4, "Some modules are configured with an
  unsupported configuration", in under 10 ms.
- **The simulator transcribes nothing.** Its speech service
  (`localspeechrecognition`) runs, but logs "Received update for
  GeneralASR assets, available languages: []": the simulator runtime has
  no asset set `com.apple.speech.automaticspeechrecognition`, so
  `AssetInventory` has nothing to install, in any language. Developers
  report the same for the iOS 26 simulator on Apple's forums. The
  simulator's Turkish in the log is Siri's list (Assistant assets), not
  the transcriber's.
- **Model size**, from the Mac (no Turkish model exists to measure): the
  English transcription asset `com.apple.speech.asr.transcription.en` is a
  138 MB download, 206 MB unpacked by its catalog entry (380 MB on disk
  with its other files), plus a 14 MB language-identification asset. It
  lives in the system's asset store, not in the app, and the system may
  remove it. A TV's model may differ in size.
- **Which TVs:** Apple publishes no device list (an Apple engineer on the
  forums: check `isAvailable` at runtime). Developers report `false` on
  the iPhone 11 series and the iPhone SE (2nd generation), all A13 with an
  8-core Neural Engine, and `true` from the iPhone 12 (A14, 16 cores). The
  Apple TV 4K (2nd generation) has an A12 with an 8-core Neural Engine,
  the 3rd generation an A15 with 16. If the rule holds, the older TV gets
  no `SpeechTranscriber` at all and the newer one does. Unverified: the TV
  decides.

## 2. Getting the video's audio

| Source | API | tvOS 27.2 simulator |
|---|---|---|
| HLS | `AVPlayerItemSampleBufferOutput` + `…AudioConfiguration` (tvOS 27.0) | **works**: PCM in the format asked for, ahead of the picture |
| Progressive MP4 | `MTAudioProcessingTap` on `AVPlayerItem.audioMix` | **works**: PCM at play time |
| Progressive MP4 | `AVPlayerItemSampleBufferOutput` | **nothing**: 0 buffers in 15 s with the item ready and playing, as the header says (HLS only) |
| Progressive MP4, ahead | `AVAssetReader` on the http(s) address | **refused**: `-11838` "Cannot initialize an instance of AVAssetReader with an asset at non-local URL" |
| FairPlay HLS | either | not tried (no FairPlay stream here); expected no |

- **HLS.** Asked for 48 kHz mono Float32, the output gave that format, in
  8,192-frame buffers; the first came 1.2 s after the item was made, with
  the playlist on the same Mac. The output follows the player's forward
  buffer, not the play time: 33 s of audio were out 1 s into playback,
  100 s by 2.5 s, then more in steps as the player buffered (150 s at play
  time 50 s, all 179 s at 101 s). So the transcriber can stay about a
  minute ahead of the picture, at no extra download: it reads what the
  player has already fetched. The Swift `nextSampleBuffer()` never returns
  after the item's last buffer; the probe polls `nextAvailableSampleBuffer()`
  and stops on `didPlayToEndTime`.
- **MP4.** The tap's prepare callback reported 2 channels, 48 kHz,
  Float32, deinterleaved, 4,096 frames at most; audio arrived 0.25 to
  0.3 s before the play time (the render buffer), never further. The
  tap's time range came back invalid (NaN start) with the post-effects
  flag, so the media time has to be counted from the frames and the
  player's time, not taken from the callback. Getting MP4 audio ahead of
  the picture needs a second download: AVAssetReader takes only local
  files, so the file (or its audio) would have to be fetched first.
- **FairPlay.** Not testable here, and moot today: the native player has
  no FairPlay key handling (no `AVContentKeySession` or resource loader in
  `Browser/Video`), so a FairPlay stream does not play in it. The
  output's header speaks of HLS and decoded PCM and says nothing about
  protected content; expect no audio for FairPlay, as with audio taps.
- **Cost of the capture** (simulator, so the Mac's processor; the app's
  own CPU time and footprint, sampled every 5 s): HLS playback alone 9.2 s
  of CPU in the first 56 s (16 %), 101 MB; with the output attached and
  drained, 9.2 s in 56 s (16 %), 99 MB. MP4 with the tap 10.1 s in 61 s
  (17 %), 77 MB. Taking the audio costs nothing measurable; the audio kept
  ahead is small (100 s of 48 kHz mono Float32 is 19 MB, 3 MB once
  converted to the transcriber's 16 kHz Int16).

## 3. Speed and lag

None in the simulator (no model). On the Mac, English, the same pipeline
(the item's PCM converted to the analyzer's 16 kHz mono Int16, fed as
`AnalyzerInput`, `SpeechTranscriber` with volatile results and
`audioTimeRange`):

| Run (English, 149 s) | Speed | When each final line arrived |
|---|---|---|
| File, AVAssetReader (as fast as it goes) | 56 times real time: 149 s in 2.7 s | all 48 lines within 2.4 s of the first audio |
| HLS, sample buffer output | real time for the picture, transcription ahead | 46 of 48 lines 2.0 to 94 s **before** they were spoken; the last two only when the input ended, 1.8 s after |
| MP4 tap, default options | real time | 0.04 to 3.5 s **after** it was spoken, median 1.6 s; volatile text every 3.8 s |
| MP4 tap, `.fastResults` | real time | 0.08 to 0.85 s after, median 0.66 s; volatile text every 0.94 s |

All four runs wrote every sentence word for word (once "For dinner, we"
with a comma and once without). Preparing the analyzer took 0.06 to
0.23 s with the model installed; the HLS output's first buffer came 4.6 s
after the item was made on the Mac (1.2 s in the simulator).

- **Ahead of the picture is the way.** With the HLS output or a file, the
  Mac transcribed 149 s of audio in 2.7 s (56 times real time) and every
  sentence but the last two was final before it was spoken (the analyzer
  keeps the last sentence open until more audio or the end comes, so a
  build finalizes at the item's end). Even an A12 at a twentieth of
  that speed would keep up, if it could run the model.
- **At play time (the MP4 tap)** lines come late, like live TV captions:
  a median of 1.6 s after the speech (3.5 s at worst), or 0.66 s (0.85 s)
  with `.fastResults`, on the Mac; an A15 is probably slower. Delaying
  the picture to hide that is not practical: the tap
  only delivers while the item plays, so the picture would have to start
  late and stay late, with the player's own time, seeking and the page
  handback all shifted. Showing a line a second or two late, or reading
  ahead with a second download of the file, are the real choices.
- English came out word for word from the synthetic voice; real films
  (music, several voices, noise) will do worse, and only a TV can say how
  much worse on its own model.

## 4. Turkish lines for English audio

`SpeechTranscriber` gives English text from English audio; Turkish lines
need a translator, and tvOS 27.2 has none: `TranslationSession` and
FoundationModels' `LanguageModelSession` are both marked unavailable on
tvOS. The options, none built: (a) the roadmap's later item, Firefox's
Bergamot translator (MPL-2.0) running in WebAssembly in a hidden web view,
fed the cues a few at a time ahead of play time; about 20 to 40 MB a
language pair, its Turkish models and its speed on an A12 still to check,
and it would serve page translation too; (b) a Marian/OPUS-MT English to
Turkish model converted to Core ML and shipped in the app, the same idea
outside the web view, with our own conversion and tokenizer to maintain;
(c) the phone: the panel is a web page in the phone's browser, which has
no translation API either, so this needs an app on the phone and is out;
(d) a cloud translation service, which sends every line of what the
viewer watches to a third party, needs a key and a bill, and breaks the
privacy rules for private tabs; out. Each one also needs the English
transcription first, so none helps an A12 TV, and each Turkish line then
comes out of two models in a row, with the errors of both.

## 5. Cost

- **Simulator:** no transcription to measure. The capture itself costs
  nothing measurable (part 2): 16 to 17 % of a Mac core for playback with
  or without it, 77 to 101 MB footprint.
- **Mac:** the app's own process stayed at 19 MB and 1 to 3 % of a core
  while transcribing (2.4 s of CPU for 149 s of audio at play time, 1.1 s
  for the whole file ahead). The model does not run in the app: Speech
  sends the audio to its system service (`localspeechrecognition`, which
  the simulator runs too), and the model probably runs on the Neural
  Engine, which per-process CPU does not show. So the app's numbers are
  not the cost; the TV's whole-system numbers are.
- **A12 against A15:** the community reports above point to the A12
  having no `SpeechTranscriber` at all (8-core Neural Engine). On an A15
  the model shares memory with 4K playback and the web view; the English
  model is 206 MB unpacked, and tvOS's memory limit for an app is the
  question only if the model counts against the app, which the service
  design suggests it does not. Measuring it needs the TV (Instruments'
  Activity Monitor over the whole system, not the app).

## Verdict

**Don't build it now.** The one case worth an L effort, Turkish speech
to Turkish subtitles, is impossible with Apple's APIs on tvOS 27.2,
because `SpeechTranscriber` has no Turkish. What it would do today:
subtitles in German, French, Spanish, Japanese and the rest of the 36
non-English locales on an A15 TV (the A12 probably has no model), which
tvOS does not generate itself (it generates English only). That is little for this
app's viewers. Turkish for English audio adds a translator that tvOS does
not have, an L of its own.

Revisit when:

- `SpeechTranscriber.supportedLocales` lists `tr` on a new tvOS or macOS
  (one line in a Mac Swift script: `await SpeechTranscriber.supportedLocales`).
- The Bergamot item is built for page translation: then English
  transcription plus translation becomes a smaller step.

What stays useful from this: the audio paths are proven in the simulator,
with their traps (HLS output's `nextSampleBuffer()` at the end, the tap's
invalid time range, AVAssetReader refusing remote files).

## Build plan, for when Turkish is listed

1. **S:** `OwnSubtitles` in BrowserCore: results to `SubtitleCue`s (one cue
   per final result, split at about 42 characters and 6 s, volatile text
   shown as the cue in progress), with tests. A Subtitles menu entry
   "Generated (Turkish)" after the page's tracks, marked as generated.
2. **M:** the capture in the app: `AVPlayerItemSampleBufferOutput` on HLS
   items (tvOS 27), the tap on MP4 items, both behind `#available` and
   `SpeechTranscriber.isAvailable`, started only when the viewer picks the
   entry; restart on seek (`outputSequenceWasRestarted`), stop on close
   and in Picture in Picture; nothing for FairPlay items.
3. **S:** model install: `AssetInventory.assetInstallationRequest` with a
   progress line in the player ("Downloading Turkish speech model, 40%"),
   the one reserved locale released when the viewer turns it off.
4. **M:** the TV: A12 and A15 speed, CPU and memory with a real film,
   lag at play time on MP4, and whether tvOS 27's own generated subtitles
   and ours step on each other (the guard in `keepGeneratedSubtitlesOff`
   covers it if ours count as page tracks).

About one to two weeks with the TV checks; plus an L for translation if English
audio should get Turkish lines.

## What needs the TV

- `SpeechTranscriber.isAvailable` and `supportedLocales` on an Apple TV 4K
  (2nd generation, A12) and (3rd generation, A15), tvOS 27.2. Turkish is
  expected absent on both; the A12 is expected to report false.
- On the A15, if available: install time and size of the English model,
  speed (times real time) ahead of the picture, the lag at play time, CPU
  and memory beside 4K video.
- The HLS output and the tap with a real stream, and one FairPlay stream.

## Sources

- tvOS 27.2 SDK: `AVPlayerItemSampleBufferOutput.h` ("Currently supported
  for HLS AVPlayerItems only, and only for delivering decoded PCM
  audio"), `MTAudioProcessingTap.h`, `Speech.swiftmodule` (tvOS: no
  `DictationTranscriber`), `SFSpeechRecognizer.h` (`API_UNAVAILABLE(tvos)`).
- Apple, [SpeechTranscriber](https://developer.apple.com/documentation/speech/speechtranscriber).
- Apple Developer Forums,
  [SpeechTranscriber on Simulator](https://developer.apple.com/forums/thread/802969),
  [What iPhone and iPad models under iOS 26 support SpeechTranscriber](https://developer.apple.com/forums/thread/802863),
  [SpeechTranscriber not supported](https://developer.apple.com/forums/thread/806765).
