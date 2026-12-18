// Profiles on the phone (docs/remote.md, Profiles on the phone): what the panel waits for after it
// asks the TV to add, edit, delete or copy a profile. The phone never knows which profiles have a
// PIN: it sends every action the same way, and the TV answers one on a profile with a PIN with
// `{t:'prof', op:'pin', id}`. The phone's own pad then takes the four digits (held here until the
// fourth, then sent once as `unlock` and forgotten), and once the TV answers `unlocked` the action
// goes again. A copy between two profiles with a PIN asks for both, one after the other.

import { useSyncExternalStore } from 'react';
import { listen, send } from './store';
import type { Message } from './types';
import type { Counts, SectionId } from './backupStore';

export interface CopySection {
  id: SectionId;
  on: boolean;
  source: { count: number; parts: Counts };
  here: { count: number; parts: Counts };
  merge: Counts;
  replace: Counts;
}

export interface ManageSnapshot {
  /** The phone's pad, for the profile whose PIN the TV asked for: how many digits are typed here. */
  pad: { id: string; digits: number; msg: 'wrong' | 'wait' | null; of?: number } | null;
  /** The action that waits for a PIN, or for the TV's answer. */
  waiting: Message | null;
  /** The last notice the TV gave this phone about a profile, and a count that changes with each. */
  result: { code: string; n: number } | null;
  preview: { from: string; to: string; sections: CopySection[] } | 'waiting' | null;
  copied: { from: string; to: string; sections: { id: SectionId; report: Counts }[] } | 'copying' | null;
}

/** The notice codes about profiles (`ProfileNotice` on the TV), and those that mean it worked. */
export const DONE = new Set(['profile-added', 'profile-saved', 'profile-deleted', 'profile-copied', 'setting-saved']);
const CODES = new Set([...DONE, 'guest-profiles', 'profile-gone', 'profile-default', 'copy-same', 'profiles-full',
  'profile-name-empty', 'profile-name-taken', 'profile-invalid', 'copy-sections', 'locked', 'busy']);

let snapshot: ManageSnapshot = { pad: null, waiting: null, result: null, preview: null, copied: null };
/** The digits, or a pattern's steps as `U`, `D`, `L` and `R`, until the last one. */
let digits: string[] = [];
let results = 0;
const listeners = new Set<() => void>();

function update(fields: Partial<ManageSnapshot>): void {
  snapshot = { ...snapshot, ...fields };
  for (const listener of listeners) listener();
}

export function useManage(): ManageSnapshot {
  return useSyncExternalStore((listener) => {
    listeners.add(listener);
    return () => listeners.delete(listener);
  }, () => snapshot);
}

/** Sends an action on a profile and keeps it, to send again once a PIN the TV asks for is right. */
export function act(message: Message): void {
  update({ waiting: message, result: null, ...(message.op === 'preview' ? { preview: 'waiting' } : {}),
    ...(message.op === 'copy' ? { copied: 'copying' } : {}) });
  send(message);
}

/** A sheet closed: nothing waits any more. */
export function resetManage(): void {
  digits = [];
  update({ pad: null, waiting: null, result: null, preview: null, copied: null });
}

// ---- The phone's pad ---------------------------------------------------------------------------

/** One digit of a PIN, or one step of a pattern (`of` is its length): the last one sends them. */
function padKey(key: string, pattern: boolean): void {
  const pad = snapshot.pad;
  if (!pad || pad.msg === 'wait' || pattern !== !!pad.of) return;
  const length = pad.of ?? 4;
  if (digits.length >= length) return;
  digits.push(key);
  if (digits.length < length) return update({ pad: { ...pad, digits: digits.length, msg: null } });
  send({ t: 'prof', op: 'unlock', id: pad.id, pin: digits.join('') });
  digits = [];
  update({ pad: { ...pad, digits: 0, msg: null } });
}

export function padDigit(digit: number): void {
  padKey(String(digit), false);
}

export function padStep(direction: 'U' | 'D' | 'L' | 'R'): void {
  padKey(direction, true);
}

export function padDelete(): void {
  const pad = snapshot.pad;
  if (!pad) return;
  digits.pop();
  update({ pad: { ...pad, digits: digits.length } });
}

/** Closing the pad gives the action up. */
export function padCancel(): void {
  digits = [];
  update({ pad: null, waiting: null, preview: null, copied: null });
}

// ---- The TV's answers --------------------------------------------------------------------------

const count = (value: unknown): number => (typeof value === 'number' && Number.isFinite(value) ? value : 0);
const counts = (value: unknown): Counts =>
  Object.fromEntries(Object.entries((value ?? {}) as Record<string, unknown>).map(([key, n]) => [key, count(n)]));

listen((message) => {
  if (message.t === 'prof') {
    const id = String(message.id ?? '');
    if (message.op === 'pin' && snapshot.waiting) {
      if (snapshot.pad?.id !== id) digits = [];
      const msg = message.msg === 'wrong' || message.msg === 'wait' ? message.msg : null;
      const of = message.kind === 'pattern' && typeof message.of === 'number' ? Math.min(Math.max(message.of, 4), 6) : undefined;
      update({ pad: { id, digits: digits.length, msg, ...(of ? { of } : {}) } });
    } else if (message.op === 'unlocked') {
      digits = [];
      update({ pad: null });
      if (snapshot.waiting) send(snapshot.waiting);
    } else if (message.op === 'preview' && Array.isArray(message.sections)) {
      const sections = (message.sections as Record<string, unknown>[]).map((section) => ({
        id: section.id as SectionId, on: section.on === true,
        source: { count: count((section.source as Record<string, unknown>)?.count), parts: counts((section.source as Record<string, unknown>)?.parts) },
        here: { count: count((section.here as Record<string, unknown>)?.count), parts: counts((section.here as Record<string, unknown>)?.parts) },
        merge: counts(section.merge), replace: counts(section.replace),
      }));
      update({ preview: { from: String(message.from), to: String(message.to), sections }, waiting: null });
    } else if (message.op === 'copied' && Array.isArray(message.sections)) {
      const sections = (message.sections as Record<string, unknown>[]).map((section) => ({
        id: section.id as SectionId, report: counts(section.report),
      }));
      update({ copied: { from: String(message.from), to: String(message.to), sections }, waiting: null });
    }
  } else if (message.t === 'notice' && typeof message.code === 'string' && snapshot.waiting && CODES.has(message.code)) {
    const failed = !DONE.has(message.code);
    update({
      result: { code: message.code, n: ++results }, waiting: null,
      ...(failed && snapshot.preview === 'waiting' ? { preview: null } : {}),
      ...(failed && snapshot.copied === 'copying' ? { copied: null } : {}),
    });
  }
});
