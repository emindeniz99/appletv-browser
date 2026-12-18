// A small store around the TV connection, read with useSyncExternalStore: the connection's
// status, the TV's last state (with when it came, for the playhead), the last notice, the
// Home Screen address the loader keeps ready, and a bookmark file on its way in or out.
// Components never hold a copy of the TV's state.

import { useSyncExternalStore } from 'react';
import { backupMessage, backupRefused } from './backupStore';
import { known, t } from './strings';
import type { Message, ShareStatus, State, Status, TVRemote } from './types';

export interface Notice {
  id: number;
  text: string;
  warn: boolean;
}

/** What the TV counted in a bookmark file: what it would add (a preview) or added. */
export interface ImportReport {
  favorites: number;
  bookmarks: number;
  duplicates: number;
  skipped: number;
  full: number;
}

/** A bookmark file sent to the TV (docs/remote.md, Bookmarks on the phone). */
export type Importing = { id: string; name: string } & (
  | { phase: 'sending' | 'adding' }
  | { phase: 'preview' | 'done'; report: ImportReport }
  | { phase: 'failed'; code: string }
);

/** The profile's bookmarks as a file, ready to save. */
export interface Exported {
  name: string;
  data: string;
  count: number;
}

export interface Snapshot {
  status: Status;
  state: State | null;
  /** `performance.now()` when `state` came: the TV sends the playhead only when it changes course. */
  stateAt: number;
  notice: Notice | null;
  homeAddress: string;
  /** Open on TV's link: its site and how it went (the loader sends it). */
  share: { host: string; status: ShareStatus };
  importing: Importing | null;
  /** 'waiting' between Export and the TV's answer. */
  exported: Exported | 'waiting' | null;
  /** The last round trip to the TV in whole milliseconds, null until one came back on this
   *  connection (`measureRoundTrip`). */
  roundTrip: number | null;
}

const remote = (window as unknown as { tvRemote: TVRemote }).tvRemote;

let snapshot: Snapshot = {
  status: remote.status,
  state: null,
  stateAt: 0,
  notice: null,
  homeAddress: remote.home?.address ?? '',
  share: { host: remote.share?.host ?? '', status: remote.share?.status ?? 'idle' },
  importing: null,
  exported: null,
  roundTrip: null,
};
const listeners = new Set<() => void>();
/** The keepalive probe last sent, and `performance.now()` when it went (`measureRoundTrip`). */
let probe = 0;
let probeSent = 0;

function update(fields: Partial<Snapshot>): void {
  snapshot = { ...snapshot, ...fields };
  for (const listener of listeners) listener();
}

function subscribe(listener: () => void): () => void {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

export function useStore(): Snapshot {
  return useSyncExternalStore(subscribe, () => snapshot);
}

let noticeId = 0;
let noticeTimer = 0;

/** A short line at the top: what the TV said, or what the phone did. */
export function toast(text: string, warn = false): void {
  clearTimeout(noticeTimer);
  update({ notice: { id: ++noticeId, text, warn } });
  noticeTimer = setTimeout(() => update({ notice: null }), 2200);
}

export function send(message: Message): boolean {
  return remote.send(message);
}

export const transport = remote;

/** Other parts of the panel that read messages of their own (the Library's lists). */
const readers = new Set<(message: Message) => void>();
export function listen(reader: (message: Message) => void): () => void {
  readers.add(reader);
  return () => readers.delete(reader);
}

remote.onstatus = (status) => {
  update({ status, roundTrip: null });
  if (status === 'open') measureRoundTrip();
};
remote.onmessage = (message) => {
  for (const reader of readers) reader(message);
  if (message.t === 'k') {
    // The TV's answer to the last probe; an older one, from before a reconnect, is not timed.
    if (message.p === probe && probeSent) update({ roundTrip: Math.max(0, Math.round(performance.now() - probeSent)) });
  } else if (message.t === 'state') {
    update({ state: message as State, stateAt: performance.now() });
  } else if (message.t === 'notice' && typeof message.code === 'string') {
    toast(known(message.code) ? t(message.code) : message.code, message.warn !== false);
    // Export refused (Guest, locked, busy): stop waiting for the file.
    if (snapshot.exported === 'waiting' && message.warn !== false) update({ exported: null });
    if (message.warn !== false) backupRefused();
  } else if (message.t === 'import') {
    importMessage(message);
  } else if (message.t === 'backup' || message.t === 'restore') {
    backupMessage(message);
  } else if (message.t === 'export' && typeof message.data === 'string') {
    update({ exported: { name: String(message.name || 'bookmarks.html'), data: message.data, count: Number(message.count) || 0 } });
  }
};
if (remote.home) remote.home.onchange = () => update({ homeAddress: remote.home?.address ?? '' });
if (remote.share) remote.share.onchange = () => update({ share: { host: remote.share.host, status: remote.share.status } });

// ---- Keepalive and round trip ----------------------------------------------------------------
// The TV closes a phone that has been silent for 45 s, so a keepalive goes every 15 s. Each carries
// a probe number the TV sends straight back (`k` with `p`, RemoteServer.keepAliveEcho), which
// times the round trip This phone shows ("Home network · 7 ms", C43) over the connection the
// panel already has: no other request, and no address of the TV shown.

/** Sends a keepalive with a new probe: at every connection, when This phone opens, every 15 s. */
export function measureRoundTrip(): void {
  probe = (probe % 1_000_000) + 1;
  probeSent = send({ t: 'k', p: probe }) ? performance.now() : 0;
}

setInterval(measureRoundTrip, 15000);
if (remote.status === 'open') measureRoundTrip();

// ---- Bookmark files --------------------------------------------------------------------------

/** The TV's limit for a file (BookmarkUploads.maxBytes); bigger ones are not read at all. */
const MAX_FILE = 1024 * 1024;
const MAX_READ = 32 * 1024 * 1024;
/** A message holds 16 KB at most; each part stays under this as JSON. */
const MAX_PART_BYTES = 12000;

function count(value: unknown): number {
  return typeof value === 'number' && Number.isFinite(value) ? value : 0;
}

function importMessage(message: Message): void {
  const current = snapshot.importing;
  if (!current || message.id !== current.id) return;
  const { id, name } = current;
  if (message.op === 'preview' || message.op === 'done') {
    const report = { favorites: count(message.favorites), bookmarks: count(message.bookmarks),
      duplicates: count(message.duplicates), skipped: count(message.skipped), full: count(message.full) };
    update({ importing: { id, name, phase: message.op, report } });
  } else if (message.op === 'failed') {
    update({ importing: { id, name, phase: 'failed', code: String(message.code ?? 'import-failed') } });
  }
}

/** A file in parts of at most MAX_PART_BYTES as JSON, never between the halves of a surrogate pair:
 *  a bookmark file (`import`), a backup to restore (`restore`, backupStore.ts), an add-on's file
 *  or code (`addon`, addonsData.ts) or My Filters' rules (`filters`, filtersData.ts). */
export function parts(text: string, id: string, kind: 'import' | 'restore' | 'addon' | 'filters' = 'import'): Message[] {
  const encoder = new TextEncoder();
  const out: Message[] = [];
  let at = 0;
  do {
    let size = 10000;
    for (;;) {
      let end = Math.min(text.length, at + size);
      const code = text.charCodeAt(end - 1);
      if (end < text.length && code >= 0xd800 && code <= 0xdbff) end -= 1;
      const message = { t: kind, id, seq: out.length, data: text.slice(at, end), last: end >= text.length };
      if (encoder.encode(JSON.stringify(message)).length <= MAX_PART_BYTES || size <= 64) {
        out.push(message);
        at = end;
        break;
      }
      size = Math.floor(size / 2);
    }
  } while (at < text.length);
  return out;
}

/** Sends a bookmark file the user picked; the TV answers with a preview (`importing`). */
export async function importFile(file: File): Promise<void> {
  const bytes = crypto.getRandomValues(new Uint8Array(6));
  const id = [...bytes].map((b) => b.toString(16).padStart(2, '0')).join('');
  const name = file.name || 'bookmarks';
  const fail = (code: string) => update({ importing: { id, name, phase: 'failed', code } });
  if (file.size > MAX_READ) return fail('import-too-large');
  update({ importing: { id, name, phase: 'sending' } });
  let text: string;
  try {
    text = await file.text();
  } catch {
    return fail('import-failed');
  }
  // A browser's export can carry every site's icon as a data: address; the TV keeps none.
  text = text.replace(/\s(?:ICON|ICON_URI)\s*=\s*("[^"]*"|'[^']*')/gi, '');
  if (new TextEncoder().encode(text).length > MAX_FILE) return fail('import-too-large');
  if (!(await sendParts(parts(text, id), () => snapshot.importing?.id === id))) fail('import-failed');
}

/** Sends `all` while `current()` holds, pausing to stay under the TV's message rate: it takes 240
 *  messages at once and 120 a second after that. False when one could not be sent. */
export async function sendParts(all: Message[], current: () => boolean, progress?: (sent: number) => void): Promise<boolean> {
  for (let i = 0; i < all.length; i++) {
    if (!current()) return true;
    if (!send(all[i])) return false;
    progress?.(i + 1);
    if (i % 50 === 49) await new Promise((done) => setTimeout(done, 600));
  }
  return true;
}

/** Adds what the preview listed. */
export function addImport(): void {
  const current = snapshot.importing;
  if (current?.phase !== 'preview') return;
  if (send({ t: 'import', id: current.id, op: 'add' })) update({ importing: { id: current.id, name: current.name, phase: 'adding' } });
}

/** Forgets the file: the TV drops a preview it holds. */
export function closeImport(): void {
  const current = snapshot.importing;
  if (current?.phase === 'preview') send({ t: 'import', id: current.id, op: 'cancel' });
  update({ importing: null });
}

export function requestExport(): void {
  update({ exported: send({ t: 'export' }) ? 'waiting' : null });
}

export function closeExport(): void {
  update({ exported: null });
}
