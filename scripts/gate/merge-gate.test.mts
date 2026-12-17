// The merge gate's options (scripts/merge-gate.sh). --ui-smoke claims a pool simulator, and the pool
// needs devlock: without it the gate must say so before it merges or builds anything, not after
// minutes of builds. With devlock, --ui-smoke goes with --e2e and --continue. These run the gate
// with stubs for git and mise that stop it at its first git call, so nothing is merged or pushed.
//
//   mise run test:scripts

import { afterAll, describe, expect, test } from 'bun:test';
import { spawnSync } from 'node:child_process';
import { chmodSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const gate = new URL('../merge-gate.sh', import.meta.url).pathname;
const scratch = mkdtempSync(join(tmpdir(), 'merge-gate-test-'));
afterAll(() => rmSync(scratch, { recursive: true, force: true }));

let runs = 0;
/** Runs the gate with `args` up to its first git call, which exits 9. Returns its exit status,
 *  its output and the git calls. */
function run(args: string[], { devlock }: { devlock: boolean }) {
  const dir = join(scratch, String(++runs));
  const bin = join(dir, 'bin');
  mkdirSync(bin, { recursive: true });
  const calls = join(dir, 'calls.txt');
  writeFileSync(calls, '');
  const stubs: Record<string, string> = {
    git: `echo "git $*" >> '${calls}'; exit 9`,
    mise: `echo '${dir}'`,
  };
  if (devlock) stubs.devlock = 'exit 0';
  for (const [name, body] of Object.entries(stubs)) {
    writeFileSync(join(bin, name), `#!/bin/sh\n${body}\n`);
    chmodSync(join(bin, name), 0o755);
  }
  const r = spawnSync(gate, args, {
    encoding: 'utf8',
    // Past the gate's own lock, which would otherwise run it again under devlock.
    env: { PATH: `${bin}:/usr/bin:/bin`, WB_MERGE_GATE_LOCKED: '1', WB_WORK_ROOT: join(dir, 'work') },
  });
  return { status: r.status, out: r.stdout + r.stderr, git: readFileSync(calls, 'utf8').trim().split('\n').filter(Boolean) };
}

describe('merge-gate.sh options', () => {
  test('the usage names --ui-smoke', () => {
    const r = run([], { devlock: true });
    expect(r.status).toBe(2);
    expect(r.out).toContain('[--ui-smoke]');
  });

  test('an unknown option stops it before git', () => {
    const r = run(['fix/x', '--ui-smoek'], { devlock: true });
    expect(r.status).toBe(2);
    expect(r.out).toContain('unknown option: --ui-smoek');
    expect(r.git).toEqual([]);
  });

  test('--ui-smoke without devlock stops it before it merges anything, and says why', () => {
    const r = run(['fix/x', '--ui-smoke'], { devlock: false });
    expect(r.status).toBe(2);
    expect(r.out).toContain('--ui-smoke needs the simulator pool, and the pool needs devlock');
    expect(r.git).toEqual([]);
  });

  test('without --ui-smoke, no devlock is needed', () => {
    const r = run(['fix/x', '--e2e'], { devlock: false });
    expect(r.status).toBe(9);
  });

  test('--ui-smoke goes with --e2e: it reaches the fetch', () => {
    const r = run(['fix/x', '--e2e', '--ui-smoke', '-m', 'Merge it'], { devlock: true });
    expect(r.status).toBe(9);
    expect(r.git[0]).toEndWith('fetch -q origin');
  });

  test('--ui-smoke goes with --continue: it skips the merge and checks the merge tree', () => {
    const r = run(['--continue', '--ui-smoke', 'fix/x'], { devlock: true });
    expect(r.status).toBe(9);
    expect(r.git[0]).toContain('diff --name-only --diff-filter=U');
  });
});
