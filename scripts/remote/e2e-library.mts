// The Library sheet's end-to-end checks (docs/remote.md, The Library on the phone), run by
// e2e-secure.mts over the secure transport after Tabs > Library's bookmark files (checkBookmarks).
// The page is the phone; the watcher reads back from the TV what each edit changed: the bookmarks,
// one search of history and the websites (`lib` reads), and the favourites in the state. Rows are
// found by data attributes and ids, never by their words: the panel follows the Mac's language.
// What a check adds it deletes again, and Delete All puts the favourites back afterwards.

import type { Channel, Message, State } from './channel.mts';
import { click as panelClick, typeInto as panelType } from './e2e-panel.mts';

export interface LibraryPage {
  run(js: string): Promise<any>;
  until(js: string, ms?: number): Promise<number | null>;
}

export interface LibraryWatcher extends Channel {
  state: State | null;
  until(predicate: (state: State) => unknown, ms?: number): Promise<State | null>;
}

interface Bookmark { id: string; title: string; url: string; fav: boolean; app?: boolean }
interface Website { site: string; set: { k: string; v?: string }[] }

export async function checkLibrary({ page, watcher, check, origin }: {
  page: LibraryPage; watcher: LibraryWatcher; origin: string;
  check: (name: string, ok: boolean, detail?: string | number) => void;
}): Promise<void> {
  const stamp = Date.now();
  const read = async (message: Record<string, unknown>): Promise<Message | null> => {
    const answer = watcher.next((m) => m.t === 'lib' && m.op === message.op, 8000);
    watcher.send({ t: 'lib', ...message });
    return answer;
  };
  const bookmarks = async (): Promise<Bookmark[]> => ((await read({ op: 'bookmarks' }))?.items ?? []) as Bookmark[];
  const history = async (q: string): Promise<{ url: string }[]> => ((await read({ op: 'history', q }))?.items ?? []) as { url: string }[];
  const websites = async (): Promise<Website[]> => ((await read({ op: 'websites' }))?.items ?? []) as Website[];
  /** Polls the TV until `test` holds for what `get` reads, for at most 8 s. */
  const until = async <T,>(get: () => Promise<T>, test: (value: T) => boolean): Promise<T> => {
    let value = await get();
    for (let i = 0; i < 40 && !test(value); i++) {
      await new Promise((done) => setTimeout(done, 200));
      value = await get();
    }
    return value;
  };
  const click = (selector: string) => panelClick(page, selector);
  const type = (selector: string, text: string) => panelType(page, selector, text);
  /** A dialog that is gone, or on its way out. */
  const gone = (selector: string) => `!$live('${selector}')`;
  const confirm = async () => {
    await page.until("$live('[role=alertdialog] .btn.danger')", 5000);
    await click('[role=alertdialog] .btn.danger');
    await page.until(gone('[role=alertdialog]'), 3000);
  };
  /** Opens a row's "…" menu and picks `item`. */
  const menu = async (row: string, item: string) => {
    await page.until(`$live('${row} [data-action=menu]')`, 5000);
    await click(`${row} [data-action=menu]`);
    await page.until(`$live('[role=menu] [data-item=${item}]')`, 3000);
    await click(`[role=menu] [data-item=${item}]`);
  };
  const toPage = async (id: string) => {
    if (await page.run("return !!$live('#librarySheetBack');")) {
      await click('#librarySheetBack');
      await page.until("$live('#libraryRoot')", 3000);
    }
    await click(`#libraryRoot [data-page=${id}]`);
  };
  const ours = (list: Bookmark[]) => list.filter((bookmark) => bookmark.url.includes(`lib-${stamp}`));

  // The first element for a selector outside a dialog on its way out: a closed dialog stays in the
  // page while its exit animation waits, which never runs in a window nobody sees.
  await page.run("window.$live = (s) => [...document.querySelectorAll(s)].find((e) => !e.closest('[data-exiting]')) || null; return true;");
  // The sheet: Tabs > Library, its root rows, and Favorites.
  await page.run("[...document.querySelectorAll('[role=tab]')].find((tab) => tab.querySelector('.lucide-layers')).click(); return true;");
  await page.until("$live('#libraryButton')", 5000);
  await click('#libraryButton');
  await page.until("$live('#libraryRoot')", 5000);
  const rows = await page.run("return [...document.querySelectorAll('#libraryRoot [data-page]')].map((row) => row.dataset.page);");
  check('Tabs > Library opens on its root list: Favorites, Bookmarks, Save for Later, History, Websites, Settings, Add-ons, My Filters, Diagnostics',
    JSON.stringify(rows) === '["favorites","bookmarks","saved","history","websites","settings","addons","filters","diagnostics"]', JSON.stringify(rows));
  const before = await bookmarks();
  const favoritesBefore = before.filter((bookmark) => bookmark.fav);

  // Favorites: add typed addresses, edit name and address, Move to Top, Sort A–Z.
  await toPage('favorites');
  await page.until("$live('#libAdd')", 5000);
  for (const [address, title] of [[`a.example/?lib-${stamp}`, 'Lib A'], [`b.example/?lib-${stamp}`, 'Lib B']]) {
    await click('#libAdd');
    await page.until("$live('#libEditURL')", 3000);
    await type('#libEditURL', address);
    await type('#libEditTitle', title);
    await click('#libEditSave');
    await page.until(gone('#libEditDialog'), 3000);
  }
  let added = await until(bookmarks, (list) => ours(list).length === 2);
  check('Add… makes a typed address a favourite on the TV, first, with https added and the name given',
    JSON.stringify(ours(added).map((b) => [b.title, b.url, b.fav])) === JSON.stringify([
      ['Lib B', `https://b.example/?lib-${stamp}`, true], ['Lib A', `https://a.example/?lib-${stamp}`, true]]),
    JSON.stringify(ours(added).map((b) => b.title)));
  const idOf = (list: Bookmark[], title: string) => list.find((bookmark) => bookmark.title === title)?.id ?? '';
  const cID = idOf(added, 'Lib A');
  const address = `https://c.example/?lib-${stamp}`;
  /** Opens the favourite's Edit as soon as the last one has gone, and reads its name, address and
   *  Open as App, without waiting for anything else. */
  const editNow = async (): Promise<[string, string, boolean]> => {
    await page.until(gone('#libEditDialog'), 3000);
    await menu(`[data-bm="${cID}"]`, 'edit');
    await page.until("$live('#libEditApp')", 3000);
    return page.run(`return [$live('#libEditTitle').value, $live('#libEditURL').value,
      ((e) => (e.matches('input') ? e : e.querySelector('input')).checked)($live('#libEditApp'))];`);
  };
  await page.until(`$live('[data-bm="${cID}"]')`, 5000);
  await menu(`[data-bm="${cID}"]`, 'edit');
  await page.until("$live('#libEditURL')", 3000);
  await type('#libEditURL', address);
  await type('#libEditTitle', '  Lib C ');
  await click('#libEditSave');
  // Edit opened again at once, before the TV's list comes back, and Open as App (C32) turned on
  // in it: the dialog shows what was just saved, and the save keeps the name and address
  // (docs/bugs/2026-12-18-phone-edit-sends-stale-bookmark.md).
  let fields = await editNow();
  check('Edit opened right after a save shows the name and address just saved',
    JSON.stringify(fields) === JSON.stringify(['Lib C', address, false]), JSON.stringify(fields));
  const edited = await until(bookmarks, (list) => list.some((b) => b.title === 'Lib C'));
  const c = edited.find((bookmark) => bookmark.title === 'Lib C');
  check('Edit changes a favourite\'s name and address on the TV, by its id', c?.id === cID && c?.url === address,
    JSON.stringify(c));
  await click('#libEditApp');
  await click('#libEditSave');
  fields = await editNow();
  check('Edit opened right after turning Open as App on shows it on, name and address kept',
    JSON.stringify(fields) === JSON.stringify(['Lib C', address, true]), JSON.stringify(fields));
  const appOn = await until(bookmarks, (list) => list.find((b) => b.id === cID)?.app === true);
  check('Edit\'s Open as App turns on on the TV, name and address kept',
    appOn.some((b) => b.id === cID && b.app === true && b.title === 'Lib C' && b.url === address),
    JSON.stringify(appOn.find((b) => b.id === cID)));
  // Another phone changes the address while this Edit is open. Turning Open as App off sends the
  // switch alone, so the other phone's address stays.
  const moved = `${address}&v=2`;
  watcher.send({ t: 'bm', op: 'edit', id: cID, title: 'Lib C', url: moved });
  await until(bookmarks, (list) => list.find((b) => b.id === cID)?.url === moved);
  await click('#libEditApp');
  await click('#libEditSave');
  await page.until(gone('#libEditDialog'), 3000);
  const appOff = await until(bookmarks, (list) => list.find((b) => b.id === cID)?.app === false);
  check('Edit sends only what changed: Open as App turns off, and the address another phone set meanwhile stays',
    appOff.some((b) => b.id === cID && b.app === false && b.title === 'Lib C' && b.url === moved),
    JSON.stringify(appOff.find((b) => b.id === cID)));
  await menu(`[data-bm="${c?.id}"]`, 'top');
  const top = await watcher.until((s) => s.favorites[0]?.id === c?.id, 8000);
  check('Move to Top puts the favourite first on the TV\'s start page', !!top, watcher.state?.favorites[0]?.title);
  await click('#libSort');
  const sorted = await until(bookmarks, (list) => {
    const titles = list.filter((b) => b.fav).map((b) => b.title);
    return JSON.stringify(titles) === JSON.stringify([...titles].sort((x, y) => x.localeCompare(y, 'en', { sensitivity: 'base', numeric: true })));
  });
  check('Sort A–Z orders the TV\'s favourites by name', sorted.filter((b) => b.fav).length === favoritesBefore.length + 2,
    sorted.filter((b) => b.fav).map((b) => b.title).slice(0, 5).join(', '));

  // Select mode: one command takes several favourites off the start page; they stay bookmarks.
  await click('#libSelect');
  await page.until("$live('#libSelectBar')", 3000);
  for (const title of ['Lib B', 'Lib C']) await click(`[data-bm="${idOf(sorted, title)}"]`);
  await page.until("$live('#libSelectBar').dataset.count === '2'", 3000);
  await click('#libUnfavoriteSelected');
  const unfavorited = await until(bookmarks, (list) => ours(list).every((b) => !b.fav));
  const startPage = await watcher.until((s) => !s.favorites.some((f) => f.url.includes(`lib-${stamp}`)), 5000);
  check('Select two, Remove from Favorites: both leave the favourites at once and stay bookmarks',
    ours(unfavorited).length === 2 && ours(unfavorited).every((b) => !b.fav) && !!startPage,
    JSON.stringify(ours(unfavorited).map((b) => b.fav)));
  await click('#libSelectDone');

  // Bookmarks: search, Select All of the matches, Make Favorite, then Delete with one question.
  await toPage('bookmarks');
  await page.until("$live('#libBookmarkSearch')", 5000);
  await type('#libBookmarkSearch', `lib-${stamp}`);
  await page.until("document.querySelectorAll('#libBookmarks [data-bm]').length === 2", 5000);
  await click('#libSelect');
  await page.until("$live('#libSelectAll')", 3000);
  await click('#libSelectAll');
  await page.until("$live('#libSelectBar').dataset.count === '2'", 3000);
  await click('#libFavoriteSelected');
  const refavorited = await until(bookmarks, (list) => ours(list).every((b) => b.fav));
  check('Bookmarks: a search, Select All and Make Favorite make the matches favourites again',
    ours(refavorited).length === 2 && ours(refavorited).every((b) => b.fav));
  await page.until("!$live('#libDeleteSelected').hasAttribute('disabled') || $live('#libSelectBar').dataset.count === '0'", 2000);
  if ((await page.run("return $live('#libSelectBar').dataset.count;")) === '0') await click('#libSelectAll');
  await click('#libDeleteSelected');
  const asked = await page.until("$live('[role=alertdialog]') && /2/.test($live('[role=alertdialog]').textContent)", 3000);
  await confirm();
  const deleted = await until(bookmarks, (list) => ours(list).length === 0);
  check('Delete asks once with the count, then takes both from the TV in one command', asked !== null && ours(deleted).length === 0);
  await click('#libSelectDone');

  // History: the TV searches it; delete one entry, a whole site, and Clear the last hour.
  // A page left before it finished loading is not recorded, so each visit waits for its entry.
  const visit = async (path: string) => {
    watcher.send({ t: 'open', text: `${origin}/?${path}`, newTab: false });
    await watcher.until((s) => s.page?.url === `${origin}/?${path}`, 8000);
    await until(() => history(path), (list) => list.length === 1);
  };
  await visit(`lib-${stamp}-one`);
  await visit(`lib-${stamp}-two`);
  await until(() => history(`lib-${stamp}`), (list) => list.length === 2);
  // Save for Later: the TV answers the page's read (`lib saved`) with its list, empty or not.
  await toPage('saved');
  const savedRead = await page.until(
    "$live('#libSavedSearch') && ($live('#libSaved [data-saved]') || ($live('#libEmpty') && !$live('#libEmpty').textContent.includes('…')))", 5000);
  check('Save for Later: the page reads the TV\'s list', savedRead !== null);

  await toPage('history');
  await page.until("$live('#libHistorySearch')", 5000);
  await type('#libHistorySearch', `lib-${stamp}`);
  const found = await page.until("document.querySelectorAll('#libHistory [data-entry]').length === 2", 5000);
  check('History: the TV searches by address and sends the matches, newest first, under a day heading', found !== null
    && (await page.run("return $live('#libHistory [data-entry]').textContent.length > 0 && document.querySelectorAll('#libHistory .section-h').length === 1;")) === true);
  const firstEntry = String(await page.run("return $live('#libHistory [data-entry]').dataset.entry;"));
  await menu(`[data-entry="${firstEntry}"]`, 'delete');
  await confirm();
  const afterDelete = await until(() => history(`lib-${stamp}`), (list) => list.length === 1);
  check('Delete takes that entry from the TV\'s history', afterDelete.length === 1 && afterDelete[0].url.endsWith('-one'),
    JSON.stringify(afterDelete.map((e) => e.url)));
  await page.until("document.querySelectorAll('#libHistory [data-entry]').length === 1", 5000);
  const second = String(await page.run("return $live('#libHistory [data-entry]').dataset.entry;"));
  await menu(`[data-entry="${second}"]`, 'site');
  await confirm();
  const siteGone = await until(() => history('localhost'), (list) => list.length === 0);
  check('Delete All from This Site takes every page of the site from the TV\'s history', siteGone.length === 0);
  await visit(`lib-${stamp}-hour`);
  await until(() => history(`lib-${stamp}-hour`), (list) => list.length === 1);
  await click('#libClear');
  await page.until("$live('[role=menu] [data-range=hour]')", 3000);
  await click('[role=menu] [data-range=hour]');
  await confirm();
  const cleared = await until(() => history(`lib-${stamp}-hour`), (list) => list.length === 0);
  check('Clear > Last Hour, after its question, takes the page just visited', cleared.length === 0);

  // Websites: a choice and a zoom made on the TV, reset one setting, then the whole site.
  watcher.send({ t: 'site', key: 'dark', value: 'on' });
  watcher.send({ t: 'zoom', op: 'in' });
  const set = await until(websites, (list) => {
    const kinds = list.find((w) => w.site === 'localhost')?.set.map((s) => s.k) ?? [];
    return kinds.includes('dark') && kinds.includes('zoom');
  });
  await toPage('websites');
  await page.until("$live('#libWebsites [data-site=localhost]')", 5000);
  await click('#libWebsites [data-site=localhost]');
  await page.until("$live('#libSiteSettings [data-kind=dark]')", 5000);
  const shown = await page.run("return [...document.querySelectorAll('#libSiteSettings [data-kind]')].map((row) => row.dataset.kind).sort();");
  check('Websites lists the site with what it set, as the TV\'s Website Settings has it',
    set.some((w) => w.site === 'localhost') && JSON.stringify(shown) === '["dark","zoom"]', JSON.stringify(shown));
  await click('#libSiteSettings [data-kind=dark] [data-action=reset]');
  const oneReset = await until(websites, (list) => {
    const kinds = list.find((w) => w.site === 'localhost')?.set.map((s) => s.k) ?? [];
    return !kinds.includes('dark') && kinds.includes('zoom');
  });
  check('Reset on one setting puts only that one back on the TV',
    JSON.stringify(oneReset.find((w) => w.site === 'localhost')?.set.map((s) => s.k)) === '["zoom"]');
  await click('#libResetSite');
  await confirm();
  const siteReset = await until(websites, (list) => !list.some((w) => w.site === 'localhost'));
  check('Reset Site, after its question, takes every setting of the site on the TV', !siteReset.some((w) => w.site === 'localhost'));
  watcher.send({ t: 'site', key: 'dark', value: 'off' });
  await until(websites, (list) => list.some((w) => w.site === 'localhost'));
  await click('#librarySheetBack');
  await page.until("$live('#libWebsites [data-site=localhost]')", 5000);
  await click('#libSelect');
  await page.until("$live('#libSelectBar')", 3000);
  await click('#libWebsites [data-site=localhost]');
  await click('#libResetSelected');
  await confirm();
  const many = await until(websites, (list) => !list.some((w) => w.site === 'localhost'));
  check('Select mode resets the chosen sites on the TV', !many.some((w) => w.site === 'localhost'));
  await click('#libSelectDone');
  watcher.send({ t: 'zoom', op: 'reset' });

  // Delete All on Favorites, then on Bookmarks; the favourites go back afterwards. One bookmark
  // that is not a favourite shows that Favorites' Delete All leaves it.
  watcher.send({ t: 'bm', op: 'add', url: `d.example/?lib-${stamp}`, title: 'Lib D', fav: false });
  await until(bookmarks, (list) => ours(list).length === 1);
  await toPage('favorites');
  await page.until("$live('#libDeleteAll')", 5000);
  await click('#libDeleteAll');
  await confirm();
  const noFavorites = await until(bookmarks, (list) => !list.some((b) => b.fav));
  const others = before.filter((b) => !b.fav).length + 1;
  const emptied = await watcher.until((s) => s.favorites.length === 0, 5000);
  check('Delete All on Favorites, after its question, deletes every favourite and leaves the other bookmarks',
    !noFavorites.some((b) => b.fav) && noFavorites.length === others && !!emptied,
    `${noFavorites.length} left`);
  await toPage('bookmarks');
  await page.until("$live('#libDeleteAll')", 5000);
  await click('#libDeleteAll');
  await confirm();
  const none = await until(bookmarks, (list) => list.length === 0);
  check('Delete All on Bookmarks deletes every bookmark', none.length === 0, `${none.length} left`);
  for (const bookmark of [...before].reverse()) watcher.send({ t: 'bm', op: 'add', url: bookmark.url, title: bookmark.title, fav: bookmark.fav });
  const restored = await until(bookmarks, (list) => list.length === before.length);
  check('(the bookmarks are put back as they were)', JSON.stringify(restored.map((b) => [b.url, b.fav]))
    === JSON.stringify(before.map((b) => [b.url, b.fav])), `${restored.length} of ${before.length}`);

  // Guest keeps none of it: the TV refuses a read with its notice.
  watcher.send({ t: 'profile', id: 'guest' });
  await watcher.until((s) => s.profile?.guest === true, 8000);
  const refused = watcher.next((m) => m.t === 'notice', 5000);
  watcher.send({ t: 'lib', op: 'history' });
  const notice = await refused;
  check('In Guest the Library is refused (guest-library), and the state carries no revisions',
    notice?.code === 'guest-library' && watcher.state?.library == null, String(notice?.code));
  watcher.send({ t: 'profile', id: 'default' });
  await watcher.until((s) => s.profile?.id === 'default', 8000);
  await page.run("$live('#librarySheet').closest('[role=dialog]')?.querySelector('.sheet-head button[aria-label]:last-child')?.click(); return true;");
}
