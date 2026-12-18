// The Library's lists (docs/remote.md, The Library on the phone): the TV answers each read to this
// phone only (`lib`), and the state says when a list changed (`library`), so a page asks again. The
// TV keeps the lists; this holds the copy the open page shows. History comes a page at a time,
// searched on the TV; bookmarks, Save for Later and websites come whole (each fits its share of the
// keep suite).

import { useEffect, useRef, useSyncExternalStore } from 'react';
import { OwnEdits } from './edits';
import { listen, send, useStore } from './store';
import type { Message } from './types';

export interface LibraryBookmark {
  id: string;
  title: string;
  url: string;
  fav: boolean;
  /** Open as App (C32): a favourite that opens full screen in its own tab. */
  app?: boolean;
}

/** A page of Save for Later, newest saved first. */
export interface SavedPage {
  id: string;
  title: string;
  url: string;
  read: boolean;
  /** Seconds since 1970, when it was saved. */
  at: number;
}

export interface HistoryEntry {
  id: string;
  title: string;
  url: string;
  /** Seconds since 1970, the page's latest visit. */
  at: number;
}

export interface WebsiteSetting {
  /** A `WebsiteSettingsIndex.Kind` name. */
  k: string;
  /** The site's own value (`on`, `desktop`, `125`…); absent where being set says it all. */
  v?: string;
}

export interface Website {
  site: string;
  set: WebsiteSetting[];
}

export interface HistoryList {
  q: string;
  items: HistoryEntry[];
  more: boolean;
  loading: boolean;
}

interface Lists {
  bookmarks: LibraryBookmark[] | null;
  saved: SavedPage[] | null;
  history: HistoryList;
  websites: Website[] | null;
}

/** The TV's limits (LibraryCommand): ids per command, and history entries per page. */
export const MAX_IDS = 300;
export const HISTORY_PAGE = 50;
const MAX_HISTORY = 500;

let lists: Lists = { bookmarks: null, saved: null, history: { q: '', items: [], more: false, loading: false }, websites: null };
const listeners = new Set<() => void>();

function update(fields: Partial<Lists>): void {
  lists = { ...lists, ...fields };
  for (const listener of listeners) listener();
}

export function useLibrary(): Lists {
  return useSyncExternalStore((listener) => {
    listeners.add(listener);
    return () => listeners.delete(listener);
  }, () => lists);
}

const array = <T>(value: unknown): T[] => (Array.isArray(value) ? (value as T[]) : []);

/** The bookmarks as the TV sent them last, and this phone's edits it does not show yet. */
let tvBookmarks: LibraryBookmark[] | null = null;
const ownEdits = new OwnEdits<LibraryBookmark>((bookmark) => bookmark.id);
const showBookmarks = () => update({ bookmarks: tvBookmarks && ownEdits.over(tvBookmarks) });

listen((message: Message) => {
  if (message.t === 'notice' && message.warn !== false) {
    ownEdits.clear();
    if (tvBookmarks) showBookmarks();
    return;
  }
  if (message.t !== 'lib') return;
  if (message.op === 'bookmarks') {
    tvBookmarks = array<LibraryBookmark>(message.items);
    showBookmarks();
  } else if (message.op === 'websites') update({ websites: array<Website>(message.items) });
  else if (message.op === 'saved') update({ saved: array<SavedPage>(message.items) });
  else if (message.op === 'history') {
    // An answer to an older search is dropped; a later page joins the one shown.
    if (message.q !== lists.history.q) return;
    const items = array<HistoryEntry>(message.items);
    const from = Number(message.from) || 0;
    const kept = from === 0 ? [] : lists.history.items.slice(0, from);
    update({ history: { q: lists.history.q, items: [...kept, ...items], more: message.more === true, loading: false } });
  }
});

export const loadBookmarks = () => send({ t: 'lib', op: 'bookmarks' });
export const loadWebsites = () => send({ t: 'lib', op: 'websites' });
export const loadSaved = () => send({ t: 'lib', op: 'saved' });

/** History for `q` from the start: one page, or as many as are shown when it is asked again. */
export function loadHistory(q: string, count = HISTORY_PAGE): void {
  const fresh = q !== lists.history.q;
  update({ history: { q, items: fresh ? [] : lists.history.items, more: fresh ? false : lists.history.more, loading: true } });
  send({ t: 'lib', op: 'history', q, from: 0, count: Math.min(MAX_HISTORY, Math.max(HISTORY_PAGE, count)) });
}

export function moreHistory(): void {
  const { q, items, loading } = lists.history;
  if (loading) return;
  update({ history: { ...lists.history, loading: true } });
  send({ t: 'lib', op: 'history', q, from: items.length, count: HISTORY_PAGE });
}

/** Edit…'s save: only the fields the user changed go to the TV, which keeps the rest as it has
 *  them, and the list here shows them at once (edits.ts). */
export function editBookmark(bookmark: LibraryBookmark, fields: Partial<Pick<LibraryBookmark, 'title' | 'url' | 'app'>>): void {
  if (!Object.keys(fields).length || !send({ t: 'bm', op: 'edit', id: bookmark.id, ...fields })) return;
  ownEdits.put(bookmark, fields);
  showBookmarks();
}

/** A many-item edit: one command, or one per MAX_IDS ids for a larger selection. */
export function sendIds(message: Message, ids: string[]): void {
  for (let at = 0; at < ids.length; at += MAX_IDS) send({ ...message, ids: ids.slice(at, at + MAX_IDS) });
}

/** Loads a list when its page opens, and again when the TV says it changed, the profile changed or
 *  the connection came back. */
export function useList(which: 'bookmarks' | 'saved' | 'history' | 'websites' | 'addOns', load: () => void): void {
  const { state, status } = useStore();
  const revision = state?.library?.[which];
  const profile = state?.profile?.id;
  const latest = useRef(load);
  latest.current = load;
  useEffect(() => {
    if (status === 'open' && revision !== undefined) latest.current();
  }, [revision, profile, status]);
}
