// A relaunch must leave the new copy of the app in front. `simctl terminate` returns before tvOS
// has handled the old copy's death, and tvOS then opens the Home screen (HeadBoard) "for reason:
// App died"; when the new launch reached tvOS first, the Home screen opened over it, the app went
// to the background and its phone-remote server stopped (docs/bugs/2026-11-08-e2e-failed-under-load.md).
// These tests drive relaunch() with a fake simulator whose Home screen request comes late.
//
//   mise run test:scripts

import { describe, expect, test } from 'bun:test';
import { homeRequests, relaunch, streamReady, type RelaunchTools } from './relaunch.mts';
import { testLaunchArgs } from '../test-launch.mts';

/** A simulator where the app runs (or not), and tvOS asks for the Home screen `homeAfter` ms after
 *  a terminate. The calls are recorded with the fake clock's time. */
function fakeSim(running: boolean, homeAfter: number | null, earlier = 0) {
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
      requests: () => earlier
        + (terminatedAt !== null && homeAfter !== null && now >= terminatedAt + homeAfter ? 1 : 0),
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

  test('a Home screen request from before the terminate is not this death\'s', () => {
    const { tools, calls } = fakeSim(true, 400, 1);
    expect(relaunch('UDID', 'app', [], tools)).toBe('home');
    expect(Number(calls[1].split(' ')[0])).toBeGreaterThanOrEqual(400);
  });
});

describe('test launch arguments', () => {
  // Search suggestions are on by default (2026-12-05): a test launch that left them on would send
  // what the test types to Google (scripts/test-launch.mts).
  test('every relaunch turns suggestions off before the caller\'s own arguments', () => {
    let launched: string[] = [];
    const { tools } = fakeSim(false, null);
    const run = tools.run;
    tools.run = (args) => {
      if (args[1] === 'launch') launched = args;
      return run(args);
    };
    relaunch('UDID', 'app', ['-a', '1'], tools);
    expect(launched).toEqual(['simctl', 'launch', 'UDID', 'app', ...testLaunchArgs, '-a', '1']);
    expect(testLaunchArgs).toEqual([
      '-settings.searchSuggestions', 'NO', '-WBTestNoRemoteGuide', 'YES', '-settings.hideIdlePointer', 'NO',
      '-icloud.sync', 'NO',
    ]);
  });
});

describe('reading log stream', () => {
  // What `xcrun simctl spawn <udid> log stream --style compact --predicate …` printed on 2026-12-04.
  const header = 'getpwuid_r did not find a match for uid 501\n'
    + 'Filtering the log data using "process == "PineBoard" AND composedMessage CONTAINS "Request to launch kiosk app""\n';
  const request = '2026-12-04 01:53:06.920 Df PineBoard[45557:a7602e5] [com.apple.PineBoard.appDelegate:] '
    + 'Request to launch kiosk app (com.apple.HeadBoard) for reason: App died\n';

  test('the filter line, which quotes the request, is no request: relaunch() never waited before', () => {
    expect(streamReady(header)).toBe(true);
    expect(homeRequests(header)).toBe(0);
  });

  test('each logged request counts', () => {
    expect(homeRequests(header + request)).toBe(1);
    expect(homeRequests(header + request + request)).toBe(2);
  });
});
