// Runs the merge gate's e2e checks and follows the one-minute load average while they run, so the
// gate can tell a failure on a quiet Mac, which is the branch's, from one on a Mac that got busy
// during the checks, which may be the load's.
//
// wait-for-quiet.mts holds the checks back until the Mac is quiet, but only their start: on
// 2026-11-21 they started at 19.99, other agents' builds and UI runs began beside them, the load
// reached 247, and one check failed; the same gate run again at once passed all 74
// (docs/bugs/2026-11-21-e2e-load-rises-during-run.md). Other projects' simulators load this Mac
// too, and nothing in this repo can hold them off, so the gate cannot keep every run quiet; it can
// see which run was not. Every look counts, the first and the one after the command ends included:
// a failure is called the load's when the load was at or over the limit at any of them.
//
//   bun scripts/gate/watch-load.mts -- <command> [arguments]
//   Environment: WB_GATE_LOAD_MAX (the limit wait-for-quiet.mts waits for).
//   The command's output passes through; [load] lines at the end say what the load was.
//   Exit status: 0 the command passed; 1 it failed and the load stayed under the limit; 3 it
//   failed and the load reached the limit; 2 usage.

import { spawn } from 'node:child_process';
import { constants, loadavg } from 'node:os';
import { loadLimit } from './wait-for-quiet.mts';

export interface WatchTools {
  /** The one-minute load average. */
  load(): number;
  now(): number;
  sleep(ms: number): Promise<void>;
  /** Starts the command; resolves with its exit status. */
  run(): Promise<number>;
}

export interface Watched {
  status: number;
  /** The load at the start, the highest seen and when (ms after the start), and at the end. */
  start: number;
  highest: number;
  highestAtMs: number;
  end: number;
  ms: number;
}

export type Verdict = 'passed' | 'failed' | 'failed-busy';
export const exitStatus: Record<Verdict, number> = { passed: 0, failed: 1, 'failed-busy': 3 };

/** Looks at the load once before the command starts, every pollMs while it runs, and once more
 *  when it has ended. */
export async function watchLoad(pollMs: number, tools: WatchTools): Promise<Watched> {
  const t0 = tools.now();
  const start = tools.load();
  let highest = start;
  let highestAtMs = 0;
  let status: number | undefined;
  const finished = tools.run().then((s) => { status = s; });
  for (;;) {
    await Promise.race([finished, tools.sleep(pollMs)]);
    const load = tools.load();
    if (load > highest) { highest = load; highestAtMs = tools.now() - t0; }
    if (status !== undefined) return { status, start, highest, highestAtMs, end: load, ms: tools.now() - t0 };
  }
}

/** Busy means at or over the limit, as wait-for-quiet.mts counts it. A pass is a pass on any Mac:
 *  the load can slow a check into failing, and the gate does not throw away a run that passed. */
export function verdict(w: Watched, limit: number): Verdict {
  if (w.status === 0) return 'passed';
  return w.highest >= limit ? 'failed-busy' : 'failed';
}

export function report(w: Watched, limit: number): string[] {
  // Two decimals, as sysctl vm.loadavg prints it: 19.99 is under 20, and must not read as 20.0.
  const n = (x: number) => x.toFixed(2);
  const s = (ms: number) => `${Math.round(ms / 1000)} s`;
  if (w.highest < limit) {
    return [`under ${limit} throughout the checks: ${n(w.start)} at the start, ${n(w.highest)} at most, ${n(w.end)} at the end (${s(w.ms)})`];
  }
  const lines = [`the load reached ${n(w.highest)} during the checks, ${s(w.highestAtMs)} in (limit ${limit}): ${n(w.start)} at the start, ${n(w.end)} at the end (${s(w.ms)})`];
  if (w.status === 0) {
    lines.push('passed on a busy Mac: a check whose line says "a fixed wait" rests on one, which the load can fool (docs/bugs/2026-11-21-e2e-refusal-checks-pass-under-load.md)');
  }
  return lines;
}

if (import.meta.main) {
  // Bun drops the first `--` after the script's name, Node keeps it.
  const argv = process.argv.slice(2);
  const [command, ...args] = argv[0] === '--' ? argv.slice(1) : argv;
  if (!command) {
    console.error('usage: bun scripts/gate/watch-load.mts -- <command> [arguments]');
    process.exit(2);
  }
  const limit = loadLimit();
  const watched = await watchLoad(5_000, {
    load: () => loadavg()[0]!,
    now: () => Date.now(),
    sleep: (ms) => new Promise((resolve) => setTimeout(resolve, ms)),
    run: () => new Promise((resolve) => {
      const child = spawn(command, args, { stdio: 'inherit' });
      child.on('error', (error) => { console.error(`watch-load: ${error.message}`); resolve(127); });
      child.on('exit', (code, signal) => resolve(code ?? 128 + (signal ? constants.signals[signal] : 0)));
    }),
  });
  for (const line of report(watched, limit)) console.log(`[load] ${line}`);
  process.exit(exitStatus[verdict(watched, limit)]);
}
