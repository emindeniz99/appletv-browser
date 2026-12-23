// The merge gate's options (scripts/merge-gate.sh). --ui-smoke claims a pool simulator, and the pool
// needs devlock: without it the gate must say so before it merges or builds anything, not after
// minutes of builds. With devlock, --ui-smoke goes with --e2e and --continue. These run the gate
// with stubs for git and mise that stop it at its first git call, so nothing is merged or pushed.
//
// What it pushes is what it tested: those run a copy of the gate in a repository of their own, in a
// temporary folder, with real git, a bare repository beside it as origin and a stub for mise.
//
//   mise run test:scripts

import { afterAll, describe, expect, setDefaultTimeout, test } from 'bun:test';
import { spawnSync } from 'node:child_process';
import { chmodSync, copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

// Dozens of git calls each, on a Mac that may be building: bun's 5 s is too short.
setDefaultTimeout(60_000);

const gate = new URL('../merge-gate.sh', import.meta.url).pathname;
const scratch = mkdtempSync(join(tmpdir(), 'merge-gate-test-'));
afterAll(() => rmSync(scratch, { recursive: true, force: true }));

let runs = 0;
/** Runs the gate with `args` up to its first git call, which exits 9. Returns its exit status,
 *  its output and the git calls. */
function run(
  args: string[],
  { devlock, git, held, tree }: { devlock: boolean; git?: string; held?: string; tree?: boolean },
) {
  const dir = join(scratch, String(++runs));
  const bin = join(dir, 'bin');
  mkdirSync(bin, { recursive: true });
  const calls = join(dir, 'calls.txt');
  writeFileSync(calls, '');
  const stubs: Record<string, string> = {
    git: git ? git.replaceAll('CALLS', calls) : `echo "git $*" >> '${calls}'; exit 9`,
    mise: `echo '${dir}'`,
  };
  if (devlock) stubs.devlock = 'exit 0';
  if (held) mkdirSync(join(dir, 'work', 'merge-held', held), { recursive: true });
  if (tree) mkdirSync(join(dir, 'work', 'merge-worktree'), { recursive: true });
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
    const r = run(['--continue', '--ui-smoke', 'fix/x'], { devlock: true, tree: true });
    // The stub's git says no to everything, so the merge tree fails its first check.
    expect(r.status).toBe(1);
    expect(r.out).toContain('does not hold fix/x');
    expect(r.git[0]).toContain('diff --name-only --diff-filter=U');
  });

  // A conflicted merge left at the shared worktree was removed by the next queued gate
  // (2026-12-18). It now waits in a folder of its own branch.
  test('a merge that stops on conflicts moves to a folder of its branch, where the next gate does not start', () => {
    const git = `echo "git $*" >> 'CALLS'; case "$*" in *"merge --no-ff"*) exit 1 ;; *"worktree move"*) exit 9 ;; *absolute-git-dir*) dirname 'CALLS' ;; esac; exit 0`;
    const r = run(['fix/x'], { devlock: true, git });
    expect(r.status).toBe(9);
    const move = r.git.find((c) => c.includes('worktree move')) ?? '';
    expect(move).toMatch(/merge-worktree \S*merge-held\/fix-x$/);
  });

  test('--continue moves the held merge back before it checks for conflicts', () => {
    const r = run(['--continue', 'fix/x'], { devlock: true, held: 'fix-x' });
    expect(r.status).toBe(9);
    expect(r.git[0]).toMatch(/worktree move \S*merge-held\/fix-x \S*merge-worktree$/);
  });
});

/** A repository of its own with this checkout's gate, a bare origin beside it, and two branches
 *  that change docs/ only, so the gate's path is lint and script tests, both the stub. */
function repository() {
  const dir = join(scratch, `repo-${++runs}`);
  const root = join(dir, 'root');
  const origin = join(dir, 'origin.git');
  const work = join(dir, 'work');
  const tree = join(work, 'merge-worktree');
  const bin = join(dir, 'bin');
  const env = {
    PATH: `${bin}:/usr/bin:/bin`,
    HOME: dir,
    GIT_CONFIG_GLOBAL: '/dev/null',
    GIT_CONFIG_SYSTEM: '/dev/null',
    GIT_AUTHOR_NAME: 'Test',
    GIT_AUTHOR_EMAIL: 'test@example.com',
    GIT_COMMITTER_NAME: 'Test',
    GIT_COMMITTER_EMAIL: 'test@example.com',
    WB_MERGE_GATE_LOCKED: '1',
    WB_WORK_ROOT: work,
  };
  const git = (at: string, ...args: string[]) => {
    const r = spawnSync('git', ['-C', at, ...args], { encoding: 'utf8', env });
    if (r.status !== 0) throw new Error(`git ${args.join(' ')}: ${r.stderr}`);
    return r.stdout.trim();
  };
  const write = (at: string, path: string, text: string) => writeFileSync(join(at, path), text);
  for (const folder of [bin, join(root, 'scripts', 'gate'), join(root, 'docs')]) mkdirSync(folder, { recursive: true });
  for (const script of ['merge-gate.sh', 'lock.sh', 'prune-builds.sh', 'gate/keep-log.sh', 'gate/full-check-passed.sh']) {
    copyFileSync(new URL(`../${script}`, import.meta.url).pathname, join(root, 'scripts', script));
    chmodSync(join(root, 'scripts', script), 0o755);
  }
  write(root, 'scripts/worktree-inputs.sh', '#!/bin/sh\n');
  chmodSync(join(root, 'scripts/worktree-inputs.sh'), 0o755);
  /** `lint` runs in the merged tree when the gate lints it. */
  const lint = (body: string) => {
    write(bin, 'mise', `#!/bin/sh\ncase "$*" in *"where bun") echo '${dir}' ;; *"run lint") cd '${tree}' && { ${body}; } ;; esac\n`);
    chmodSync(join(bin, 'mise'), 0o755);
  };
  lint(':');
  write(root, 'docs/a.md', 'a\n');
  spawnSync('git', ['init', '-q', '--bare', '-b', 'main', origin], { env });
  spawnSync('git', ['init', '-q', '-b', 'main', root], { env });
  git(root, 'add', '.');
  git(root, 'commit', '-qm', 'start');
  git(root, 'remote', 'add', 'origin', origin);
  git(root, 'push', '-q', 'origin', 'main');
  const branch = (name: string, file: string, text: string) => {
    git(root, 'switch', '-qc', name, 'main');
    write(root, file, text);
    git(root, 'add', '.');
    git(root, 'commit', '-qm', name);
    git(root, 'switch', '-q', 'main');
  };
  branch('fix/one', 'docs/one.md', 'one\n');
  branch('fix/two', 'docs/two.md', 'two\n');
  const main = () => git(origin, 'rev-parse', 'main');
  const start = main();
  const gateIt = (...args: string[]) => {
    const r = spawnSync(join(root, 'scripts', 'merge-gate.sh'), args, { encoding: 'utf8', env, cwd: root });
    return { status: r.status, out: r.stdout + r.stderr };
  };
  const recordFullCheck = () => {
    const r = spawnSync(join(root, 'scripts/gate/full-check-passed.sh'), ['record', git(root, 'rev-parse', 'HEAD')], { encoding: 'utf8', env, cwd: root });
    if (r.status !== 0) throw new Error(r.stderr);
  };
  return { root, origin, tree, held: join(work, 'merge-held'), git, write, branch, lint, gate: gateIt, main, start, recordFullCheck };
}

// Four releases went out after the last full check (2026-12-05 to 2026-12-18) while two UI tests
// were failing: the gate runs only a few of them.
describe('a release needs a full check', () => {
  const release = 'release-please--branches--main';

  test('without one it stops before it merges, and says what to run', () => {
    const r = repository();
    r.branch(release, 'docs/notes.md', 'notes\n');
    const run = r.gate(release);
    expect(run.status).toBe(1);
    expect(run.out).toContain('no full check has passed');
    expect(run.out).toContain('mise run full-check');
    expect(existsSync(r.tree)).toBe(false);
    expect(r.main()).toBe(r.start);
  });

  test('a check that passed on main lets it in, also when only documents changed since', () => {
    const r = repository();
    r.recordFullCheck();
    expect(r.gate('fix/one').status).toBe(0);
    r.branch(release, 'docs/notes.md', 'notes\n');
    const run = r.gate(release);
    expect(run.out).toContain('full check passed on');
    expect(run.status).toBe(0);
    expect(r.git(r.origin, 'show', 'main:docs/notes.md')).toBe('notes');
  });

  test('code merged after the check needs a new one', () => {
    const r = repository();
    r.recordFullCheck();
    r.branch('fix/code', 'app.swift', 'let one = 1\n');
    r.git(r.root, 'merge', '-q', '--no-ff', '-m', 'merge code', 'fix/code');
    r.git(r.root, 'push', '-q', 'origin', 'main');
    r.branch(release, 'docs/notes.md', 'notes\n');
    const run = r.gate(`origin/${release}`);
    expect(run.status).toBe(1);
    expect(run.out).toContain('the last one before it');
    // The check on that code opens the way again.
    r.recordFullCheck();
    expect(r.gate(release).status).toBe(0);
  });
});

describe('what merge-gate.sh pushes', () => {
  test('a merge that passes is pushed, and its worktree is gone', () => {
    const r = repository();
    const run = r.gate('fix/one');
    expect(run.out).toContain('to main');
    expect(run.status).toBe(0);
    expect(r.git(r.origin, 'show', 'main:docs/one.md')).toBe('one');
    expect(existsSync(r.tree)).toBe(false);
  });

  // docs/bugs/2026-12-22-merge-gate-continue-pushes-other-than-it-tested.md: the steps read the
  // files, the push sent the commit without the last edit, and the edit went with the worktree.
  test('--continue stops when the finished merge has an edit nobody committed', () => {
    const r = repository();
    r.lint('exit 1');
    expect(r.gate('fix/one').out).toContain('LINT FAILED');
    r.lint(':');
    r.write(r.tree, 'docs/a.md', 'the fix that made lint pass\n');
    const run = r.gate('fix/one', '--continue');
    expect(run.status).toBe(1);
    expect(run.out).toContain('not committed in');
    expect(run.out).toContain('docs/a.md');
    expect(r.main()).toBe(r.start);
    expect(readFileSync(join(r.tree, 'docs/a.md'), 'utf8')).toContain('the fix');
    // Committed, it goes on and pushes that commit.
    r.git(r.tree, 'commit', '-qam', 'fix lint');
    expect(r.gate('fix/one', '--continue').status).toBe(0);
    expect(r.git(r.origin, 'show', 'main:docs/a.md')).toContain('the fix');
  });

  test("--continue stops at the worktree another branch's failed gate left", () => {
    const r = repository();
    r.lint('exit 1');
    expect(r.gate('fix/one').out).toContain('LINT FAILED');
    r.lint(':');
    const run = r.gate('fix/two', '--continue');
    expect(run.status).toBe(1);
    expect(run.out).toContain('holds the merge of fix/one, not of fix/two');
    expect(r.main()).toBe(r.start);
  });

  test('--continue stops when the branch has moved on since its merge, and when there is no merge', () => {
    const r = repository();
    expect(r.gate('fix/one', '--continue').out).toContain('no merge of fix/one to continue');
    r.lint('exit 1');
    r.gate('fix/one');
    r.lint(':');
    r.git(r.root, 'switch', '-q', 'fix/one');
    r.write(r.root, 'docs/one.md', 'one, corrected\n');
    r.git(r.root, 'commit', '-qam', 'correct it');
    r.git(r.root, 'switch', '-q', 'main');
    const run = r.gate('fix/one', '--continue');
    expect(run.status).toBe(1);
    expect(run.out).toContain('does not hold fix/one as it is now');
    expect(r.main()).toBe(r.start);
  });

  test('a merge finished by hand in its held folder is continued and pushed', () => {
    const r = repository();
    r.branch('fix/a', 'docs/a.md', 'theirs\n');
    r.write(r.root, 'docs/a.md', 'ours\n');
    r.git(r.root, 'commit', '-qam', 'main moves');
    r.git(r.root, 'push', '-q', 'origin', 'main');
    const moved = r.main();
    expect(r.gate('fix/a').out).toContain('CONFLICTS in');
    const held = join(r.held, 'fix-a');
    r.write(held, 'docs/a.md', 'both\n');
    r.git(held, 'add', '.');
    // Resolved but not committed: HEAD is still main.
    expect(r.gate('fix/a', '--continue').status).toBe(1);
    expect(r.main()).toBe(moved);
    r.git(r.tree, 'commit', '-qm', 'merge fix/a');
    expect(r.gate('fix/a', '--continue').status).toBe(0);
    expect(r.git(r.origin, 'show', 'main:docs/a.md')).toBe('both');
  });

  test('a file or a commit that changes while the steps run is not pushed', () => {
    for (const change of ['echo changed >docs/a.md', 'git commit -q --allow-empty -m later']) {
      const r = repository();
      r.lint(change);
      const run = r.gate('fix/one');
      expect(run.status).toBe(1);
      expect(run.out).toContain('NOT PUSHED');
      expect(r.main()).toBe(r.start);
    }
  });
});
