// A failed step's log must outlive the next run: the merge gate and the milestone check write each
// step to the same file every time, and on 2026-11-16 a gate's rerun overwrote the only log of
// docs/bugs/2026-11-16-e2e-quick-agent-access-no-answer.md. These run scripts/gate/keep-log.sh, and
// read the two scripts for a failure message that still points at the file the next run overwrites.
//
//   mise run test:scripts

import { afterAll, describe, expect, test } from 'bun:test';
import { spawnSync } from 'node:child_process';
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { basename, dirname, join } from 'node:path';

const here = dirname(new URL(import.meta.url).pathname);
const keep = join(here, 'keep-log.sh');
const scratch = mkdtempSync(join(tmpdir(), 'keep-log-test-'));
afterAll(() => rmSync(scratch, { recursive: true, force: true }));

function run(log: string, label: string) {
  const r = spawnSync(keep, [log, label], { encoding: 'utf8' });
  expect(r.status).toBe(0);
  return r.stdout.trim();
}

describe('keep-log.sh', () => {
  test('copies the log beside it under failed/, named by time, label and log, and prints the path', () => {
    const log = join(scratch, 'e2e.log');
    writeFileSync(log, 'FAIL  with agent access, ui describes the screen\n');
    const kept = run(log, 'fix/remote-panel');
    expect(dirname(kept)).toBe(join(scratch, 'failed'));
    // The branch's slash would make a folder; it becomes a dash.
    expect(basename(kept)).toMatch(/^\d{4}-\d{2}-\d{2}T\d{6}Z-fix-remote-panel-e2e\.log$/);
    expect(readFileSync(kept, 'utf8')).toBe(readFileSync(log, 'utf8'));
  });

  test('a rerun that writes the same log again leaves the kept copy as it was', () => {
    const log = join(scratch, 'test.log');
    writeFileSync(log, 'the failing run\n');
    const first = run(log, 'branch');
    writeFileSync(log, 'the passing rerun\n');
    const second = run(log, 'branch');
    expect(second).not.toBe(first);
    expect(readFileSync(first, 'utf8')).toBe('the failing run\n');
    expect(readFileSync(second, 'utf8')).toBe('the passing rerun\n');
  });

  test('a step that wrote no log still leaves a note, so the failure is not silent', () => {
    const kept = run(join(scratch, 'never-written.log'), 'branch');
    expect(existsSync(kept)).toBe(true);
    expect(readFileSync(kept, 'utf8')).toContain('no log was written');
  });
});

describe('the scripts that keep their logs', () => {
  // A step added later with the old message would point at a file the next run overwrites.
  for (const script of ['merge-gate.sh', 'full-check.sh', 'gate/e2e-step.sh']) {
    test(`${script} names a kept copy in every failure message`, () => {
      const text = readFileSync(join(here, '..', script), 'utf8');
      expect(text).toMatch(/(scripts\/gate|\$here)\/keep-log\.sh/);
      const pointsAtReused = text.split('\n').filter((line) => /log: \$(logs\/|log\b)/.test(line));
      expect(pointsAtReused).toEqual([]);
    });
  }

  // Under `set -e` and `pipefail`, a grep that finds nothing ends the script. On 2026-11-17 an e2e
  // step failed at once on a lock and wrote no FAIL line, so the gate's grep for one ended it:
  // "[gate] ERROR task failed", no kept log and no reason. A grep that only shows lines from a log
  // must not decide the gate.
  for (const script of ['merge-gate.sh', 'gate/e2e-step.sh']) {
    test(`${script}: a grep that shows lines from a log cannot end the gate`, () => {
      const text = readFileSync(join(here, '..', script), 'utf8');
      expect(text).toMatch(/^set -[a-z]*e/m);
      const unguarded = text
        .split('\n')
        .filter((line) => /^\s*grep -E\b.*"\$logs\//.test(line))
        .filter((line) => !/\|\| true\b/.test(line));
      expect(unguarded).toEqual([]);
    });
  }
});
