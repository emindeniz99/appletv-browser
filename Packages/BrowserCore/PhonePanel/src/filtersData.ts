// My Filters as the TV keeps them (docs/remote.md, My Filters on the phone): the active profile's
// rules, their switch, how the last save went and the lists added by address. Answered to this
// phone only (`filters` with `op: get`), asked again when the state's `filters` number changes,
// the profile changes or the connection comes back. The rules go up in parts, as a bookmark file
// does; the TV checks and converts them.

import { useEffect, useSyncExternalStore } from 'react';
import { listen, parts, send, sendParts, toast, useStore } from './store';
import { known, t } from './strings';
import type { Message } from './types';

export interface FilterList {
  id: string;
  name: string;
  url: string;
  on: boolean;
  /** When the TV last fetched it, in seconds since 1970. */
  fetched?: number;
  /** What stopped it, in the TV's words. */
  problem?: string;
}

export interface FiltersFailure {
  code: string;
  /** The first line the converter could not read, as the owner wrote it, and why. */
  line?: number;
  rule?: string;
  reason?: string;
  more?: number;
}

export interface Filters {
  text: string;
  on: boolean;
  rules: number;
  /** `ok` (these rules are in use), `converting`, `failed`, `empty`, `waiting` (not converted yet). */
  status: string;
  /** The longest text, in UTF-8 bytes. */
  max: number;
  maxLists: number;
  /** Block Ads & Trackers is on, and this tvOS can block. */
  blocking: boolean;
  failure?: FiltersFailure;
  lists: FilterList[];
}

let filters: Filters | null = null;
const listeners = new Set<() => void>();
/** A rule the This Site sheet asked to start with ("example.com##"), taken by the page once. */
let pendingRule: string | null = null;

function changed(): void {
  for (const listener of listeners) listener();
}

listen((message: Message) => {
  if (message.t !== 'filters') return;
  if (message.op === 'get' && typeof message.text === 'string') {
    filters = message as unknown as Filters;
    changed();
  } else if (message.op === 'failed' && typeof message.code === 'string') {
    toast(known(message.code) ? t(message.code) : message.code, true);
  }
});

export function useFilters(): Filters | null {
  return useSyncExternalStore((listener) => {
    listeners.add(listener);
    return () => listeners.delete(listener);
  }, () => filters);
}

/** Asks for the rules when the page opens, and again whenever the TV says they changed. */
export function useFiltersList(): void {
  const { state, status } = useStore();
  const revision = state?.filters;
  const profile = state?.profile?.id;
  useEffect(() => {
    if (status === 'open') send({ t: 'filters', op: 'get' });
  }, [revision, profile, status]);
}

/** Sends the rules in parts; false when a part could not be sent. */
export async function saveFilters(text: string): Promise<boolean> {
  const bytes = crypto.getRandomValues(new Uint8Array(6));
  const id = [...bytes].map((b) => b.toString(16).padStart(2, '0')).join('');
  return sendParts(parts(text, id, 'filters'), () => true);
}

export function setFiltersOn(on: boolean): void {
  send({ t: 'filters', op: 'on', value: on });
}

export function addList(url: string, name: string): void {
  send({ t: 'filters', op: 'add', url, name });
}

export function setList(id: string, on: boolean): void {
  send({ t: 'filters', op: 'list', id, value: on });
}

export function removeList(id: string): void {
  send({ t: 'filters', op: 'remove', id });
}

/** The This Site sheet: the page opens with `rule` on a new line at the end of the editor. */
export function startWithRule(rule: string): void {
  pendingRule = rule;
}

export function takePendingRule(): string | null {
  const rule = pendingRule;
  pendingRule = null;
  return rule;
}

export function hasPendingRule(): boolean {
  return pendingRule !== null;
}
