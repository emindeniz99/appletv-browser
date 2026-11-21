// Waits until the Mac is quiet enough for the merge gate's phone e2e step to be trusted.
//
// The e2e checks have timeouts of seconds (a Guest switch waits 15 s) and run in a simulator on
// the same Mac as other branches' builds and UI tests. At load averages of 41 to 145 a different
// check timed out in each of five gate and agent runs, and every one passed again on a quieter Mac
// (docs/bugs/2026-11-15-e2e-fails-under-heavy-load.md). So the gate waits for the one-minute load
// average to fall under 2 x the logical core count (20 on this 10-core Mac) before it starts the
// checks, and prints what it saw. It never fails the gate: after the wait is used up it says so
// and the checks run anyway. The wait covers only the start: watch-load.mts follows the load while
// the checks run, and the gate judges a failure by that (docs/bugs/2026-11-21-e2e-load-rises-during-run.md).
//
//   bun scripts/gate/wait-for-quiet.mts
//   Environment: WB_GATE_LOAD_MAX (the limit), WB_GATE_LOAD_WAIT_S (the longest wait, default 900).
//   Exit status: 0 the Mac was quiet, 1 the wait ran out.

import { cpus, loadavg } from 'node:os';

export interface QuietTools {
  /** The one-minute load average. */
  load(): number;
  sleep(ms: number): Promise<void>;
  say(line: string): void;
}

export interface QuietOptions {
  /** Quiet means a load average strictly under this. */
  limit: number;
  pollMs: number;
  maxWaitMs: number;
}

export interface QuietResult {
  outcome: 'quiet' | 'timeout';
  /** The load average that ended the wait. */
  load: number;
  waitedMs: number;
}

/** Two runnable threads per core on average: every core busy and one more thread queued behind
 *  it, so a check that needs a few hundred ms of CPU gets it within about a second. On this Mac a
 *  quiet gate (build and package tests side by side) measured 15 to 25 (docs/testing.md); the
 *  failures started well above that, at 41. */
export function quietLimit(logicalCores: number): number {
  return 2 * logicalCores;
}

/** A number of 0 or more from the environment, or the fallback when the variable is unset. */
export function envNumber(name: string, fallback: number, env: Record<string, string | undefined> = process.env): number {
  const raw = env[name];
  if (raw === undefined || raw === '') return fallback;
  const value = Number(raw);
  if (!Number.isFinite(value) || value < 0) throw new Error(`${name} must be a number of 0 or more, not "${raw}"`);
  return value;
}

/** The gate's load limit: WB_GATE_LOAD_MAX, else quietLimit() of this Mac. watch-load.mts judges a
 *  run by the same number this script waits for. */
export function loadLimit(env: Record<string, string | undefined> = process.env): number {
  return envNumber('WB_GATE_LOAD_MAX', quietLimit(cpus().length), env);
}

/** Polls the load until it is under the limit or the wait is used up. The first look is at once,
 *  so a quiet Mac costs no time. */
export async function waitForQuiet(options: QuietOptions, tools: QuietTools): Promise<QuietResult> {
  let waitedMs = 0;
  for (;;) {
    const load = tools.load();
    if (load < options.limit) {
      tools.say(waitedMs === 0
        ? `load ${load.toFixed(1)} is under ${options.limit}: no wait`
        : `load ${load.toFixed(1)} is under ${options.limit} after ${Math.round(waitedMs / 1000)} s`);
      return { outcome: 'quiet', load, waitedMs };
    }
    if (waitedMs >= options.maxWaitMs) {
      tools.say(`WARNING: load ${load.toFixed(1)} is still not under ${options.limit} after ${Math.round(waitedMs / 1000)} s`);
      return { outcome: 'timeout', load, waitedMs };
    }
    tools.say(`load ${load.toFixed(1)}, waiting for under ${options.limit} (waited ${Math.round(waitedMs / 1000)} s of ${Math.round(options.maxWaitMs / 1000)} s)`);
    const step = Math.min(options.pollMs, options.maxWaitMs - waitedMs);
    await tools.sleep(step);
    waitedMs += step;
  }
}

if (import.meta.main) {
  const result = await waitForQuiet(
    {
      limit: loadLimit(),
      pollMs: 15_000,
      maxWaitMs: envNumber('WB_GATE_LOAD_WAIT_S', 900) * 1000,
    },
    {
      load: () => loadavg()[0]!,
      sleep: (ms) => new Promise((resolve) => setTimeout(resolve, ms)),
      say: (line) => console.log(`[load] ${line}`),
    },
  );
  process.exit(result.outcome === 'quiet' ? 0 : 1);
}
