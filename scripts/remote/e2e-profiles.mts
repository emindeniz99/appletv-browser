// Profiles on the phone's end-to-end checks (docs/remote.md, Profiles on the phone), run by
// e2e-secure.mts over the secure transport. The page is the phone; the watcher reads the TV's list
// of profiles back from its state, and reads a copy back with a preview of its own (the TV counts
// what the target profile holds).
//
// checkManage, in the default profile: Add Profile with a name, a symbol and a colour; Edit renames
// it; Copy Into Another copies the default profile's bookmarks into it with Merge; Delete, after its
// question, removes it. Everything it adds it deletes again.
//
// checkManagePIN, in a profile with a PIN, from a panel unlocked to use it: Edit asks for the
// profile's PIN on the phone's own pad, a wrong PIN changes nothing, the right one saves the edit,
// and a second edit within the grant asks for nothing (it puts the name back).
//
// Rows and buttons are found by ids and data attributes, never by their words.

import { fixedWait, type Message, type State } from './channel.mts';
import type { LibraryPage, LibraryWatcher } from './e2e-library.mts';

type Check = (name: string, ok: boolean, detail?: string | number) => void;

/** A closed dialog stays in the page while its exit animation waits, which never runs in a window
 *  nobody sees: $live skips it. A sheet opened again while it waits keeps its data-exiting mark
 *  (seen with Profiles after checkProfiles), so $open, for pressing things, takes it then. */
const LIVE = `window.$live = (s) => [...document.querySelectorAll(s)].find((e) => !e.closest('[data-exiting]')) || null;
  window.$open = (s) => window.$live(s) || document.querySelector(s); return true;`;

/** Sets a React Aria text field's value as typing would. */
const type = (selector: string, text: string) => `const input = $open('${selector}');
  Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(input, ${JSON.stringify(text)});
  input.dispatchEvent(new Event('input', { bubbles: true }));
  await new Promise((done) => setTimeout(done, 100)); return true;`;

async function openProfiles(page: LibraryPage) {
  if (!(await page.run("return !!$live('#profilesSheet');"))) {
    // The chip is missing for a moment while the panel takes the state of a profile just opened.
    await page.until("document.getElementById('profile')", 8000);
    await page.run("document.getElementById('profile')?.click(); return true;");
  }
  await page.until("$open('#profilesSheet')", 5000);
}

/** A profile row's "…" menu, then one of its items. */
async function rowItem(page: LibraryPage, id: string, item: string) {
  await openProfiles(page);
  await page.until(`$open('#profilesSheet [data-manage="${id}"] [data-action=menu]')`, 5000);
  await page.run(`$open('#profilesSheet [data-manage="${id}"] [data-action=menu]').click(); return true;`);
  await page.until(`$live('[role=menu] [data-item=${item}]')`, 3000);
  await page.run(`$live('[role=menu] [data-item=${item}]').click(); return true;`);
}

/** The TV's preview of a copy, asked by the watcher itself: what `from` holds, per section. */
async function holds(watcher: LibraryWatcher, from: string, to: string): Promise<Record<string, number>> {
  const answer = watcher.next((m: Message) => m.t === 'prof' && m.op === 'preview' && m.from === from, 8000);
  watcher.send({ t: 'prof', op: 'preview', from, to });
  const sections = ((await answer)?.sections ?? []) as { id: string; source: { count: number } }[];
  return Object.fromEntries(sections.map((section) => [section.id, section.source.count]));
}

export async function checkManage({ page, watcher, check }: { page: LibraryPage; watcher: LibraryWatcher; check: Check }) {
  const seen = (): State | null => watcher.state;
  const profiles = () => (seen()?.profiles ?? []).filter((profile) => !profile.guest);
  // The TV closes a socket after 45 s without a message, and the watcher sends no keepalive.
  const fresh = async () => {
    watcher.close();
    watcher.state = null;
    await watcher.open();
    await watcher.until(() => true);
  };
  await fresh();
  // Room for the profile it adds: a run stopped halfway leaves its own, and the UI tests theirs.
  await makeRoom(watcher, 1, ['e2e5ec00', 'e2eb4c00']);
  await page.run(LIVE);
  const before = profiles().map((profile) => profile.id);
  const name = `E2E ${String(Date.now()).slice(-6)}`;

  // Add. The page may still hold the state checkProfiles handed it, with no profiles: the TV sends
  // a state only when something changes, and the new profile is such a change.
  await openProfiles(page);
  const offered = await page.until("$open('#profileAdd') && !$open('#profileAdd').disabled", 8000);
  if (offered === null) {
    return check('Profiles offers Add Profile', false,
      String(await page.run(`return JSON.stringify([...document.querySelectorAll('#profileAdd, #profilesSheet')].map((e) => [e.id,
        e.disabled, e.getAttribute('data-disabled'), !!e.closest('[data-exiting]'), e.textContent.slice(0, 120)]));`)));
  }
  await page.run("$open('#profileAdd').click(); return true;");
  await page.until("document.querySelector('#profileEditSheet [data-editing=new]')", 5000);
  await page.run(type('#profileEditSheet #profileName', name));
  await page.run(`$open('#profileEditSheet [data-symbol="book.fill"] input').click();
    $open('#profileEditSheet [data-color="#1B7A3A"] input').click(); return true;`);
  await page.until(`$open('#profileEditSheet [data-symbol="book.fill"][data-selected]')`, 3000);
  await page.run("$open('#profileSave').click(); return true;");
  const added = await watcher.until((s) => (s.profiles ?? []).some((p) => p.name === name), 8000);
  const made = profiles().find((profile) => profile.name === name);
  check('Add Profile from the phone makes the profile on the TV, with the name, symbol and colour chosen',
    !!added && made?.symbol === 'book.fill' && made?.color === '#1B7A3A' && !before.includes(made.id),
    JSON.stringify(made));
  if (!made) return;
  const closed = await page.until("!$live('#profileEditSheet') && $open('#profilesSheet')", 5000);
  check('the sheet closes once the TV has it, back on Profiles', closed !== null);

  // Rename.
  const renamed = `${name} b`;
  await rowItem(page, made.id, 'edit');
  // The sheet fills its fields from the profile once it opens: type after that.
  await page.until(`document.querySelector('#profileEditSheet [data-editing="${made.id}"]')
    && ($open('#profileEditSheet #profileName') || {}).value === ${JSON.stringify(name)}`, 5000);
  await page.run(type('#profileEditSheet #profileName', `  ${renamed} `));
  await page.run("$open('#profileSave').click(); return true;");
  const shown = await watcher.until((s) => (s.profiles ?? []).some((p) => p.id === made.id && p.name === renamed), 8000);
  check('Edit renames it on the TV, trimmed, and keeps its picture', !!shown
    && profiles().find((p) => p.id === made.id)?.symbol === 'book.fill', profiles().find((p) => p.id === made.id)?.name);

  // Copy the default profile's bookmarks into it, with Merge.
  const source = await holds(watcher, 'default', made.id);
  await page.until("!$live('#profileEditSheet')", 5000);
  await rowItem(page, 'default', 'copy');
  await page.until(`$open('#profileCopySheet [data-target="${made.id}"] input')`, 5000);
  await page.run(`$open('#profileCopySheet [data-target="${made.id}"] input').click(); return true;`);
  const listed = await page.until("$open('#copySections [data-section]')", 10000);
  // Only Bookmarks & Favorites: every other switch that is on goes off.
  await page.run(`for (const row of document.querySelectorAll('#copySections [data-section]')) {
      if ((row.dataset.section === 'bookmarks') !== row.hasAttribute('data-selected')) row.querySelector('input').click();
    }
    await new Promise((done) => setTimeout(done, 200)); return true;`);
  const chosen = await page.run(`return [...document.querySelectorAll('#copySections [data-section][data-selected]')]
    .map((row) => row.dataset.section);`);
  const merge = await page.run("return !!$open('#profileCopySheet .choice-merge[data-selected]') && !!$open('#copyLeavesOut');");
  check('Copy Into Another previews each section, Merge chosen, and says what a copy leaves out',
    listed !== null && merge === true && JSON.stringify(chosen) === '["bookmarks"]', JSON.stringify(chosen));
  await page.run("$open('#copyApply').click(); return true;");
  await page.until("$live('[role=alertdialog] .btn.danger')", 5000);
  await page.run("$live('[role=alertdialog] .btn.danger').click(); return true;");
  const done = await page.until("$open('#copyStatus[data-phase=done]')", 15000);
  const target = await holds(watcher, made.id, 'default');
  check('after one confirmation the TV copies the bookmarks into the new profile: it holds as many as the source',
    done !== null && (source.bookmarks ?? 0) > 0 && target.bookmarks === source.bookmarks && (target.settings ?? 0) === 0,
    `source ${JSON.stringify(source)}, target ${JSON.stringify(target)}`);
  check('a copy between two profiles leaves the TV on its profile', seen()?.profile?.id === 'default', seen()?.profile?.id);
  await page.run("$open('#copyClose')?.click(); return true;");

  // Delete.
  await fresh();
  await page.until("!$live('#profileCopySheet')", 5000);
  await rowItem(page, made.id, 'delete');
  const asked = await page.until("$live('[role=alertdialog] .btn.danger')", 5000);
  await page.run("$live('[role=alertdialog] .btn.danger').click(); return true;");
  const gone = await watcher.until((s) => (s.profiles ?? []).length > 0 && !(s.profiles ?? []).some((p) => p.id === made.id), 15000);
  check('Delete, after its question, removes the profile from the TV: the list is as it was',
    asked !== null && !!gone && JSON.stringify(profiles().map((p) => p.id)) === JSON.stringify(before),
    `${asked === null ? 'no question; ' : ''}${JSON.stringify(profiles().map((p) => p.name))}`);
  await page.run("$open('#profilesSheet .sheet-head button[aria-label]:last-child')?.click(); return true;");
}

/** In the profile `id` with PIN `pin`, which the page's session has unlocked to use. */
export async function checkManagePIN({ page, watcher, check, id, pin }: {
  page: LibraryPage; watcher: LibraryWatcher; check: Check; id: string; pin: string;
}) {
  await page.run(LIVE);
  const nameOf = () => (watcher.state?.profiles ?? []).find((p) => p.id === id)?.name ?? watcher.state?.profile?.name;
  const original = nameOf() ?? '';
  const edit = async (name: string) => {
    await rowItem(page, id, 'edit');
    await page.until(`document.querySelector('#profileEditSheet [data-editing="${id}"]')`, 5000);
    await new Promise((done) => setTimeout(done, 300));
    await page.run(type('#profileEditSheet #profileName', name));
    await page.run("$open('#profileSave').click(); return true;");
  };
  const keys = (digits: string) => page.run(`for (const d of ${JSON.stringify(digits.split(''))}) {
      [...document.querySelectorAll('#managePinSheet .pin-key')].find((b) => b.getAttribute('aria-label') === d).click();
      await new Promise((done) => setTimeout(done, 100));
    } return true;`);
  const changed = `PIN ${id.slice(0, 6)}`;
  await edit(changed);
  const asked = await page.until("$open('#managePinSheet') && document.querySelectorAll('#managePinSheet .pin-key').length === 11", 8000);
  // The pad is the TV's answer to the edit, given instead of making it. The name is read on the
  // watcher, another connection, which no order ties to the panel's
  // (docs/bugs/2026-11-21-e2e-refusal-checks-pass-under-load.md).
  const askedWait = await fixedWait(1000, 'the name is read on a second connection');
  check('an edit of a profile with a PIN asks for its PIN on the phone\'s pad, and changes nothing yet',
    asked !== null && nameOf() === original, `${nameOf()}; ${askedWait}`);
  await keys(pin === '0000' ? '1111' : '0000');
  const wrong = await page.until("($open('#managePinSheet .pin-message') || {}).textContent", 8000);
  const wrongWait = await fixedWait(1000, 'the name is read on a second connection');
  check('a wrong PIN is refused on the pad and the profile stays as it was', wrong !== null && nameOf() === original,
    `${await page.run("return ($open('#managePinSheet .pin-message') || {}).textContent || 'no message';")}; ${wrongWait}`);
  await keys(pin);
  const saved = await watcher.until((s) => (s.profiles ?? []).some((p) => p.id === id && p.name === changed)
    || (s.profile?.id === id && s.profile.name === changed), 8000);
  check('the right PIN lets the edit through: the TV has the new name, and the pad closes', !!saved
    && (await page.until("!$live('#managePinSheet')", 5000)) !== null, `${nameOf()}`);
  await page.until("!$live('#profileEditSheet')", 5000);
  await edit(original);
  const back = await watcher.until((s) => (s.profiles ?? []).some((p) => p.id === id && p.name === original)
    || (s.profile?.id === id && s.profile.name === original), 8000);
  check('a second edit within the grant asks for nothing: the name is back', !!back
    && (await page.run("return !$live('#managePinSheet');")) === true, `${nameOf()}`);
  await page.run("$open('#profilesSheet .sheet-head button[aria-label]:last-child')?.click(); return true;");
}

/** Deletes profile `id` from the panel: its row's "…", Delete…, and the question's Delete. True
 *  when the question came up and was answered. */
export async function deleteFromPhone(page: LibraryPage, id: string): Promise<boolean> {
  await page.run(LIVE);
  await rowItem(page, id, 'delete');
  const asked = await page.until("$live('[role=alertdialog] .btn.danger')", 5000);
  await page.run("$live('[role=alertdialog] .btn.danger')?.click(); return true;");
  return asked !== null;
}

/** Deletes test profiles (`Test <id>`, which `-WBProfile` makes, and `E2E <n>`, which checkManage
 *  makes) until the TV has room for `room` more: the UI tests' profiles and these scripts' fill the
 *  TV's five otherwise, and a launch naming a new test profile then opens another one. Never the
 *  ones in `keep`, the open one, or one with a PIN (the TV answers those with `pin`). */
export async function makeRoom(watcher: LibraryWatcher, room = 1, keep: string[] = []) {
  const max = 5;
  const skipped = new Set(keep);
  for (;;) {
    const state = watcher.state;
    const profiles = (state?.profiles ?? []).filter((profile) => !profile.guest);
    if (profiles.length + room <= max) return;
    const victim = profiles.find((profile) => !skipped.has(profile.id) && profile.id !== state?.profile?.id
      && /^(Test [0-9a-f]{8}|E2E \d{6}.*)$/.test(profile.name));
    if (!victim) return;
    skipped.add(victim.id);
    const asked = watcher.next((m: Message) => m.t === 'prof' && m.op === 'pin', 2000);
    watcher.send({ t: 'prof', op: 'delete', id: victim.id });
    const gone = watcher.until((s) => !(s.profiles ?? []).some((p) => p.id === victim.id), 10000);
    if (await Promise.race([asked.then((pin) => (pin ? 'pin' : 'none')), gone.then(() => 'gone')]) === 'pin') continue;
    await gone;
  }
}
