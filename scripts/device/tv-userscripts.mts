// The 30 popular userscripts of docs/userscript-compat.md on the TV (`mise run tv-check -- --userscripts`).
// Each is installed from Greasy Fork as a viewer does it, opens the page it is for once, is judged by what it
// left in the page and in the app's log, and is deleted. Opt-in: it takes about 15 minutes and loads
// other people's sites.

import { b64url, sleep, type Message } from '../remote/channel.mts';
import { randomBytes } from 'node:crypto';
import { scriptErrors, scriptLines, userscriptProbes, verdictOf, type Level, type Probe } from './tv-check-logic.mts';
import { Skip, type Check, type TV } from './tv-link.mts';

interface Userscript {
  id: number;
  name: string;
  /** What it did in the simulator, which the TV must not fall behind: works; partly (it runs, and the page
   *  lacks what it acts on, or a part of it does not work here); no (nothing it can act on). */
  expected: Level;
  /** Its page; one that starts with a slash is the test server's. */
  page: string;
  /** What to read in the page's world, as the properties of an object literal (`q(s)` counts elements). */
  reads?: string;
  /** Its effect shows. */
  works?(page: Record<string, any>, log: string[]): unknown;
  /** It is known to have run. Without this, a run that logs no error is all there is to see; a script that
   *  grants nothing logs none, because the page's world holds no way to the app. */
  ran?(page: Record<string, any>, log: string[]): unknown;
  /** What the page does before it is read: statements. */
  first?: string;
  /** The pointer goes on the first of these elements before the page is read. */
  hover?: string;
  /** Run Among the Page's Scripts is turned on, without which the page does not show its effect. */
  amongPageScripts?: boolean;
}

// A video with sponsored segments, and a Short.
const WATCH = 'https://www.youtube.com/watch?v=0e3GPea1Tyg';
const SHORT = 'https://www.youtube.com/shorts/Cpu37OcZkDs';
const answered = (log: string[], host: string) => log.some((line) => line.includes(` ${host} answered 200`));

const userscripts: Userscript[] = [
  { id: 14178, name: 'AC-baidu', expected: 'works', page: 'https://www.bing.com/search?q=apple+tv',
    reads: `styles: q('.AC-CSSAutoInsertBase'), columns: getComputedStyle(document.querySelector('#b_results')).gridTemplateColumns`,
    works: (p) => String(p.columns).split(' ').length === 2, ran: (p) => p.styles > 0 },
  { id: 28497, name: 'Remove web limits', expected: 'works', page: '/reader', reads: `mark: q('#rwl-iqxin')`, works: (p) => p.mark },
  { id: 381682, name: 'h5player', expected: 'partly', page: 'https://www.w3schools.com/html/html5_video.asp',
    reads: `shadow: typeof Element.prototype._attachShadow, listener: typeof HTMLMediaElement.prototype._rawAddEventListener_`,
    ran: (p) => p.shadow === 'function' && p.listener === 'function' },
  // It ends itself with an error in this site's frames, on purpose.
  { id: 30545, name: 'HTML5 video tool', expected: 'partly', page: 'https://v.qq.com/',
    ran: (_, log) => scriptErrors(log).every((line) => line.includes('Process the main page only')) },
  { id: 372673, name: 'Timer speed-up', expected: 'works', page: '/reader', reads: `control: q('._th-container')`, works: (p) => p.control },
  { id: 412245, name: 'Github Enhancement', expected: 'works', page: 'https://github.com/mozilla/pdf.js',
    reads: `style: q('#XIU2-Github')`, works: (p) => p.style },
  { id: 419215, name: 'AutoPager', expected: 'works', page: 'https://gitea.com/explore/repos',
    reads: `button: q('[id^=Autopage_number]')`, works: (p) => p.button },
  { id: 438684, name: 'Pagetual', expected: 'works', page: 'https://news.ycombinator.com/',
    reads: `marks: q('[class*=pagetual],[id*=pagetual]')`, works: (p) => p.marks },
  { id: 431691, name: 'Bypass All Shortlinks', expected: 'partly', page: '/reader' },
  { id: 4881, name: 'AdsBypasser', expected: 'works', page: 'https://adsbypasser.github.io/configure.html', amongPageScripts: true,
    reads: `inputs: q('input, select'), text: document.body.innerText.slice(0, 80)`, works: (p) => p.inputs > 0 },
  { id: 24204, name: 'Picviewer CE+', expected: 'works', page: 'https://en.wikipedia.org/wiki/Mount_Fuji', hover: '.infobox img',
    reads: `bar: q('#pv-float-bar-container')`, works: (p) => p.bar },
  { id: 445274, name: 'SearchJumper', expected: 'works', page: 'https://www.bing.com/search?q=apple+tv',
    reads: `bar: q('#search-jumper, #search-jumper-root, .search-jumper-searchBar, [class*=search-jumper]')`, works: (p) => p.bar },
  { id: 406540, name: 'Undiscord', expected: 'partly', page: 'https://discord.com/login', reads: `button: q('#undicord-btn'), panel: q('#undiscord')`,
    works: (p) => p.button, ran: (p) => p.panel },
  { id: 4870, name: 'Maximize Video', expected: 'works', page: 'https://www.w3schools.com/html/html5_video.asp', hover: 'video',
    reads: `button: (e => e ? getComputedStyle(e).visibility : 'none')(document.getElementById('playerControlBtn'))`,
    works: (p) => p.button === 'visible', ran: (p) => p.button !== 'none' },
  { id: 426377, name: 'Dark Mode', expected: 'works', page: '/reader', reads: `style: q('#XIU2DarkMode')`, works: (p) => p.style },
  { id: 19993, name: 'RU AdList JS Fixes', expected: 'works', page: '/reader', amongPageScripts: true,
    reads: `videojs: typeof Object.getOwnPropertyDescriptor(window, 'videojs')?.get`, works: (p) => p.videojs === 'function' },
  { id: 436115, name: 'Return YouTube Dislike', expected: 'no', page: WATCH, reads: `bar: q('#return-youtube-dislike-bar-container')`, works: (p) => p.bar,
    ran: () => false },
  { id: 459541, name: 'youtube-adb', expected: 'partly', page: WATCH, reads: `style: q('#removeADHTMLElement')`, ran: (p) => p.style },
  // It writes HTML as a string before it hooks anything, which YouTube's Trusted Types refuse in the page's world.
  { id: 519077, name: 'Simple YouTube Age Restriction Bypass', expected: 'no', page: WATCH,
    reads: `hook: typeof Object.getOwnPropertyDescriptor(Object.prototype, 'playerResponse')?.set`, ran: (p) => p.hook === 'function' },
  { id: 560869, name: 'SponsorBlock Lite', expected: 'partly', page: WATCH, reads: `bar: q('#sb-lite-previewbar')`,
    works: (p) => p.bar, ran: (_, log) => answered(log, 'sponsor.ajay.app') },
  { id: 453320, name: 'Simple Sponsor Skipper', expected: 'works', page: WATCH, works: (_, log) => answered(log, 'sponsor.ajay.app') },
  { id: 431573, name: 'YouTube CPU Tamer', expected: 'no', page: WATCH, reads: `flag: typeof window.nzsxclvflluv`, works: (p) => p.flag === 'boolean',
    ran: () => false },
  { id: 9165, name: 'Auto Close YouTube Ads', expected: 'partly', page: WATCH },
  { id: 38182, name: 'Hide youtube google ad', expected: 'no', page: WATCH,
    reads: `style: [...document.querySelectorAll('style')].filter(s => s.textContent.includes('ytd-companion-slot-renderer')).length`,
    works: (p) => p.style, ran: () => false },
  { id: 439993, name: 'Youtube shorts redirect', expected: 'works', page: SHORT, works: (p) => p.u.includes('/watch?v=') },
  { id: 537017, name: 'YouTube +', expected: 'partly', page: WATCH, reads: `settings: q('.yp-settings-button'), styles: q('#youtube-plus-styles')`,
    ran: (p, log) => p.settings || p.styles || answered(log, 'returnyoutubedislikeapi.com') },
  { id: 943, name: 'YouTube Center', expected: 'no', page: WATCH },
  { id: 23329, name: 'Disable YouTube 60 FPS', expected: 'no', page: WATCH,
    reads: `patched: !/native code/.test(document.createElement('video').canPlayType.toString())`, works: (p) => p.patched, ran: () => false },
  { id: 397070, name: 'Anti-AdBlocker Fuckoff', expected: 'works', page: '/reader',
    first: `var w=document.createElement('div');w.id='wall';w.style.cssText='position:fixed;inset:0;z-index:9999;background:#fff';`
      + `w.innerHTML='<div>Please disable your AdBlock to go on</div>';document.body.appendChild(w)`,
    reads: `wall: (e => e ? getComputedStyle(e).display : 'gone')(document.getElementById('wall'))`, works: (p) => p.wall === 'none' || p.wall === 'gone', ran: () => false },
  { id: 34613, name: 'YouTube Ultimate Downloader', expected: 'works', page: WATCH, reads: `button: q('.punisher-main')`, works: (p) => p.button },
];

interface Installed { id: string; name: string; version: string; builtin: boolean }
const isList = (m: Message) => m.t === 'addons' && m.op === 'list';
/** The scripts a person installed in the open profile, as the phone is told them. */
const installed = async (tv: TV): Promise<Installed[]> =>
  ((await tv.ask({ t: 'addons', op: 'list' }, 15_000, isList)).scripts as Installed[]).filter((script) => !script.builtin);

/** Installs the script. Only the remote answers the sheet; its focus is on Cancel, below Install. */
async function install(tv: TV, script: Userscript): Promise<Installed> {
  const request = b64url(new Uint8Array(randomBytes(9)));
  const sheet = (open: boolean) => (m: Message) => m.t === 'addons' && m.op === 'sheet' && m.id === request && m.open === open;
  const url = `https://update.greasyfork.org/scripts/${script.id}/script.user.js`;
  await tv.ask({ t: 'addons', op: 'install', id: request, url }, 15_000, sheet(true));
  const ready = await tv.screenWhen((all) => all.some((e) => /^tvOnly\.installSheet\.(install|close)$/.test(e.id ?? '')), 60_000);
  if (!ready.some((e) => e.id === 'tvOnly.installSheet.install')) {
    const why = ready.filter((e) => !e.id && e.label).map((e) => e.label).join(' ').slice(0, 200);
    await tv.closePanel();
    throw new Skip(`not installed: ${why}`);
  }
  await tv.remote('key:up,key:select');
  for (const end = Date.now() + 30_000; Date.now() < end; await sleep(1000)) {
    const [found] = await installed(tv);
    if (!found) continue;
    // While the sheet is up the app takes no address.
    await tv.screenWhen((all) => !all.some((e) => e.id?.startsWith('tvOnly.')));
    await sleep(1000);
    return found;
  }
  throw new Error('Install did not install it');
}

/** Turns Run Among the Page's Scripts on in the script's settings. The install sheet has the switch too, but
 *  below rows that take the focus one by one. Only the remote may press it. */
async function runAmongPageScripts(tv: TV, script: Installed): Promise<void> {
  await tv.ask({ t: 'key', key: 'playpause', settle: 1 });
  for (const id of ['toolbar.sidebar', 'sidebar.settings', 'settings.page.general', 'settings.userscripts']) { await tv.press(id); await sleep(1000); }
  const row = (await tv.screenWhen((all) => all.some((e) => e.label.startsWith(script.name)))).find((e) => e.label.startsWith(script.name));
  if (!row) throw new Error('its row in Settings is not on screen');
  await tv.press(row.label, 'label');
  const on = (e?: { id?: string }) => e?.id === 'tvOnly.userscript.pageWorld';
  await tv.screenWhen((all) => all.some(on) && all.some((e) => e.focused));
  await sleep(1000);
  for (let press = 0; press < 4 && !on(await tv.focus()); press++) await tv.remote('key:down,wait:0.5');
  if (!on(await tv.focus())) throw new Error('the focus did not reach Run Among the Page\'s Scripts');
  await tv.remote('key:select');
  await sleep(1000);
  if (!(await tv.screen()).find(on)?.line.includes('= "1"')) throw new Error('Run Among the Page\'s Scripts did not turn on');
  await tv.closePanel();
}

/** The page's own answer to the probe: what `reads` gives, and the address it is on. */
function probeOf(script: Userscript): string {
  const read = `(function(){var q=function(s){return document.querySelectorAll(s).length};return JSON.stringify({u:location.href,${script.reads ?? ''}})})`;
  if (!script.hover && !script.first) return `${read}()`;
  // First the page's own act, and where the element is, as parts of the page's width and height; then, in
  // the title, what is there nine seconds later.
  const where = script.hover ? `var e=document.querySelector(${JSON.stringify(script.hover)});if(!e)return JSON.stringify(a);`
    + `e.scrollIntoView({block:'center'});var r=e.getBoundingClientRect();a.x=(r.left+r.width/2)/innerWidth;a.y=(r.top+r.height/2)/innerHeight;` : '';
  return `(function(){var a={u:location.href};${where}${script.first ?? ''};setTimeout(function(){document.title='WB '+${read}()},9000);`
    + `return JSON.stringify(a)})()`;
}

async function check(script: Userscript, tv: TV, pages: string): Promise<string> {
  const twice = script.hover !== undefined || script.first !== undefined;
  // Only with `-WBTestPrivate` the log says which server answered a script.
  await tv.launch('7ec4ec00', ['-settings.restoreTabs', 'NO', '-AppleLanguages', '(en)', '-WBTestPrivate', 'YES', '-WBPageProbe', probeOf(script),
    '-WBPageProbeDelay', twice ? '5' : '15']);
  for (const left of await installed(tv)) tv.send({ t: 'addons', op: 'delete', kind: 'script', id: left.id });
  // The tab's web view is made, and muted, on a page that is silent anyway.
  tv.send({ t: 'open', text: `${pages}/find` });
  if (!await tv.until((s) => s.page?.title === 'Find on Page', 20_000)) throw new Error('the test page did not open');
  const muted = (log: string[]) => log.some((line) => line.includes('Mute flag: muted a tab')) && !log.some((line) => line.includes('no page mute'));
  if (!muted(await tv.log())) throw new Error('the page is not muted, so nothing was opened');

  const record = await install(tv, script);
  const said = record.version;
  try {
    if (script.amongPageScripts) await runAmongPageScripts(tv, record);
    const address = script.page.startsWith('/') ? pages + script.page : script.page;
    tv.send({ t: 'open', text: address });
    if (!await tv.until((s) => s.page && !s.page.url.endsWith('/find'), 30_000)) throw new Skip(`${said}: the page did not open`);
    let probes: Probe[] = [];
    let log: string[] = [];
    let alerts = 0;
    for (const start = Date.now(); Date.now() < start + 60_000; await sleep(1000)) {
      // AutoPager opens with an alert, and nothing in the page goes on under one. Asking also keeps the
      // connection: the app closes one that is silent for 45 s.
      if ((await tv.screen()).some((e) => e.id === 'alert.ok')) { await tv.press('alert.ok'); alerts++; }
      if (Date.now() < start + (twice ? 6000 : 16_000)) continue;
      log = await tv.log();
      // The first answer is for the test page's load, whichever page is there by then.
      probes = userscriptProbes(log).slice(1);
      if (probes.length > 0) break;
    }
    let page = probes.at(-1);
    if (!page) throw new Error(`${said}: the page did not finish loading, so it was not read; ${scriptLines(log).join('; ')}`);
    if (twice) {
      if (script.hover && page.x === undefined) throw new Skip(`${said}: the page has nothing to hover`);
      if (script.hover) await tv.point(page.x * 1920, page.y * 1080);
      const titled = await tv.until((s) => s.page?.title.startsWith('WB {'), 15_000);
      if (!titled) throw new Error(`${said}: the page did not answer the second time`);
      page = JSON.parse(titled.page!.title.slice(3)) as Probe;
      log = await tv.log();
    }
    const errors = scriptErrors(log);
    const level: Level = script.works?.(page, log) ? 'works'
      : (script.ran ? script.ran(page, log) : errors.length === 0) ? 'partly' : 'no';
    const seen = `${said}: ${level}; ${JSON.stringify(page)}; ${[...(alerts ? [`${alerts} alert answered`] : []), ...scriptLines(log).slice(0, 6)].join('; ') || 'nothing logged'}`;
    if (!verdictOf(level, script.expected)) throw new Error(`${seen}; in the simulator: ${script.expected}`);
    return seen;
  } finally {
    tv.send({ t: 'addons', op: 'delete', kind: 'script', id: record.id });
    if ((await installed(tv)).length > 0) throw new Error(`${said}: it was not deleted`);
  }
}

export const userscriptChecks: Check[] = userscripts.map((script) => (
  { name: `userscript ${script.id}: ${script.name}`, run: (tv, pages) => check(script, tv, pages) }));
