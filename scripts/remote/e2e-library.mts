// The Library sheet's end-to-end checks (docs/remote.md, The Library on the phone), run by
// e2e-secure.mts over the secure transport after Tabs > Library's bookmark files (checkBookmarks).
// The page is the phone; the watcher reads back from the TV what each edit changed: the bookmarks,
// one search of history and the websites (`lib` reads), and the favourites in the state. Rows are
// found by data attributes and ids, never by their words: the panel follows the Mac's language.
// What a check adds it deletes again, and Delete All puts the favourites back afterwards.

import type { Channel, Message, State } from './channel.mts';

export interface LibraryPage {
  run(js: string): Promise<any>;
  until(js: string, ms?: number): Promise<number | null>;
}

export interface LibraryWatcher extends Channel {
  state: State | null;
  until(predicate: (state: State) => unknown, ms?: number): Promise<State | null>;
}

interface Bookmark { id: string; title: string; url: string; fav: boolean }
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
  const click = (selector: string) => page.run(`document.querySelector(${JSON.stringify(selector)}).click(); return true;`);
  const type = (selector: string, text: string) => page.run(`const input = document.querySelector(${JSON.stringify(selector)});
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(input, ${JSON.stringify(text)});
    input.dispatchEvent(new Event('input', { bubbles: true })); await new Promise((done) => setTimeout(done, 100)); return true;`);
  /** A dialog that is gone, or on its way out: its exit animation may never run in a window nobody sees. */
  const gone = (selector: string) =>
    `!document.querySelector('${selector}') || !!document.querySelector('${selector}').closest('[data-exiting]')`;
  const confirm = async () => {
    await page.until("document.querySelector('[role=alertdialog]:not([data-exiting]) .btn.danger')", 5000);
    await click('[role=alertdialog] .btn.danger');
    await page.until(gone('[role=alertdialog]'), 3000);
  };
  /** Opens a row's "…" menu and picks `item`. */
  const menu = async (row: string, item: string) => {
    await page.until(`document.querySelector('${row} [data-action=menu]')`, 5000);
    await click(`${row} [data-action=menu]`);
    await page.until(`document.querySelector('[role=menu] [data-item=${item}]')`, 3000);
    await click(`[role=menu] [data-item=${item}]`);
  };
  const toPage = async (id: string) => {
    if (await page.run("return !!document.getElementById('librarySheetBack');")) {
      await click('#librarySheetBack');
      await page.until("document.getElementById('libraryRoot')", 3000);
    }
    await click(`#libraryRoot [data-page=${id}]`);
  };
  const ours = (list: Bookmark[]) => list.filter((bookmark) => bookmark.url.includes(`lib-${stamp}`));

  // The sheet: Tabs > Library, its root rows, and Favorites.
  await page.run("[...document.querySelectorAll('[role=tab]')].find((tab) => tab.querySelector('.lucide-layers')).click(); return true;");
  await page.until("document.getElementById('libraryButton')", 5000);
  await click('#libraryButton');
  await page.until("document.getElementById('libraryRoot')", 5000);
  const rows = await page.run("return [...document.querySelectorAll('#libraryRoot [data-page]')].map((row) => row.dataset.page);");
  check('Tabs > Library opens on its root list: Favorites, Bookmarks, History, Websites',
    JSON.stringify(rows) === '["favorites","bookmarks","history","websites"]', JSON.stringify(rows));
  const before = await bookmarks();
  const favoritesBefore = before.filter((bookmark) => bookmark.fav);

  // Favorites: add typed addresses, edit name and address, Move to Top, Sort A–Z.
  await toPage('favorites');
  await page.until("document.getElementById('libAdd')", 5000);
  for (const [address, title] of [[`a.example/?lib-${stamp}`, 'Lib A'], [`b.example/?lib-${stamp}`, 'Lib B']]) {
    await click('#libAdd');
    await page.until("document.getElementById('libEditURL')", 3000);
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
  await page.until(`document.querySelector('[data-bm="${idOf(added, 'Lib A')}"]')`, 5000);
  await menu(`[data-bm="${idOf(added, 'Lib A')}"]`, 'edit');
  await page.until("document.getElementById('libEditURL')", 3000);
  await type('#libEditURL', `https://c.example/?lib-${stamp}`);
  await type('#libEditTitle', '  Lib C ');
  await click('#libEditSave');
  let edited = await until(bookmarks, (list) => list.some((b) => b.title === 'Lib C'));
  const c = edited.find((bookmark) => bookmark.title === 'Lib C');
  check('Edit changes a favourite\'s name and address on the TV, by its id', c?.id === idOf(added, 'Lib A')
    && c?.url === `https://c.example/?lib-${stamp}`, JSON.stringify(c));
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
  await page.until("document.getElementById('libSelectBar')", 3000);
  for (const title of ['Lib B', 'Lib C']) await click(`[data-bm="${idOf(sorted, title)}"]`);
  await page.until("document.getElementById('libSelectBar').dataset.count === '2'", 3000);
  await click('#libUnfavoriteSelected');
  const unfavorited = await until(bookmarks, (list) => ours(list).every((b) => !b.fav));
  const startPage = await watcher.until((s) => !s.favorites.some((f) => f.url.includes(`lib-${stamp}`)), 5000);
  check('Select two, Remove from Favorites: both leave the favourites at once and stay bookmarks',
    ours(unfavorited).length === 2 && ours(unfavorited).every((b) => !b.fav) && !!startPage,
    JSON.stringify(ours(unfavorited).map((b) => b.fav)));
  await click('#libSelectDone');

  // Bookmarks: search, Select All of the matches, Make Favorite, then Delete with one question.
  await toPage('bookmarks');
  await page.until("document.getElementById('libBookmarkSearch')", 5000);
  await type('#libBookmarkSearch', `lib-${stamp}`);
  await page.until("document.querySelectorAll('#libBookmarks [data-bm]').length === 2", 5000);
  await click('#libSelect');
  await page.until("document.getElementById('libSelectAll')", 3000);
  await click('#libSelectAll');
  await page.until("document.getElementById('libSelectBar').dataset.count === '2'", 3000);
  await click('#libFavoriteSelected');
  const refavorited = await until(bookmarks, (list) => ours(list).every((b) => b.fav));
  check('Bookmarks: a search, Select All and Make Favorite make the matches favourites again',
    ours(refavorited).length === 2 && ours(refavorited).every((b) => b.fav));
  await page.until("!document.getElementById('libDeleteSelected').hasAttribute('disabled') || document.getElementById('libSelectBar').dataset.count === '0'", 2000);
  if ((await page.run("return document.getElementById('libSelectBar').dataset.count;")) === '0') await click('#libSelectAll');
  await click('#libDeleteSelected');
  const asked = await page.until("document.querySelector('[role=alertdialog]') && /2/.test(document.querySelector('[role=alertdialog]').textContent)", 3000);
  await confirm();
  const deleted = await until(bookmarks, (list) => ours(list).length === 0);
  check('Delete asks once with the count, then takes both from the TV in one command', asked !== null && ours(deleted).length === 0);
  await click('#libSelectDone');

  // History: the TV searches it; delete one entry, a whole site, and Clear the last hour.
  const visit = async (path: string) => {
    watcher.send({ t: 'open', text: `${origin}/?${path}`, newTab: false });
    await watcher.until((s) => s.page?.url === `${origin}/?${path}`, 8000);
  };
  await visit(`lib-${stamp}-one`);
  await visit(`lib-${stamp}-two`);
  await until(() => history(`lib-${stamp}`), (list) => list.length === 2);
  await toPage('history');
  await page.until("document.getElementById('libHistorySearch')", 5000);
  await type('#libHistorySearch', `lib-${stamp}`);
  const found = await page.until("document.querySelectorAll('#libHistory [data-entry]').length === 2", 5000);
  check('History: the TV searches by address and sends the matches, newest first, under a day heading', found !== null
    && (await page.run("return document.querySelector('#libHistory [data-entry]').textContent.length > 0 && document.querySelectorAll('#libHistory .section-h').length === 1;")) === true);
  const firstEntry = String(await page.run("return document.querySelector('#libHistory [data-entry]').dataset.entry;"));
  await menu(`[data-entry="${firstEntry}"]`, 'delete');
  await confirm();
  const afterDelete = await until(() => history(`lib-${stamp}`), (list) => list.length === 1);
  check('Delete takes that entry from the TV\'s history', afterDelete.length === 1 && afterDelete[0].url.endsWith('-one'),
    JSON.stringify(afterDelete.map((e) => e.url)));
  await page.until("document.querySelectorAll('#libHistory [data-entry]').length === 1", 5000);
  const second = String(await page.run("return document.querySelector('#libHistory [data-entry]').dataset.entry;"));
  await menu(`[data-entry="${second}"]`, 'site');
  await confirm();
  const siteGone = await until(() => history('localhost'), (list) => list.length === 0);
  check('Delete All from This Site takes every page of the site from the TV\'s history', siteGone.length === 0);
  await visit(`lib-${stamp}-hour`);
  await until(() => history(`lib-${stamp}-hour`), (list) => list.length === 1);
  await click('#libClear');
  await page.until("document.querySelector('[role=menu] [data-range=hour]')", 3000);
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
  await page.until("document.querySelector('#libWebsites [data-site=localhost]')", 5000);
  await click('#libWebsites [data-site=localhost]');
  await page.until("document.querySelector('#libSiteSettings [data-kind=dark]')", 5000);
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
  await page.until("document.querySelector('#libWebsites [data-site=localhost]')", 5000);
  await click('#libSelect');
  await page.until("document.getElementById('libSelectBar')", 3000);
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
  await page.until("document.getElementById('libDeleteAll')", 5000);
  await click('#libDeleteAll');
  await confirm();
  const noFavorites = await until(bookmarks, (list) => !list.some((b) => b.fav));
  const others = before.filter((b) => !b.fav).length + 1;
  const emptied = await watcher.until((s) => s.favorites.length === 0, 5000);
  check('Delete All on Favorites, after its question, deletes every favourite and leaves the other bookmarks',
    !noFavorites.some((b) => b.fav) && noFavorites.length === others && !!emptied,
    `${noFavorites.length} left`);
  await toPage('bookmarks');
  await page.until("document.getElementById('libDeleteAll')", 5000);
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
  await page.run("document.querySelector('#librarySheet').closest('[role=dialog]')?.querySelector('.sheet-head button[aria-label]:last-child')?.click(); return true;");
}
