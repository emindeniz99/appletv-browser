// The tabs an end-to-end run opened and left open (docs/bugs/2026-11-14-held-menu-rows-missing.md).
// A check that fails before its own close leaves its tab behind, and the next run in the same
// simulator starts with one more: over a day of runs one simulator held 8, then 14, then 17 tabs,
// and All Tabs' checks then depended on how many there were. e2e.mts and e2e-secure.mts note the
// default profile's tabs when they start, and their exit handler closes any tab that was not there
// then (e2e-secure-cleanup.mts, `--keep-tabs`), as it takes away a PIN a run left.

import { sleep, type State } from './channel.mts';

/** The ids of the tabs in `now` that were not open at the start (`start`, the ids then). */
export function leftBehind(start: readonly string[], now: readonly { id: string }[]): string[] {
  const kept = new Set(start);
  return now.map((tab) => tab.id).filter((id) => !kept.has(id));
}

/** A connection whose `state` follows the TV's (e2e-secure-cleanup.mts's watcher). */
interface Watching {
  state: State | null;
  send(message: Record<string, unknown>): unknown;
  until(predicate: (state: State) => unknown, ms?: number): Promise<State | null>;
}

/** Closes every tab of the open profile that is not in `keep`, and says how many and which pages
 *  they held (the test pages name the check that opened them). True when none is left. Nothing is
 *  closed without a list of tabs to keep: an empty list would mean every tab. */
export async function closeLeftBehind(tv: Watching, keep: readonly string[]): Promise<boolean> {
  if (keep.length === 0) return true;
  const state = await tv.until((s) => s.tabs.length > 0 && !s.phoneLocked, 10000);
  if (!state) {
    console.log('CLEANUP  no tabs to compare: the tabs a run opened may still be open');
    return false;
  }
  const extra = leftBehind(keep, state.tabs);
  const pages = state.tabs.filter((tab) => extra.includes(tab.id)).map((tab) => tab.url || 'start page');
  for (const id of extra) tv.send({ t: 'tab', op: 'close', id });
  const done = extra.length === 0 || !!(await tv.until((s) => leftBehind(keep, s.tabs).length === 0, 10000));
  // The store writes the session two seconds after a change: the caller ends the app next, and
  // closed at once the tabs came back with the next launch (simulator, 2026-11-15).
  if (extra.length > 0) await sleep(3000);
  if (extra.length > 0) {
    console.log(`CLEANUP  closed ${extra.length} tab${extra.length === 1 ? '' : 's'} the run left open: ${pages.join(', ')}`);
  }
  if (!done) console.log('CLEANUP  some tabs the run opened did not close');
  return done;
}
