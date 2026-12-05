// Relaunching the app in a tvOS simulator so that it ends up in front.
//
// `simctl terminate` returns before tvOS (PineBoard) has handled the old copy's death; PineBoard then
// asks for its Home screen (HeadBoard) "for reason: App died". When `simctl launch` reached PineBoard
// before that request, the Home screen opened over the new copy a second or two later: the app went
// to the background and its phone-remote server stopped, and the next check could not reach it
// (docs/bugs/2026-11-08-e2e-failed-under-load.md, 2026-11-14; seen in e2e and e2e-secure, at load
// averages of 15 to 150). So relaunch() waits for that Home screen request between the two.
// `launch --terminate-running-process` loses the same race every time (docs/testing.md).
//
// Synchronous, like the execFileSync launches it replaces. tvOS only: an iPhone simulator has no
// PineBoard, so a relaunch there waits the whole `waitMs`.

import { execFileSync, spawn } from 'node:child_process';
import { closeSync, mkdtempSync, openSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { testLaunchArgs } from '../test-launch.mts';

export interface RelaunchTools {
  /** Runs `xcrun <args>`; true when it exited 0. */
  run(args: string[]): boolean;
  /** Starts watching the simulator's log for PineBoard's Home screen requests: how many it logged
   *  since the watch began. */
  watchHome(udid: string): { ready(): boolean; requests(): number; stop(): void };
  sleep(ms: number): void;
  now(): number;
}

/** How relaunch() went: the Home screen came before the launch; the app was not running, so
 *  nothing died; or no Home screen request came within the wait (the launch went ahead anyway). */
export type RelaunchOutcome = 'home' | 'not running' | 'no home request';

const HOME_REQUEST = 'Request to launch kiosk app';

/** Whether `log stream` has started: it prints its filter line first. */
export const streamReady = (text: string): boolean => text.includes('Filtering the log data');

/** How many Home screen requests PineBoard logged in `log stream`'s output. Only log entries count,
 *  the lines that start with a date: the filter line `log stream` prints first quotes the predicate,
 *  which names the request, so a plain search found one before anything died, and relaunch() never
 *  waited (docs/bugs/2026-11-16-e2e-quick-agent-access-no-answer.md). */
export const homeRequests = (text: string): number =>
  text.split('\n').filter((line) => /^\d{4}-\d\d-\d\d /.test(line) && line.includes(HOME_REQUEST)).length;

export const systemTools: RelaunchTools = {
  run(args) {
    try {
      execFileSync('xcrun', args, { stdio: 'ignore' });
      return true;
    } catch {
      return false;
    }
  },
  watchHome(udid) {
    const dir = mkdtempSync(join(tmpdir(), 'wb-relaunch-'));
    const file = join(dir, 'log');
    const fd = openSync(file, 'w');
    const child = spawn('xcrun', ['simctl', 'spawn', udid, 'log', 'stream', '--style', 'compact', '--predicate',
      `process == "PineBoard" AND eventMessage CONTAINS "${HOME_REQUEST}"`], { stdio: ['ignore', fd, fd] });
    closeSync(fd);
    const text = () => { try { return readFileSync(file, 'utf8'); } catch { return ''; } };
    return {
      ready: () => streamReady(text()),
      requests: () => homeRequests(text()),
      stop: () => { child.kill(); rmSync(dir, { recursive: true, force: true }); },
    };
  },
  sleep(ms) {
    Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);
  },
  now: () => Date.now(),
};

/** Stops the app in simulator `udid` if it runs, waits until tvOS has asked for its Home screen
 *  (at most `waitMs`), then launches it with `testLaunchArgs` and `args`. */
export function relaunch(udid: string, bundle: string, args: string[], tools: RelaunchTools = systemTools,
  waitMs = 10000): RelaunchOutcome {
  const home = tools.watchHome(udid);
  let outcome: RelaunchOutcome;
  try {
    const start = tools.now();
    while (!home.ready() && tools.now() - start < 5000) tools.sleep(100);
    // A request logged before the terminate is not this death's.
    const before = home.requests();
    const seen = () => home.requests() > before;
    if (!tools.run(['simctl', 'terminate', udid, bundle])) {
      outcome = 'not running';
    } else {
      const died = tools.now();
      while (!seen() && tools.now() - died < waitMs) tools.sleep(100);
      outcome = seen() ? 'home' : 'no home request';
    }
  } finally {
    home.stop();
  }
  // Every launch here is a test's: suggestions off first (scripts/test-launch.mts).
  if (!tools.run(['simctl', 'launch', udid, bundle, ...testLaunchArgs, ...args])) throw new Error(`simctl launch ${bundle} failed in ${udid}`);
  return outcome;
}
