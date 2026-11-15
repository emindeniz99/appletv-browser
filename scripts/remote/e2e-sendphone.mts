// Send to Phone and Diagnostics on the phone (docs/remote.md), run by e2e-secure.mts over the
// secure transport outside the quick tier. The page is the phone; the watcher is the test agent,
// which opens pages on the TV and presses the menu's Send to Phone. Two pages of its own, served
// here: one with no link, and one whose whole viewport is a link, so wherever the pointer rests it
// is on that link.
//
// - This Site's card offers the TV's page: Open on This Phone is a new-tab link to its address, and
//   Copy reaches the clipboard or shows the address to copy by hand;
// - Send to Phone on the plain page puts "Sent from the TV" up with the page's address, and the TV
//   logs that it sent something, never the address; on the link page it sends the link instead;
//   both land in This phone's Sent to This Phone;
// - Library > Diagnostics: lines written for another profile (a place no profile has) arrive with
//   "(another profile)" for their address, the default profile's own with theirs; the crash marker
//   is among the unexpected ends with its build; the filter and the search find lines; Save as
//   File holds the same lines; Clear Log asks first (answered Cancel: the run's other checks read
//   the log).

import { execFileSync } from 'node:child_process';
import { appendFileSync } from 'node:fs';
import { join } from 'node:path';
import type { Message, State } from './channel.mts';

interface SendPage {
  run(js: string): Promise<any>;
  until(js: string, ms?: number): Promise<number | null>;
}
interface SendWatcher {
  state: State | null;
  open(): Promise<unknown>;
  close(): void;
  send(message: Record<string, unknown>): void;
  until(predicate: (state: State) => unknown, ms?: number): Promise<State | null>;
}

export async function checkSendToPhone({ page, watcher, check, act, sim, bundle, tvLog }: {
  page: SendPage; watcher: SendWatcher; sim: string; bundle: string; tvLog: () => string[];
  check: (name: string, ok: boolean, detail?: string | number) => void;
  act: (message: Record<string, unknown>, ready?: (text: string) => boolean, ms?: number) => Promise<Message>;
}): Promise<void> {
  const stamp = Date.now();
  const target = `https://link-${stamp}.example/target?from=tv`;
  const server = Bun.serve({
    hostname: '127.0.0.1', port: 0,
    fetch(request) {
      const path = new URL(request.url).pathname;
      const body = path === '/link'
        ? `<title>Link page</title><a href="${target}" style="position:fixed;inset:0;display:block;font-size:40px">The link ${stamp}</a>`
        : `<title>Plain ${stamp}</title><p style="font-size:40px">No link here.</p>`;
      return new Response(`<!doctype html><meta name="viewport" content="width=device-width">${body}`,
        { headers: { 'content-type': 'text/html; charset=utf-8' } });
    },
  });
  const plain = `http://127.0.0.1:${server.port}/plain?s=${stamp}`;
  const linkPage = `http://127.0.0.1:${server.port}/link?s=${stamp}`;
  const click = (selector: string) => page.run(`$live(${JSON.stringify(selector)}).click(); return true;`);
  const attr = (selector: string, name: string) =>
    page.run(`const e = $live(${JSON.stringify(selector)}); return e ? e.getAttribute(${JSON.stringify(name)}) : null;`);
  /** Share's Send to Phone, through agent access, as the Siri Remote presses it. */
  const sendFromMenu = async () => {
    await act({ t: 'key', key: 'playpause' }, (text) => text.includes('focus: [toolbar.'));
    await act({ t: 'press', id: 'toolbar.share' }, (text) => text.includes('[share.sendToPhone]'));
    await act({ t: 'press', id: 'share.sendToPhone' }, (text) => !text.includes('[share.sendToPhone]'));
    // Send to Phone keeps the toolbar up; Back returns to the page.
    await act({ t: 'key', key: 'menu' });
  };
  try {
    await page.run("window.$live = (s) => [...document.querySelectorAll(s)].find((e) => !e.closest('[data-exiting]')) || null; return true;");
    // The TV closes a socket after 45 s without a message, and the watcher sends no keepalive.
    watcher.close();
    watcher.state = null;
    await watcher.open();
    await watcher.until(() => true);
    watcher.send({ t: 'open', text: plain, newTab: true });
    const opened = await watcher.until((s) => s.page?.url === plain, 15000);
    check('the TV opens the plain page for Send to Phone', !!opened);
    if (!opened) return;

    // This Site's card: the TV's page on this phone.
    await click('#thisSite');
    await page.until(`$live('#pageOnPhone[data-url="${plain}"]')`, 5000);
    const href = await attr('#pageOpen', 'href');
    const tab = await attr('#pageOpen', 'target');
    check('This Site offers the TV\'s page: Open on This Phone is a link to its address in a new tab',
      href === plain && tab === '_blank', `${href} ${tab}`);
    await page.run("window.__copied = null; if (navigator.clipboard) { const w = navigator.clipboard.writeText.bind(navigator.clipboard); "
      + "navigator.clipboard.writeText = (text) => { window.__copied = text; return w(text).catch(() => {}); }; } return true;");
    await click('#pageCopy');
    await page.until("window.__copied || $live('#pageAddress')", 3000);
    const copied = await page.run('return window.__copied;');
    const manual = await page.run("const f = $live('#pageAddress'); return f ? f.value : null;");
    check('Copy puts the address on the clipboard, or shows it selected to copy by hand',
      copied === plain || manual === plain, copied ? 'clipboard' : manual ? 'by hand' : 'neither');
    await page.run("$live('#siteSheet .sheet-head button[aria-label]:last-child')?.click(); return true;");
    await page.until("!$live('#siteSheet')", 3000);

    // The TV's menu: Send to Phone on a page with no link sends the page.
    const mark = tvLog().length;
    await sendFromMenu();
    const card = await page.until(`$live('#sentCard[data-url="${plain}"]')`, 8000);
    const line = tvLog().slice(mark).find((text) => text.includes('Sent the page to'));
    check('Send to Phone in the TV\'s menu shows "Sent from the TV" on the phone with the page\'s address',
      card !== null && (await attr('#sentOpen', 'href')) === plain, String(await attr('#sentCard', 'data-url')));
    check('the TV logs that it sent the page, to both phones, and never the address',
      !!line && /to 2 phones/.test(line) && !tvLog().slice(mark).some((text) => text.includes(String(stamp))), line ?? 'no line');

    // A page whose viewport is one link: the pointer rests on it, so the link goes, not the page.
    watcher.send({ t: 'open', text: linkPage });
    await watcher.until((s) => s.page?.url === linkPage, 15000);
    await new Promise((done) => setTimeout(done, 800));
    await sendFromMenu();
    const linkCard = await page.until(`$live('#sentCard[data-url="${target}"]')`, 8000);
    const title = await page.run("return $live('#sentCard .ellipsis')?.textContent || '';");
    check('with the pointer on a link, Send to Phone sends the link and its text', linkCard !== null
      && title === `The link ${stamp}`, `${await attr('#sentCard', 'data-url')} "${title}"`);

    // This phone keeps both, newest first, in its own storage.
    await click('#sentClose');
    await click('#status .who');
    await page.until("$live('#sentList')", 5000);
    const list = await page.run("return [...document.querySelectorAll('#sentList li[data-url]')].map((li) => li.dataset.url);");
    const stored = await page.run("return JSON.parse(localStorage.getItem('tvremote.sentToPhone') || '[]').map((i) => i.url);");
    check('This phone lists both under Sent to This Phone, newest first, kept in the page\'s own storage',
      list[0] === target && list[1] === plain && stored[0] === target, JSON.stringify(list));
    await page.run("$live('#phoneSheet .sheet-head button[aria-label]:last-child')?.click(); return true;");
    await page.until("!$live('#phoneSheet')", 3000);
    const tvTab = (watcher.state as State | null)?.tabs?.find((t) => t.active)?.id;
    if (tvTab) watcher.send({ t: 'tab', op: 'close', id: tvTab });

    await checkDiagnostics({ page, check, sim, bundle, stamp, click });
  } finally {
    server.stop(true);
  }
}

async function checkDiagnostics({ page, check, sim, bundle, stamp, click }: {
  page: SendPage; sim: string; bundle: string; stamp: number;
  click: (selector: string) => Promise<unknown>;
  check: (name: string, ok: boolean, detail?: string | number) => void;
}): Promise<void> {
  // Lines as the app writes them: the default profile is place 1; place 9 is a profile this TV
  // does not have, as another profile's line would be to this phone.
  const data = execFileSync('xcrun', ['simctl', 'get_app_container', sim, bundle, 'data']).toString().trim();
  const now = new Date().toISOString().replace(/\.\d+Z$/, 'Z');
  const own = `https://own-${stamp}.example/page`;
  const other = `other-${stamp}.example`;
  appendFileSync(join(data, 'Library/Caches/Diagnostics/wb.log'), [
    `${now} navigation [profile 1] Load failed on ${own}: NSURLErrorDomain -1004`,
    `${now} engine [profile 9] Web content process ended on https://${other}/film (crash); reloading`,
    `${now} launch Previous run ended unexpectedly while in front (in front since ${now}, 1.0 (9), e2e${stamp}); crash reports: scripts/device/crashes.sh`,
  ].join('\n') + '\n');

  await page.run("[...document.querySelectorAll('[role=tab]')].find((tab) => tab.querySelector('.lucide-layers')).click(); return true;");
  await page.until("$live('#libraryButton')", 5000);
  await click('#libraryButton');
  await page.until("$live('#libraryRoot [data-page=diagnostics]')", 5000);
  await click('#libraryRoot [data-page=diagnostics]');
  const ready = await page.until("$live('#diagInfo')", 15000);
  check('Library > Diagnostics shows the TV\'s log and the build it runs', ready !== null
    && /\S/.test(String(await page.run("return $live('#diagBuild')?.textContent || '';"))),
    String(await page.run("return $live('#diagStatus')?.dataset.phase || 'shown';")));
  if (ready === null) return;
  const text = String(await page.run("return $live('#diagLines')?.textContent || '';"));
  check('another profile\'s address arrives as "(another profile)", this profile\'s own as it is',
    !text.includes(other) && text.includes(own) && /\(another profile\)/.test(text), text.includes(other) ? 'leaked' : '');
  const ends = String(await page.run("return $live('#diagEnds')?.textContent || '';"));
  check('the unexpected ends list the crash marker with the build it ran and the process end',
    ends.includes(`1.0 (9), e2e${stamp}`) && Number(await page.run("return $live('#diagEnds')?.dataset.count;")) >= 2);

  await click('#diagKinds [data-kind=page]');
  await page.until("$live('#diagKinds [data-kind=page][aria-pressed=true]')", 3000);
  const kinds = await page.run("return [...document.querySelectorAll('#diagLines [data-kind]')].map((e) => e.dataset.kind);");
  check('the filter shows only lines of its kind (page failures)', kinds.length > 0 && kinds.every((k: string) => k === 'page'),
    JSON.stringify([...new Set(kinds)]));
  await click('#diagKinds [data-kind=all]');
  await page.run(`const input = $live('#diagSearch');
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(input, ${JSON.stringify(`own-${stamp}`)});
    input.dispatchEvent(new Event('input', { bubbles: true })); return true;`);
  await page.until("$live('#diagLines')?.dataset.count === '1'", 3000);
  check('the search finds the one line that names it', (await page.run("return $live('#diagLines')?.dataset.count;")) === '1');

  // The page's CSP lets nothing fetch a blob: address, so the file is read from the Blob the panel
  // makes for its link.
  await page.run(`window.__blobs = []; const make = URL.createObjectURL;
    URL.createObjectURL = (blob) => { window.__blobs.push(blob); return make.call(URL, blob); }; return true;`);
  await click('#diagSaveFile');
  await page.until("$live('#diagSave')", 3000);
  const file = await page.run(`const a = $live('#diagSave'); const blob = window.__blobs.at(-1);
    return { name: a.getAttribute('download'), text: blob ? await blob.text() : '' };`);
  const lines = Number(await page.run("return $live('#diagInfo')?.dataset.lines;"));
  check('Save as File is a .txt of the same lines, the other profile\'s address left out',
    /\.txt$/.test(file.name) && file.text.split('\n').filter(Boolean).length === lines && file.text.includes(own)
      && !file.text.includes(other), `${file.name}, ${file.text.length} characters, ${lines} lines`);

  await click('#diagClear');
  const asked = await page.until("$live('[role=alertdialog]')", 3000);
  await page.run("[...document.querySelectorAll('[role=alertdialog] .btn')].find((b) => !b.classList.contains('danger')).click(); return true;");
  await page.until("!$live('[role=alertdialog]')", 3000);
  check('Clear Log asks first; Cancel keeps the log', asked !== null
    && Number(await page.run("return $live('#diagInfo')?.dataset.lines;")) === lines);
  await page.run("$live('#librarySheet .sheet-head button[aria-label]:last-child')?.click(); return true;");
}
