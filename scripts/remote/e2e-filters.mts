// My Filters' end-to-end checks (docs/remote.md, My Filters on the phone; docs/engine.md, My
// Filters), run by e2e-secure.mts over the secure transport after Settings (checkSettings). The
// page is the phone: it types the rules into Library > My Filters and saves them, turns them off
// and on, and adds a list by its address. The TV then loads the test server's /my-filters page,
// whose title says what each rule did (scripts/test-server.py): a request blocked and an element
// hidden by the owner's rules, a script blocked by the list added by address, and the owner's `@@`
// exceptions undoing that list's block and a default list's block of google-analytics.com. Those
// exceptions are in another compiled list than the rules they undo, which only works because they
// also go after every group's rules (`ExceptionTail`). A `trusted-` scriptlet saved from the phone
// waits for the TV's "Allow Trusted Rules?", which only the TV's remote answers (the simulator's
// keyboard, `axe`). Everything a check adds is removed again.

import { execFileSync, spawn } from 'node:child_process';
import { createServer } from 'node:net';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { recordScreens } from './channel.mts';
import type { LibraryPage, LibraryWatcher } from './e2e-library.mts';
import { click as panelClick, defineLive } from './e2e-panel.mts';

interface Filters {
  text: string; on: boolean; status: string; failure?: { code: string; line?: number }; waiting?: number;
  lists: { id: string; url: string; fetched?: number }[];
}

const root = join(dirname(fileURLToPath(import.meta.url)), '../..');

async function freePort(): Promise<number> {
  return new Promise((resolve) => {
    const server = createServer();
    server.listen(0, '127.0.0.1', () => {
      const port = (server.address() as { port: number }).port;
      server.close(() => resolve(port));
    });
  });
}

export async function checkFilters({ page, watcher, check, sim }: {
  page: LibraryPage; watcher: LibraryWatcher; sim: string;
  check: (name: string, ok: boolean, detail?: string | number) => void;
}): Promise<void> {
  await defineLive(page);
  const port = await freePort();
  const server = spawn('/usr/bin/python3', ['-I', join(root, 'scripts/test-server.py'), '--port', String(port)], { stdio: 'ignore' });
  const base = `http://127.0.0.1:${port}`;
  try {
    for (let i = 0; i < 50; i++) {
      if (await fetch(`${base}/filters/custom.txt`).then((r) => r.ok, () => false)) break;
      await new Promise((done) => setTimeout(done, 200));
    }
    await run(base);
  } finally {
    server.kill();
  }

  async function run(base: string) {
    const read = async (): Promise<Filters | null> => {
      const answer = watcher.next((m) => m.t === 'filters' && m.op === 'get', 8000);
      watcher.send({ t: 'filters', op: 'get' });
      return (await answer) as unknown as Filters | null;
    };
    /** Polls the TV until `test` holds for its My Filters, for at most `ms`. */
    const until = async (test: (filters: Filters) => boolean, ms = 30000): Promise<Filters | null> => {
      let filters = await read();
      for (let waited = 0; waited < ms && !(filters && test(filters)); waited += 500) {
        await new Promise((done) => setTimeout(done, 500));
        filters = await read();
      }
      return filters;
    };
    let loads = 0;
    /** Opens /my-filters on the TV again and again (a compiled list reaches the next load) until
     *  its title passes `test`, for at most `ms`; the last title. */
    const load = async (test: (title: string) => boolean, ms = 90000): Promise<string> => {
      let title = '';
      const started = Date.now();
      while (Date.now() - started < ms) {
        const url = `${base}/my-filters?load=${++loads}`;
        watcher.send({ t: 'open', text: url, newTab: false });
        const state = await watcher.until((s) => s.page?.url === url && s.page.title.startsWith('own='), 15000);
        title = state?.page?.title ?? title;
        if (test(title)) return title;
        await new Promise((done) => setTimeout(done, 1500));
      }
      return title;
    };
    const click = (selector: string) => panelClick(page, selector);
    const typeRules = async (text: string) => {
      await page.run(`const box = $live('#filtersText');
        Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value').set.call(box, ${JSON.stringify(text)});
        box.dispatchEvent(new Event('input', { bubbles: true })); await new Promise((done) => setTimeout(done, 150)); return true;`);
    };
    const save = async (text: string) => {
      await typeRules(text);
      await page.until("!$live('#filtersSave').disabled", 3000);
      await click('#filtersSave');
    };

    // The page: Library > My Filters, back from wherever Settings left the sheet.
    for (let i = 0; i < 3 && await page.run("return !!$live('#librarySheetBack');"); i++) {
      await click('#librarySheetBack');
      await page.until("$live('#libraryRoot') || !$live('#librarySheetBack')", 3000);
    }
    if (!(await page.run("return !!$live('#libraryRoot');"))) {
      await page.run("[...document.querySelectorAll('[role=tab]')].find((tab) => tab.querySelector('.lucide-layers')).click(); return true;");
      await page.until("$live('#libraryButton')", 5000);
      await click('#libraryButton');
      await page.until("$live('#libraryRoot')", 5000);
    }
    await click('#libraryRoot [data-page=filters]');
    const opened = await page.until("$live('#filtersText')", 8000);
    check('Library > My Filters opens with the rules in a box that neither corrects nor capitalizes',
      opened !== null && await page.run(`const box = $live('#filtersText');
        return box.getAttribute('autocorrect') === 'off' && box.getAttribute('autocapitalize') === 'off' && box.spellcheck === false;`));
    const before = await read();
    const listed = await load((title) => title.includes('ga='), 30000);
    check('before: the default lists block google-analytics.com on the test page', listed.includes('ga=blocked'), listed);

    // The owner's rules: a hiding rule and a block.
    const rules = '! e2e\n##.wb-own-ad\n/my-filters/blocked.js';
    await save(rules);
    const converted = await until((f) => f.text === rules && f.status === 'ok');
    check('saved from the phone, the rules convert on the TV', converted?.status === 'ok', converted?.status);
    check('the page counts the lines', (await page.run("return $live('#filtersCount').dataset.lines;")) === '3');
    const applied = await load((title) => title.includes('own=hidden') && title.includes('script=blocked'));
    check('the owner\'s ##.wb-own-ad hides the element and /my-filters/blocked.js blocks the request',
      applied.includes('own=hidden') && applied.includes('script=blocked'), applied);

    // Off and on again: the rules go with the switch.
    await click('#filtersOn');
    await until((f) => !f.on, 5000);
    const off = await load((title) => title.includes('own=shown') && title.includes('script=loaded'));
    check('My Filters off: the element shows and the request goes through', off.includes('own=shown') && off.includes('script=loaded'), off);
    await click('#filtersOn');
    await until((f) => f.on && f.status === 'ok', 10000);
    const on = await load((title) => title.includes('script=blocked'));
    check('My Filters on again: the request is blocked again', on.includes('script=blocked'), on);

    // A rule the converter cannot read: the line is named, the last good rules stay.
    await save(`${rules}\n||bad.example^$no-such-option`);
    const failed = await until((f) => f.status === 'failed');
    check('a rule the converter cannot read is named by its line', failed?.failure?.code === 'filters-bad-rule' && failed.failure.line === 4,
      JSON.stringify(failed?.failure));
    check('the phone shows that line', (await page.until("$live('#filtersStatus').dataset.line === '4'", 5000)) !== null);
    const kept = await load((title) => title.includes('script=blocked'), 15000);
    check('and the rules that converted before still block', kept.includes('script=blocked'), kept);
    await save(rules);
    await until((f) => f.text === rules && f.status === 'ok');

    // Trusted rules from the phone (docs/bugs/2026-11-15-phone-approves-own-addons.md): a paired
    // phone is not the TV's owner, so a `trusted-` scriptlet it adds waits for the TV's "Allow
    // Trusted Rules?", as a list added by address does, and only the TV's remote answers. Allow
    // keeps the rule; a second one, answered Don't Allow, leaves My Filters, and the first, already
    // allowed, is not asked again.
    const sleep = (ms: number) => new Promise((done) => setTimeout(done, ms));
    /** The TV's screen as agent access reads it; `all` adds the text that is not a control. */
    const ui = async (all = false) => {
      const answer = watcher.next((m) => m.t === 'ui', 8000);
      watcher.send({ t: 'ui', all });
      return String((await answer)?.text ?? '');
    };
    const asking = async (rules: number) => {
      for (let i = 0; i < 30; i++) {
        const text = await ui(true);
        if (text.includes('Allow Trusted Rules?') && text.includes(`Trusted rules the phone added: ${rules}.`)) return true;
        await sleep(500);
      }
      return false;
    };
    /** The question's button `id` with the TV's remote: Right (Allow) or Left (Don't Allow) until
     *  it has focus, then Select. Don't Allow has focus when the question opens. */
    const remote = async (id: string) => {
      const toward = id.endsWith('.allow') ? '79' : '80';
      for (let i = 0; i < 6; i++) {
        if ((await ui()).includes(`focus: [${id}]`)) {
          execFileSync('axe', ['key', '40', '--udid', sim], { stdio: 'ignore' });
          return true;
        }
        execFileSync('axe', ['key', toward, '--udid', sim], { stdio: 'ignore' });
        await sleep(400);
      }
      return false;
    };
    const allowed = "wb-trusted.example#%#//scriptlet('trusted-click-element', '#wb-allowed')";
    const refusedRule = "wb-trusted.example#%#//scriptlet('trusted-click-element', '#wb-refused')";
    // Every list the TV sends counts, not only the last: one that named a TV-only question's
    // buttons was there for a moment (docs/bugs/2026-12-04-phone-screen-list-shows-tv-only-sheet.md).
    const screens = recordScreens(watcher);
    const saved = Date.now();
    await save(`${rules}\n${allowed}`);
    const asked = await asking(1);
    const askedAt = Date.now();
    const busy = watcher.next((m) => m.t === 'notice' && m.code === 'busy', 3000);
    watcher.send({ t: 'btn', b: 'select' });
    const phoneRefused = !!(await busy);
    await ui();
    const questionListed = [
      ...screens.withControlsSince(saved).filter((screen) => screen.labels.some((label) => /Allow/.test(label))),
      ...screens.withControlsSince(askedAt),
    ].map((screen) => screen.labels.slice(0, 5).join('/'));
    screens.stop();
    check('a trusted rule saved from the phone makes the TV ask "Allow Trusted Rules?", which the phone neither lists nor answers',
      asked && phoneRefused && questionListed.length === 0,
      `asked ${asked}, Select busy ${phoneRefused}, controls listed ${questionListed.length ? [...new Set(questionListed)].join('; ') : 'none'}`);
    const pressedAllow = await remote('tvOnly.trustedRules.allow');
    // Converted with it: nothing waits any more (the status alone is `ok` while it still waits).
    const withAllowed = await until((f) => f.text === `${rules}\n${allowed}` && f.status === 'ok' && !f.waiting);
    check('Allow with the TV\'s remote keeps the rule, and My Filters convert with it',
      pressedAllow && withAllowed?.status === 'ok',
      JSON.stringify({ status: withAllowed?.status, failure: withAllowed?.failure }));
    await save(`${rules}\n${allowed}\n${refusedRule}`);
    const askedAgain = await asking(1);
    const pressedDeny = await remote('tvOnly.trustedRules.deny');
    const without = await until((f) => f.text === `${rules}\n${allowed}` && f.status === 'ok' && !f.waiting);
    /** What the panel shows, for a check that fails: a dialog, a toast, the box and Save. */
    const panel = () => page.run(`return JSON.stringify({ dialog: document.querySelector('[role=alertdialog]')?.textContent ?? null,
      toast: document.querySelector('[role=status], .toast')?.textContent ?? null,
      box: $live('#filtersText')?.value.length ?? null, save: $live('#filtersSave')?.disabled ?? null });`);
    check('a second one asks about that one alone; Don\'t Allow on the TV takes it out of My Filters',
      askedAgain && pressedDeny && without?.text === `${rules}\n${allowed}`,
      `asked ${askedAgain}, pressed ${pressedDeny}, ${JSON.stringify(without)}; panel ${await panel()}`);
    // A question a failed check left open would refuse the phones' commands from here on, and in
    // the next run too (the rule waits in the profile): Don't Allow takes the rule out.
    for (let i = 0; i < 3 && (await ui(true)).includes('Allow Trusted Rules?'); i++) {
      await remote('tvOnly.trustedRules.deny');
      await sleep(1500);
    }
    await save(rules);
    await until((f) => f.text === rules && f.status === 'ok');

    // A list added by address, served by the test server.
    await click('#filtersAddList');
    await page.until("$live('#filtersListURL')", 3000);
    await page.run(`for (const [id, value] of [['#filtersListURL', ${JSON.stringify(`${base}/filters/custom.txt`)}], ['#filtersListName', 'E2E list']]) {
        const input = $live(id);
        Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(input, value);
        input.dispatchEvent(new Event('input', { bubbles: true }));
      }
      await new Promise((done) => setTimeout(done, 150)); return true;`);
    await click('#filtersListSave');
    const fetched = await until((f) => f.lists.some((list) => list.url.endsWith('/filters/custom.txt') && !!list.fetched), 30000);
    const list = fetched?.lists.find((entry) => entry.url.endsWith('/filters/custom.txt'));
    check('a list added by its address is fetched by the TV', !!list?.fetched, JSON.stringify(fetched?.lists));
    check('the phone lists it with its switch', (await page.until(`$live('[data-list="${list?.id}"]')`, 5000)) !== null);
    const blocked = await load((title) => title.includes('custom=blocked'));
    check('the list added by address blocks its script on the test page', blocked.includes('custom=blocked'), blocked);

    // The owner's exceptions undo what lists in other compiled lists block.
    const exceptions = `${rules}\n@@/my-filters/custom.js\n@@||google-analytics.com^`;
    await save(exceptions);
    await until((f) => f.text === exceptions && f.status === 'ok');
    const undone = await load((title) => title.includes('custom=loaded') && title.includes('ga=loaded'), 120000);
    check('the owner\'s @@ exception lets through what the list added by address blocks', undone.includes('custom=loaded'), undone);
    check('and what a default list blocks (google-analytics.com; needs the network)', undone.includes('ga=loaded'), undone);
    check('the owner\'s own rules still apply beside the exceptions', undone.includes('own=hidden') && undone.includes('script=blocked'), undone);

    // Put everything back.
    if (list) watcher.send({ t: 'filters', op: 'remove', id: list.id });
    await save(before?.text ?? '');
    const restored = await until((f) => f.text === (before?.text ?? '') && !f.lists.some((entry) => entry.id === list?.id));
    check('the rules and lists are as they were', !!restored, JSON.stringify(restored?.lists));
    const back = await load((title) => title.includes('ga=blocked') && title.includes('script=loaded'), 120000);
    check('and so is the test page', back.includes('ga=blocked') && back.includes('script=loaded'), back);
  }
}
