// Add-ons on the phone's end-to-end checks (docs/remote.md, Add-ons on the phone), run by
// e2e-secure.mts over the secure transport after Settings (checkSettings). The page is the phone;
// the watcher reads the TV's list back (`addons` with `op: list`) and, with agent access, starts
// Hide an Element on the TV. The local test server (scripts/test-server.py, started here on a free
// port) serves the script and /addons, a page that puts in its title, which the TV's state carries,
// which version of the script ran, its CSS box's colour and whether the element to hide shows (and
// reports the same to the server's log, `/beacon?addons=…`). Beacons are not what the checks read:
// in the simulator one sent the moment a style changed reached the server more than 10 s later.
//
// It installs WB Phone Sample from its test-server address, confirmed with the sheet's own Install
// from the panel's list of the TV's buttons; turns it off and on; edits its code (saved without the
// sheet) and sees the new code run; saves an edit that adds a @connect host and cancels the sheet it
// opens; sets the site's CSS and sees it at once; hides the element on the TV (This Site > Hide an
// Element through agent access, the alert's Hide with the remote's keys through `axe`) and
// unhides it from the panel; then puts everything back. Panel rows are found by ids and data attributes; the TV's
// own button is found by its word, Install, as the sheet in the simulator's English names it.

import { execFileSync, spawn, type ChildProcess } from 'node:child_process';
import { writeFileSync } from 'node:fs';
import { createServer, type AddressInfo } from 'node:net';
import { join } from 'node:path';
import type { Message } from './channel.mts';
import type { LibraryPage, LibraryWatcher } from './e2e-library.mts';

interface Script { id: string; name: string; on: boolean; edited: boolean }
interface Site { site: string; css: string; hidden: { id: string; sel: string }[] }
interface List { scripts: Script[]; sites: Site[] }

const sleep = (ms: number) => new Promise((done) => setTimeout(done, ms));

async function freePort(): Promise<number> {
  return new Promise((done) => {
    const server = createServer();
    server.listen(0, '127.0.0.1', () => {
      const port = (server.address() as AddressInfo).port;
      server.close(() => done(port));
    });
  });
}

export async function checkAddOns({ page, watcher, check, root, work, sim }: {
  page: LibraryPage; watcher: LibraryWatcher; root: string; work: string; sim: string;
  check: (name: string, ok: boolean, detail?: string | number) => void;
}): Promise<void> {
  // The test server, its log in a file the checks read.
  const port = await freePort();
  const log = join(work, `addons-test-server-${port}.log`);
  writeFileSync(log, '');
  const server: ChildProcess = spawn('/usr/bin/python3', ['-I', join(root, 'scripts/test-server.py'), '--port', String(port),
    '--https-port', '0'], { stdio: ['ignore', 'pipe', 'pipe'] });
  // Each request is a line on its standard output: `GET /beacon?addons=script-v1 -> 204 …`.
  for (const stream of [server.stdout, server.stderr]) stream?.on('data', (chunk) => writeFileSync(log, chunk, { flag: 'a' }));
  const origin = `http://localhost:${port}`;
  for (let i = 0; i < 100; i++) {
    if (await fetch(`${origin}/addons`).then((r) => r.ok, () => false)) break;
    await sleep(200);
  }
  // The page puts what it sees in its title (`Add-ons <load> script=… css=… hidden=…`), which the
  // TV's state carries; the server's log has the same as beacons, for a person reading it.
  const title = () => watcher.state?.page?.title ?? '';
  const loadOf = (text: string) => /^Add-ons (\d+) /.exec(text)?.[1] ?? null;
  /** Waits until the page on the TV shows `token` (`script=v1`, `css=rgb(0,128,0)`). */
  const shows = async (token: string, ms = 10000) => !!(await watcher.until(() => title().includes(token), ms));
  const tvPage = `${origin}/addons`;
  /** Loads /addons again in the tab on screen and waits for the new document's first report. */
  const load = async () => {
    const before = loadOf(title());
    watcher.send({ t: 'open', text: tvPage, newTab: false });
    await watcher.until((s) => s.page?.url === tvPage && !!loadOf(title()) && loadOf(title()) !== before, 10000);
  };
  const list = async (): Promise<List> => {
    const answer = watcher.next((m: Message) => m.t === 'addons' && m.op === 'list', 8000);
    watcher.send({ t: 'addons', op: 'list' });
    return ((await answer) ?? { scripts: [], sites: [] }) as unknown as List;
  };
  const until = async <T,>(get: () => Promise<T>, test: (value: T) => boolean): Promise<T> => {
    let value = await get();
    for (let i = 0; i < 40 && !test(value); i++) {
      await sleep(200);
      value = await get();
    }
    return value;
  };
  const ours = (l: List) => l.scripts.find((script) => script.name === 'WB Phone Sample');
  const click = (selector: string) => page.run(`$live(${JSON.stringify(selector)}).click(); return true;`);
  const typeInto = (selector: string, text: string) => page.run(`const el = $live(${JSON.stringify(selector)});
    const proto = el instanceof HTMLTextAreaElement ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
    Object.getOwnPropertyDescriptor(proto, 'value').set.call(el, ${JSON.stringify(text)});
    el.dispatchEvent(new Event('input', { bubbles: true })); await new Promise((done) => setTimeout(done, 100)); return true;`);
  const confirm = async () => {
    await page.until("$live('[role=alertdialog] .btn.danger')", 5000);
    await click('[role=alertdialog] .btn.danger');
    await page.until("!$live('[role=alertdialog]')", 3000);
  };
  /** Presses the TV's sheet button named `word` in the panel's list of the TV's buttons. */
  const pressOnTV = (word: string) => page.run(`const button = [...document.querySelectorAll('#addOnScreen .ctl')]
    .find((b) => b.querySelector('.label')?.textContent.trim() === ${JSON.stringify(word)});
    if (!button) return false; button.click(); return true;`);
  const agent = async (request: Record<string, unknown>, ready: (text: string) => boolean) => {
    const ask = async (message: Record<string, unknown>) => {
      const answer = watcher.next((m: Message) => m.t === 'ui', 8000);
      watcher.send(message);
      return String((await answer)?.text ?? '');
    };
    let text = await ask({ ...request, settle: 0 });
    for (const start = Date.now(); !ready(text) && Date.now() - start < 8000; await sleep(150)) text = await ask({ t: 'ui' });
    return ready(text);
  };
  const toRoot = async () => {
    if (await page.run("return !!$live('#librarySheetBack') && !$live('#libraryRoot');")) {
      await click('#librarySheetBack');
      await page.until("$live('#libraryRoot') || $live('#addOnAddress')", 3000);
    }
  };

  /** What a run that stopped early left on the TV: the script, the site's CSS and hidden elements. */
  const clean = async () => {
    const left = await list();
    const script = ours(left);
    if (script) watcher.send({ t: 'addons', op: 'delete', kind: 'script', id: script.id });
    const site = left.sites.find((entry) => entry.site === 'localhost');
    if (site?.css) watcher.send({ t: 'addons', op: 'css', site: 'localhost', css: '' });
    if (site?.hidden.length) watcher.send({ t: 'addons', op: 'unhide', site: 'localhost', all: true });
    await until(list, (l) => !ours(l) && !l.sites.some((entry) => entry.site === 'localhost'));
  };

  try {
    await clean();
    await page.run("window.$live = (s) => [...document.querySelectorAll(s)].find((e) => !e.closest('[data-exiting]')) || null; return true;");
    await load();
    // Tabs > Library > Add-ons.
    await page.run("[...document.querySelectorAll('[role=tab]')].find((tab) => tab.querySelector('.lucide-layers')).click(); return true;");
    await page.until("$live('#libraryButton')", 5000);
    await click('#libraryButton');
    await page.until("$live('#libraryRoot [data-page=addons]')", 5000);
    await click('#libraryRoot [data-page=addons]');
    const opened = await page.until("$live('#addOnAddress') && $live('#addOnScripts')", 5000);
    check('Tabs > Library > Add-ons lists the userscripts, with the address field and Choose a File',
      opened !== null && (await page.run("return !!$live('#addOnPick') && !!$live('#addOnNew');")) === true);

    // Install from a pasted address: the TV shows its sheet, the panel says so and lists its buttons.
    await typeInto('#addOnAddress', `${origin}/addons/phone.user.js`);
    await click('#addOnInstall');
    const waiting = await page.until("$live('#addOnStatus[data-phase=open]') && $live('#addOnScreen .ctl')", 10000);
    const words = await page.run("return [...document.querySelectorAll('#addOnScreen .ctl .label')].map((l) => l.textContent.trim());");
    check('Install from an address opens the TV\'s install sheet; the panel says the TV waits and lists the sheet\'s buttons',
      waiting !== null && Array.isArray(words) && words.includes('Install') && !ours(await list()), JSON.stringify(words));
    await pressOnTV('Install');
    const installed = await page.until("$live('#addOnStatus[data-phase=closed]')", 10000);
    const afterInstall = await until(list, (l) => !!ours(l));
    const script = ours(afterInstall);
    check('Install, pressed from the phone\'s list of the TV\'s buttons, installs it on the TV, and the panel says so',
      installed !== null && !!script && script.on && !script.edited, JSON.stringify(script));
    await click('#addOnStatusClose');
    if (!script) return;
    await load();
    check('it runs on the test page from the next load', await shows('script=v1'), title());

    // Off and on.
    await page.until(`$live('[data-script="${script.id}"]')`, 5000);
    await click(`[data-script="${script.id}"]`);
    await page.until("$live('[data-toggle=addOnOn] input')", 5000);
    await click('[data-toggle=addOnOn] input');
    const off = await until(list, (l) => ours(l)?.on === false);
    await load();
    check('Off from the phone turns it off on the TV, and the page runs it no more',
      ours(off)?.on === false && await shows('script=none'), title());
    await click('[data-toggle=addOnOn] input');
    await until(list, (l) => ours(l)?.on === true);
    await load();
    check('On turns it back on', await shows('script=v1'), title());

    // An edit that changes only the code is saved without the sheet, and marked edited.
    await click('#addOnEdit');
    await page.until("$live('#addOnCode') && $live('#addOnCode').value.includes('WB Phone Sample')", 8000);
    const code = String(await page.run("return $live('#addOnCode').value;"));
    const lines = await page.run("return $live('#addOnLines').textContent;");
    await typeInto('#addOnCode', code.replace("var wbPhoneMark = 'v1'", "var wbPhoneMark = 'v2'"));
    await click('#addOnSave');
    const saved = await page.until("$live('#addOnStatus[data-phase=saved]')", 10000);
    const editedList = await until(list, (l) => ours(l)?.edited === true);
    check('Edit Code loads the code with its line count; Save without a permission change saves it directly, marked edited',
      saved !== null && ours(editedList)?.edited === true && /\d/.test(String(lines)), String(lines));
    await load();
    check('the edited code runs on the test page from the next load', await shows('script=v2'), title());
    // Adding a host it may reach goes to the sheet; Cancel there changes nothing.
    const withHost = code.replace("var wbPhoneMark = 'v1'", "var wbPhoneMark = 'v3'")
      .replace('// @grant        none', '// @grant        none\n// @connect      api.example');
    await click('#addOnStatusClose');
    await typeInto('#addOnCode', withHost);
    await click('#addOnSave');
    const asks = await page.until("$live('#addOnStatus[data-phase=open]') && $live('#addOnScreen .ctl')", 10000);
    await pressOnTV('Cancel');
    const cancelled = await page.until("$live('#addOnStatus[data-phase=closed]')", 10000);
    await load();
    check('Save with a new @connect host opens the TV\'s sheet; Cancel there keeps the code as it was',
      asks !== null && cancelled !== null && await shows('script=v2'), title());
    await click('#addOnStatusClose');

    // Site CSS, applied to the open page at once.
    await toRoot();
    await page.until("$live('#addOnSiteCSS') && !$live('#addOnSiteCSS').disabled", 5000);
    await click('#addOnSiteCSS');
    await page.until("$live('#addOnCSS')", 5000);
    await typeInto('#addOnCSS', '#css-box { color: rgb(0, 128, 0) !important; }');
    await click('#addOnCSSSave');
    const savedAt = Date.now();
    const site = await until(list, (l) => l.sites.some((s) => s.css.includes('css-box')));
    const green = await shows('css=rgb(0,128,0)');
    check('CSS for the TV\'s site, saved on the phone, changes the open page at once, without a reload',
      site.sites.some((s) => s.site === 'localhost') && green,
      `${JSON.stringify(site.sites.map((s) => s.site))}, the page showed it ${Date.now() - savedAt} ms after Save`);

    // Hide an Element on the TV, then Unhide from the phone.
    await agent({ t: 'key', key: 'playpause' }, (text) => text.includes('[menu.siteSettings]'));
    await agent({ t: 'press', id: 'menu.siteSettings' }, (text) => text.includes('[site.hideElement]'));
    await agent({ t: 'press', id: 'site.hideElement' }, (text) => !text.includes('[site.hideElement]'));
    // The picker outlines what is under the pointer once the pointer moves; a click then asks.
    let asked = false;
    for (let tries = 0; tries < 3 && !asked; tries++) {
      await sleep(800);
      watcher.send({ t: 'm', dx: tries % 2 ? -6 : 6, dy: 4 });
      await sleep(400);
      watcher.send({ t: 'c' });
      asked = await agent({ t: 'ui' }, (text) => /Hide This Element/.test(text));
    }
    // The alert's Hide. The phone's screen list lists it, but `accessibilityActivate` does not run a
    // UIKit alert action (docs/testing.md), so the remote's keys press it, as e2e.mts does for
    // Delete Profile: arrows until focus is on Hide, then Select.
    const axe = (key: string) => execFileSync('axe', ['key', key, '--udid', sim], { stdio: 'ignore' });
    const onHide = (text: string) => /^focus: .*"Hide" @/m.test(text);
    let focus = '';
    const read = async () => {
      const answer = watcher.next((m: Message) => m.t === 'ui', 8000);
      watcher.send({ t: 'ui' });
      focus = String((await answer)?.text ?? '');
    };
    await read();
    for (const key of ['80', '82', '79', '81', '80', '82']) {
      if (onHide(focus)) break;
      axe(key);
      await sleep(400);
      await read();
    }
    for (let i = 0; i < 3 && /Hide This Element/.test(focus); i++) {
      axe('40');
      await sleep(600);
      await read();
    }
    const hidden = await shows('hidden=true');
    const withHidden = await until(list, (l) => (l.sites.find((s) => s.site === 'localhost')?.hidden.length ?? 0) > 0);
    const rule = withHidden.sites.find((s) => s.site === 'localhost')?.hidden[0];
    check('an element hidden on the TV is listed under its site on the phone', asked && hidden && !!rule,
      `${JSON.stringify(rule)}; ${title()}`);
    if (rule) {
      await page.until(`$live('[data-hidden="${rule.id}"] [data-action=unhide]')`, 5000);
      const unhiddenAt = Date.now();
      await click(`[data-hidden="${rule.id}"] [data-action=unhide]`);
      const gone = await until(list, (l) => !l.sites.find((s) => s.site === 'localhost')?.hidden.length);
      check('Unhide shows it again on the open page at once, and the rule is gone',
        !gone.sites.find((s) => s.site === 'localhost')?.hidden.length && await shows('hidden=false'),
        `${Date.now() - unhiddenAt} ms; ${title()}`);
    }

    // Put everything back: the CSS, then the script, after its question.
    await typeInto('#addOnCSS', '');
    await click('#addOnCSSSave');
    const noCSS = await until(list, (l) => !l.sites.some((s) => s.site === 'localhost'));
    await toRoot();
    await page.until(`$live('[data-script="${script.id}"]')`, 5000);
    await click(`[data-script="${script.id}"]`);
    await page.until("$live('#addOnDelete')", 5000);
    await click('#addOnDelete');
    await confirm();
    const deleted = await until(list, (l) => !ours(l));
    check('Delete, after its question, removes the script from the TV; the site\'s CSS is gone too',
      !ours(deleted) && !noCSS.sites.some((s) => s.site === 'localhost'));
  } finally {
    await clean().catch(() => {});
    await page.run("$live('#librarySheet')?.closest('[role=dialog]')?.querySelector('.sheet-head button[aria-label]:last-child')?.click(); return true;")
      .catch(() => {});
    server.kill();
  }
}
