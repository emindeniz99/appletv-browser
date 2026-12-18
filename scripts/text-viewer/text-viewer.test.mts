// The JSON and text viewer's model (Browser/Resources/TextViewer/text-viewer.js, docs/engine.md,
// JSON and text): a large answer must open with only its top level drawn and grow 100 rows at a
// time, Pretty must write the value back without losing an ID's digits, and plain text must keep
// monospace for code and logs and lose it for prose. Run with `mise run test:scripts`.

import { describe, expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

interface Model {
  CHUNK: number;
  Exact: new (source: string) => { source: string };
  parseJSON(text: string): { ok: boolean; value?: unknown; error?: string };
  isContainer(value: unknown): boolean;
  summary(value: unknown): string;
  entries(value: unknown, from: number, count: number): { items: [string, unknown][]; next: number; total: number };
  leaf(value: unknown): { text: string; kind: string };
  pretty(value: unknown): string;
  looksLikeCode(text: string, path: string): boolean;
}

const root = join(dirname(fileURLToPath(import.meta.url)), '../..');
// The app runs the file as a classic script in WebKit's client world, so it is read the same way
// here rather than imported as a module.
const source = readFileSync(join(root, 'Browser/Resources/TextViewer/text-viewer.js'), 'utf8');
const model: Model = new Function(source + '\nreturn wbTextViewer.model;')();

describe('parsing', () => {
  test('a byte order mark before the JSON is skipped, as servers on Windows send it', () => {
    expect(model.parseJSON('﻿{"a":1}')).toEqual({ ok: true, value: { a: 1 } });
  });

  test('text that is not JSON says so instead of throwing', () => {
    const parsed = model.parseJSON('{"a":');
    expect(parsed.ok).toBe(false);
    expect(typeof parsed.error).toBe('string');
  });

  test('an integer past 2^53 keeps its digits where the engine gives a reviver the source', () => {
    const parsed = model.parseJSON('{"id":12345678901234567890,"n":5}');
    const value = parsed.value as { id: unknown; n: number };
    expect(value.n).toBe(5);
    // JSON.parse source text access: without it the number rounds, as every viewer's does.
    const engineHasSource = (() => {
      let seen = false;
      JSON.parse('1', (_k, v, context?: { source?: string }) => ((seen = typeof context?.source === 'string'), v));
      return seen;
    })();
    if (engineHasSource) expect(model.leaf(value.id).text).toBe('12345678901234567890');
    else expect(model.leaf(value.id).text).toBe(String(12345678901234567890));
  });
});

describe('the tree', () => {
  const answer = { meta: { a: 1, b: 2 }, items: Array.from({ length: 250 }, (_, i) => i), name: 'x' };

  test('a folded row says what it holds: [count] for an array, {count} for an object', () => {
    expect(model.summary(answer.items)).toBe('[250]');
    expect(model.summary(answer.meta)).toBe('{2}');
    expect(model.summary({})).toBe('{0}');
  });

  test('a long list is drawn 100 rows at a time, and the last part says it is the last', () => {
    expect(model.CHUNK).toBe(100);
    const first = model.entries(answer.items, 0, model.CHUNK);
    expect(first.items.length).toBe(100);
    expect(first.items[0]).toEqual(['0', 0]);
    expect(first.next).toBe(100);
    expect(first.total).toBe(250);
    const last = model.entries(answer.items, 200, model.CHUNK);
    expect(last.items.map((item) => item[0])).toEqual(Array.from({ length: 50 }, (_, i) => String(200 + i)));
    expect(last.next).toBe(-1);
  });

  test("an object's rows keep the answer's key order", () => {
    expect(model.entries(answer, 0, 100).items.map((item) => item[0])).toEqual(['meta', 'items', 'name']);
  });

  test('objects and arrays fold; strings, numbers, booleans, null and exact integers are leaves', () => {
    expect(model.isContainer({})).toBe(true);
    expect(model.isContainer([])).toBe(true);
    for (const value of ['s', 1, true, null, new model.Exact('9007199254740993')]) {
      expect(model.isContainer(value)).toBe(false);
    }
  });

  test('a leaf shows a string as JSON writes it, so quotes and line breaks are visible', () => {
    expect(model.leaf('a "b"\nc')).toEqual({ text: '"a \\"b\\"\\nc"', kind: 'string' });
    expect(model.leaf(null)).toEqual({ text: 'null', kind: 'null' });
    expect(model.leaf(false)).toEqual({ text: 'false', kind: 'boolean' });
    expect(model.leaf(-1.5e-7)).toEqual({ text: '-1.5e-7', kind: 'number' });
  });
});

describe('Pretty', () => {
  test('writes what JSON.stringify writes with two spaces, empty objects and arrays included', () => {
    const value = { a: [1, { b: null, c: [] }], d: {}, e: 'é "q"', f: true };
    expect(model.pretty(value)).toBe(JSON.stringify(value, null, 2));
    expect(model.pretty([])).toBe('[]');
    expect(model.pretty('top')).toBe('"top"');
  });

  test('writes an exact integer with its own digits, not a rounded number or an object', () => {
    expect(model.pretty({ id: new model.Exact('12345678901234567890') })).toBe('{\n  "id": 12345678901234567890\n}');
  });
});

describe('plain text', () => {
  const prose =
    'Notes for the film night\n\nBring the extension cable and the spare remote. The film starts at eight, and the doors open half an hour before.\n';
  const log = Array.from({ length: 20 }, (_, i) => `2026-12-18 10:00:${String(i).padStart(2, '0')} INFO handled ${i}`).join('\n');
  const code = 'function a(b) {\n  if (b) {\n    return b;\n  }\n  return 0;\n}\n';

  test('prose gets the system font', () => {
    expect(model.looksLikeCode(prose, '/notes.txt')).toBe(false);
    expect(model.looksLikeCode(prose, '/notes')).toBe(false);
  });

  test('a log keeps monospace by its time stamps, whatever its name', () => {
    expect(model.looksLikeCode(log, '/output')).toBe(true);
  });

  test('indented code keeps monospace, and so does a file named as code or a log', () => {
    expect(model.looksLikeCode(code, '/snippet')).toBe(true);
    expect(model.looksLikeCode(prose, '/build.log')).toBe(true);
    expect(model.looksLikeCode(prose, '/main.swift')).toBe(true);
  });

  test('an empty answer is not code', () => {
    expect(model.looksLikeCode('', '/empty')).toBe(false);
  });
});
