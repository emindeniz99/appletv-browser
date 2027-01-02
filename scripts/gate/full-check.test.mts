// The milestone check (scripts/full-check.sh) is what a release goes out on. xcodebuild ends with 0 for
// a test that skipped itself and for one that never ran, and the check once recorded a pass for both,
// and for a checkout with a source file git did not know
// (docs/bugs/2026-12-23-full-check-passes-with-skipped-tests.md). These run the real check, ui:only
// and the record in a small repository of their own, with stubs for the tools that build and test:
// mise, xcodebuild, xcrun and the build script. No simulator, lock or build of this checkout is touched.
//
//   mise run test:scripts

import { afterAll, describe, expect, setDefaultTimeout, test } from 'bun:test';
import { spawnSync } from 'node:child_process';
import { chmodSync, copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';

setDefaultTimeout(60_000);

const scratch = mkdtempSync(join(tmpdir(), 'full-check-test-'));
afterAll(() => rmSync(scratch, { recursive: true, force: true }));

const reason = "tvOS gave the held Play/Pause to the page's Now Playing player in 5 launches";
const held = 'FocusTransitions/testHoldPlayPauseRaisesTheToolbarWhileMediaPlays';

let runs = 0;
/** Runs the full check with every tool passing. `skips` names UI tests that skip themselves, with
 *  their reason, and `silent` ones that never run; `packageLog` is what the package tests print;
 *  `remote` names a suite of the phone remote that fails; `before` and `during` change the checkout before the check and in its package tests. */
function fullCheck({ skips = {}, silent = [], packageLog = '', before, during = ':', remote = '' }: {
  skips?: Record<string, string>; silent?: string[]; packageLog?: string;
  before?: (root: string) => void; during?: string; remote?: string;
} = {}) {
  const dir = join(scratch, String(++runs));
  const root = join(dir, 'root');
  const bin = join(dir, 'bin');
  const work = join(dir, 'work');
  for (const folder of [bin, work, ...['gate', 'ui', 'sim'].map((f) => join(root, 'scripts', f)), join(root, 'BrowserUITests'),
    join(root, 'Browser')]) mkdirSync(folder, { recursive: true });
  const script = (path: string, body: string) => {
    writeFileSync(path, `#!/bin/bash\n${body}\n`);
    chmodSync(path, 0o755);
  };
  for (const file of ['full-check.sh', 'lock.sh', 'gate/full-check-passed.sh', 'gate/keep-log.sh', 'ui/only.sh',
    'ui/classes.py', 'ui/results.py', 'ui/known-skips.txt']) {
    copyFileSync(new URL(`../${file}`, import.meta.url).pathname, join(root, 'scripts', file));
    if (file.endsWith('.sh')) chmodSync(join(root, 'scripts', file), 0o755);
  }
  const app = '$WB_WORK_ROOT/DerivedData/root/Build/Products/Release-appletvsimulator';
  script(join(root, 'scripts/worktree-inputs.sh'), ':');
  script(join(root, 'scripts/bundle-id.sh'), 'echo example.browser');
  script(join(root, 'scripts/xcodebuild.sh'), `mkdir -p "${app}/Browser.app" "${app}/BrowserUITests-Runner.app"`);
  writeFileSync(join(root, 'scripts/ui/seconds.txt'), '# no class measured\n');
  writeFileSync(join(root, 'scripts/sim/ports.mts'), "console.log('47900');\n");
  writeFileSync(join(root, '.gitignore'), '__pycache__/\nbuild/\n');
  writeFileSync(join(root, 'BrowserUITests/All.swift'), `final class FocusTransitions: XCTestCase {
    func testHoldPlayPauseRaisesTheToolbarWhileMediaPlays() throws {}
    func testTabs() {}
    func testState() -> [String: Any] { [:] }
}
final class ReaderTests: XCTestCase {
    func testOpens() {}
}
`);
  script(join(bin, 'mise'), `case "$*" in
"run test") cat '${dir}/package.txt'; cd '${root}' && { ${during}; } ;;
"run sim -- claim"*) echo "SIM-$DEVLOCK_TOKEN" ;;
"run ${remote || 'no suite'} -- "*) exit 1 ;;
esac`);
  writeFileSync(join(dir, 'package.txt'), packageLog);
  script(join(bin, 'xcrun'), ':');
  // Runs each test of a class it is asked for, as xcodebuild prints it.
  const outcomes = Object.fromEntries([...Object.entries(skips).map(([n, why]) => [n, `skip ${why}`]), ...silent.map((n) => [n, 'silent'])]);
  writeFileSync(join(dir, 'outcomes.json'), JSON.stringify(outcomes));
  writeFileSync(join(dir, 'xcodebuild.mts'), `
import { appendFileSync } from 'node:fs';
const all: Record<string, string[]> = { FocusTransitions: ['testHoldPlayPauseRaisesTheToolbarWhileMediaPlays', 'testTabs'], ReaderTests: ['testOpens'] };
const outcomes = JSON.parse(await Bun.file('${dir}/outcomes.json').text());
const asked = process.argv.filter((a) => a.startsWith('-only-testing:')).map((a) => a.replace('-only-testing:BrowserUITests/', ''));
appendFileSync('${dir}/ran.txt', asked.join(' ') + '\\n');
for (const argument of process.argv.filter((a) => a.startsWith('-only-testing:'))) {
  const [, group = '', one] = argument.split('/');
  for (const name of one ? [one] : all[group] ?? []) {
    const outcome = outcomes[group + '/' + name] ?? 'pass';
    if (outcome === 'silent') continue;
    const label = '-[BrowserUITests.' + group + ' ' + name + ']';
    console.log("Test Case '" + label + "' started.");
    if (outcome.startsWith('skip ')) console.log('/src/' + group + '.swift:9: ' + label + ' : Test skipped - ' + outcome.slice(5));
    console.log("Test Case '" + label + "' " + (outcome === 'pass' ? 'passed' : 'skipped') + ' (0.100 seconds).');
  }
}
`);
  script(join(bin, 'xcodebuild'), `exec bun '${dir}/xcodebuild.mts' "$@"`);
  const env = {
    PATH: `${bin}:${dirname(process.execPath)}:/usr/bin:/bin`,
    HOME: dir,
    TMPDIR: dir,
    GIT_CONFIG_GLOBAL: '/dev/null',
    GIT_CONFIG_SYSTEM: '/dev/null',
    GIT_AUTHOR_NAME: 'Test',
    GIT_AUTHOR_EMAIL: 'test@example.com',
    GIT_COMMITTER_NAME: 'Test',
    GIT_COMMITTER_EMAIL: 'test@example.com',
    DEVLOCK_TOKEN: 'full',
    WB_WORK_ROOT: work,
    // No test server is started.
    TEST_RUNNER_WB_SERVER: 'http://127.0.0.1:9',
  };
  const git = (...args: string[]) => {
    const r = spawnSync('git', ['-C', root, ...args], { encoding: 'utf8', env });
    if (r.status !== 0) throw new Error(`git ${args.join(' ')}: ${r.stderr}`);
    return r.stdout.trim();
  };
  git('init', '-q', '-b', 'main');
  git('add', '.');
  git('commit', '-qm', 'start');
  const commit = git('rev-parse', 'HEAD');
  before?.(root);
  const ran = join(dir, 'ran.txt');
  const r = spawnSync(join(root, 'scripts/full-check.sh'), [], { encoding: 'utf8', env, cwd: root });
  const record = join(work, 'full-check/passed');
  return {
    status: r.status,
    out: r.stdout + r.stderr,
    commit,
    /** The names each xcodebuild run was asked for. */
    jobs: existsSync(ran) ? readFileSync(ran, 'utf8').trim().split('\n') : [],
    recorded: existsSync(record) ? readFileSync(record, 'utf8').trim().split('\n').map((line) => line.split(' ')[0]) : [],
  };
}

describe('full-check.sh', () => {
  test('a check in which every test ran is recorded for its commit', () => {
    const r = fullCheck();
    expect(r.out).toMatch(/^ok {6}ui-tests/m);
    expect(r.out).toMatch(/^ok {6}e2e-secure/m);
    expect(r.status).toBe(0);
    expect(r.recorded).toEqual([r.commit]);
  });

  test("the simulator's known limit is recorded, and the summary names the test and its reason", () => {
    const r = fullCheck({ skips: { [held]: reason }, packageLog: '➜ Test benchmark() skipped.\n' });
    expect(r.out).toContain(`skipped  ${held}: ${reason} (known)`);
    expect(r.out).toContain('skipped  package/benchmark(): no reason given (known)');
    expect(r.status).toBe(0);
    expect(r.recorded).toEqual([r.commit]);
  });

  test('any other skipped test fails the check, by name and reason', () => {
    const r = fullCheck({ skips: { 'ReaderTests/testOpens': 'the server is not up' } });
    expect(r.out).toMatch(/^FAILED {2}ui-tests/m);
    expect(r.out).toContain('SKIPPED  ReaderTests/testOpens: the server is not up');
    expect(r.status).toBe(1);
    expect(r.recorded).toEqual([]);
  });

  test('the listed test skipped for another reason fails it too', () => {
    const r = fullCheck({ skips: { [held]: 'no audio' } });
    expect(r.out).toContain(`SKIPPED  ${held}: no audio`);
    expect(r.status).toBe(1);
    expect(r.recorded).toEqual([]);
  });

  test('a declared test that never ran fails it', () => {
    const r = fullCheck({ silent: ['FocusTransitions/testTabs'] });
    expect(r.out).toContain('NOT RUN  FocusTransitions/testTabs');
    expect(r.status).toBe(1);
    expect(r.recorded).toEqual([]);
  });

  test('a class that takes long is split into jobs, and each test runs in one of them', () => {
    const before = (root: string) => writeFileSync(join(root, 'scripts/ui/seconds.txt'), 'FocusTransitions 1200\n');
    const r = fullCheck({ before });
    expect(r.out).toMatch(/^ok {6}ui-tests/m);
    expect(r.jobs.toSorted()).toEqual([held, 'FocusTransitions/testTabs', 'ReaderTests'].toSorted());
    expect(fullCheck({ before, silent: ['FocusTransitions/testTabs'] }).out).toContain('NOT RUN  FocusTransitions/testTabs');
  });

  test('a class that is in no job fails it', () => {
    const r = fullCheck({
      before: (root) => {
        const path = join(root, 'scripts/ui/classes.py');
        const text = readFileSync(path, 'utf8');
        writeFileSync(path, text.replace(/print\("\\n"\.join\(" "\.join\(job\)/, (found) => `del run["ReaderTests"]\n        ${found}`));
      },
    });
    expect(r.jobs).toEqual(['FocusTransitions']);
    expect(r.out).toMatch(/^FAILED {2}ui-tests/m);
    expect(r.out).toContain('NOT RUN  ReaderTests/testOpens');
  });

  test('the remote\'s suites run in the same simulators, and one that fails fails the check', () => {
    const r = fullCheck({ remote: 'e2e-secure' });
    expect(r.out).toMatch(/^ok {6}ui-tests/m);
    expect(r.out).toMatch(/^ok {6}e2e \(/m);
    expect(r.out).toMatch(/^FAILED {2}e2e-secure/m);
    expect(r.recorded).toEqual([]);
  });

  test('a skipped package test fails it', () => {
    const r = fullCheck({ packageLog: '➜ Test reads() skipped: "no network"\n' });
    expect(r.out).toMatch(/^FAILED {2}package-tests/m);
    expect(r.out).toContain('SKIPPED  package/reads(): no network');
    expect(r.recorded).toEqual([]);
  });

  test('a source file git does not know stops the record, and the check says which', () => {
    const r = fullCheck({ before: (root) => writeFileSync(join(root, 'Browser/New.swift'), 'let new = 1\n') });
    expect(r.out).toStartWith('This check will not be recorded');
    expect(r.out).toContain('not recorded for a release');
    expect(r.out).toContain('Browser/New.swift');
    expect(r.recorded).toEqual([]);
  });

  test('so does one an ignore rule hides', () => {
    const r = fullCheck({
      before: (root) => {
        mkdirSync(join(root, 'Browser/build'));
        writeFileSync(join(root, 'Browser/build/New.swift'), 'let new = 1\n');
      },
    });
    expect(r.out).toContain('!! Browser/build/New.swift');
    expect(r.recorded).toEqual([]);
  });

  test('so does a file that comes, or an edit or a commit made, while the check runs', () => {
    const added = fullCheck({ during: "echo 'let late = 1' > Browser/Late.swift" });
    expect(added.out).toContain('not recorded for a release');
    expect(added.out).toContain('Browser/Late.swift');
    const edited = fullCheck({ during: 'echo >> BrowserUITests/All.swift' });
    expect(edited.out).toContain('BrowserUITests/All.swift');
    const committed = fullCheck({ during: 'git commit -q --allow-empty -m later' });
    expect(committed.out).toContain('during the check');
    expect([...added.recorded, ...edited.recorded, ...committed.recorded]).toEqual([]);
  });
});
