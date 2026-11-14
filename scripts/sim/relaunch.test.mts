// A relaunch must leave the new copy of the app in front. `simctl terminate` returns before tvOS
// has handled the old copy's death, and tvOS then opens the Home screen (HeadBoard) "for reason:
// App died"; when the new launch reached tvOS first, the Home screen opened over it, the app went
// to the background and its phone-remote server stopped (docs/bugs/2026-11-08-e2e-failed-under-load.md).
// These tests drive relaunch() with a fake simulator whose Home screen request comes late.
//
//   mise run test:scripts

import { describe, expect, test } from 'bun:test';
import { relaunch, type RelaunchTools } from './relaunch.mts';

/** A simulator where the app runs (or not), and tvOS asks for the Home screen `homeAfter` ms after
 *  a terminate. The calls are recorded with the fake clock's time. */
function fakeSim(running: boolean, homeAfter: number | null) {
  let now = 0;
  let terminatedAt: number | null = null;
  const calls: string[] = [];
  const tools: RelaunchTools = {
    run: (args) => {
      calls.push(`${now} ${args[1]}`);
      if (args[1] === 'terminate') {
        if (!running) return false;
        terminatedAt = now;
      }
      return true;
    },
    watchHome: () => ({
      ready: () => true,
      seen: () => terminatedAt !== null && homeAfter !== null && now >= terminatedAt + homeAfter,
      stop: () => {},
    }),
    sleep: (ms) => { now += ms; },
    now: () => now,
  };
  return { tools, calls };
}

describe('relaunch', () => {
  test('launches only after tvOS asked for the Home screen, so the Home screen cannot cover the app', () => {
    const { tools, calls } = fakeSim(true, 400);
    expect(relaunch('UDID', 'app', ['-a', '1'], tools)).toBe('home');
    expect(calls[0]).toBe('0 terminate');
    const launchedAt = Number(calls[1].split(' ')[0]);
    expect(calls[1].endsWith('launch')).toBe(true);
    expect(launchedAt).toBeGreaterThanOrEqual(400);
  });

  test('an app that was not running is launched at once: there is no death to wait for', () => {
    const { tools, calls } = fakeSim(false, null);
    expect(relaunch('UDID', 'app', [], tools)).toBe('not running');
    expect(calls).toEqual(['0 terminate', '0 launch']);
  });

  test('a Home screen request that never comes delays the launch by the wait, then launches', () => {
    const { tools, calls } = fakeSim(true, null);
    expect(relaunch('UDID', 'app', [], tools, 3000)).toBe('no home request');
    expect(calls.at(-1)).toMatch(/^\d+ launch$/);
    expect(Number(calls.at(-1)!.split(' ')[0])).toBeGreaterThanOrEqual(3000);
  });
});
