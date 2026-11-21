// What holding every native-tests slot and the xcode-build lock during the merge gate's e2e step
// would have cost, read from devlock's own logs (docs/bugs/2026-11-21-e2e-load-rises-during-run.md).
//
//   mise exec -- bun docs/research/2026-11-21-gate-e2e-load-probe/lock-costs.mts ~/.local/state/devlock
//
// A hold is an acquire and its release (or the "broke" line when devlock freed a dead holder's
// slot). The gate's e2e step is the last remote-e2e hold inside a merge-gate hold whose reason has
// --e2e. "This repo" is told apart from other projects by the reasons this repo's scripts give.
// Prints counts and durations only, no reasons, so the output names no other project.
import { readFileSync } from 'node:fs';
import { join } from 'node:path';

interface Hold { start: number; end: number; reason: string }

function holds(dir: string, name: string): Hold[] {
  const open = new Map<string, Hold>();
  const done: Hold[] = [];
  for (const line of readFileSync(join(dir, `${name}.log`), 'utf8').split('\n')) {
    const m = /^(\S+ \S+) (\S+) pid=(\d+) owner=(\S+) reason=(.*)$/.exec(line);
    if (!m) continue;
    const [, when, event, pid, owner, reason] = m;
    const t = new Date(when!.replace(' ', 'T')).getTime() / 1000;
    const key = `${pid}/${owner}`;
    if (event === 'acquire' || (event === 'renew' && !open.has(key))) open.set(key, { start: t, end: Infinity, reason: reason! });
    else if (event === 'release' || event === 'broke' || event === 'release-forced') {
      const h = open.get(key);
      if (h) { h.end = t; done.push(h); open.delete(key); }
    }
  }
  const now = Date.now() / 1000;
  for (const h of open.values()) { h.end = now; done.push(h); }
  return done.sort((a, b) => a.start - b.start);
}

const dir = process.argv[2];
if (!dir) { console.error('usage: lock-costs.mts <devlock state dir>'); process.exit(2); }
const native = holds(dir, 'native-tests');
const build = holds(dir, 'xcode-build');
const e2e = holds(dir, 'remote-e2e');
const gates = holds(dir, 'merge-gate').filter((g) => g.reason.includes('--e2e'));

const ours = (h: Hold) => /BrowserCore|ui:only|merge gate|Debug build|fresh-clone|Distribution build/.test(h.reason);
const at = (list: Hold[], t: number) => list.filter((h) => h.start <= t && h.end > t);
/** When only the holders present at t have finished: a gate that took each freed slot and won
 *  every race for it would hold them all then. The lower bound of the wait. */
const presentDone = (list: Hold[], t: number) => Math.max(t, ...at(list, t).map((h) => h.end));
/** The first moment from t on with no holder at all: the wait when the gate loses every race. */
function idle(list: Hold[], t: number): number {
  let until = t;
  for (;;) {
    const busy = at(list, until);
    if (busy.length === 0) return until;
    until = Math.max(...busy.map((h) => h.end));
  }
}

const fmt = (s: number) => (s < 120 ? `${Math.round(s)} s` : `${(s / 60).toFixed(1)} min`);
const pct = (xs: number[], p: number) => [...xs].sort((a, b) => a - b)[Math.min(xs.length - 1, Math.floor(p * xs.length))]!;
const summary = (label: string, xs: number[], f: (x: number) => string = fmt) =>
  console.log(`${label}: median ${f(pct(xs, 0.5))}, p90 ${f(pct(xs, 0.9))}, max ${f(Math.max(...xs))} (n=${xs.length})`);

const first = Math.min(native[0]!.start, build[0]!.start);
console.log(`devlock logs from ${new Date(first * 1000).toISOString().slice(0, 10)}: native-tests ${native.length} holds (${native.filter(ours).length} this repo's), xcode-build ${build.length}, merge-gate with --e2e ${gates.length}`);

const stepLength: number[] = [], lower: number[] = [], upper: number[] = [];
const nativeStarts: number[] = [], otherStarts: number[] = [], buildStarts: number[] = [];
for (const g of gates) {
  const step = e2e.filter((h) => h.start >= g.start && h.end <= g.end + 1).at(-1);
  if (!step) continue; // a docs-only merge, or a gate that stopped before its e2e step
  const t = step.start;
  stepLength.push(step.end - t);
  lower.push(Math.max(presentDone(native, t), presentDone(build, t)) - t);
  upper.push(Math.max(idle(native, t), idle(build, t)) - t);
  const started = native.filter((h) => h.start > t && h.start < step.end);
  nativeStarts.push(started.length);
  otherStarts.push(started.filter((h) => !ours(h)).length);
  buildStarts.push(build.filter((h) => h.start > t && h.start < step.end).length);
}
console.log(`\n${stepLength.length} gates reached their e2e step`);
summary('e2e step', stepLength);
summary('wait to hold every slot, lower bound', lower);
summary('wait to hold every slot, until both locks were idle', upper);
summary('native-tests runs that started during the step', nativeStarts, String);
summary('  of them other projects\'', otherStarts, String);
summary('xcode-build holds that started during the step', buildStarts, String);
console.log(`gates with a native-tests run or a build starting during the step: ${nativeStarts.filter((n, i) => n + buildStarts[i]! > 0).length} of ${nativeStarts.length}`);
summary('merge-gate hold, --e2e gates', gates.map((g) => g.end - g.start));

const longest = native.filter((h) => h.end - h.start > 30 * 60);
console.log(`\nnative-tests holds over 30 min: ${longest.length} (${longest.filter(ours).length} this repo's), longest ${fmt(Math.max(...native.map((h) => h.end - h.start)))}`);
