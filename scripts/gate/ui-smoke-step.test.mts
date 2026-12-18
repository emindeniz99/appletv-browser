// The merge gate's UI smoke (scripts/gate/ui-smoke-step.sh, merge-gate.sh --ui-smoke) runs a few UI
// test cases on the gate's own build, so a change like the 2026-12-16 one, which failed two
// PageIsolationTests and sat on main for a day, stops the gate. These check that it builds nothing,
// counts a case only on its own "passed" line (a renamed case that runs nothing must not pass),
// fails at once on a quiet Mac, runs only the failed cases once more after a busy failure and says
// so, never loops, and always gives its pool simulator back. They run the step with stubs for mise
// (the pool) and the merged tree's scripts/ui/only.sh; the load is made quiet or busy through
// WB_GATE_LOAD_MAX (a limit of 0 makes every look busy). The last test reads the real case list.
//
//   mise run test:scripts

import { afterAll, describe, expect, test } from 'bun:test';
import { spawnSync } from 'node:child_process';
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';

const step = new URL('./ui-smoke-step.sh', import.meta.url).pathname;
const repo = new URL('../..', import.meta.url).pathname;
const scratch = mkdtempSync(join(tmpdir(), 'ui-smoke-step-test-'));
afterAll(() => rmSync(scratch, { recursive: true, force: true }));

const listed = ['PageIsolationTests/testA', 'PageIsolationTests/testB', 'PopupWindowTests/testC'];

let runs = 0;
/** Runs the step on a Mac that is quiet or busy throughout, where each only.sh run gives the next
 *  outcome: `pass`, `fail:<test>` (that case fails on the same assertion every run, exit 1),
 *  `flake:<test>` (that case fails on an assertion that names the run, as a timeout's wait does)
 *  or `skip:<test>` (that case prints nothing, exit 0, as a renamed case does). Returns its exit status and output, every pool and
 *  only.sh call, and the kept logs. */
function smoke(load: 'quiet' | 'busy', outcomes: string[], options: { config?: string; claim?: 'fails' } = {}) {
  const dir = join(scratch, String(++runs));
  const bin = join(dir, 'bin');
  const tree = join(dir, 'tree');
  const logs = join(dir, 'logs');
  for (const d of [bin, join(tree, 'scripts/ui'), join(tree, 'scripts/gate'), logs]) mkdirSync(d, { recursive: true });
  const calls = join(dir, 'calls.txt');
  writeFileSync(calls, '');
  writeFileSync(join(dir, 'outcomes.txt'), outcomes.join('\n') + '\n');
  writeFileSync(join(tree, 'scripts/gate/ui-smoke.txt'),
    `# a comment line\n${listed[0]} # why A\n\n${listed[1]}   # why B\n${listed[2]} # why C\n`);
  writeFileSync(join(bin, 'mise'), `#!/bin/sh
# mise -C <root> run sim -- claim tv "<reason>" | release <udid>
case "$6 $7" in
"claim tv")
  echo "claim $DEVLOCK_TOKEN" >> '${calls}'
  ${options.claim === 'fails' ? 'echo "no simulator" >&2; exit 1' : ''}
  n=$(($(cat '${dir}/sims' 2>/dev/null || echo 0) + 1)); echo $n > '${dir}/sims'; echo "SIM-$n" ;;
release*) echo "release $7 $DEVLOCK_TOKEN" >> '${calls}' ;;
*) echo "mise $*" >> '${calls}' ;;
esac
`);
  writeFileSync(join(tree, 'scripts/ui/only.sh'), `#!/bin/sh
echo "only $*" >> '${calls}'
outcome=$(head -1 '${dir}/outcomes.txt'); sed -i '' 1d '${dir}/outcomes.txt'
status=0
for arg in "$@"; do
  case "$arg" in
  */*)
    class=\${arg%%/*}; name=\${arg#*/}
    if [ "$outcome" = "skip:$name" ]; then continue; fi
    echo "Test Case '-[BrowserUITests.$class $name]' started."
    if [ "$outcome" = "fail:$name" ]; then
      echo "/src/BrowserUITests/$class.swift:42: error: -[BrowserUITests.$class $name] : XCTAssertEqual failed: (\"[getGamepads]\") is not equal to (\"[]\")"
      echo "Test Case '-[BrowserUITests.$class $name]' failed (4.250 seconds)."; status=1
    elif [ "$outcome" = "flake:$name" ]; then
      echo "/src/BrowserUITests/$class.swift:42: error: -[BrowserUITests.$class $name] : XCTAssertTrue failed - no answer after $(wc -l < '${calls}') s"
      echo "Test Case '-[BrowserUITests.$class $name]' failed (4.250 seconds)."; status=1
    else
      echo "Test Case '-[BrowserUITests.$class $name]' passed (12.500 seconds)."
    fi ;;
  esac
done
exit $status
`);
  for (const f of [join(bin, 'mise'), join(tree, 'scripts/ui/only.sh')]) chmodSync(f, 0o755);
  const r = spawnSync(step, [tree, join(dir, 'DerivedData'), options.config ?? 'Debug', logs, 'fix/some-branch'], {
    encoding: 'utf8',
    env: {
      PATH: `${bin}:${dirname(process.execPath)}:/usr/bin:/bin`,
      DEVLOCK_TOKEN: 'coordinator',
      WB_GATE_LOAD_MAX: load === 'busy' ? '0' : '1000000',
      WB_GATE_LOAD_WAIT_S: '0',
    },
  });
  const all = readFileSync(calls, 'utf8').trim().split('\n');
  const failed = join(logs, 'failed');
  return {
    status: r.status,
    out: r.stdout + r.stderr,
    calls: all,
    only: all.filter((c) => c.startsWith('only ')),
    kept: existsSync(failed) ? readdirSync(failed).map((f) => readFileSync(join(failed, f), 'utf8')) : [],
  };
}

describe('ui-smoke-step.sh', () => {
  test('every listed case passes: one run on the gate\'s own build, nothing built, the simulator given back', () => {
    const g = smoke('quiet', ['pass']);
    expect(g.status).toBe(0);
    expect(g.only).toEqual([`only --sim SIM-1 --derived-data ${join(scratch, String(runs), 'DerivedData')} ${listed.join(' ')}`]);
    expect(g.only[0]).not.toContain('--build');
    expect(g.out).toContain('passed  PageIsolationTests/testA (12.500 s)');
    // Its own token, so the gate never renews or releases a simulator its caller holds.
    expect(g.calls).toEqual(['claim coordinator-ui-smoke', g.only[0], 'release SIM-1 coordinator-ui-smoke']);
  });

  test('with --e2e\'s Release build it runs ui:only with --release', () => {
    const g = smoke('quiet', ['pass'], { config: 'Release' });
    expect(g.status).toBe(0);
    expect(g.only[0]).toContain(' --release PageIsolationTests/testA');
  });

  test('a failure on a quiet Mac is the branch\'s: the step fails at once, with no rerun', () => {
    const g = smoke('quiet', ['fail:testB', 'pass']);
    expect(g.status).toBe(1);
    expect(g.out).toContain('UI SMOKE FAILED with the load under the limit throughout: PageIsolationTests/testB');
    expect(g.only).toHaveLength(1);
    expect(g.kept).toHaveLength(1);
    expect(g.calls.at(-1)).toBe('release SIM-1 coordinator-ui-smoke');
  });

  test('a busy failure reruns only the failed case, and the pass says it needed a second run', () => {
    const g = smoke('busy', ['fail:testB', 'pass']);
    expect(g.status).toBe(0);
    expect(g.only).toHaveLength(2);
    expect(g.only[1]).toEndWith(' PageIsolationTests/testB');
    expect(g.out).toContain('UI smoke failed while the Mac was busy');
    // A flaky pass is still reported, with the first run's log kept as evidence.
    expect(g.out).toContain('UI smoke passed on the second run. Failed on the first, on a busy Mac: PageIsolationTests/testB');
    expect(g.kept).toHaveLength(1);
    // The first simulator is given back before the wait, so none is held while the step waits.
    expect(g.calls.indexOf('release SIM-1 coordinator-ui-smoke')).toBeLessThan(g.calls.lastIndexOf('claim coordinator-ui-smoke'));
  });

  test('two busy failures on different assertions fail the step, say neither is a verdict, and stop there', () => {
    const g = smoke('busy', ['flake:testB', 'flake:testB', 'pass']);
    expect(g.status).toBe(1);
    expect(g.out).toContain('UI SMOKE FAILED twice, each time while the Mac was busy: not yet a verdict');
    expect(g.only).toHaveLength(2);
    expect(g.kept).toHaveLength(2);
    expect(g.calls.filter((c) => c.startsWith('release'))).toHaveLength(2);
  });

  test('two busy failures on the same assertion are the branch\'s, and the step says so with the assertion', () => {
    const g = smoke('busy', ['fail:testB', 'fail:testB', 'pass']);
    expect(g.status).toBe(1);
    expect(g.out).toContain('UI SMOKE FAILED twice with the same assertions: the branch\'s, though the Mac was busy: PageIsolationTests/testB');
    expect(g.out).toContain('-[BrowserUITests.PageIsolationTests testB] : XCTAssertEqual failed');
    expect(g.out).not.toContain('not yet a verdict');
    expect(g.only).toHaveLength(2);
    expect(g.kept).toHaveLength(2);
  });

  test('a listed case that did not run fails the step, even though xcodebuild passed, with no rerun', () => {
    const g = smoke('busy', ['skip:testC', 'pass']);
    expect(g.status).toBe(1);
    expect(g.out).toContain('UI SMOKE FAILED: these cases did not run: PopupWindowTests/testC');
    expect(g.only).toHaveLength(1);
  });

  test('no simulator from the pool fails the step before any test runs', () => {
    const g = smoke('quiet', ['pass'], { claim: 'fails' });
    expect(g.status).toBe(1);
    expect(g.out).toContain('UI SMOKE FAILED: no simulator from the pool');
    expect(g.only).toHaveLength(0);
    expect(g.calls.filter((c) => c.startsWith('release'))).toHaveLength(0);
  });
});

describe('scripts/gate/ui-smoke.txt', () => {
  // The step fails a case that does not run, but only once a gate has built and started it: this
  // catches a rename or a typo before that, and keeps every case's reason beside it.
  const lines = readFileSync(join(repo, 'scripts/gate/ui-smoke.txt'), 'utf8').split('\n')
    .filter((l) => l.trim() && !l.startsWith('#'));
  const sources = readdirSync(join(repo, 'BrowserUITests')).filter((f) => f.endsWith('.swift'))
    .map((f) => readFileSync(join(repo, 'BrowserUITests', f), 'utf8'));

  test('lists at least one case', () => expect(lines.length).toBeGreaterThan(0));

  test.each(lines)('%s exists in BrowserUITests and says why it is listed', (line) => {
    const match = /^(\w+)\/(\w+)\s+#\s*(\S.*)$/.exec(line);
    expect(match).not.toBeNull();
    const [, cls, name] = match!;
    const source = sources.find((s) => new RegExp(`\\bclass ${cls}\\b`).test(s));
    expect(source).toBeDefined();
    expect(source).toMatch(new RegExp(`\\bfunc ${name}\\(\\)`));
  });
});
