// scripts/prune-builds.sh deletes folders of 5 to 10 GB by their names alone, so what it must keep
// matters most: a checkout git still names, the merge gate's own output, and everything when git
// cannot say. The folders here are made for the test; git is a stub that names the worktrees.
//
//   mise run test:scripts

import { afterAll, describe, expect, test } from 'bun:test';
import { spawnSync } from 'node:child_process';
import { chmodSync, mkdirSync, mkdtempSync, readdirSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const script = new URL('./prune-builds.sh', import.meta.url).pathname;
const scratch = mkdtempSync(join(tmpdir(), 'prune-builds-test-'));
afterAll(() => rmSync(scratch, { recursive: true, force: true }));

let runs = 0;
/** A work folder with `folders` (DerivedData/x, swiftpm/x), 2 MB in each, and a git that names
 *  `worktrees`, or fails. */
function setup(folders: string[], worktrees: string[] | 'fails') {
  const dir = join(scratch, String(++runs));
  const work = join(dir, 'work');
  const bin = join(dir, 'bin');
  mkdirSync(bin, { recursive: true });
  for (const folder of folders) {
    mkdirSync(join(work, folder), { recursive: true });
    writeFileSync(join(work, folder, 'object.o'), Buffer.alloc(2 << 20, 1));
  }
  const names = worktrees === 'fails' ? '' : worktrees.map((path) => `echo 'worktree ${path}'; echo 'HEAD 0'; echo`).join('\n');
  writeFileSync(join(bin, 'git'), `#!/bin/sh\n${worktrees === 'fails' ? 'exit 128' : names}\n`);
  chmodSync(join(bin, 'git'), 0o755);
  const run = (...args: string[]) => {
    const r = spawnSync(script, args, {
      encoding: 'utf8',
      env: { PATH: `${bin}:/usr/bin:/bin`, WB_WORK_ROOT: work, LANG: 'tr_TR.UTF-8' },
    });
    return { status: r.status, out: r.stdout + r.stderr };
  };
  const left = () =>
    ['DerivedData', 'swiftpm'].flatMap((kind) => {
      try {
        return readdirSync(join(work, kind)).map((name) => `${kind}/${name}`);
      } catch {
        return [];
      }
    });
  return { work, run, left };
}

const LIVE = ['/x/browser', '/x/work/wt-live', '/x/work/tools-odd'];
const KEPT = [
  'DerivedData/browser',
  'DerivedData/browser-distribution',
  'DerivedData/merge',
  'DerivedData/merge-sim',
  'DerivedData/merge-uitests',
  'DerivedData/wt-live',
  'swiftpm/merge',
  'swiftpm/tools-browser',
  'swiftpm/tools-merge-worktree',
  'swiftpm/tools-odd',
  'swiftpm/wt-live',
];
const DEAD = ['DerivedData/wt-dead', 'DerivedData/wt-dead-distribution', 'swiftpm/tools-wt-dead', 'swiftpm/wt-live-2'];

describe('prune-builds.sh', () => {
  test('without --yes it lists what would go and deletes nothing', () => {
    const w = setup([...KEPT, ...DEAD], LIVE);
    const r = w.run();
    expect(r.status).toBe(0);
    for (const folder of DEAD) expect(r.out).toContain(`GB  ${folder}\n`);
    for (const folder of KEPT) expect(r.out).not.toContain(` ${folder}\n`);
    expect(r.out).toContain('4 folders');
    expect(w.left().sort()).toEqual([...KEPT, ...DEAD].sort());
  });

  test('--yes deletes the output of worktrees that are gone, and only that', () => {
    const w = setup([...KEPT, ...DEAD], LIVE);
    expect(w.run('--yes').out).toContain('deleted 4 folders');
    expect(w.left().sort()).toEqual([...KEPT].sort());
    expect(w.run('--yes').out).toContain('no build output of a worktree that is gone');
  });

  test('when git cannot name the worktrees, nothing is deleted', () => {
    for (const worktrees of ['fails', []] as const) {
      const w = setup(DEAD, worktrees === 'fails' ? 'fails' : []);
      const r = w.run('--yes');
      expect(r.status).toBe(1);
      expect(w.left().sort()).toEqual([...DEAD].sort());
    }
  });

  test('a link and an unknown option are left alone', () => {
    const w = setup(['DerivedData/wt-live'], LIVE);
    symlinkSync(join(w.work, 'DerivedData', 'wt-live'), join(w.work, 'DerivedData', 'wt-gone'));
    w.run('--yes');
    expect(w.left().sort()).toEqual(['DerivedData/wt-gone', 'DerivedData/wt-live']);
    expect(w.run('--force').status).toBe(2);
  });

  test('--hint says one line past the limit, else nothing, and deletes nothing', () => {
    const w = setup(DEAD, LIVE);
    expect(w.run('--hint', '1')).toEqual({ status: 0, out: '' });
    const r = w.run('--hint', '0');
    expect(r.status).toBe(0);
    expect(r.out).toBe('more than 0 GB of build output belongs to worktrees that are gone: mise run prune-builds\n');
    expect(w.left().sort()).toEqual([...DEAD].sort());
  });
});
