// The TV's description of its settings (docs/remote.md, Settings on the phone): answered to this
// phone only (`set` with `op: get`), asked again when the state's `settings` number changes, the
// profile changes or the connection comes back. The panel holds no list of settings, titles or
// values of its own: everything it draws is in the description, in the TV's language.

import { useEffect, useSyncExternalStore } from 'react';
import { act } from './profilesData';
import { listen, send, useStore } from './store';
import type { Message } from './types';

export type SettingKind = 'switch' | 'choice' | 'number' | 'text';

export interface SettingItem {
  id: string;
  kind: SettingKind;
  title: string;
  /** The line under the title on the TV. */
  about?: string;
  /** A switch's boolean; a choice's, number's or text's string. */
  value: boolean | string;
  /** A choice's or number's allowed values, in order, with their names. */
  choices?: { v: string; name: string }[];
  /** Not on this tvOS: the panel leaves it out. */
  hidden?: boolean;
  /** False where the TV dims it. */
  enabled?: boolean;
  /** Behind the profile's PIN while it is on (Allowed Websites): a change goes through `act`. */
  locked?: boolean;
}

export interface SettingSection {
  id: string;
  title: string;
  items: SettingItem[];
}

export interface Engine {
  id: string;
  name: string;
  keyword?: string;
  /** A custom engine's address, with %s. */
  url?: string;
  builtIn: boolean;
}

export interface Engines {
  list: Engine[];
  default: string;
  presets: { name: string; url: string; keyword: string }[];
  max: number;
  /** False in Guest, which keeps no engines of its own. */
  editable: boolean;
}

export interface Description {
  sections: SettingSection[];
  engines: Engines;
}

let description: Description | null = null;
const listeners = new Set<() => void>();

listen((message: Message) => {
  if (message.t !== 'set' || message.op !== 'get' || !Array.isArray(message.sections)) return;
  description = { sections: message.sections as SettingSection[], engines: message.engines as Engines };
  for (const listener of listeners) listener();
});

export function useSettings(): Description | null {
  return useSyncExternalStore((listener) => {
    listeners.add(listener);
    return () => listeners.delete(listener);
  }, () => description);
}

/** Asks for the description when the page opens, and again whenever the TV says it changed. */
export function useSettingsList(): void {
  const { state, status } = useStore();
  const revision = state?.settings;
  const profile = state?.profile?.id;
  useEffect(() => {
    if (status === 'open' && revision !== undefined && revision !== null) send({ t: 'set', op: 'get' });
  }, [revision, profile, status]);
}

/** A change; one the TV may answer with `prof pin` (a `locked` item) waits for the PIN and goes again. */
export function setValue(id: string, value: boolean | string, locked = false): void {
  const message = { t: 'set', op: 'set', id, value };
  if (locked) act(message); else send(message);
}
