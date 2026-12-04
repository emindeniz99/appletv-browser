// scripts/lock.sh is how every script and task takes a lock. With devlock it must be exactly
// `devlock run`, or the owner's machine loses the limits that keep it from running out of memory;
// without devlock it must still run the command, or a contributor cannot build or test at all.
// These run the wrapper against a PATH with no devlock and against a stub devlock that records
// what it was called with.
//
//   mise run test:scripts

import { afterAll, describe, expect, test } from 'bun:test';
import { spawnSync } from 'node:child_process';
import { chmodSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const wrapper = new URL('./lock.sh', import.meta.url).pathname;
const scratch = mkdtempSync(join(tmpdir(), 'lock-test-'));
afterAll(() => rmSync(scratch, { recursive: true, force: true }));

/** A devlock that writes its arguments, one per line, to calls.txt, then runs the command after --. */
const stubDir = join(scratch, 'bin');
const calls = join(scratch, 'calls.txt');
spawnSync('mkdir', ['-p', stubDir]);
writeFileSync(
  join(stubDir, 'devlock'),
  `#!/bin/sh\nprintf '%s\\n' "$@" > '${calls}'\nwhile [ "$1" != -- ]; do shift; done\nshift\nexec "$@"\n`,
);
chmodSync(join(stubDir, 'devlock'), 0o755);

const plainPath = '/usr/bin:/bin';
function run(args: string[], path = plainPath, env: Record<string, string> = {}) {
  return spawnSync(wrapper, args, { encoding: 'utf8', env: { PATH: path, ...env } });
}

describe('lock.sh without devlock', () => {
  test('runs the command with its arguments and passes on its exit status', () => {
    const r = run(['run', 'native-tests', 'a reason', '60', '--', 'sh', '-c', 'echo "$1|$2"; exit 7', 'sh', 'two words', '--x']);
    expect(r.status).toBe(7);
    expect(r.stdout).toBe('two words|--x\n');
  });

  test('says once, on stderr, that no lock is held, and a nested call says nothing', () => {
    const r = run(['run', 'merge-gate', 'outer', '60', '--', wrapper, 'run', 'xcode-build', 'inner', '60', '--', 'true']);
    expect(r.status).toBe(0);
    expect(r.stdout).toBe('');
    expect(r.stderr.trim().split('\n')).toEqual([
      'lock.sh: devlock is not installed: running without the "merge-gate" lock (or any lock inside it)',
    ]);
  });

  test('replaces itself with the command, so a signal to the job reaches the command', () => {
    // The merge gate stops a failed side's job by its process id; a wrapper left in between would
    // take the signal and leave the build running.
    const proc = Bun.spawnSync([wrapper, 'run', 'x', 'r', '60', '--', 'sh', '-c', 'echo $$'], { env: { PATH: plainPath } });
    expect(proc.stdout.toString().trim()).toBe(String(proc.pid));
  });
});

// The tasks run `-- timeout 1200 swift test`. macOS has no timeout of its own, and GitHub's macOS
// runner has no coreutils: the first CI run on 2026-12-04 died on "exec: timeout: not found" before
// a single test ran. macOS 27 has /usr/bin/timeout, so these use a PATH with only sh and true, as
// a machine without it would have.
const bare = join(scratch, 'bare');
spawnSync('mkdir', ['-p', bare]);
for (const tool of ['/bin/sh', '/usr/bin/true']) spawnSync('ln', ['-sf', tool, join(bare, tool.split('/').pop()!)]);
describe('lock.sh with a timeout in front of the command', () => {
  test('runs the command without the limit, and says so, when the machine has no timeout', () => {
    const r = run(['run', 'native-tests', 'r', '60', '--', 'timeout', '5', 'sh', '-c', 'echo "ran $1"', 'sh', 'one'], bare);
    expect(r.status).toBe(0);
    expect(r.stdout).toBe('ran one\n');
    expect(r.stderr).toContain('lock.sh: no timeout command: running without the 5 s limit');
  });

  test('uses gtimeout, with the same arguments, where only that name exists', () => {
    const dir = join(scratch, 'gnu');
    spawnSync('mkdir', ['-p', dir]);
    const seen = join(scratch, 'gtimeout.txt');
    writeFileSync(join(dir, 'gtimeout'), `#!/bin/sh\nprintf '%s\\n' "$@" > '${seen}'\nshift\nexec "$@"\n`);
    chmodSync(join(dir, 'gtimeout'), 0o755);
    const r = run(['run', 'x', 'r', '60', '--', 'timeout', '7', 'sh', '-c', 'echo ok'], `${dir}:${bare}`);
    expect(r.status).toBe(0);
    expect(r.stdout).toBe('ok\n');
    expect(readFileSync(seen, 'utf8')).toBe(['7', 'sh', '-c', 'echo ok', ''].join('\n'));
  });

  test('leaves a timeout with options alone', () => {
    const r = run(['run', 'x', 'r', '60', '--', 'timeout', '-k', '1', '5', 'true'], bare);
    expect(r.status).not.toBe(0);
  });
});

describe('lock.sh with devlock', () => {
  test('is exactly devlock run with the same arguments', () => {
    rmSync(calls, { force: true });
    const r = run(['run', 'native-tests', 'tests (wt)', '1200', '--', 'sh', '-c', 'echo ran'], `${stubDir}:${plainPath}`);
    expect(r.status).toBe(0);
    expect(r.stdout).toBe('ran\n');
    expect(r.stderr).toBe('');
    expect(readFileSync(calls, 'utf8')).toBe(['run', 'native-tests', 'tests (wt)', '1200', '--', 'sh', '-c', 'echo ran', ''].join('\n'));
  });
});

describe('lock.sh usage', () => {
  for (const args of [[], ['run', 'name', 'reason', '60', 'true'], ['acquire', 'name', 'reason', '60', '--', 'true'], ['run', 'name', 'reason', '60', '--']]) {
    test(`refuses ${JSON.stringify(args)} without running anything`, () => {
      const r = run(args, `${stubDir}:${plainPath}`);
      expect(r.status).toBe(2);
      expect(r.stderr).toContain('usage: scripts/lock.sh run');
    });
  }
});
