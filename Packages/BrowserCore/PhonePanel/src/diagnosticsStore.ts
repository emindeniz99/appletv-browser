// The TV's diagnostics log on its way to the phone (docs/remote.md, Diagnostics on the phone):
// `{"t":"diag","op":"get","id"}` asks for it; the TV answers this phone with `ready` and the parts of
// one JSON text, `{"entries":[{"l","k","u","b"}]}`, oldest first, the addresses this phone may not
// see already replaced on the TV. Its own small store, read with useSyncExternalStore like store.ts.

import { useSyncExternalStore } from 'react';
import { listen, send } from './store';

/** The kinds the TV sorts each line into (`DiagnosticsEntry.Kind`), in the filter's order. */
export const KINDS = ['launch', 'page', 'process', 'video', 'blockLists', 'remote', 'memory', 'other'] as const;
export type Kind = (typeof KINDS)[number];

export interface DiagEntry {
  /** The line as the TV sent it, for the file. */
  line: string;
  /** ISO 8601, from the line. */
  time: string;
  message: string;
  kind: Kind;
  /** An unexpected end: the run ended in front, a web content process ended, memory ran short. */
  unexpected: boolean;
  build?: string;
}

export type DiagState =
  | { phase: 'idle' }
  | { phase: 'loading'; id: string; got: number; total: number }
  | { phase: 'ready'; id: string; build: string; entries: DiagEntry[] }
  | { phase: 'failed' };

let snapshot: DiagState = { phase: 'idle' };
const listeners = new Set<() => void>();
function update(next: DiagState): void {
  snapshot = next;
  for (const listener of listeners) listener();
}
export function useDiagnostics(): DiagState {
  return useSyncExternalStore((listener) => {
    listeners.add(listener);
    return () => listeners.delete(listener);
  }, () => snapshot);
}

/** "2026-11-10T02:59:34Z remote [profile 2] Server listening": the time, then the message without
 *  the category and the profile's tag. */
export function parseLine(line: string, kind: Kind, unexpected: boolean, build?: string): DiagEntry {
  const [time = '', , ...rest] = line.split(' ');
  const message = rest.join(' ').replace(/^\[profile \d+\] /, '');
  return { line, time, message, kind, unexpected, build };
}

let parts: string[] = [];
let build = '';
let timer = 0;

/** Asks the TV for its log; the page shows it once every part came. */
export function requestLog(): void {
  const id = [...crypto.getRandomValues(new Uint8Array(6))].map((b) => b.toString(16).padStart(2, '0')).join('');
  parts = [];
  clearTimeout(timer);
  if (!send({ t: 'diag', op: 'get', id })) return update({ phase: 'failed' });
  update({ phase: 'loading', id, got: 0, total: 0 });
  timer = setTimeout(() => {
    if (snapshot.phase === 'loading' && snapshot.id === id) update({ phase: 'failed' });
  }, 20000);
}

export function clearLog(): void {
  send({ t: 'diag', op: 'clear' });
}

const KIND_SET = new Set<string>(KINDS);

listen((message) => {
  // Clear Log went through: the page reads the (now short) log again. A refusal while waiting for
  // the log (locked, busy) ends the wait.
  if (message.t === 'notice') {
    if (message.code === 'diag-cleared') requestLog();
    else if (message.warn !== false && snapshot.phase === 'loading') update({ phase: 'failed' });
    return;
  }
  if (message.t !== 'diag' || snapshot.phase !== 'loading' || message.id !== snapshot.id) return;
  const { id } = snapshot;
  if (message.op === 'ready') {
    build = String(message.build ?? '');
    update({ phase: 'loading', id, got: 0, total: Number(message.parts) || 0 });
  } else if (message.op === 'part' && typeof message.data === 'string') {
    parts[Number(message.seq) || 0] = message.data;
    const got = parts.filter((part) => part !== undefined).length;
    if (message.last !== true || got !== parts.length) return update({ phase: 'loading', id, got, total: snapshot.total });
    clearTimeout(timer);
    try {
      const items = (JSON.parse(parts.join('')) as { entries?: unknown[] }).entries ?? [];
      const entries = items.flatMap((item) => {
        const { l, k, u, b } = (item ?? {}) as { l?: unknown; k?: unknown; u?: unknown; b?: unknown };
        if (typeof l !== 'string') return [];
        return [parseLine(l, KIND_SET.has(String(k)) ? (k as Kind) : 'other', u === true, typeof b === 'string' ? b : undefined)];
      });
      update({ phase: 'ready', id, build, entries });
    } catch {
      update({ phase: 'failed' });
    }
    parts = [];
  }
});
