// The merge gate's e2e step reruns a failure only when the Mac was busy during it, at most once,
// and on a new simulator (docs/bugs/2026-11-21-e2e-load-rises-during-run.md): a failure on a quiet
// Mac must stop the gate at once, a busy one must not fail a branch on its own, and nothing may
// loop. Each simulator it makes runs slim, as the laptop's rule and the pool's simulators do, and
// a failing or missing simslim must not stop it. These run scripts/gate/e2e-step.sh with stubs for
// xcrun, simslim and mise; the load is made quiet or busy through WB_GATE_LOAD_MAX (a limit of 0
// makes every look busy).
//
//   mise run test:scripts

import { afterAll, describe, expect, test } from 'bun:test';
import { spawnSync } from 'node:child_process';
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, normalize } from 'node:path';
import { slimProfiles } from '../sim/pool.mts';

const step = new URL('./e2e-step.sh', import.meta.url).pathname;
const scratch = mkdtempSync(join(tmpdir(), 'e2e-step-test-'));
afterAll(() => rmSync(scratch, { recursive: true, force: true }));

let runs = 0;
/** Runs the step against a Mac that is quiet or busy throughout, where e2e:quick gives `outcomes`
 *  in turn and simslim slims, fails or is not installed. Returns its exit status and output, every
 *  xcrun, simslim and mise call, and the kept logs. */
function gate(load: 'quiet' | 'busy', outcomes: ('pass' | 'fail')[], simslim: 'slims' | 'fails' | 'missing' = 'slims') {
  const dir = join(scratch, String(++runs));
  const bin = join(dir, 'bin');
  const logs = join(dir, 'logs');
  mkdirSync(bin, { recursive: true });
  mkdirSync(logs);
  const calls = join(dir, 'calls.txt');
  writeFileSync(join(dir, 'outcomes.txt'), outcomes.join('\n') + '\n');
  writeFileSync(join(bin, 'xcrun'), `#!/bin/sh
echo "xcrun $*" >> '${calls}'
if [ "$2" = create ]; then
  n=$(($(cat '${dir}/sims' 2>/dev/null || echo 0) + 1)); echo $n > '${dir}/sims'; echo "SIM-$n"
fi
`);
  writeFileSync(join(bin, 'mise'), `#!/bin/sh
echo "mise $*" >> '${calls}'
outcome=$(head -1 '${dir}/outcomes.txt'); sed -i '' 1d '${dir}/outcomes.txt'
if [ "$outcome" = pass ]; then echo "62/62 checks passed"; exit 0; fi
echo "FAIL  +63.7s  the phone deletes the open profile"; echo "61/62 checks passed"; exit 1
`);
  chmodSync(join(bin, 'xcrun'), 0o755);
  chmodSync(join(bin, 'mise'), 0o755);
  if (simslim !== 'missing') {
    writeFileSync(join(bin, 'simslim'), `#!/bin/sh
echo "simslim $*" >> '${calls}'
[ "$1" = --version ] && { echo 0.14.0; exit 0; }
${simslim === 'fails' ? 'echo "error: could not write the overrides" >&2; exit 1' : 'exit 0'}
`);
    chmodSync(join(bin, 'simslim'), 0o755);
  }
  const r = spawnSync(step, [join(dir, 'tree'), join(dir, 'Browser.app'), logs, 'fix/some-branch'], {
    encoding: 'utf8',
    env: {
      PATH: `${bin}:${dirname(process.execPath)}:/usr/bin:/bin`,
      WB_GATE_LOAD_MAX: load === 'busy' ? '0' : '1000000',
      WB_GATE_LOAD_WAIT_S: '0',
    },
  });
  const failed = join(logs, 'failed');
  return {
    status: r.status,
    out: r.stdout + r.stderr,
    calls: readFileSync(calls, 'utf8').trim().split('\n'),
    e2eRuns: () => readFileSync(calls, 'utf8').split('\n').filter((c) => c.includes('run e2e:quick')),
    kept: existsSync(failed) ? readdirSync(failed).map((f) => readFileSync(join(failed, f), 'utf8')) : [],
  };
}

describe('e2e-step.sh', () => {
  test('a failure on a quiet Mac is the branch\'s: the step fails at once, with no rerun', () => {
    const g = gate('quiet', ['fail', 'pass']);
    expect(g.status).toBe(1);
    expect(g.out).toContain('E2E FAILED with the load under the limit throughout');
    expect(g.e2eRuns()).toHaveLength(1);
    expect(g.kept).toHaveLength(1);
    expect(g.kept[0]).toContain('FAIL  +63.7s');
  });

  test('a failure on a busy Mac runs once more on a new simulator, and a pass then merges', () => {
    const g = gate('busy', ['fail', 'pass']);
    expect(g.status).toBe(0);
    expect(g.out).toContain('e2e failed while the Mac was busy');
    expect(g.e2eRuns().map((c) => c.split(' ').at(-1))).toEqual(['SIM-1', 'SIM-2']);
    // The first simulator is gone before the second is made, so two never run side by side.
    expect(g.calls.indexOf('xcrun simctl delete SIM-1')).toBeLessThan(g.calls.indexOf('xcrun simctl create MergeGate-e2e Apple TV 4K (2nd generation) com.apple.CoreSimulator.SimRuntime.tvOS-27-2', 1));
    expect(g.calls).toContain('xcrun simctl delete SIM-2');
    // The busy failure's log is kept, though the rerun passed: it is evidence for the load bug.
    expect(g.kept).toHaveLength(1);
  });

  test('two failures on a busy Mac fail the step, say neither is a verdict, and stop there', () => {
    const g = gate('busy', ['fail', 'fail', 'pass']);
    expect(g.status).toBe(1);
    expect(g.out).toContain('E2E FAILED twice, each time while the Mac was busy: not yet a verdict');
    expect(g.e2eRuns()).toHaveLength(2);
    expect(g.kept).toHaveLength(2);
    expect(g.calls.filter((c) => c.startsWith('xcrun simctl delete'))).toEqual(['xcrun simctl delete SIM-1', 'xcrun simctl delete SIM-2']);
  });

  test('a pass on a busy Mac is not run again, and the output says the Mac was busy', () => {
    const g = gate('busy', ['pass']);
    expect(g.status).toBe(0);
    expect(g.e2eRuns()).toHaveLength(1);
    expect(g.out).toContain('passed on a busy Mac');
    expect(g.kept).toHaveLength(0);
  });

  test('each run\'s simulator gets the pool\'s slim profile before its first boot', () => {
    const g = gate('busy', ['fail', 'pass']);
    expect(g.status).toBe(0);
    for (const sim of ['SIM-1', 'SIM-2']) {
      const on = g.calls.findIndex((c) => c.startsWith(`simslim on ${sim} `));
      expect(on).toBeGreaterThan(-1);
      // --preserve-boot-state leaves it shut down, so the slim boot is its first.
      expect(on).toBeLessThan(g.calls.indexOf(`xcrun simctl boot ${sim}`));
      const [, , udid, flag, profile, preserve] = g.calls[on]!.split(' ');
      expect([udid, flag, normalize(profile!), preserve]).toEqual([sim, '--profile', slimProfiles.tv, '--preserve-boot-state']);
    }
    // Never the commands that touch other simulators or delete files.
    expect(g.calls.filter((c) => /^simslim (watch|disk-clean|clone)/.test(c))).toEqual([]);
  });

  test('when simslim on fails, the simulator runs stock and the checks still run', () => {
    const g = gate('quiet', ['pass'], 'fails');
    expect(g.status).toBe(0);
    expect(g.out).toContain('simslim on failed, the simulator runs stock: error: could not write the overrides');
    expect(g.e2eRuns()).toHaveLength(1);
  });

  test('without simslim the simulator runs stock and says so', () => {
    const g = gate('quiet', ['pass'], 'missing');
    expect(g.status).toBe(0);
    expect(g.out).toContain('simslim is not installed: the simulator runs stock');
    expect(g.calls).toContain('xcrun simctl boot SIM-1');
  });

  test('a pass on a quiet Mac prints its count and load, and deletes its simulator', () => {
    const g = gate('quiet', ['pass']);
    expect(g.status).toBe(0);
    expect(g.out).toContain('62/62 checks passed');
    expect(g.out).toContain('[load] under 1000000 throughout the checks');
    expect(g.calls.at(-1)).toBe('xcrun simctl delete SIM-1');
  });
});
