#!/usr/bin/env bun
// Checks the browser on a real Apple TV by itself: PASS, FAIL or SKIP per check and an exit status,
// with nobody looking at pictures (docs/testing.md#the-apple-tv-check).
//
//   WB_ATV_UDID=<udid> WB_ATV_IP=<tv-ip> mise run tv-check [-- --only <text>]
//   mise run tv-check -- --sim <simulator udid> [--only <text>]     in a simulator (tv-sim.mts), to write a check
//   mise run tv-check -- --userscripts [--only <text>]     the popular userscripts instead (tv-userscripts.mts)
//
// It reads the app's screen as text over agent access, presses the remote's real buttons through
// pyatv, and reads pictures with Vision where there is no text. It installs nothing: it checks the build
// that is on the TV against this checkout's.
//
// It works in a profile of its own, silent, and only on a TV nobody uses: it takes the appletv lock and
// stops when somebody holds it or the TV is awake. At the end, after a failure and after Ctrl-C too, it
// deletes that profile, puts the one that was in use back, ends the app (so no later use of it is muted
// or open to agents) and puts the TV to sleep if it slept. A run that was killed is cleaned up by the next.
//
// A new check is one more entry in `checks`: start with `tv.launch`, say what must hold with `expect`,
// `skip` when something outside the app is missing, and return what it saw.
//
// Exit status: 0 every check passed, 1 one failed or the TV was not put back, 2 nothing ran,
// 3 none failed but one was skipped.
// Environment: WB_ATV_UDID, WB_ATV_IP, and WB_ATV_CREDS as for scripts/touch/atv.py; DEVLOCK_TOKEN when
// you hold the appletv lock already.

import { spawn, spawnSync, type ChildProcess } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:net';
import { homedir, loadavg } from 'node:os';
import { dirname, join } from 'node:path';
import { b64url, sleep, type State } from '../remote/channel.mts';
import {
  bridgeFaults, buildOf, exitStatus, hasPrivateTabs, isUnused, keyboardEnter, leftovers, plain, plan, type Defaults, type Element, type Result,
} from './tv-check-logic.mts';
import { addressToward, Skip, TV, WrongProfile, type Check } from './tv-link.mts';
import { SimTV } from './tv-sim.mts';
import { userscriptChecks } from './tv-userscripts.mts';

const repo = join(dirname(new URL(import.meta.url).pathname), '..', '..');
/** The check's own profile, which `-WBProfile` makes as "Test 7ec4ec00". */
const OWN = '7ec4ec00';
/** The profile the owner had in use, until the TV is put back, and the run that wrote it: what a killed
 *  run leaves for the next. */
const note = (sim?: string) => join(homedir(), 'Library/Caches/appletv-browser', sim ? `tv-check-${sim}.json` : 'tv-check.json');
/** What the bridge check is known to miss on the current tvOS, as its log line names it. */
const KNOWN_BRIDGE_FAULTS: string[] = [];
/** What the app is built from: a build of another commit is this checkout's when none of it differs. */
const APP_SOURCES = ['Browser', 'TopShelf', 'Packages', 'Vendor', 'Config', 'Browser.xcodeproj'];

const skip = (why: string): never => { throw new Skip(why); };
const fail = (why: string): never => { throw new Error(why); };
function expect(holds: unknown, otherwise: string): asserts holds { if (!holds) throw new Error(otherwise); }

// ---- the checks --------------------------------------------------------------------------------

const fresh = ['-settings.restoreTabs', 'NO'];
const english = [...fresh, '-AppleLanguages', '(en)'];
const has = (id: string) => (elements: Element[]) => elements.some((e) => e.id === id);

async function open(tv: TV, address: string, title: string): Promise<void> {
  tv.send({ t: 'open', text: address });
  const state = await tv.until((s) => s.page?.title === title, 20_000);
  expect(state, `the page's title is "${tv.state?.page?.title ?? ''}", not "${title}" (a Mac that waits for an answer `
    + `about incoming connections to Python looks like this too, and so does a busy one: its load is ${loadavg()[0]!.toFixed(0)})`);
}

async function openSettings(tv: TV, page: string): Promise<void> {
  await tv.press('toolbar.sidebar');
  await tv.press('sidebar.settings');
  await tv.press(`settings.page.${page}`);
  await sleep(1000);
}

/** What the test server was told by its pages. */
const told = async (pages: string, path: string): Promise<any> => (await fetch(pages + path)).json();

/** The sidebar over a page, as the remote opens it: Play/Pause for the toolbar, and again. */
async function openSidebar(tv: TV): Promise<Element[]> {
  await tv.remote('key:play_pause');
  expect(has('toolbar.address')(await tv.screenWhen(has('toolbar.address'))), 'Play/Pause did not raise the toolbar');
  await tv.remote('key:play_pause');
  const elements = await tv.screenWhen((all) => all.some((e) => e.focused && e.id === 'sidebar.tab'));
  expect(elements.some((e) => e.focused && e.id === 'sidebar.tab'), 'the sidebar did not open on a tab');
  return elements;
}

/** /fixed-bar, drawn. The title comes before the picture, and a click right behind it was lost now and then
 *  after a cold start (simulator, 2027-01-02); nobody clicks what is not on the screen yet. */
async function openFixedBar(tv: TV, pages: string): Promise<void> {
  await open(tv, `${pages}/fixed-bar`, 'Fixed bar');
  await sleep(1000);
}

async function openPageMenu(tv: TV): Promise<void> {
  await tv.remote('key:play_pause');
  await tv.press('toolbar.pageMenu');
}

/** Types into the field whose keyboard is open, and presses the keyboard's own Next or Done. */
async function typeAndEnter(tv: TV, text: string): Promise<void> {
  const enter = keyboardEnter(await tv.screenWhen(keyboardEnter)) ?? fail('the keyboard did not open');
  await tv.remote(`keys:${text}`);
  for (let press = 0; press < 6 && (await tv.focus())?.label !== enter.label; press++) await tv.remote('key:down,wait:0.3');
  expect((await tv.focus())?.label === enter.label, `the focus did not reach the keyboard's "${enter.label}"`);
  await tv.remote('key:select');
  await sleep(1000);
}

/** Leaves the native player with Back: the first press may only take its bar away. */
async function closePlayer(tv: TV): Promise<State> {
  for (let press = 0; press < 3; press++) {
    await tv.remote('key:menu');
    const closed = await tv.until((s) => s.media?.native === false, 4000);
    if (closed) return closed;
  }
  throw new Error('Back did not close the player');
}

/** The labels on the start page's shelf with this header, or none when it is not there. */
function shelf(elements: Element[], title: string): string[] {
  const start = elements.findIndex((e) => e.id === 'header' && e.label === title);
  if (start < 0) return [];
  const rest = elements.slice(start + 1);
  const end = rest.findIndex((e) => e.id === 'header');
  // Its tiles have no identifier but the first; the sidebar's rows beside it have one.
  return rest.slice(0, end < 0 ? undefined : end).filter((e) => e.line.includes('button') && (!e.id || e.id === 'start.first'))
    .map((e) => e.label);
}

const checks: Check[] = [
  {
    name: 'the app starts, one copy of it, built from this checkout',
    async run(tv) {
      await tv.launch(OWN, fresh);
      const copies = await tv.copies();
      expect(copies.length === 1, `${copies.length} copies run`);
      const build = buildOf(await tv.log());
      expect(build && !build.endsWith('-dirty'), `the build on the TV says ${build ?? 'no commit'}`);
      const git = spawnSync('git', ['-C', repo, 'diff', '--name-only', build, '--', ...APP_SOURCES], { encoding: 'utf8' });
      expect(git.status === 0, `the build on the TV is ${build}, which this checkout does not know`);
      const differing = git.stdout.split('\n').filter(Boolean);
      expect(differing.length === 0, `the build on the TV is ${build}; ${differing.length} of the app's files differ here`);
      return `build ${build}`;
    },
  },
  {
    name: 'a page loads and shows its title',
    async run(tv, pages) {
      await tv.launch(OWN, fresh);
      await open(tv, `${pages}/find`, 'Find on Page');
      const text = await tv.pageText();
      expect(!/ 0 lines/.test(text), 'nothing is drawn on the page');
      return 'Find on Page';
    },
  },
  {
    name: 'WebKit has everything the bridge asks for',
    async run(tv, pages) {
      await tv.launch(OWN, fresh);
      await open(tv, `${pages}/find`, 'Find on Page');
      const log = await tv.log();
      // The page mute goes through the bridge, so its line says that the check ran.
      expect(log.some((line) => line.includes('Mute flag: muted a tab')), 'the log does not say that a web view was made');
      const faults = bridgeFaults(log, KNOWN_BRIDGE_FAULTS);
      expect(faults.length === 0, faults.join('; '));
      return 'no class or method is missing';
    },
  },
  {
    name: 'typing a page\'s title offers its tab, and Select goes there',
    async run(tv, pages) {
      await tv.launch(OWN, english);
      const address = `${pages}/find`;
      await open(tv, address, 'Find on Page');
      tv.send({ t: 'tab', op: 'new' });
      expect(await tv.until((s) => s.tabs.length === 2 && !s.page), 'no new tab opened');
      await tv.press('toolbar.address');
      await tv.screenWhen((elements) => elements.some((e) => e.line.startsWith('field,search')));
      await sleep(1000);
      await tv.remote('keys:Find on');
      expect(has('search.switchToTab')(await tv.screenWhen(has('search.switchToTab'))), 'no Switch to Tab row');
      // Down from the keyboard goes to the row Return acts on, then to this one.
      for (let press = 0; press < 4 && (await tv.focus())?.id !== 'search.switchToTab'; press++) await tv.remote('key:down,wait:0.3');
      expect((await tv.focus())?.id === 'search.switchToTab', 'the focus did not reach Switch to Tab');
      await tv.remote('key:select');
      expect(await tv.until((s) => s.page?.title === 'Find on Page'), 'the tab did not come on screen');
      await sleep(1000);
      const tabs = tv.state!.tabs;
      const holding = tabs.filter((tab) => tab.url === address);
      expect(tabs.length === 2 && holding.length === 1 && holding[0]!.active,
        `${holding.length} of ${tabs.length} tabs hold the page`);
      return 'two tabs before and after';
    },
  },
  {
    name: 'the Favorites shelf goes and comes back with its switch',
    async run(tv) {
      await tv.launch(OWN, english);
      const title = 'Favorites';
      const shown = (elements: Element[]) => shelf(elements, title).length > 0;
      const before = shelf(await tv.screenWhen(shown), title);
      expect(before.length > 0, 'the start page shows no favorites to begin with');
      const flip = async () => {
        await openSettings(tv, 'search');
        await tv.press('settings.showFavorites');
        await tv.closePanel();
      };
      await flip();
      const without = await tv.screenWhen((elements) => has('start.first')(elements) && !shown(elements));
      expect(has('start.first')(without), 'the start page did not come back');
      expect(!shown(without), 'the shelf is there while its switch is off');
      await tv.launch(OWN, english);
      await flip();
      const after = shelf(await tv.screenWhen(shown), title);
      expect(after.join('|') === before.join('|'), `${after.length} of ${before.length} favorites came back`);
      return `${after.length} favorites`;
    },
  },
  {
    name: 'the Turkish names of five skipped segments are there and not cut off',
    async run(tv) {
      const names: Record<string, string> = {
        SelfPromo: 'Karşılıksız Tanıtım veya Kendi Reklamı', Interaction: 'Beğen ve Abone Ol Hatırlatması',
        Intro: 'Mola veya İntro', Hook: 'Merak Uyandıran Giriş veya Selamlama', Filler: 'Konudan Sapma',
      };
      await tv.launch(OWN, [...fresh, '-AppleLanguages', '(tr)', '-settings.sponsorBlock', 'YES']);
      await openSettings(tv, 'general');
      // The label is what the app means to show, the picture what it shows. The first stop has the upper
      // names in the picture, the page's end the lower ones.
      const unread = new Set(Object.keys(names));
      const pictured = new Set<string>();
      for (const row of ['sponsorBlockOutro', 'blockRedirects']) {
        await tv.focusOn((e) => e.id === `settings.${row}`);
        const elements = await tv.screen();
        const { text, bottom } = await tv.screenText('tr-TR');
        for (const [kind, name] of Object.entries(names)) {
          const element = elements.find((e) => e.id === `settings.sponsorBlock${kind}`);
          if (!element) continue;
          expect(element.label === name, `${kind} is called "${element.label}", not "${name}"`);
          // Rows fade under the page's title, which ends at 180.
          if (element.top >= 180 && element.bottom <= bottom) pictured.add(kind);
          if (plain(text).includes(plain(name))) unread.delete(kind);
        }
      }
      const cut = [...unread].filter((kind) => pictured.has(kind)).map((kind) => names[kind]);
      expect(cut.length === 0, `not whole in the picture: ${cut.join(', ')}`);
      expect(unread.size < 2, `never in the picture: ${[...unread].map((kind) => names[kind]).join(', ')}`);
      return unread.size === 0 ? 'all five read whole in the picture'
        : `four read whole in the picture, which ends above "${names[[...unread][0]!]}": that one by its label only`;
    },
  },
  {
    name: 'the focus stays on App Language after a choice',
    async run(tv) {
      // Choosing what is stored already writes nothing new: App Language is the TV's, not the profile's.
      // `-settings.appLanguage tr` holds for this launch and makes Automatic a change that takes Quit Now
      // away from under the row, which is when the focus was lost.
      if ((await tv.defaults()).appLanguage !== null) skip('App Language is not Automatic here, and the check would change it');
      await tv.launch(OWN, [...english, '-settings.appLanguage', 'tr']);
      await openSettings(tv, 'general');
      expect(has('settings.quitNow')(await tv.screen()), 'Quit Now is not there before the choice');
      await tv.focusOn((e) => e.id === 'settings.appLanguage');
      await tv.remote('key:select');
      await tv.screenWhen((elements) => elements.some((e) => e.focused && e.label === 'Türkçe'));
      await tv.focusOn((e) => e.label.startsWith('Automatic'), 'up');
      await tv.remote('key:select');
      const elements = await tv.screenWhen((all) => has('settings.appLanguage')(all) && !has('settings.quitNow')(all));
      await sleep(1000);
      const row = elements.find((e) => e.id === 'settings.appLanguage');
      expect(row && row.label.includes('Automatic'), `Automatic was not chosen: ${row?.label}`);
      const focus = await tv.focus();
      expect(focus?.id === 'settings.appLanguage', `the focus is on ${focus?.line ?? 'nothing'}`);
      return row.label;
    },
  },
  {
    name: 'a slow Select on a row of a list is a press',
    async run(tv) {
      await tv.launch(OWN, english);
      // A setting that deletes nothing, should the wrong profile ever be open.
      await openSettings(tv, 'siriRemote');
      const row = (elements: Element[]) => elements.find((e) => e.id === 'settings.cursorSpeed');
      await tv.focusOn((e) => e.id === 'settings.cursorSpeed');
      await tv.remote('key:select:hold:0.6');
      // The focus opens on the choice in use, Normal in a new profile.
      const choices = await tv.screenWhen((all) => all.some((e) => e.focused && e.label === 'Normal'), 4000);
      expect(!row(choices), 'Select held for 0.6 s did not open the list of choices');
      await tv.focusOn((e) => e.label === 'Fast', 'down');
      await tv.remote('key:select:hold:0.6');
      const after = row(await tv.screenWhen(row, 4000))?.label;
      expect(after, 'Select held for 0.6 s did not take the choice');
      expect(after.includes('Fast'), `the row says "${after}" after Fast was chosen`);
      return after;
    },
  },
  {
    name: 'a video plays in the native player, without sound',
    async run(tv, pages) {
      await tv.launch(OWN, fresh);
      await open(tv, `${pages}/video`, 'Video with subtitles');
      const log = await tv.log();
      expect(log.some((line) => line.includes('Mute flag: muted a tab')) && !log.some((line) => line.includes('no page mute')),
        'the page is not muted, so nothing was played');
      await sleep(1000);
      await tv.remote('key:play_pause:hold');
      expect(await tv.until((s) => s.media?.native && s.media.playing, 15_000), 'the native player did not start');
      expect((await tv.log()).some((line) => line.includes('Mute flag: muted the native player')), 'the player is not muted');
      await sleep(4000);
      // The app sends the position when something changes; a pause is such a change.
      tv.send({ t: 'media', op: 'toggle' });
      const paused = await tv.until((s) => s.media?.playing === false && s.media.time > 0, 8000);
      expect(paused && paused.media!.time >= 3, `after 4 s the video is at ${tv.state?.media?.time ?? 'no position'}`);
      return `at ${paused.media!.time.toFixed(1)} s of ${paused.media!.duration} s`;
    },
  },
  {
    name: 'a known tracker is blocked, and loads with blocking off for the site',
    async run(tv, pages) {
      await tv.launch(OWN, english);
      // The page's title says what came of Google Analytics' script.
      await open(tv, `${pages}/my-filters`, 'own=shown script=loaded custom=loaded ga=blocked');
      await openPageMenu(tv);
      const row = (await tv.screenWhen(has('page.toggleSiteBlocking'))).find((e) => e.id === 'page.toggleSiteBlocking');
      const count = Number(/, (\d+) blocked/.exec(row?.label ?? '')?.[1] ?? 0);
      expect(count > 0, `the page menu counts nothing blocked: ${row?.label}`);
      await tv.press('page.toggleSiteBlocking');
      await tv.closePanel();
      // Without this the first half proves nothing: a network that refuses the address looks the same.
      if (!await tv.until((s) => s.page?.title.endsWith('ga=loaded'), 20_000)) skip('the tracker does not load with blocking off either');
      return `${count} counted as blocked`;
    },
  },
  {
    name: 'page zoom lays the page out anew, and goes back',
    async run(tv, pages) {
      await tv.launch(OWN, english);
      // The title says which of its layouts the page took, and whether it fits the screen's width.
      await open(tv, `${pages}/reflow`, 'Reflow medium fits');
      const before = tv.state!.site!.zoom;
      await openPageMenu(tv);
      await tv.press('page.zoomIn');
      const larger = await tv.until((s) => s.page?.title === 'Reflow narrow fits' && s.site!.zoom > before);
      expect(larger, `after Larger the page says "${tv.state?.page?.title}" at ${tv.state?.site?.zoom}`);
      const zoom = larger.site!.zoom;
      await tv.press('page.zoomReset');
      expect(await tv.until((s) => s.page?.title === 'Reflow medium fits' && s.site!.zoom === before),
        `after the reset the page says "${tv.state?.page?.title}" at ${tv.state?.site?.zoom}`);
      return `${before * 100}%, ${zoom * 100}% and back`;
    },
  },
  {
    name: 'a page goes full screen on Select and comes back with Back',
    async run(tv, pages) {
      await tv.launch(OWN, english);
      await open(tv, `${pages}/page-fullscreen?anyclick=1`, 'Page full screen');
      expect(has('pill')(await tv.screenWhen(has('pill'))), 'the page shows without the browser\'s pill to begin with');
      await tv.highlight('Full Screen');
      await tv.remote('key:select');
      expect(await tv.until((s) => s.page?.title === 'Full screen: box'), 'the page did not go full screen');
      expect(!has('pill')(await tv.screenWhen((all) => !has('pill')(all))), 'the browser\'s pill stayed over the full screen');
      await tv.remote('key:menu');
      expect(await tv.until((s) => s.page?.title === 'Full screen: none'), 'Back did not end the full screen');
      return 'the page says so both times';
    },
  },
  {
    name: 'the sidebar opens on the current tab, and another tab\'s row goes there',
    async run(tv, pages) {
      await tv.launch(OWN, english);
      await open(tv, `${pages}/find`, 'Find on Page');
      tv.send({ t: 'open', text: `${pages}/reflow`, newTab: true });
      expect(await tv.until((s) => s.tabs.length === 2 && s.page?.title.startsWith('Reflow')), 'no second tab opened');
      await openSidebar(tv);
      expect((await tv.focus())?.label.startsWith('Reflow'), `the focus is on ${(await tv.focus())?.line}`);
      await tv.focusOn((e) => e.id === 'sidebar.tab' && e.label === 'Find on Page', 'up');
      await tv.remote('key:select');
      expect(await tv.until((s) => s.page?.title === 'Find on Page'), 'the other tab did not come on screen');
      expect(!has('sidebar.settings')(await tv.screenWhen((all) => !has('sidebar.settings')(all))), 'the sidebar stayed');
      expect((await tv.focus())?.id === 'browser.surface', `the focus is on ${(await tv.focus())?.line}, not the page`);
      return 'two tabs';
    },
  },
  {
    name: 'Find on Page finds every match and steps through them',
    async run(tv, pages) {
      await tv.launch(OWN, english);
      // Three times the word; the page says when it was scrolled, which only the last one needs.
      await open(tv, `${pages}/find-watch`, 'Find watch');
      await tv.remote('key:play_pause');
      await tv.press('toolbar.address');
      await tv.screenWhen((elements) => elements.some((e) => e.line.startsWith('field,search')));
      await sleep(1000);
      await tv.remote('keys:wbfindsecret');
      expect(has('search.find')(await tv.screenWhen(has('search.find'))), 'no Find on This Page row');
      for (let press = 0; press < 8 && (await tv.focus())?.id !== 'search.find'; press++) await tv.remote('key:down,wait:0.3');
      expect((await tv.focus())?.id === 'search.find', 'the focus did not reach Find on This Page');
      await tv.remote('key:select');
      const at = (place: string) => (elements: Element[]) => elements.some((e) => e.label === place);
      expect(at('1 of 3')(await tv.screenWhen(at('1 of 3'))), 'the find bar does not say 1 of 3');
      for (let press = 0; press < 4 && (await tv.focus())?.label !== 'Next Match'; press++) await tv.remote('key:right,wait:0.3');
      for (const place of ['2 of 3', '3 of 3']) {
        await tv.remote('key:select');
        expect(at(place)(await tv.screenWhen(at(place))), `Next Match did not go to ${place}`);
      }
      await sleep(1000);
      const reports = JSON.stringify(await told(pages, '/find-watch/state'));
      expect(reports.includes('scroll'), 'the page was not scrolled to the last match');
      await tv.remote('key:menu');
      expect(!at('3 of 3')(await tv.screenWhen((all) => !at('3 of 3')(all))), 'Back did not close the find bar');
      return 'three of three, the last far down the page';
    },
  },
  {
    name: 'a sign-in form is filled in and sent',
    async run(tv, pages) {
      // Made up: the page is the test server's own, and takes any name.
      const [user, password] = ['viewer', 'notasecret'];
      await tv.launch(OWN, english);
      await open(tv, `${pages}/signin`, 'Sign-in test');
      // Either field opens the prompt for both.
      await tv.highlight('Password');
      await tv.remote('key:select');
      const ready = (elements: Element[]) => has('pageEntry.primary')(elements) && elements.some((e) => e.focused && e.line.startsWith('field'));
      const prompt = await tv.screenWhen(ready);
      expect(ready(prompt), 'no prompt opened for the field');
      expect(prompt.some((e) => e.label === `Sign In to ${new URL(pages).hostname}`), 'the prompt does not name the page\'s site');
      // A Select while the prompt still comes in is lost.
      await sleep(1000);
      await tv.remote('key:select');
      await typeAndEnter(tv, user);
      await typeAndEnter(tv, password);
      await tv.focusOn((e) => e.id === 'pageEntry.primary');
      await tv.remote('key:select');
      let text = '';
      for (let tries = 0; tries < 5 && !text.includes(`signed in as ${user}`); tries++) {
        await sleep(2000);
        text = plain(await tv.pageText());
      }
      expect(text.includes(`signed in as ${user}`), 'the page does not say that it is signed in');
      expect(!(await tv.log()).some((line) => line.includes(password)), 'the log has the password');
      return `signed in as ${user}`;
    },
  },
  {
    name: 'the tab, its cookie and what the site stored are there after the app ended',
    async run(tv, pages) {
      // Tabs are restored here, as for a viewer. Only the second address is read at the end: the first writes.
      await tv.launch(OWN, ['-AppleLanguages', '(en)']);
      await open(tv, `${pages}/profile-data?set=kept`, 'Profile data');
      tv.send({ t: 'open', text: `${pages}/profile-data` });
      expect(await tv.until((s) => s.page?.url.endsWith('/profile-data') && s.page.title === 'Profile data'), 'the page did not open');
      await sleep(5000);
      const before = (await told(pages, '/profile-data/last')).at;
      await tv.launch(OWN, ['-AppleLanguages', '(en)']);
      expect(await tv.until((s) => s.page?.url === `${pages}/profile-data`, 20_000), 'the tab did not come back');
      let found = await told(pages, '/profile-data/last');
      for (let tries = 0; tries < 10 && found.at === before; tries++) { await sleep(1000); found = await told(pages, '/profile-data/last'); }
      expect(found.at !== before, 'the page did not load again');
      const lost = Object.entries({ cookie: 'the cookie', ls: 'localStorage', idb: 'IndexedDB' }).filter(([key]) => found[key] !== 'kept');
      expect(lost.length === 0, `gone: ${lost.map(([, name]) => name).join(', ')}`);
      return 'cookie, localStorage and IndexedDB';
    },
  },
  {
    name: 'a sign-in window answers the page that opened it, and closes',
    async run(tv, pages) {
      await tv.launch(OWN, english);
      // `other`: the window is on the server's other name, as a sign-in provider's is.
      await open(tv, `${pages}/popup-window?other=1`, 'Pop-up window');
      await tv.highlight('Sign in', 'right');
      await tv.remote('key:select');
      const kinds = async () => (await told(pages, '/popup-window/state') as Record<string, string>[]);
      const has = (all: Record<string, string>[], kind: string) => all.find((entry) => entry.kind === kind);
      for (let tries = 0; tries < 30 && !has(await kinds(), 'closed'); tries++) await sleep(500);
      const all = await kinds();
      expect(has(all, 'opened')?.returned === 'object', 'the page got no window');
      const message = has(all, 'message');
      expect(message?.data === 'signed-in' && message.fromWindow === 'true', 'the window\'s answer did not reach the page');
      expect(has(all, 'closed'), 'the page did not see the window close');
      expect(await tv.until((s) => s.tabs.length === 1 && s.page?.title === 'Pop-up window'), 'the page that opened it is not back on screen');
      return 'opened, answered, closed';
    },
  },
  {
    name: 'a private tab has no cookie of the others and leaves no history',
    async run(tv, pages) {
      await tv.launch(OWN, english);
      await open(tv, `${pages}/profile-data?set=normal`, 'Profile data');
      await openSidebar(tv);
      await tv.press('sidebar.side.private');
      await sleep(500);
      await tv.press('sidebar.newTab');
      // The phone hears nothing of a private tab, so what it shows is read from the screen's text.
      const shows = async (holds: (line: string) => boolean) => {
        for (let tries = 0; tries < 20; tries++) { if (holds(await tv.pageLine())) return true; await sleep(500); }
        return false;
      };
      expect(await shows((line) => line.includes('private')), 'no private tab opened');
      const { at } = await told(pages, '/profile-data/last');
      tv.send({ t: 'open', text: `${pages}/profile-data` });
      expect(await shows((line) => line.includes('"Profile data"') && line.includes('(private)')), 'the page did not open in the private tab');
      let found = await told(pages, '/profile-data/last');
      for (let tries = 0; tries < 10 && found.at === at; tries++) { await sleep(500); found = await told(pages, '/profile-data/last'); }
      expect(found.at !== at, 'the private tab\'s page did not run');
      expect(!found.cookie && !found.ls && !found.idb, 'the private tab has what the normal one stored');
      tv.send({ t: 'open', text: `${pages}/link-actions-target?n=secret` });
      expect(await shows((line) => line.includes('"Link target secret"')), 'the second private page did not open');
      expect(!JSON.stringify(tv.state).includes('Link target'), 'the phone was told the private page\'s title');
      await openSidebar(tv);
      await tv.press('sidebar.history');
      const rows = (await tv.screenWhen((all) => all.some((e) => e.label.startsWith('Profile data,')))).filter((e) => e.line.includes('button'));
      expect(rows.some((e) => e.label.startsWith('Profile data,')), 'History does not list the normal page');
      expect(!rows.some((e) => e.label.startsWith('Link target')), 'History lists the private page');
      const log = await tv.log();
      expect(!log.some((line) => line.includes('link-actions-target')), 'the log names the private page');
      // What keeps the next run from ending the owner's.
      expect(hasPrivateTabs(log), 'the log does not say that a private tab is open');
      return 'History has the normal page only';
    },
  },
  {
    name: 'a film pauses, seeks, shows its subtitles and plays on from Continue Watching',
    async run(tv, pages) {
      await tv.launch(OWN, english);
      await open(tv, `${pages}/video?run=${Date.now()}`, 'Video with subtitles');
      await tv.remote('key:play_pause:hold');
      expect(await tv.until((s) => s.media?.native && s.media.playing, 15_000), 'the native player did not start');
      expect((await tv.log()).some((line) => line.includes('Mute flag: muted the native player')), 'the player is not muted');
      const line = (elements: Element[]) => elements.find((e) => e.id === 'player.subtitle')?.label;
      expect(line(await tv.screenWhen(line)) === 'First subtitle line', 'the first subtitle line does not show');
      await tv.remote('key:select');
      expect(await tv.until((s) => s.media?.playing === false), 'Select did not pause it');
      tv.send({ t: 'media', op: 'seek', to: 15 });
      expect(await tv.until((s) => Math.abs((s.media?.time ?? 0) - 15) < 1), `the seek to 15 s left it at ${tv.state?.media?.time}`);
      const left = (await closePlayer(tv)).media!.time;
      expect(Math.abs(left - 15) < 1, `the page's own video is at ${left} s after the player closed at 15 s`);
      tv.send({ t: 'btn', b: 'home' });
      const shelves = await tv.screenWhen((all) => shelf(all, 'Continue Watching').length > 0);
      expect(shelf(shelves, 'Continue Watching')[0]?.startsWith('Video with subtitles'), 'Continue Watching does not have it first');
      // The shelf is the page's first, so the focus is on its first tile.
      await tv.focusOn((e) => e.id === 'start.first');
      await tv.remote('key:select');
      const again = await tv.until((s) => s.media?.native && s.media.playing, 20_000);
      expect(again, 'the film did not start again from its tile');
      expect(again.media!.time >= 14 && again.media!.time < 20, `it starts again at ${again.media!.time} s, not at 15 s`);
      return `left at ${left.toFixed(0)} s, on again at ${again.media!.time.toFixed(1)} s`;
    },
  },
  {
    name: 'after a click and a scroll, a fixed bar takes the click that is on it',
    async run(tv, pages) {
      await tv.launch(OWN, english);
      await openFixedBar(tv, pages);
      // The fault needs a click by WebKit in text, then scrolls that come in one step each. The third is the
      // one that showed it every time without the fix, and two did not (simulator, 2027-01-02).
      await tv.click(960, 800);
      expect(await tv.until((s) => s.page?.title === 'Clicked behind 1'), `the first click gave "${tv.state?.page?.title}"`);
      await sleep(1000);
      for (let scroll = 0; scroll < 3; scroll++) { tv.send({ t: 's', dx: 0, dy: 500 }); await sleep(1300); }
      await tv.click(960, 250);
      expect(await tv.until((s) => s.page?.title.startsWith('Clicked') && s.page.title.endsWith(' 2')), 'the second click reached nothing');
      expect(tv.state!.page!.title === 'Clicked bar 2', 'the click on the bar went to the page behind it');
      return 'the bar got it';
    },
  },
  {
    name: 'a page whose process ended comes back and takes a click',
    async run(tv, pages) {
      await tv.launch(OWN, english);
      await openFixedBar(tv, pages);
      await tv.click(960, 800);
      expect(await tv.until((s) => s.page?.title === 'Clicked behind 1'), `the first click gave "${tv.state?.page?.title}"; ${await tv.pageLine()}`);
      await tv.endPage();
      expect(await tv.until((s) => s.page?.title === 'Fixed bar', 20_000), 'the page did not load again');
      expect((await tv.log()).some((line) => line.includes('Web content process ended on') && line.includes('; reloading')),
        'the log does not say that the page\'s process ended');
      await sleep(1000);
      await tv.click(960, 800);
      expect(await tv.until((s) => s.page?.title === 'Clicked behind 1'), 'the page that came back did not take a click');
      return 'loaded again, and clicked';
    },
  },
  {
    name: 'a phone pairs with the code, and its Open, Menu and Back work',
    async run(tv, pages) {
      const code = new Uint8Array(randomBytes(32));
      await tv.launch(OWN, [...english, '-WBPhoneRemoteCode', b64url(code)]);
      await open(tv, `${pages}/find`, 'Find on Page');
      const phone = await tv.pair(code);
      try {
        expect(await phone.until((s) => s.page?.title === 'Find on Page'), 'the phone is not told what the TV shows');
        phone.send({ t: 'open', text: `${pages}/link-actions-target?n=phone` });
        expect(await phone.until((s) => s.page?.title === 'Link target phone', 20_000), 'its Open did not open the page');
        phone.send({ t: 'btn', b: 'menu' });
        const listed = (s: State) => s.screen?.sections.flatMap((section) => section.controls).some((control) => control.f) ?? false;
        expect(await phone.until(listed), 'its Menu did not bring the toolbar, or the phone is not sent its buttons');
        expect(has('toolbar.address')(await tv.screen()), 'the toolbar is not on the TV');
        phone.send({ t: 'btn', b: 'back' });
        expect(!has('toolbar.address')(await tv.screenWhen((all) => !has('toolbar.address')(all))), 'its Back did not lower the toolbar');
        phone.send({ t: 'btn', b: 'back' });
        expect(await phone.until((s) => s.page?.title === 'Find on Page'), 'its Back did not go back a page');
      } finally {
        phone.close();
      }
      return 'paired, opened a page and went back';
    },
  },
  {
    name: 'a passkey request does not end the app',
    async run(tv) {
      await tv.launch(OWN, fresh);
      const [pid] = await tv.copies();
      tv.send({ t: 'open', text: 'https://webauthn.io/' });
      if (!await tv.until((s) => /webauthn/i.test(s.page?.title ?? ''), 30_000)) skip('webauthn.io did not open');
      const lines = (text: string) => [...text.matchAll(/^\s*"(.*)" @(-?\d+),(-?\d+) (\d+)x(\d+)/gm)]
        .map(([, label, ...box]) => ({ label: label!, box: box.map(Number) as [number, number, number, number] }));
      let before: ReturnType<typeof lines> = [];
      for (let tries = 0; tries < 8 && !before.some((line) => line.label === 'Authenticate'); tries++) {
        await sleep(2000);
        before = lines(await tv.pageText());
      }
      // Never Register, which would make a passkey.
      const button = before.find((line) => line.label === 'Authenticate') ?? skip('webauthn.io shows no Authenticate');
      const [x, y, width, height] = button.box;
      await tv.click(x + width / 2, y + height / 2);
      // The site answers every request on the page, a refused one with the error's text.
      let answer: string | undefined;
      for (let tries = 0; tries < 6 && !answer; tries++) {
        await sleep(2000);
        const copies = await tv.copies();
        expect(copies.length === 1 && copies[0] === pid, 'the app ended');
        answer = lines(await tv.pageText()).find((line) => /\s/.test(line.label) && !before.some((old) => plain(old.label) === plain(line.label)))?.label;
      }
      expect(answer, 'the page did not change after Authenticate, so no request was seen');
      return `the site says "${answer}"`;
    },
  },
];

// ---- the run -----------------------------------------------------------------------------------

const say = (text: string) => console.log(text);
const message = (error: unknown) => (error instanceof Error ? error.message : String(error));
function refuse(why: string): never { console.error(`tv-check: ${why}`); process.exit(2); }

/** Takes the appletv lock without waiting, and returns how to give it back. */
function lock(seconds: number): () => void {
  const devlock = (...args: string[]) => spawnSync('devlock', args, { encoding: 'utf8', env: process.env });
  if (devlock('status', 'appletv').error) {
    console.error('tv-check: devlock is not installed: running without the "appletv" lock');
    return () => {};
  }
  process.env.DEVLOCK_TOKEN ||= `tv-check-${process.pid}`;
  // Somebody who holds the lock already and passes its token keeps it.
  const held = devlock('status', 'appletv').stdout.includes(`(token ${process.env.DEVLOCK_TOKEN.slice(0, 8)}`);
  const taken = devlock('acquire', 'appletv', 'tv-check: the scripted check of the browser', String(seconds));
  if (taken.status !== 0) refuse(`somebody has the TV:\n${(taken.stdout + taken.stderr).trim()}`);
  return () => { if (!held) devlock('release', 'appletv'); };
}

const alive = (pid: number): boolean => { try { process.kill(pid, 0); return true; } catch { return false; } };

async function freePort(): Promise<number> {
  const server = createServer();
  await new Promise<void>((done) => server.listen(0, done));
  const { port } = server.address() as { port: number };
  await new Promise((done) => server.close(done));
  return port;
}

/** The repository's test pages, on an address the TV reaches. The first run renders the videos. */
async function servePages(host: string): Promise<{ server: ChildProcess; pages: string }> {
  const port = await freePort();
  const server = spawn('/usr/bin/python3', [join(repo, 'scripts/test-server.py'), '--port', String(port), '--https-port', '0'],
    { stdio: 'ignore', detached: true });
  for (const end = Date.now() + 240_000; Date.now() < end && server.exitCode === null; await sleep(500)) {
    const up = await fetch(`http://127.0.0.1:${port}/find`).then((answer) => answer.ok, () => false);
    if (up) return { server, pages: `http://${await addressToward(host)}:${port}` };
  }
  server.kill();
  throw new Error('the test server did not start');
}

/** Opens the owner's profile, deletes the check's own for good, ends the app and puts a TV that slept
 *  back to sleep. What is still not as it was, or nothing. */
async function putBack(tv: TV, before: Defaults, owner: string, slept: boolean): Promise<string[]> {
  let wrong: string[] = [];
  for (let tries = 0; tries < 2; tries++) {
    try {
      await tv.wake();
      // No agent access. The flag deletes the named profile, which is not the open one, each time the app
      // comes back to the front; a phone's Delete would leave it 30 days under Recently Deleted.
      await tv.launch(owner, ['-WBTestICloudDelete', OWN], { agent: false });
      await sleep(3000);
      await tv.remote('key:home');
      await sleep(1500);
      await tv.activate();
      for (let wait = 0; wait < 8; wait++) {
        await sleep(1500);
        wrong = leftovers(before, await tv.defaults(), owner, OWN);
        if (wrong.length === 0) break;
      }
    } catch (error) {
      wrong = [message(error)];
    }
    if (wrong.length === 0) break;
  }
  // The flags of a launch last as long as its process: silent, and no question for a profile's PIN.
  for (const step of [() => tv.remote('key:home,wait:1'), () => tv.terminate(), ...(slept ? [() => tv.remote('sleep')] : [])]) {
    try { await step(); } catch (error) { wrong.push(message(error)); }
  }
  return wrong;
}

/** Keeps what the screen said and the log since the last launch, with every press the app saw: the next
 *  checks' lines push them out. Says where, and nothing when neither can be read. */
async function keep(tv: TV, name: string): Promise<string> {
  const screen = await tv.screen().then((all) => all.map((e) => e.line), (error) => [`no screen: ${message(error)}`]);
  const log = await tv.log().catch((error) => [`no log: ${message(error)}`]);
  const path = join(homedir(), 'Library/Caches/appletv-browser/tv-check-failures',
    `${new Date().toISOString().replace(/[:.]/g, '-')}-${name.replace(/[^a-z0-9]+/gi, '-').slice(0, 40)}.txt`);
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, [name, '', ...screen, '', ...log, ''].join('\n'));
  return `; kept in ${path.replace(homedir(), '~')}`;
}

async function main(): Promise<number> {
  const args = process.argv.slice(2);
  const option = (name: string): string | undefined => args.includes(name) ? args.splice(args.indexOf(name), 2)[1] : undefined;
  const [only, sim] = [option('--only'), option('--sim')];
  const userscripts = args.includes('--userscripts') && args.splice(args.indexOf('--userscripts'), 1).length > 0;
  if (args.length > 0) refuse('usage: tv-check [--userscripts] [--only <part of a check\'s name>] [--sim <simulator udid>]');
  const chosen = (userscripts ? userscriptChecks : checks).filter((check) => !only || check.name.includes(only));
  if (chosen.length === 0) refuse(`no check is named like "${only}"`);
  const { WB_ATV_UDID: udid, WB_ATV_IP: host } = process.env;
  if (!sim && (!udid || !host)) refuse('set WB_ATV_UDID and WB_ATV_IP (docs/testing.md, The Apple TV)');
  const connect = () => (sim ? new SimTV(sim) : new TV(udid!, host!));

  // A simulator has its own lock, which whoever passes its UDID holds.
  const unlock = sim ? () => {} : lock(userscripts ? 3600 : 1800);
  const tv = connect();
  const file = note(sim);
  let stopping = false;
  for (const signal of ['SIGINT', 'SIGTERM', 'SIGHUP'] as const) {
    process.on(signal, () => {
      if (!stopping) say(`\n${signal}: stopping after this step, then putting the TV back (about half a minute)`);
      stopping = tv.stopped = true;
    });
  }
  // A closed terminal or pipe must not end the cleanup.
  process.stdout.on('error', () => {});

  let server: ChildProcess | undefined;
  const results: Result[] = [];
  try {
    const left = existsSync(file) ? JSON.parse(readFileSync(file, 'utf8')) as { owner: string; pid: number } : undefined;
    // The lock lets two runs of one holder in.
    if (left && alive(left.pid)) { console.error('tv-check: another run is under way'); return 2; }
    const attention = await tv.attention();
    if (!isUnused(attention)) {
      console.error(`tv-check: the TV says ${attention}, so somebody may be using it or something plays. Run this once it sleeps or `
        + 'shows its screen saver.');
      return 2;
    }
    // The first launch ends the copy that runs, and its private tabs are nowhere else.
    if ((await tv.copies()).length > 0 && hasPrivateTabs(await tv.log())) {
      console.error('tv-check: private tabs are open in the browser on the TV, and the run would end them. Close them, or run this '
        + 'once the browser has ended.');
      return 2;
    }
    const slept = attention === 'Asleep';
    const before = await tv.defaults();
    const start = plan(before, OWN, left?.owner);
    if ('refused' in start) { console.error(`tv-check: ${start.refused}`); return 2; }
    const crashes = await tv.crashFiles();
    const pagesUp = await servePages(tv.host);
    server = pagesUp.server;

    mkdirSync(dirname(file), { recursive: true });
    writeFileSync(file, JSON.stringify({ owner: start.owner, pid: process.pid }));
    try {
      if (slept) await tv.wake();
      if (before.profiles.some((profile) => profile.id === OWN)) {
        say('an earlier run was cut off: putting the TV back first');
        const wrong = await putBack(connect(), before, start.owner, false);
        if (wrong.length > 0) throw new Error(wrong.join('; '));
      }
      let end: string | undefined;
      for (const check of chosen) {
        const began = Date.now();
        const result: Result = { name: check.name, verdict: 'PASS', detail: '' };
        try {
          if (end) throw new Skip(end);
          result.detail = await check.run(tv, pagesUp.pages);
        } catch (error) {
          if (tv.stopped) end = 'the run was stopped';
          else if (error instanceof WrongProfile) end = 'the app was in another profile';
          result.verdict = tv.stopped || error instanceof Skip ? 'SKIP' : 'FAIL';
          result.detail = tv.stopped ? end! : message(error);
          if (result.verdict === 'FAIL') result.detail += await keep(tv, check.name);
        }
        results.push(result);
        say(`${result.verdict}  ${result.name} (${result.detail}), ${Math.round((Date.now() - began) / 1000)} s`);
      }
    } catch (error) {
      results.push({ name: 'the run', verdict: 'FAIL', detail: message(error) });
      say(`FAIL  the run (${message(error)})`);
    }
    tv.disconnect();

    const report = (name: string, wrong: string[], detail: string) => {
      results.push({ name, verdict: wrong.length ? 'FAIL' : 'PASS', detail: wrong.join('; ') || detail });
      say(`${wrong.length ? 'FAIL' : 'PASS'}  ${name} (${wrong.join('; ') || detail})`);
    };
    const wrong = await putBack(connect(), before, start.owner, slept);
    if (wrong.length === 0) rmSync(file, { force: true });
    if (wrong.length > 0) wrong.push('run tv-check again: it puts the TV back first');
    report('the TV is as it was', wrong, `the profile in use is back, the check's own is gone${slept ? ', the TV sleeps' : ''}`);
    const crashed = (await connect().crashFiles()).filter((file) => !crashes.includes(file));
    report('no new crash report', crashed.length ? [...crashed, 'read them with scripts/device/crashes.sh'] : [], `${crashes.length} before and after`);
  } catch (error) {
    results.push({ name: 'the run', verdict: 'FAIL', detail: message(error) });
    say(`FAIL  the run (${message(error)})`);
  } finally {
    if (server?.pid) try { process.kill(-server.pid, 'SIGTERM'); } catch {}
    unlock();
  }
  const count = (verdict: string) => results.filter((result) => result.verdict === verdict).length;
  say(`${count('PASS')} passed, ${count('FAIL')} failed, ${count('SKIP')} SKIPPED${count('SKIP') ? ': what was skipped was not checked' : ''}`);
  return exitStatus(results);
}

process.exit(await main());
