// The Settings page's end-to-end checks (docs/remote.md, Settings on the phone), run by
// e2e-secure.mts over the secure transport after the Library's (checkLibrary). The page is the
// phone; the watcher reads back from the TV what each change did (`set` with `op: get`, the TV's
// own description) and opens what the address bar would. A switch, a choice, a number and the
// Home Page are changed from the panel, an engine is added there and then searched with its
// keyword on the TV, and each refusal the TV must make is sent by the watcher. Rows are found by
// data attributes and ids, never by their words. Every value a check changes is put back.

import type { Message, State } from './channel.mts';
import type { LibraryPage, LibraryWatcher } from './e2e-library.mts';
import { click as panelClick, defineLive, typeInto as panelType } from './e2e-panel.mts';

interface Item { id: string; kind: string; value: boolean | string; choices?: { v: string }[]; hidden?: boolean; enabled?: boolean }
interface Engine { id: string; name: string; keyword?: string; url?: string; builtIn: boolean }
interface Description { sections: { id: string; items: Item[] }[]; engines: { list: Engine[]; default: string } }

export async function checkSettings({ page, watcher, check, origin }: {
  page: LibraryPage; watcher: LibraryWatcher; origin: string;
  check: (name: string, ok: boolean, detail?: string | number) => void;
}): Promise<void> {
  const stamp = Date.now();
  const read = async (): Promise<Description | null> => {
    const answer = watcher.next((m) => m.t === 'set' && m.op === 'get', 8000);
    watcher.send({ t: 'set', op: 'get' });
    return (await answer) as unknown as Description | null;
  };
  const item = (description: Description | null, id: string) =>
    description?.sections.flatMap((section) => section.items).find((entry) => entry.id === id);
  const valueOf = async (id: string) => item(await read(), id)?.value;
  /** Polls the TV until `test` holds for what `get` reads, for at most 8 s. */
  const until = async <T,>(get: () => Promise<T>, test: (value: T) => boolean): Promise<T> => {
    let value = await get();
    for (let i = 0; i < 40 && !test(value); i++) {
      await new Promise((done) => setTimeout(done, 200));
      value = await get();
    }
    return value;
  };
  const noticeFor = async (message: Record<string, unknown>): Promise<string | undefined> => {
    const answer = watcher.next((m: Message) => m.t === 'notice', 5000);
    watcher.send(message);
    return (await answer)?.code as string | undefined;
  };
  const click = (selector: string) => panelClick(page, selector);
  const type = (selector: string, text: string) => panelType(page, selector, text);
  const shown = () => page.run("return [...document.querySelectorAll('[data-setting]')].map((row) => row.dataset.setting);") as Promise<string[]>;

  // The page: Tabs > Library > Settings, drawn from the TV's description.
  await defineLive(page);
  const before = await read();
  const ids = before?.sections.flatMap((section) => section.items.filter((entry) => !entry.hidden).map((entry) => entry.id)) ?? [];
  if (await page.run("return !!$live('#librarySheetBack');")) {
    await click('#librarySheetBack');
    await page.until("$live('#libraryRoot')", 3000);
  }
  if (!(await page.run("return !!$live('#libraryRoot');"))) {
    await page.run("[...document.querySelectorAll('[role=tab]')].find((tab) => tab.querySelector('.lucide-layers')).click(); return true;");
    await page.until("$live('#libraryButton')", 5000);
    await click('#libraryButton');
    await page.until("$live('#libraryRoot')", 5000);
  }
  await click('#libraryRoot [data-page=settings]');
  await page.until("$live('[data-setting=darkPages]')", 8000);
  const drawn = await shown();
  check('Library > Settings draws every setting of the TV\'s description, and only those',
    ids.length > 30 && JSON.stringify(drawn) === JSON.stringify(ids), `${drawn.length} of ${ids.length}`);
  check('the phone remote\'s own switch, its network and the profiles are not in it',
    !ids.some((id) => ['phoneRemote', 'phoneRemoteNetwork', 'askBeforeSharedLinks', 'showHints'].includes(id)));

  // Search: titles and the lines under them.
  await type('#setSearch', 'speed');
  await page.until("!$live('[data-setting=darkPages]')", 3000);
  const found = await shown();
  check('a search for "speed" keeps Pointer Speed and Scroll Speed and hides the rest',
    found.includes('cursorSpeed') && found.includes('scrollSpeed') && !found.includes('darkPages'), JSON.stringify(found));
  await type('#setSearch', '');
  await page.until("$live('[data-setting=darkPages]')", 3000);

  // A switch.
  const bold = await valueOf('boldText');
  await click('[data-setting=boldText] input');
  const switched = await until(() => valueOf('boldText'), (value) => value === !bold);
  check('a switch on the phone changes the TV\'s setting (Bolder Text)', switched === !bold, String(switched));
  watcher.send({ t: 'set', op: 'set', id: 'boldText', value: bold });
  const followed = await page.until(`$live('[data-setting=boldText] input').checked === ${bold}`, 8000);
  check('a change made elsewhere reaches the open page (the state\'s settings number)', followed !== null);

  // Dark Pages is a choice of three since Automatic (2026-11-15).
  const darkBefore = await valueOf('darkPages');
  watcher.send({ t: 'set', op: 'set', id: 'darkPages', value: 'automatic' });
  const automatic = await until(() => valueOf('darkPages'), (value) => value === 'automatic');
  check('Dark Pages takes Automatic from the phone', automatic === 'automatic', String(automatic));
  watcher.send({ t: 'set', op: 'set', id: 'darkPages', value: darkBefore });
  await until(() => valueOf('darkPages'), (value) => value === darkBefore);

  // A choice.
  const speed = await valueOf('cursorSpeed');
  const next = speed === '2.2' ? '3.0' : '2.2';
  await click('[data-setting=cursorSpeed] [data-action=pick]');
  await page.until(`$live('[role=option][data-value="${next}"]')`, 3000);
  await click(`[role=option][data-value="${next}"]`);
  const chosen = await until(() => valueOf('cursorSpeed'), (value) => value === next);
  check('a choice on the phone changes the TV\'s setting (Pointer Speed)', chosen === next, String(chosen));
  watcher.send({ t: 'set', op: 'set', id: 'cursorSpeed', value: speed });

  // A number.
  const sizes = item(before, 'textSize')?.choices?.map((choice) => choice.v) ?? [];
  const size = await valueOf('textSize');
  const up = sizes[sizes.indexOf(String(size)) + 1];
  await page.until("!$live('[data-setting=textSize] [data-step=up]').disabled", 3000);
  await click('[data-setting=textSize] [data-step=up]');
  const stepped = await until(() => valueOf('textSize'), (value) => value === up);
  check('More on a number steps the TV\'s setting to its next value (Text Size)', !!up && stepped === up, `${size} → ${stepped}`);
  watcher.send({ t: 'set', op: 'set', id: 'textSize', value: size });

  // Text.
  const home = await valueOf('homePage');
  await type('#set-homePage', `https://home.example/?settings-${stamp}`);
  await click('[data-setting=homePage] [data-action=save]');
  const saved = await until(() => valueOf('homePage'), (value) => value === `https://home.example/?settings-${stamp}`);
  check('the Home Page typed on the phone is the TV\'s', saved === `https://home.example/?settings-${stamp}`, String(saved));
  watcher.send({ t: 'set', op: 'set', id: 'homePage', value: home });
  await until(() => valueOf('homePage'), (value) => value === home);

  // What the TV refuses.
  const gone = await noticeFor({ t: 'set', op: 'set', id: 'phoneRemote', value: false });
  const invalid = await noticeFor({ t: 'set', op: 'set', id: 'cursorSpeed', value: '9' });
  const kind = await noticeFor({ t: 'set', op: 'set', id: 'boldText', value: 'on' });
  check('the TV refuses its remote\'s own switch, a speed it does not offer and a string for a switch',
    gone === 'setting-gone' && invalid === 'setting-invalid' && kind === 'setting-invalid', `${gone}, ${invalid}, ${kind}`);

  // Search engines: add one on the phone, then search it by its keyword on the TV.
  const keyword = `e2e${stamp % 100000}`;
  const template = `${origin}/?settings-${stamp}=%s`;
  await click('#setEngines');
  await page.until("$live('#setAddEngine')", 5000);
  await click('#setAddEngine');
  await page.until("$live('#setEngineURL')", 3000);
  await type('#setEngineName', 'E2E Engine');
  await type('#setEngineURL', template);
  await type('#setEngineKeyword', keyword);
  await click('#setEngineSave');
  const added = await until(read, (description) => !!description?.engines.list.some((engine) => engine.keyword === keyword));
  const engine = added?.engines.list.find((entry) => entry.keyword === keyword);
  check('Add Engine on the phone puts the engine and its keyword in the TV\'s list',
    engine?.name === 'E2E Engine' && engine.url === template && !engine.builtIn, JSON.stringify(engine));
  await page.until(`$live('[data-engine="${engine?.id}"]')`, 5000);
  watcher.send({ t: 'open', text: `${keyword.toUpperCase()} Funny Cats`, newTab: false });
  const searched = await watcher.until((s: State) => s.page?.url === `${origin}/?settings-${stamp}=Funny%20Cats`, 8000);
  check('"<keyword> <words>" typed for the TV searches that engine for the words', !!searched,
    watcher.state?.page?.url);
  const scheme = await noticeFor({ t: 'engine', op: 'add', name: 'Bad', url: 'ftp://bad.example/?q=%s', keyword: '' });
  const taken = await noticeFor({ t: 'engine', op: 'add', name: 'Twice', url: `${origin}/?twice=%s`, keyword });
  const builtIn = await noticeFor({ t: 'engine', op: 'delete', id: 'google' });
  check('the TV refuses an address that is not http(s), a keyword taken, and deleting a built-in engine',
    scheme === 'engine-scheme' && taken === 'engine-keyword-taken' && builtIn === 'engine-built-in', `${scheme}, ${taken}, ${builtIn}`);
  // Make Default from the row's menu, then Delete, which makes Google the default again.
  const defaultBefore = added?.engines.default;
  await click(`[data-engine="${engine?.id}"] [data-action=menu]`);
  await page.until("$live('[role=menu] [data-item=default]')", 3000);
  await click('[role=menu] [data-item=default]');
  const made = await until(read, (description) => description?.engines.default === engine?.id);
  check('Make Default makes the phone\'s engine the TV\'s default', made?.engines.default === engine?.id);
  // Edit while another phone renames the engine: the new keyword alone goes to the TV, so the other
  // phone's name stays, and Edit opened again at once shows the keyword just saved
  // (docs/bugs/2026-12-18-phone-edit-sends-stale-bookmark.md).
  const editEngine = async () => {
    await page.until("!$live('#setEngineDialog')", 3000);
    await page.until(`$live('[data-engine="${engine?.id}"] [data-action=menu]')`, 5000);
    await click(`[data-engine="${engine?.id}"] [data-action=menu]`);
    await page.until("$live('[role=menu] [data-item=edit]')", 3000);
    await click('[role=menu] [data-item=edit]');
    await page.until("$live('#setEngineKeyword')", 3000);
  };
  await editEngine();
  watcher.send({ t: 'engine', op: 'edit', id: engine?.id, name: 'E2E Renamed' });
  await until(read, (description) => !!description?.engines.list.some((entry) => entry.id === engine?.id && entry.name === 'E2E Renamed'));
  const newKeyword = `${keyword}k`;
  await type('#setEngineKeyword', newKeyword);
  await click('#setEngineSave');
  await editEngine();
  const reopened = await page.run("return $live('#setEngineKeyword').value;");
  await click('#setEngineDialog .btns .btn:not(.primary)');
  const edited = await until(read, (description) => !!description?.engines.list.some((entry) => entry.keyword === newKeyword));
  const both = edited?.engines.list.find((entry) => entry.id === engine?.id);
  check('Edit sends only what changed: the new keyword reaches the TV, another phone\'s new name stays, and Edit opened again shows it',
    both?.name === 'E2E Renamed' && both.keyword === newKeyword && both.url === template && reopened === newKeyword,
    `${JSON.stringify(both)}, reopened with ${reopened}`);
  await page.until(`$live('[data-engine="${engine?.id}"][data-default]')`, 5000);
  await click(`[data-engine="${engine?.id}"] [data-action=menu]`);
  await page.until("$live('[role=menu] [data-item=delete]')", 3000);
  await click('[role=menu] [data-item=delete]');
  await page.until("$live('[role=alertdialog] .btn.danger')", 5000);
  await click('[role=alertdialog] .btn.danger');
  const deleted = await until(read, (description) => !description?.engines.list.some((entry) => entry.id === engine?.id));
  check('Delete, after its question, takes the engine off the TV and Google is the default again',
    !deleted?.engines.list.some((entry) => entry.id === engine?.id) && deleted?.engines.default === 'google', deleted?.engines.default);
  if (defaultBefore && defaultBefore !== 'google') watcher.send({ t: 'set', op: 'set', id: 'searchEngine', value: defaultBefore });
  await click('#librarySheetBack');

  // The TV makes the state's settings number again only when Observation says that something in the description changed
  // (`PhoneSettings.revision`), so a setting it does not see would leave the phone with the old value. Each
  // is changed once and put back. Not these: a PIN may guard the allowed websites, a list's switch converts
  // block lists, and of the voices' 39 languages the first does for all.
  // The same description has the same number, so a setting that is back brings the first one back: a later
  // number of the setting before is not taken for this one's.
  await watcher.until(() => false, 1000); // what the checks before put back is in the state by then
  const number = watcher.state?.settings;
  const timeUntil = async (id: string, value: boolean | string, changed: boolean): Promise<number> => {
    const sent = Date.now();
    watcher.send({ t: 'set', op: 'set', id, value });
    return await watcher.until((s: State) => (s.settings !== number) === changed, 3000) ? Date.now() - sent : Infinity;
  };
  const voice = (entry: Item) => entry.id.startsWith('readAloudVoice.');
  const unseen: string[] = [];
  const took: number[] = [];
  const left = ['allowedSitesOnly', 'allowedSites', 'blockUnsafeSites'];
  const settable = (await read())?.sections.flatMap((section) => section.items)
    .filter((entry) => !entry.hidden && entry.enabled !== false && !left.includes(entry.id) && !entry.id.startsWith('blocklist.'))
    .filter((entry, index, all) => !voice(entry) || index === all.findIndex(voice)) ?? [];
  for (const entry of settable) {
    const other = typeof entry.value === 'boolean' ? !entry.value
      : entry.kind === 'text' ? 'https://number.example/' : entry.choices?.find((choice) => choice.v !== entry.value)?.v;
    if (other === undefined) continue;
    const times = [await timeUntil(entry.id, other, true), await timeUntil(entry.id, entry.value, false)];
    took.push(...times);
    if (times.includes(Infinity)) unseen.push(entry.id);
    // Each costs 3 s, and a few say it.
    if (unseen.length === 5) break;
  }
  check('a change of any setting reaches the phones within a second (the state\'s settings number)',
    unseen.length === 0 && took.length > 80 && Math.max(...took) < 1000,
    unseen.length ? unseen.join(', ') : `${took.length} changes, the slowest after ${Math.max(...took)} ms`);

  // Guest: its own session's settings only, and no engines of its own.
  watcher.send({ t: 'profile', id: 'guest' });
  await watcher.until((s: State) => s.profile?.guest === true, 8000);
  const guest = await until(read, (description) => !item(description, 'cursorSpeed'));
  const guestIDs = guest?.sections.flatMap((section) => section.items.map((entry) => entry.id)).sort() ?? [];
  const guestEngine = await noticeFor({ t: 'engine', op: 'add', name: 'Guest', url: `${origin}/?g=%s`, keyword: '' });
  check('In Guest the description holds Guest\'s settings only, and an engine is refused (guest-settings)',
    JSON.stringify(guestIDs) === JSON.stringify(['boldText', 'darkPages', 'hideStickyBars', 'minimumFontSize', 'searchEngine',
      'textSize', 'userAgent']) && guestEngine === 'guest-settings', `${guestIDs.join(',')} · ${guestEngine}`);
  watcher.send({ t: 'profile', id: 'default' });
  await watcher.until((s: State) => s.profile?.id === 'default', 8000);
  await page.run("$live('#librarySheet').closest('[role=dialog]')?.querySelector('.sheet-head button[aria-label]:last-child')?.click(); return true;");
}
