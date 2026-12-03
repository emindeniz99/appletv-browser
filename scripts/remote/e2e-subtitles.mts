// A subtitle file from the phone (docs/remote.md, Subtitles from the phone), run by e2e-secure.mts
// over the secure transport outside the quick tier. The page is the phone; the watcher is the
// test agent, which opens the test server's /subtitle-file in a new tab, starts Play Video through
// the TV's menu, moves and pauses the player (`media`), and reads the subtitle line on the TV's
// screen (agent `ui`, the player's `[player.subtitle]` label). The files are made here as bytes, so
// the Windows-1254 one reaches the TV as Windows-1254:
//
// - before the native player opens, a file is refused: the site's player gets no file;
// - a UTF-8 SubRip file in the player: the track is added and shown, 30 cues, and paused on second
//   N the TV shows "Cue N"; Later twice (+1.0 s) shows "Cue N-1", Reset "Cue N" again; Show off
//   hides the line;
// - a Windows-1254 file replaces it: the TV shows "Şişli N ığdır İğne", its Turkish letters right;
// - closed and played again, the video brings the file back; Remove forgets it.
//
// Every delay a check changes is reset, and the file is removed, so the store keeps none of it.

import { spawn } from 'node:child_process';
import { createServer } from 'node:net';
import { join } from 'node:path';
import { fixedWait, type Message, type State } from './channel.mts';

/** The test server (scripts/test-server.py, on the system Python) on a free port, for the video;
 *  the simulator reaches the Mac's loopback. It renders its test video with ffmpeg the first time. */
export async function startTestServer(root: string): Promise<{ origin: string; stop: () => void } | null> {
  const port = await new Promise<number>((done) => {
    const probe = createServer().listen(0, '127.0.0.1', () => {
      const { port } = probe.address() as { port: number };
      probe.close(() => done(port));
    });
  });
  const child = spawn('/usr/bin/python3', [join(root, 'scripts/test-server.py'), '--port', String(port), '--https-port', '0'],
    { stdio: 'ignore' });
  const origin = `http://127.0.0.1:${port}`;
  for (let i = 0; i < 240; i++) {
    try {
      if ((await fetch(`${origin}/`)).ok) return { origin, stop: () => child.kill() };
    } catch {}
    await new Promise((done) => setTimeout(done, 250));
  }
  child.kill();
  return null;
}

interface SubtitlePage {
  run(js: string): Promise<any>;
  until(js: string, ms?: number): Promise<number | null>;
}
interface SubtitleWatcher {
  state: State | null;
  open(): Promise<unknown>;
  close(): void;
  send(message: Record<string, unknown>): void;
  until(predicate: (state: State) => unknown, ms?: number): Promise<State | null>;
}
type Media = {
  native: boolean; playing: boolean; time: number;
  subtitle?: { name?: string | null; cues: number; on: boolean; delay: number } | null;
};

/** "Cue N" a second, as the test server's sample.srt, in CRLF with italics. */
function subrip(text: (n: number) => string): string {
  let out = '';
  for (let n = 0; n < 30; n++) {
    const at = (s: number) => `00:00:${String(s).padStart(2, '0')},000`;
    out += `${n + 1}\r\n${at(n)} --> ${at(n + 1)}\r\n${text(n)}\r\n\r\n`;
  }
  return out;
}

/** Windows-1254 bytes of `text`: ASCII, and the six letters where it differs from Windows-1252. */
function windows1254(text: string): number[] {
  const turkish: Record<string, number> = { 'Ğ': 0xd0, 'İ': 0xdd, 'Ş': 0xde, 'ğ': 0xf0, 'ı': 0xfd, 'ş': 0xfe };
  return [...text].map((c) => turkish[c] ?? (c.charCodeAt(0) < 0x80 ? c.charCodeAt(0) : 0x3f));
}

export async function checkSubtitles({ page, watcher, check, act, testServer }: {
  page: SubtitlePage; watcher: SubtitleWatcher; testServer: string;
  check: (name: string, ok: boolean, detail?: string | number) => void;
  act: (message: Record<string, unknown>, ready?: (text: string) => boolean, ms?: number) => Promise<Message>;
}): Promise<void> {
  const media = () => ((watcher.state as State | null)?.media ?? null) as Media | null;
  const onTV = `${testServer}/subtitle-file?e2e=${Date.now()}`;
  /** The subtitle line on the TV's screen, or '' when none shows. */
  const line = async (): Promise<string> => {
    const text = String((await act({ t: 'ui', all: true })).text ?? '');
    return /\[player\.subtitle\][^"]*"([^"]*)"/.exec(text)?.[1] ?? '';
  };
  /** Waits up to 5 s for the line to read `want`, and returns what it read last. */
  const lineBecomes = async (want: string): Promise<string> => {
    let seen = await line();
    for (let i = 0; i < 25 && seen !== want; i++) {
      await new Promise((done) => setTimeout(done, 200));
      seen = await line();
    }
    return seen;
  };
  /** Picks a file in Media > Add Subtitles, as Files would hand it over, and waits for the answer. */
  const send = async (name: string, bytes: number[]): Promise<{ phase?: string; code?: string }> => {
    // The last answer goes first, so the wait below reads this file's.
    await page.run("document.getElementById('subStatusClose')?.click(); return true;");
    await page.until("!document.getElementById('subStatus')", 3000);
    await page.run(`const input = document.querySelector('#subtitles input[type=file]');
      const files = new DataTransfer(); files.items.add(new File([new Uint8Array(${JSON.stringify(bytes)})], ${JSON.stringify(name)}));
      input.files = files.files; input.dispatchEvent(new Event('change', { bubbles: true })); return true;`);
    await page.until("document.querySelector('#subStatus[data-phase=added], #subStatus[data-phase=failed]')", 15000);
    return page.run("const s = document.getElementById('subStatus'); return s ? { phase: s.dataset.phase, code: s.dataset.code } : {};");
  };
  /** Play Video from the toolbar. A screen opened from the toolbar closes back onto it, so after
   *  the native player the toolbar may be up already, or the sidebar beside it, where one more
   *  Play/Pause would take the cycle back to the page
   *  (docs/bugs/2026-11-15-e2e-subtitles-remove-replay.md). Play/Pause is pressed only while
   *  Play Video is not on screen, at most twice: page, then toolbar. */
  const offer = (text: string) => text.includes('[toolbar.pageOffer]');
  const playVideo = async () => {
    for (let press = 0; press < 2 && !offer(String((await act({ t: 'ui' })).text ?? '')); press++) {
      await act({ t: 'key', key: 'playpause' }, offer);
    }
    await act({ t: 'press', id: 'toolbar.pageOffer' });
    return watcher.until((s) => (s.media as Media | null)?.native === true, 15000);
  };
  /** The player paused after a seek to `seconds`, and the second it stopped on. The phone's seek
   *  has no tolerance (docs/bugs/2026-11-10-phone-seek-keyframe.md): with AVPlayer's default it
   *  landed on the key frame before (8.3 s for 10.3 s in the test video, a key frame every 250
   *  frames); the check in it catches that. The cue checks read the second it reports. */
  const pauseAt = async (seconds: number): Promise<number | null> => {
    await watcher.until((s) => (s.media as Media | null)?.playing === true, 8000);
    watcher.send({ t: 'media', op: 'seek', to: seconds });
    watcher.send({ t: 'media', op: 'toggle' });
    const paused = await watcher.until((s) => (s.media as Media | null)?.playing === false, 5000);
    await new Promise((done) => setTimeout(done, 1000));
    const time = (paused && media()?.time) || 0;
    // Paused right after the seek: the playhead is where the seek put it, a few frames on at most.
    check('a seek from the phone lands where it asked, not on the key frame before',
      time >= seconds - 0.1 && time < seconds + 1, `asked ${seconds} s, at ${time.toFixed(2)} s`);
    return time >= 2 && time <= 28 ? Math.floor(time) : null;
  };
  /** Clicks a control of the Media tab once the panel shows it: the panel draws the card's
   *  controls a moment after the state that brings them, and a click before that threw and ended
   *  the run. False when it never shows. */
  const click = async (id: string) => {
    await page.until(`document.getElementById('${id}')`, 5000);
    return page.run(`const control = document.getElementById('${id}'); control?.click(); return !!control;`);
  };

  // The TV closes a socket after 45 s without a message, and the watcher sends no keepalive.
  watcher.close();
  watcher.state = null;
  await watcher.open();
  await watcher.until(() => true);
  watcher.send({ t: 'open', text: onTV, newTab: true });
  const opened = await watcher.until((s) => s.page?.url === onTV && !!s.media, 15000);
  await page.run("[...document.querySelectorAll('[role=tab]')].find((tab) => tab.querySelector('.lucide-circle-play')).click(); return true;");
  const card = await page.until("document.querySelector('#subtitles input[type=file]')", 5000);
  check('Media shows Add Subtitles while the TV\'s page has a video', !!opened && card !== null,
    opened ? '' : 'the test server\'s /subtitle-file did not load or has no video');
  if (!opened || card === null) return;

  const sample = [...new TextEncoder().encode(subrip((n) => `<i>Cue ${n}</i>`))];
  const early = await send('e2e-sample.srt', sample);
  check('in the site\'s own player a file is refused, and the phone says to use the TV\'s player',
    early.phase === 'failed' && early.code === 'subtitles-no-player', JSON.stringify(early));

  const playing = await playVideo();
  check('Play Video opens the native player, and the phone sees it', !!playing);
  if (!playing) return;
  const added = await send('e2e-sample.srt', sample);
  const shown = await watcher.until((s) => (s.media as Media | null)?.subtitle?.on === true, 8000);
  const subtitle = (shown?.media as Media | null)?.subtitle;
  check('a SubRip file from the phone becomes the player\'s track, shown at once, with its name and 30 cues',
    added.phase === 'added' && subtitle?.cues === 30 && subtitle.name === 'e2e-sample.srt' && subtitle.delay === 0,
    JSON.stringify({ added, subtitle }));
  const second = await pauseAt(10.3);
  if (second === null) return check('the player pauses near 10 s for the cue checks', false, JSON.stringify(media()));
  const cue = (n: number) => `Cue ${n}`;
  const atSecond = await lineBecomes(cue(second));
  check('paused, the TV shows the cue of the second it stopped on, its italics gone', atSecond === cue(second),
    `line "${atSecond}", time ${media()?.time}`);

  await click('subLater');
  await watcher.until((s) => (s.media as Media | null)?.subtitle?.delay === 0.5, 5000);
  await click('subLater');
  const later = await watcher.until((s) => (s.media as Media | null)?.subtitle?.delay === 1, 5000);
  const delayed = await lineBecomes(cue(second - 1));
  const label = await page.run("return document.getElementById('subDelay')?.textContent || '';");
  check('Later twice from the phone moves the delay to +1.0 s: the TV shows the cue due a second earlier',
    !!later && delayed === cue(second - 1) && /\+1[.,]0/.test(label), `line "${delayed}", button "${label}"`);
  await click('subDelay');
  const reset = await watcher.until((s) => (s.media as Media | null)?.subtitle?.delay === 0, 5000);
  check('a tap on the delay resets it to 0, and the cue is back on its second',
    !!reset && (await lineBecomes(cue(second))) === cue(second));

  await click('subShow');
  const off = await watcher.until((s) => (s.media as Media | null)?.subtitle?.on === false, 5000);
  const hidden = await lineBecomes('');
  await click('subShow');
  const on = await watcher.until((s) => (s.media as Media | null)?.subtitle?.on === true, 5000);
  check('Show off hides the line on the TV, and on shows it again',
    !!off && hidden === '' && !!on && (await lineBecomes(cue(second))) === cue(second), `line while off "${hidden}"`);

  const turkish = windows1254(subrip((n) => `Şişli ${n} ığdır İğne`));
  const replaced = await send('e2e-1254.srt', turkish);
  const renamed = await watcher.until((s) => (s.media as Media | null)?.subtitle?.name === 'e2e-1254.srt', 8000);
  const want = `Şişli ${second} ığdır İğne`;
  const turkishLine = await lineBecomes(want);
  check('a Windows-1254 file replaces it and shows its Turkish letters right',
    replaced.phase === 'added' && !!renamed && turkishLine === want, `line "${turkishLine}"`);

  watcher.send({ t: 'btn', b: 'back' });
  await watcher.until((s) => !(s.media as Media | null)?.native, 8000);
  const again = await playVideo();
  const back = again ? await watcher.until((s) => (s.media as Media | null)?.subtitle?.name === 'e2e-1254.srt', 8000) : null;
  check('closed and played again, the video brings the phone\'s file back, shown', !!back
    && (back.media as Media | null)?.subtitle?.on === true, JSON.stringify(media()?.subtitle));

  await click('subRemove');
  const removed = await watcher.until((s) => (s.media as Media | null)?.native === true && !(s.media as Media | null)?.subtitle, 5000);
  watcher.send({ t: 'btn', b: 'back' });
  await watcher.until((s) => !(s.media as Media | null)?.native, 8000);
  const third = await playVideo();
  // A file that came back would show a moment after the player opens, and no answer says none came
  // (docs/bugs/2026-11-21-e2e-refusal-checks-pass-under-load.md).
  const waited = await fixedWait(1500, 'no answer says the player has no file');
  check('Remove takes the file out of the player and the store: played again, the video has none',
    !!removed && !!third && !media()?.subtitle, `${JSON.stringify(media()?.subtitle)}; ${waited}`);
  watcher.send({ t: 'btn', b: 'back' });
  await watcher.until((s) => !(s.media as Media | null)?.native, 8000);
  const tab = (watcher.state as State | null)?.tabs?.find((t) => t.active)?.id;
  if (tab) watcher.send({ t: 'tab', op: 'close', id: tab });
}
