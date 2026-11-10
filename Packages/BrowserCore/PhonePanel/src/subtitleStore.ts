// A subtitle file sent to the TV's player (docs/remote.md, Subtitles from the phone): the file's
// bytes, not its text, go as base64 in parts, since the TV decides how to read an old Windows-1254
// or UTF-16 file. The TV answers with the track it added (its cue count) or why it refused; its
// state then carries the file's name, switch and delay (`media.subtitle`).

import { useSyncExternalStore } from 'react';
import { listen, send, sendParts } from './store';
import type { Message } from './types';

/** The TV's limit (SubtitleFile.maxBytes): a larger file is not read at all. */
export const MAX_SUBTITLE_FILE = 2 * 1024 * 1024;
/** Bytes per part: a multiple of three, so each part's base64 stands alone, and about 11.6 KB of
 *  base64, which keeps a message under the TV's 16 KB with room for its JSON. */
const PART_BYTES = 8700;
/** How long the TV may take to answer once the last part is out. */
const ANSWER_MS = 20000;

export type Subtitling = { id: string; name: string } & (
  | { phase: 'sending'; sent: number; total: number }
  | { phase: 'added'; cues: number }
  | { phase: 'failed'; code: string }
);

let current: Subtitling | null = null;
let answerTimer = 0;
const listeners = new Set<() => void>();

function update(next: Subtitling | null): void {
  current = next;
  for (const listener of listeners) listener();
}

export function useSubtitling(): Subtitling | null {
  return useSyncExternalStore((listener) => {
    listeners.add(listener);
    return () => listeners.delete(listener);
  }, () => current);
}

listen((message: Message) => {
  if (!current) return;
  if (message.t === 'sub' && message.id === current.id) {
    clearTimeout(answerTimer);
    if (message.op === 'added') {
      update({ id: current.id, name: String(message.name || current.name), phase: 'added', cues: Number(message.cues) || 0 });
    } else if (message.op === 'failed') {
      update({ id: current.id, name: current.name, phase: 'failed', code: String(message.code || 'subtitles-failed') });
    }
  } else if (message.t === 'notice' && message.warn !== false && current.phase === 'sending'
    && current.sent === current.total) {
    // Refused before the file was read (locked, busy): the toast says why, and so does the card.
    clearTimeout(answerTimer);
    update({ id: current.id, name: current.name, phase: 'failed', code: String(message.code || 'subtitles-failed') });
  }
});

/** The parts of `bytes`, base64, the last one naming the file. */
export function subtitleParts(bytes: Uint8Array, id: string, name: string): Message[] {
  const out: Message[] = [];
  let at = 0;
  do {
    const chunk = bytes.subarray(at, at + PART_BYTES);
    let binary = '';
    for (let i = 0; i < chunk.length; i++) binary += String.fromCharCode(chunk[i]);
    at += chunk.length;
    const last = at >= bytes.length;
    out.push({ t: 'sub', id, seq: out.length, data: btoa(binary), last, ...(last ? { name } : {}) });
  } while (at < bytes.length);
  return out;
}

/** Sends a subtitle file the user picked to the TV's player. */
export async function sendSubtitles(file: File): Promise<void> {
  const random = crypto.getRandomValues(new Uint8Array(6));
  const id = 's' + [...random].map((b) => b.toString(16).padStart(2, '0')).join('');
  const name = file.name || 'subtitles.srt';
  const fail = (code: string) => update({ id, name, phase: 'failed', code });
  clearTimeout(answerTimer);
  if (file.size > MAX_SUBTITLE_FILE) return fail('subtitles-too-large');
  let bytes: Uint8Array;
  try {
    bytes = new Uint8Array(await file.arrayBuffer());
  } catch {
    return fail('subtitles-failed');
  }
  const all = subtitleParts(bytes, id, name);
  update({ id, name, phase: 'sending', sent: 0, total: all.length });
  const mine = () => current?.id === id;
  const sent = await sendParts(all, mine, (count) => {
    if (mine() && current?.phase === 'sending') update({ id, name, phase: 'sending', sent: count, total: all.length });
  });
  if (!mine()) return;
  if (!sent) return fail('subtitles-failed');
  answerTimer = setTimeout(() => { if (mine() && current?.phase === 'sending') fail('subtitles-failed'); }, ANSWER_MS);
}

/** Forgets the last result, so the card shows only the TV's state. */
export function closeSubtitling(): void {
  clearTimeout(answerTimer);
  update(null);
}

export function subtitleDelay(step: 'earlier' | 'later' | 'reset'): void {
  send({ t: 'sub', op: 'delay', step });
}

export function showSubtitles(on: boolean): void {
  send({ t: 'sub', op: 'show', on });
}

export function removeSubtitles(): void {
  if (send({ t: 'sub', op: 'remove' })) closeSubtitling();
}
