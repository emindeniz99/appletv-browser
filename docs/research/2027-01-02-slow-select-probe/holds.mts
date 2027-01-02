// What a Select held for a while does on each kind of control of the app, in an Apple TV simulator with
// the app installed. Prints a table: "acted", "menu" (the control's held menu opened) or "IGNORED".
//   bun docs/research/2027-01-02-slow-select-probe/holds.mts <udid> [-v] [--only <text>] [hold seconds ...]
// Needs the test server on port 8260 (python3 scripts/test-server.py --port 8260).

import { SimTV } from '../../../scripts/device/tv-sim.mts';
import type { Element } from '../../../scripts/device/tv-check-logic.mts';
import { sleep } from '../../../scripts/remote/channel.mts';
import { press } from '../../../scripts/sim/press.mts';

const args = process.argv.slice(2);
const only = args.includes('--only') ? args.splice(args.indexOf('--only'), 2)[1]! : '';
const verbose = args.includes('-v') && !!args.splice(args.indexOf('-v'), 1);
const [udid, ...given] = args;
const holds = given.length ? given.map(Number) : [0.1, 0.4, 0.6, 1.0];
const pages = 'http://127.0.0.1:8260';
const tv = new SimTV(udid!);
const base = ['-AppleLanguages', '(en)', '-settings.restoreTabs', 'NO', '-settings.startupTab', 'startPage',
  '-WBTestWebApp', `${pages}/link-actions`];

const byID = (id: string) => (e: Element) => e.id === id;
const go = async (...ids: string[]) => { for (const id of ids) { await tv.press(id); await sleep(900); } };
const open = async (path: string) => { tv.send({ t: 'open', text: pages + path }); await sleep(3000); };
const arrows = async (key: string, on: (e: Element) => boolean) => {
  for (let n = 0; n < 14; n++) {
    const focus = await tv.focus();
    if (focus && on(focus)) return;
    await tv.remote(`key:${key}`);
    await sleep(400);
  }
  throw new Error(`the focus is on ${(await tv.focus())?.line}`);
};
const general = () => go('toolbar.sidebar', 'sidebar.settings', 'settings.page.general');
const toolbar = async () => { await open('/link-actions'); await tv.remote('key:play_pause'); await sleep(1200); };
const sidebar = async () => { await toolbar(); await tv.remote('key:play_pause'); await sleep(1500); };
const resetThisSite = async () => {
  await toolbar(); await tv.press('toolbar.pageMenu'); await sleep(1500);
  await arrows('down', byID('page.siteSettings')); await tv.remote('key:select'); await sleep(1500);
  await tv.focusOn(byID('site.reset.destructive'));
};

/** Brings up the screen with the focus on the control. */
const controls: [string, () => Promise<void>][] = [
  ['Settings, row of a page', async () => { await go('toolbar.sidebar', 'sidebar.settings'); await tv.focusOn(byID('settings.page.privacy')); }],
  ['Settings, choice row', async () => { await general(); await tv.focusOn(byID('settings.appLanguage')); }],
  ['Settings, choice in its list', async () => { await general(); await tv.focusOn(byID('settings.appLanguage')); await tv.remote('key:select'); await sleep(1500); await tv.remote('key:down'); await sleep(600); }],
  ['Settings, switch', async () => { await go('toolbar.sidebar', 'sidebar.settings', 'settings.page.privacy'); await tv.focusOn(byID('settings.globalPrivacyControl')); }],
  ['Settings, button', async () => { await go('toolbar.sidebar', 'sidebar.settings', 'settings.page.privacy'); await tv.focusOn(byID('settings.clearHistory.destructive')); }],
  ['Toolbar, button without a menu (sidebar)', async () => { await toolbar(); await arrows('left', byID('toolbar.sidebar')); }],
  ['Toolbar, button with a menu (All Tabs)', async () => { await toolbar(); await arrows('right', byID('toolbar.allTabs')); }],
  ['Sidebar, row without a menu (Settings)', async () => { await sidebar(); await arrows('down', byID('sidebar.settings')); }],
  ['Sidebar, New Tab', async () => { await sidebar(); await arrows('up', byID('sidebar.newTab')); }],
  ['Sidebar, tab row (menu)', sidebar],
  ['Start page, search field', async () => { await sleep(1500); await arrows('up', (e) => e.id === 'start.search' || /search/i.test(e.line)); }],
  ['Start page, tile (menu)', async () => { await sleep(1500); await arrows('down', (e) => e.id !== 'start.search' && !/search/i.test(e.line)); }],
  ['Page menu, row', async () => { await toolbar(); await tv.press('toolbar.pageMenu'); await sleep(1500); await arrows('down', byID('page.siteSettings')); }],
  ['Website Settings, row', resetThisSite],
  ['Its question, a button', async () => { await resetThisSite(); await tv.remote('key:select'); await sleep(1500); }],
  ['Search screen, row', async () => { await toolbar(); await tv.press('toolbar.address'); await sleep(2500); await tv.remote('keys:actions'); await sleep(2500); await arrows('down', (e) => (e.id ?? '').startsWith('search.')); }],
  ['All Tabs, card (menu)', async () => { await toolbar(); await tv.press('toolbar.allTabs'); await sleep(1500); }],
  ['All Tabs, New Tab', async () => { await toolbar(); await tv.press('toolbar.allTabs'); await sleep(1500); await arrows('up', (e) => (e.id ?? '') === 'tabs.newTab' || e.label === 'New Tab'); }],
  ['A page, its button', async () => { await open('/redirects?kind=click'); }],
  ['A page, its link', async () => { await open('/link-actions'); }],
  ['A page\'s alert', async () => { await open('/dialogs?auto=1'); }],
];

const look = async () => {
  const all = await tv.screen();
  return { all, text: JSON.stringify([all.map((e) => e.line.replace(/@.*$/, '')), all.find((e) => e.focused)?.line, await tv.pageLine()]) };
};

for (const [name, reach] of controls.filter(([name]) => name.includes(only))) {
  const row: string[] = [];
  let on = '';
  for (const hold of holds) {
    try {
      await tv.launch('7ec4ec00', base);
      await sleep(1500);
      await reach();
      const before = await look();
      on = (await tv.focus())?.line.replace(/@.*$/, '') ?? 'nothing';
      press(udid!, '40', hold);
      await sleep(2200);
      let after = await look();
      // Nothing is listed for a moment while a screen changes, too.
      if (after.all.length === 0) { await sleep(2500); after = await look(); }
      // Agent access lists nothing while a held menu is open.
      const menu = after.all.length === 0 && before.all.length > 0;
      row.push(`${hold}: ${after.text === before.text ? 'IGNORED' : menu ? 'menu' : 'acted'}`);
      if (verbose) console.log(after.text);
    } catch (error) { row.push(`${hold}: ? ${(error as Error).message}`); }
  }
  console.log(`${name} [${on}] | ${row.join(' | ')}`);
}
process.exit(0);
