// `$live` is defined in one place (LIVE in e2e-panel.mts) and every check module that calls it runs
// `defineLive` itself. On 2026-12-18 My Filters and Settings on the phone failed under `--only`
// with "Can't find variable: $live": both called it and only groups that ran before them in a
// full run defined it, each with its own copy of the line.

import { expect, test } from 'bun:test';
import { readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';

const here = import.meta.dir;
const scripts = readdirSync(here)
  .filter((name) => name.startsWith('e2e') && name.endsWith('.mts') && !name.endsWith('.test.mts'))
  .map((name) => ({ name, source: readFileSync(join(here, name), 'utf8') }));

test('the scripts are found', () => {
  expect(scripts.map((s) => s.name)).toContain('e2e-filters.mts');
  expect(scripts.map((s) => s.name)).toContain('e2e-panel.mts');
});

test('only e2e-panel.mts defines $live', () => {
  const defining = scripts.filter((s) => s.source.includes('window.$live =')).map((s) => s.name);
  expect(defining).toEqual(['e2e-panel.mts']);
});

test('every check module that calls $live defines it itself, so a group runs alone', () => {
  const missing = scripts
    .filter((s) => s.name !== 'e2e-panel.mts' && s.source.includes('$live('))
    .filter((s) => !s.source.includes('defineLive(') && !s.source.includes('${LIVE}'))
    .map((s) => s.name);
  expect(missing).toEqual([]);
});
