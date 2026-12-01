// scripts/bun-pinned.sh stops a Bun task when another Bun is first on PATH. On 2026-12-02 a zsh
// script (which reads ~/.zshenv, so Homebrew's /opt/homebrew/bin came first) ran `mise run loader`
// with Bun 1.3.14, and `bun install --frozen-lockfile` failed with "lockfile had changes"; a lint
// task failed with no message at all. These run the guard against a stub `bun` of each version.
//
//   mise run test:scripts

import { afterAll, expect, test } from 'bun:test';
import { spawnSync } from 'node:child_process';
import { chmodSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const guard = new URL('./bun-pinned.sh', import.meta.url).pathname;
const pinned = /^bun = "(.*)"$/m.exec(readFileSync(new URL('../mise.toml', import.meta.url), 'utf8'))?.[1];
const scratch = mkdtempSync(join(tmpdir(), 'bun-pinned-test-'));
afterAll(() => rmSync(scratch, { recursive: true, force: true }));

/** Runs the guard with a `bun` that reports `version` first on PATH. */
function guardWith(version: string) {
  const bin = join(scratch, version);
  spawnSync('mkdir', ['-p', bin]);
  writeFileSync(join(bin, 'bun'), `#!/bin/sh\necho ${version}\n`);
  chmodSync(join(bin, 'bun'), 0o755);
  return spawnSync('sh', [guard], { env: { PATH: `${bin}:/usr/bin:/bin` }, encoding: 'utf8' });
}

test('mise.toml pins a Bun', () => {
  expect(pinned).toMatch(/^\d+\.\d+\.\d+$/);
});

test('the pinned Bun passes', () => {
  const result = guardWith(pinned ?? '');
  expect(result.status).toBe(0);
  expect(result.stderr).toBe('');
});

test('an older Bun first on PATH stops the task and says how to fix it', () => {
  const result = guardWith('1.3.14');
  expect(result.status).toBe(1);
  expect(result.stderr).toContain(`is Bun 1.3.14, but mise.toml pins ${pinned}`);
  expect(result.stderr).toContain('zsh -f');
});
