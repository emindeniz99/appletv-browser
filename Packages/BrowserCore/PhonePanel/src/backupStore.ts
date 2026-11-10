// Back Up and Restore (docs/remote.md, Backup and Restore): what the TV says each section holds, a
// backup file on its way to the phone in parts, and a file on its way to the TV with the TV's
// preview and report. Its own small store, read with useSyncExternalStore like store.ts; store.ts
// hands it the `backup` and `restore` messages.

import { useSyncExternalStore } from 'react';
import { parts, send, sendParts } from './store';
import type { Message } from './types';

/** The sections in the TV's order (`BackupSection`). */
export const SECTIONS = ['settings', 'bookmarks', 'website', 'blockLists', 'addOns', 'tabs', 'history', 'video'] as const;
export type SectionId = (typeof SECTIONS)[number];
const isSection = (value: unknown): value is SectionId => SECTIONS.includes(value as SectionId);

/** Counts by name (`favorites`, `userscripts`, …), as the TV sends them. */
export type Counts = Record<string, number>;

export interface SectionInfo {
  id: SectionId;
  count: number;
  bytes: number;
  parts: Counts;
  on: boolean;
}

/** One section of a file to restore: what it holds, what is here, what each mode would do. */
export interface PreviewSection {
  id: SectionId;
  file: { count: number; parts: Counts };
  here: { count: number; parts: Counts };
  merge: Counts;
  replace: Counts;
}

export interface FileInfo {
  build: string;
  created: string;
  profile: { name: string; symbol?: string; color?: string };
}

export type Making = { id: string } & (
  | { phase: 'making'; got: number; total: number }
  | { phase: 'ready'; name: string; data: string; bytes: number; left: { addOns: string[]; history: number } }
  | { phase: 'failed'; code: string }
);

export type Restoring = { id: string; name: string } & (
  | { phase: 'sending'; sent: number; total: number }
  | { phase: 'preview'; file: FileInfo; sections: PreviewSection[] }
  | { phase: 'applying' }
  | { phase: 'done'; mode: string; sections: { id: SectionId; report: Counts }[] }
  | { phase: 'failed'; code: string }
);

export interface BackupSnapshot {
  /** Null until the TV answers `info`; 'waiting' meanwhile. */
  info: SectionInfo[] | 'waiting' | null;
  making: Making | null;
  restoring: Restoring | null;
}

let snapshot: BackupSnapshot = { info: null, making: null, restoring: null };
const listeners = new Set<() => void>();
function update(fields: Partial<BackupSnapshot>): void {
  snapshot = { ...snapshot, ...fields };
  for (const listener of listeners) listener();
}
export function useBackup(): BackupSnapshot {
  return useSyncExternalStore((listener) => {
    listeners.add(listener);
    return () => listeners.delete(listener);
  }, () => snapshot);
}

/** The TV's limit for a file (`ProfileBackup.maxFileBytes`); a bigger one is not read at all. */
export const MAX_FILE = 24 * 1024 * 1024;

const number = (value: unknown): number => (typeof value === 'number' && Number.isFinite(value) ? value : 0);
function counts(value: unknown): Counts {
  const out: Counts = {};
  if (value && typeof value === 'object') for (const [key, count] of Object.entries(value)) out[key] = number(count);
  return out;
}
function randomID(): string {
  return [...crypto.getRandomValues(new Uint8Array(6))].map((b) => b.toString(16).padStart(2, '0')).join('');
}

/** The parts of the file the TV is sending, by `seq`, and what its `ready` said. */
let incoming: string[] = [];
let pendingReady: { name: string; bytes: number; left: { addOns: string[]; history: number } } | null = null;

/** A `backup` or `restore` message from the TV. */
export function backupMessage(message: Message): void {
  if (message.t === 'backup') {
    if (message.op === 'info' && Array.isArray(message.sections)) {
      const sections = message.sections.flatMap((item: Record<string, unknown>) => isSection(item?.id)
        ? [{ id: item.id, count: number(item.count), bytes: number(item.bytes), parts: counts(item.parts), on: item.on === true }]
        : []);
      return update({ info: sections });
    }
    const making = snapshot.making;
    if (!making || message.id !== making.id) return;
    if (message.op === 'ready') {
      incoming = [];
      pendingReady = { name: String(message.name || 'WebBrowser-backup.json'), bytes: number(message.bytes), left: {
        addOns: Array.isArray((message.left as { addOns?: unknown })?.addOns)
          ? ((message.left as { addOns: unknown[] }).addOns).map(String) : [],
        history: number((message.left as { history?: unknown })?.history) } };
      update({ making: { id: making.id, phase: 'making', got: 0, total: number(message.parts) } });
    } else if (message.op === 'part' && typeof message.data === 'string' && making.phase === 'making') {
      incoming[number(message.seq)] = message.data;
      const got = incoming.filter((part) => part !== undefined).length;
      if (message.last === true && got === incoming.length && pendingReady) {
        const data = incoming.join('');
        incoming = [];
        update({ making: { id: making.id, phase: 'ready', name: pendingReady.name, data, bytes: pendingReady.bytes,
          left: pendingReady.left } });
      } else {
        update({ making: { ...making, got } });
      }
    } else if (message.op === 'failed') {
      update({ making: { id: making.id, phase: 'failed', code: String(message.code ?? 'busy') } });
    }
    return;
  }
  const restoring = snapshot.restoring;
  if (!restoring || message.id !== restoring.id) return;
  const { id, name } = restoring;
  if (message.op === 'failed') {
    update({ restoring: { id, name, phase: 'failed', code: String(message.code ?? 'restore-failed') } });
  } else if (message.op === 'preview' && Array.isArray(message.sections)) {
    const file = message.file as Record<string, unknown> | undefined;
    const profile = (file?.profile ?? {}) as Record<string, unknown>;
    const sections = message.sections.flatMap((item: Record<string, unknown>) => isSection(item?.id) ? [{
      id: item.id,
      file: { count: number((item.file as Counts)?.count), parts: counts((item.file as { parts?: unknown })?.parts) },
      here: { count: number((item.here as Counts)?.count), parts: counts((item.here as { parts?: unknown })?.parts) },
      merge: counts(item.merge), replace: counts(item.replace),
    }] : []).sort((a, b) => SECTIONS.indexOf(a.id) - SECTIONS.indexOf(b.id));
    update({ restoring: { id, name, phase: 'preview', sections, file: {
      build: String(file?.build ?? ''), created: String(file?.created ?? ''),
      profile: { name: String(profile.name ?? ''), symbol: String(profile.symbol ?? ''), color: String(profile.color ?? '') },
    } } });
  } else if (message.op === 'done' && Array.isArray(message.sections)) {
    const sections = message.sections.flatMap((item: Record<string, unknown>) =>
      isSection(item?.id) ? [{ id: item.id, report: counts(item.report) }] : []);
    update({ restoring: { id, name, phase: 'done', mode: String(message.mode ?? ''), sections } });
  }
}
/** A warning notice came (Guest, locked, busy): stop waiting for an answer that will not come. */
export function backupRefused(): void {
  if (snapshot.info === 'waiting') update({ info: null });
  if (snapshot.making?.phase === 'making' && snapshot.making.total === 0) update({ making: null });
  if (snapshot.restoring?.phase === 'applying') update({ restoring: null });
}

/** Asks the TV what each section holds now. */
export function requestInfo(): void {
  update({ info: send({ t: 'backup', op: 'info' }) ? 'waiting' : null });
}

/** Asks the TV for a file of `sections`; it arrives in parts (`making`). */
export function makeBackup(sections: SectionId[]): void {
  const id = randomID();
  if (send({ t: 'backup', op: 'make', id, sections })) update({ making: { id, phase: 'making', got: 0, total: 0 } });
}

export function closeBackup(): void {
  incoming = [];
  pendingReady = null;
  update({ making: null });
}

/** Sends a file the user picked to the TV, in parts; the TV answers with a preview. */
export async function restoreFile(file: File): Promise<void> {
  const id = randomID();
  const name = file.name || 'backup';
  const fail = (code: string) => update({ restoring: { id, name, phase: 'failed', code } });
  if (file.size > MAX_FILE) return fail('restore-too-large');
  update({ restoring: { id, name, phase: 'sending', sent: 0, total: 0 } });
  let text: string;
  try {
    text = await file.text();
  } catch {
    return fail('restore-failed');
  }
  if (new TextEncoder().encode(text).length > MAX_FILE) return fail('restore-too-large');
  const all = parts(text, id, 'restore');
  const current = () => snapshot.restoring?.id === id && snapshot.restoring.phase === 'sending';
  update({ restoring: { id, name, phase: 'sending', sent: 0, total: all.length } });
  const sent = await sendParts(all, current, (count) => {
    if (current() && (count % 20 === 0 || count === all.length)) {
      update({ restoring: { id, name, phase: 'sending', sent: count, total: all.length } });
    }
  });
  if (!sent) fail('restore-failed');
}

/** Restores `sections` of the previewed file; the TV answers `done`. */
export function applyRestore(sections: SectionId[], mode: 'merge' | 'replace'): void {
  const current = snapshot.restoring;
  if (current?.phase !== 'preview' || !sections.length) return;
  if (send({ t: 'restore', op: 'apply', id: current.id, sections, mode })) {
    update({ restoring: { id: current.id, name: current.name, phase: 'applying' } });
  }
}

/** Forgets the file: the TV drops a preview it holds. */
export function closeRestore(): void {
  const current = snapshot.restoring;
  if (current?.phase === 'preview') send({ t: 'restore', op: 'cancel', id: current.id });
  update({ restoring: null });
}
