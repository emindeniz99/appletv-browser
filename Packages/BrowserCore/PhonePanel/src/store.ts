// A small store around the TV connection, read with useSyncExternalStore: the connection's
// status, the TV's last state (with when it came, for the playhead), the last notice, and the
// Home Screen address the loader keeps ready. Components never hold a copy of the TV's state.

import { useSyncExternalStore } from 'react';
import { known, t } from './strings';
import type { Message, ShareStatus, State, Status, TVRemote } from './types';

export interface Notice {
  id: number;
  text: string;
  warn: boolean;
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
}

const remote = (window as unknown as { tvRemote: TVRemote }).tvRemote;

let snapshot: Snapshot = {
  status: remote.status,
  state: null,
  stateAt: 0,
  notice: null,
  homeAddress: remote.home?.address ?? '',
  share: { host: remote.share?.host ?? '', status: remote.share?.status ?? 'idle' },
};
const listeners = new Set<() => void>();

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

remote.onstatus = (status) => update({ status });
remote.onmessage = (message) => {
  if (message.t === 'state') {
    update({ state: message as State, stateAt: performance.now() });
  } else if (message.t === 'notice' && typeof message.code === 'string') {
    toast(known(message.code) ? t(message.code) : message.code, message.warn !== false);
  }
};
if (remote.home) remote.home.onchange = () => update({ homeAddress: remote.home?.address ?? '' });
if (remote.share) remote.share.onchange = () => update({ share: { host: remote.share.host, status: remote.share.status } });

// The TV closes a phone that has been silent for 45 s.
setInterval(() => send({ t: 'k' }), 15000);
