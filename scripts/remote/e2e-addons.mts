// Add-ons on the phone's end-to-end checks (docs/remote.md, Add-ons on the phone), run by
// e2e-secure.mts over the secure transport after Settings (checkSettings). The page is the phone;
// the watcher reads the TV's list back (`addons` with `op: list`) and, with agent access, starts
// Hide an Element on the TV. The local test server (scripts/test-server.py, started here on a free
// port) serves the script and /addons, a page that puts in its title, which the TV's state carries,
// which version of the script ran, its CSS box's colour and whether the element to hide shows (and
// reports the same to the server's log, `/beacon?addons=…`). Beacons are not what the checks read:
// in the simulator one sent the moment a style changed reached the server more than 10 s later.
//
// It installs WB Phone Sample from its test-server address; the sheet's Install is the TV's alone
// (docs/bugs/2026-11-15-phone-approves-own-addons.md: a paired phone approved its own add-ons), so
// the checks see that the phone neither lists nor presses it, that its commands answer `busy`
// meanwhile, and press it with the simulator's keyboard (`axe`, the Siri Remote's keys). It turns
// the script off and on; edits its code, which opens the TV's sheet too, and sees the new code run
// after Save Changes there; saves an edit that adds a @connect host and cancels the sheet it opens
// on the TV; sets the site's CSS and sees it at once; hides the element on the TV (This Site > Hide
// an Element through agent access, the alert's Hide from the phone's list of the TV's controls) and
// unhides it from the panel; then puts everything back. Panel rows are found by ids and data
// attributes, the TV's controls by their identifiers.

import { execFileSync, spawn, type ChildProcess } from 'node:child_process';
import { writeFileSync } from 'node:fs';
import { createServer, type AddressInfo } from 'node:net';
import { join } from 'node:path';
import { recordScreens, type Message } from './channel.mts';
import type { LibraryPage, LibraryWatcher } from './e2e-library.mts';
import { click as panelClick, typeInto as panelType } from './e2e-panel.mts';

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

/** Site CSS that loads an address is refused with its own notice, and the CSS saved before it
 *  stays (docs/bugs/2026-12-03-site-css-loads-addresses.md): a paired phone could make every visit
 *  to a site, private tabs too, tell an address's owner. Each step is proved by the TV's answer to
 *  it, in order: a control save, each refusal, then the list. In the quick tier: no page needed. */
export async function checkSiteCSSRefusal({ watcher, check }: {
  watcher: LibraryWatcher; check: (name: string, ok: boolean, detail?: string | number) => void;
}): Promise<void> {
  const site = 'css-refusal.example';
  const control = '#wb-e2e { color: rgb(1, 2, 3) }';
  const save = async (css: string): Promise<string | null> => {
    const answer = watcher.next((m: Message) => m.t === 'notice', 8000);
    watcher.send({ t: 'addons', op: 'css', site, css });
    return ((await answer)?.code ?? null) as string | null;
  };
  const stored = async (): Promise<string | null> => {
    const answer = watcher.next((m: Message) => m.t === 'addons' && m.op === 'list', 8000);
    watcher.send({ t: 'addons', op: 'list' });
    const sites = ((await answer)?.sites ?? []) as Site[];
    return sites.find((entry) => entry.site === site)?.css ?? null;
  };
  const saved = await save(control);
  check('site CSS that loads nothing is saved (the control)', saved === 'site-css-saved', saved ?? 'no answer');
  for (const css of [
    'html { background: url(https://tracker.example/seen) }',
    '@import "https://tracker.example/x.css"; p { color: red }',
  ]) {
    const code = await save(css);
    check(`site CSS that loads an address is refused: ${css}`, code === 'site-css-loads', code ?? 'no answer');
  }
  const kept = await stored();
  check('the refused saves left the CSS saved before them', kept === control, JSON.stringify(kept));
  const removed = await save('');
  check('the control CSS is removed again', removed === 'site-css-removed', removed ?? 'no answer');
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
  /** Loads the page until it shows `token`, three times at most: right after the TV's sheet
   *  closed, the TV can still refuse the reload as `busy`, and the page keeps the old load. */
  const loadUntil = async (token: string) => {
    for (let i = 0; i < 3; i++) {
      await load();
      if (await shows(token, 5000)) return true;
      await sleep(1000);
    }
    return false;
  };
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
  const click = (selector: string) => panelClick(page, selector);
  const typeInto = (selector: string, text: string) => panelType(page, selector, text);
  const confirm = async () => {
    await page.until("$live('[role=alertdialog] .btn.danger')", 5000);
    await click('[role=alertdialog] .btn.danger');
    await page.until("!$live('[role=alertdialog]')", 3000);
  };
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
  /** The TV's own remote: Up, Down and Select as the simulator's keyboard keys. */
  const axe = (key: string) => execFileSync('axe', ['key', key, '--udid', sim], { stdio: 'ignore' });
  /** Presses the sheet's `id` on the TV with its remote: Down (`down`) or Up until it has focus,
   *  then Select. The sheet opens with focus on its first button, Install. */
  const remote = async (id: string, down: boolean) => {
    // The sheet's buttons appear once it has read the script, and focus lands on one of them
    // (Cancel); a key sent before that moves focus off the buttons, into the rows below.
    await agent({ t: 'ui' }, (text) => /focus: \[tvOnly\.installSheet\./.test(text));
    for (let i = 0; i < 6; i++) {
      if ((await readUI()).includes(`focus: [${id}]`)) {
        axe('40');
        return true;
      }
      axe(down ? '81' : '82');
      await sleep(400);
    }
    return false;
  };
  const readUI = async () => {
    const answer = watcher.next((m: Message) => m.t === 'ui', 8000);
    watcher.send({ t: 'ui' });
    return String((await answer)?.text ?? '');
  };
  /** Waits until the TV's sheet has gone from the screen: while it closes, the TV still refuses
   *  the phones' commands (`busy`), a reload of the test page included. */
  const sheetGone = () => agent({ t: 'ui' }, (text) => !text.includes('[tvOnly.installSheet.'));
  /** What a paired phone can do about the TV's sheet: list its buttons, press them (`ctl`, Select,
   *  agent access). Every one must fail while the sheet stays up. The phone reads nothing else
   *  meanwhile: every command but agent access answers `busy`. No list the TV sent since the phone
   *  asked for the sheet (`asked`) names the sheet's buttons, and none sent since agent access saw
   *  it up names any control: each list sent counts, not only the last, since the one that named
   *  Install was there for a moment (docs/bugs/2026-12-04-phone-screen-list-shows-tv-only-sheet.md). */
  const phoneCannotAnswer = async (asked: number) => {
    const up = await agent({ t: 'ui' }, (text) => text.includes('[tvOnly.installSheet.install]'));
    const upAt = Date.now();
    const busy = watcher.next((m: Message) => m.t === 'notice' && m.code === 'busy', 3000);
    watcher.send({ t: 'btn', b: 'select' });
    const refusedSelect = !!(await busy);
    const pressed = watcher.next((m: Message) => m.t === 'ui', 8000);
    watcher.send({ t: 'press', id: 'tvOnly.installSheet.install' });
    const answer = await pressed;
    const refusedPress = typeof answer?.error === 'string' && !answer.result;
    const stillOpen = await agent({ t: 'ui' }, (text) => text.includes('[tvOnly.installSheet.install]'));
    const named = screens.withControlsSince(asked).filter((screen) => screen.labels.some((label) => sheetLabels.includes(label)));
    const meanwhile = screens.withControlsSince(upAt);
    const listed = named.length > 0 || meanwhile.length > 0;
    const lists = [...new Set([...named, ...meanwhile])].map((screen) => screen.labels.slice(0, 5).join('/'));
    return { ok: up && !listed && refusedSelect && refusedPress && stillOpen,
      detail: `listed ${listed}${listed ? ` (${lists.join('; ')})` : ''}, Select refused ${refusedSelect}, `
        + `agent press refused ${refusedPress}, sheet up ${stillOpen}` };
  };
  const sheetLabels = ['Install', 'Save Changes', 'Cancel'];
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

  const screens = recordScreens(watcher);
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

    // Install from a pasted address: the TV shows its sheet and the panel says the TV waits. Only
    // the TV's remote answers it.
    await typeInto('#addOnAddress', `${origin}/addons/phone.user.js`);
    const installAsked = Date.now();
    await click('#addOnInstall');
    const waiting = await page.until("$live('#addOnStatus[data-phase=open]')", 10000);
    const shown = await agent({ t: 'ui' }, (text) => text.includes('[tvOnly.installSheet.install]'));
    const guard = await phoneCannotAnswer(installAsked);
    check('Install from an address opens the TV\'s install sheet, and the panel says the TV waits',
      waiting !== null && shown);
    check('a paired phone neither lists the sheet\'s buttons nor presses them: Select answers busy, agent access is refused',
      guard.ok, guard.detail);
    const pressedInstall = await remote('tvOnly.installSheet.install', false);
    const installed = await page.until("$live('#addOnStatus[data-phase=closed]')", 10000);
    const afterInstall = await until(list, (l) => !!ours(l));
    const script = ours(afterInstall);
    check('Install, pressed with the TV\'s remote, installs it, and the panel says so',
      pressedInstall && installed !== null && !!script && script.on && !script.edited, JSON.stringify(script));
    await click('#addOnStatusClose');
    if (!script) return;
    await sheetGone();
    check('it runs on the test page from the next load', await loadUntil('script=v1'), title());

    // Off and on.
    await page.until(`$live('[data-script="${script.id}"]')`, 5000);
    await click(`[data-script="${script.id}"]`);
    await page.until("$live('[data-toggle=addOnOn] input')", 5000);
    await click('[data-toggle=addOnOn] input');
    const off = await until(list, (l) => ours(l)?.on === false);
    await load();
    check('Off from the phone turns it off on the TV, and the page runs it no more',
      ours(off)?.on === false && await shows('script=none'), title());
    // The switch shows the TV's list: a click before the panel has the new list would send the
    // value the TV already has.
    const panelOff = await page.until("!$live('[data-toggle=addOnOn] input').checked", 8000);
    await click('[data-toggle=addOnOn] input');
    const on = await until(list, (l) => ours(l)?.on === true);
    check('On turns it back on', ours(on)?.on === true && await loadUntil('script=v1'),
      `${JSON.stringify(ours(on))}; the panel showed it off ${panelOff !== null}; ${title()}`);

    // An edit that changes only the code opens the TV's sheet too: no new code runs before the TV
    // says Save Changes. Then it is marked edited.
    await click('#addOnEdit');
    await page.until("$live('#addOnCode') && $live('#addOnCode').value.includes('WB Phone Sample')", 8000);
    const code = String(await page.run("return $live('#addOnCode').value;"));
    const lines = await page.run("return $live('#addOnLines').textContent;");
    await typeInto('#addOnCode', code.replace("var wbPhoneMark = 'v1'", "var wbPhoneMark = 'v2'"));
    const editAsked = Date.now();
    await click('#addOnSave');
    const editAsks = await page.until("$live('#addOnStatus[data-phase=open]')", 10000);
    const editGuard = await phoneCannotAnswer(editAsked);
    check('Edit Code loads the code with its line count; Save of a code-only edit opens the TV\'s sheet, which the phone cannot answer',
      editAsks !== null && editGuard.ok && /\d/.test(String(lines)), `${lines}; ${editGuard.detail}`);
    const pressedSave = await remote('tvOnly.installSheet.install', false);
    const saved = await page.until("$live('#addOnStatus[data-phase=closed]')", 10000);
    const editedList = await until(list, (l) => ours(l)?.edited === true);
    check('Save Changes with the TV\'s remote saves it, marked edited',
      pressedSave && saved !== null && ours(editedList)?.edited === true);
    await sheetGone();
    check('the edited code runs on the test page from the next load', await loadUntil('script=v2'), title());
    // Adding a host it may reach goes to the sheet as well; Cancel there changes nothing.
    const withHost = code.replace("var wbPhoneMark = 'v1'", "var wbPhoneMark = 'v3'")
      .replace('// @grant        none', '// @grant        none\n// @connect      api.example');
    await click('#addOnStatusClose');
    await typeInto('#addOnCode', withHost);
    await click('#addOnSave');
    const asks = await page.until("$live('#addOnStatus[data-phase=open]')", 10000);
    const pressedCancel = await remote('tvOnly.installSheet.cancel', true);
    const cancelled = await page.until("$live('#addOnStatus[data-phase=closed]')", 10000);
    await sheetGone();
    check('Save with a new @connect host opens the TV\'s sheet; Cancel there keeps the code as it was',
      asks !== null && pressedCancel && cancelled !== null && await loadUntil('script=v2'),
      `asked ${asks !== null}, Cancel pressed ${pressedCancel}, closed ${cancelled !== null}; ${title()}`);
    await click('#addOnStatusClose');

    // Site CSS, applied to the open page at once.
    await toRoot();
    await page.until("$live('#addOnSiteCSS') && !$live('#addOnSiteCSS').disabled", 5000);
    await click('#addOnSiteCSS');
    await page.until("$live('#addOnCSS')", 5000);
    const css = '#css-box { color: rgb(0, 128, 0) !important; }';
    await typeInto('#addOnCSS', css);
    await click('#addOnCSSSave');
    const savedAt = Date.now();
    // Opened again at once, before the TV lists the site, the page starts from the CSS just saved
    // (docs/bugs/2026-12-18-phone-edit-sends-stale-bookmark.md).
    await toRoot();
    await page.until("$live('#addOnSiteCSS') && !$live('#addOnSiteCSS').disabled", 5000);
    await click('#addOnSiteCSS');
    await page.until("$live('#addOnCSS')", 5000);
    const reopened = await page.run("return $live('#addOnCSS').value;");
    check('the site\'s CSS page opened again right after Save shows the CSS just saved', reopened === css, String(reopened));
    const site = await until(list, (l) => l.sites.some((s) => s.css.includes('css-box')));
    const green = await shows('css=rgb(0,128,0)');
    check('CSS for the TV\'s site, saved on the phone, changes the open page at once, without a reload',
      site.sites.some((s) => s.site === 'localhost') && green,
      `${JSON.stringify(site.sites.map((s) => s.site))}, the page showed it ${Date.now() - savedAt} ms after Save`);

    // Hide an Element on the TV, then Unhide from the phone. Website Settings is reached through
    // the page menu, which hangs from the toolbar Play/Pause raises (design stage 6a): agent access
    // sees only what is on screen.
    await agent({ t: 'key', key: 'playpause' }, (text) => text.includes('[toolbar.pageMenu]'));
    await agent({ t: 'press', id: 'toolbar.pageMenu' }, (text) => text.includes('[page.siteSettings]'));
    await agent({ t: 'press', id: 'page.siteSettings' }, (text) => text.includes('[site.hideElement]'));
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
    // The alert's Hide, pressed from the phone's list of the TV's controls (`ctl`), as the
    // panel's Pointer tab does (docs/bugs/2026-11-10-phone-alert-buttons-do-nothing.md).
    const hide = () => (watcher.state?.screen?.sections ?? []).flatMap((s) => s.controls).findIndex((c) => c.l === 'Hide');
    const listedHide = await watcher.until(() => hide() >= 0, 5000);
    const screenID = watcher.state?.screen?.id;
    if (listedHide && screenID !== undefined) watcher.send({ t: 'ctl', id: screenID, i: hide() });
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
    screens.stop();
    await clean().catch(() => {});
    await page.run("$live('#librarySheet')?.closest('[role=dialog]')?.querySelector('.sheet-head button[aria-label]:last-child')?.click(); return true;")
      .catch(() => {});
    server.kill();
  }
}
