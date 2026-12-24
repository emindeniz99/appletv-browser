// The JSON and text viewer's model (Browser/Resources/TextViewer/text-viewer.js, docs/engine.md,
// JSON and text): a large answer must open with only its top level drawn and grow 100 rows at a
// time, Pretty must write the value back without losing an ID's digits, and plain text must keep
// monospace for code and logs and lose it for prose. A small answer opens fully, Collapse All folds
// it, and Find on Page finds what folded and undrawn rows say: those run the whole viewer on a
// stand-in document. Run with `mise run test:scripts`.

import { describe, expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

interface Match {
  path: number[];
  part: number;
  at: number;
}

interface Model {
  CHUNK: number;
  OPEN_ROWS: number;
  OPEN_LEVELS: number;
  FIND_LEVELS: number;
  hasAtMostRows(value: unknown, most: number): boolean;
  find(value: unknown, query: string, most: number, deep?: boolean): Match[];
  isDeep(value: unknown): boolean;
  split(from: number, to: number, index: number): { before: number[] | null; rows: number[]; after: number[] | null };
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

describe('Find in the tree', () => {
  const answer = {
    meta: { source: 'Test Server', pages: 2 },
    items: [{ name: 'Lamp' }, { name: 'Desk', maker: { city: 'Lampang' } }],
    'odd "key"': null,
  };

  /** What the match's row says at the match, followed down the path as the viewer follows it. */
  const said = (value: unknown, match: Match, length: number) => {
    let key: string | null = null;
    let child = value;
    for (const place of match.path) [key, child] = model.entries(child, place, 1).items[0]!;
    const text = match.part === 0 ? `${key}: ` : model.isContainer(child) ? model.summary(child) : model.leaf(child).text;
    return text.slice(match.at, match.at + length);
  };

  test('finds keys and values in folded rows, in the order the tree shows them, whatever their case', () => {
    const found = model.find(answer, 'LAMP', 500);
    expect(found).toEqual([
      { path: [1, 0, 0], part: 1, at: 1 },
      { path: [1, 1, 1, 0], part: 1, at: 1 },
    ]);
    expect(model.find(answer, 'name', 500).map((match) => match.path)).toEqual([[1, 0, 0], [1, 1, 0]]);
  });

  test('says yes to everything a row says: a quote in a key, the colon after it, a count, a place in a list', () => {
    for (const query of ['odd "key', 'maker: ', '[2]', '{1}', '1: ', 'null', '"desk"']) {
      const found = model.find(answer, query, 500);
      expect(found.length, query).toBeGreaterThan(0);
      for (const match of found) expect(said(answer, match, query.length).toLowerCase()).toBe(query);
    }
  });

  test('the search of whole parts by their JSON text never skips a match a look at every row finds', () => {
    const large = {
      rows: Array.from({ length: 1200 }, (_, i) => ({ id: i, 'a/b\\c': `line\n${i}`, t: [i % 3 === 0, -i / 8] })),
      Ünit: 'ΟΔΟΣ',
      numbers: Array.from({ length: 3500 }, (_, i) => (i === 3400 ? 987654 : i % 10)),
      wide: Object.fromEntries(Array.from({ length: 2500 }, (_, i) => [`the "k${i}"`, null])),
      'http://x.example/': { 'tab\there': 'say "hi"' },
    };
    const queries = [
      ...['119', '1199', '1200', '3499', '3499: ', '99:', '987654', '-0.125', '[2]', '[2', '{3}', '500}', '[3500]', '3500'],
      ...['a/b\\c', 'b\\c: ', 'c:', '\\n77', 'οδος', 'ünit', 'e', 't:', 'zz', 'true', 'null', ' ', ':', ': ', '"', '\\'],
      ...['the "k2400"', '"k2400":', 'k2400"', 'http://x', 'http://x.example/: ', 'say \\"hi', '"zz', 'zz:', '{'],
    ];
    for (const query of queries) {
      expect(model.find(large, query, 1e6), query).toEqual(model.find(large, query, 1e6, true));
    }
    // The space after a key is in no JSON text, whatever else the answer holds.
    expect(model.find({ a: 1 }, ' ', 500).length).toBe(1);
    // Queries of each kind that do find something, or the comparison would hold for nothing.
    for (const query of ['3499: ', '987654', '[3500]', 'b\\c: ', '"k2400":', 'http://x.example/: ', 'say \\"hi']) {
      expect(model.find(large, query, 500).length, query).toBeGreaterThan(0);
    }
  });

  test('stops at the most matches the find bar counts', () => {
    expect(model.find(Array(2000).fill('same'), 'same', 500).length).toBe(500);
  });

  test('an answer of thousands of brackets is searched to a depth WebKit can draw, without a stack overflow', () => {
    let nested: unknown = 'end';
    for (let i = 0; i < 100_000; i++) nested = [nested];
    expect(model.isDeep(nested)).toBe(true);
    expect(model.isDeep(answer)).toBe(false);
    expect(model.find(nested, 'end', 500, true)).toEqual([]);
    expect(model.find(nested, '0:', 500, true).length).toBe(model.FIND_LEVELS);
    expect(model.hasAtMostRows(nested, model.OPEN_ROWS)).toBe(false);
  });

  test('a match far down a list draws the 100 rows around it and leaves the rest undrawn', () => {
    expect(model.split(100, 5000, 1234)).toEqual({ before: [100, 1200], rows: [1200, 1300], after: [1300, 5000] });
    expect(model.split(0, 250, 0)).toEqual({ before: null, rows: [0, 100], after: [100, 250] });
    expect(model.split(100, 250, 249)).toEqual({ before: [100, 200], rows: [200, 250], after: null });
  });
});

// A stand-in document: only what the viewer uses of the DOM, with `toggle` sent as WebKit does,
// after the code that opened the row has run.
class Stand {
  children: Stand[] = [];
  parent: Stand | null = null;
  tagName: string;
  className = '';
  hidden = false;
  disabled = false;
  tabIndex = -1;
  type = '';
  firstChild: { length: number; text: string } | null = null;
  private listeners: Record<string, (() => void)[]> = {};
  private catchers: Record<string, (() => void)[]> = {};
  private attributes: Record<string, string> = {};
  private isOpen = false;

  constructor(tag: string) {
    this.tagName = tag.toUpperCase();
  }
  get textContent(): string {
    return this.firstChild ? this.firstChild.text : this.children.map((child) => child.textContent).join('');
  }
  set textContent(text: string) {
    this.firstChild = { length: text.length, text };
  }
  get classList() {
    const names = () => this.className.split(' ').filter(Boolean);
    return {
      add: (...added: string[]) => void (this.className = [...names(), ...added].join(' ')),
      contains: (name: string) => names().includes(name),
    };
  }
  get firstElementChild() {
    return this.children[0] ?? null;
  }
  get nextSibling(): Stand | null {
    return this.parent?.children[this.parent.children.indexOf(this) + 1] ?? null;
  }
  get open() {
    return this.isOpen;
  }
  set open(value: boolean) {
    if (this.isOpen === value) return;
    this.isOpen = value;
    queueMicrotask(() => this.send('toggle'));
  }
  appendChild(child: Stand) {
    this.insertBefore(child, null);
  }
  insertBefore(child: Stand, before: Stand | null) {
    child.remove();
    this.children.splice(before ? this.children.indexOf(before) : this.children.length, 0, child);
    child.parent = this;
  }
  remove() {
    if (this.parent) this.parent.children.splice(this.parent.children.indexOf(this), 1);
    this.parent = null;
  }
  addEventListener(name: string, listener: () => void, capture = false) {
    ((capture ? this.catchers : this.listeners)[name] ??= []).push(listener);
  }
  /** As the browser does: a disabled button gets no click, and nothing bubbles (`toggle` does not,
   * and no test needs a click to), but what is over the node can catch it on its way down. */
  send(name: string) {
    if (this.disabled && name === 'click') return;
    for (let node = this.parent; node; node = node.parent) for (const catcher of node.catchers[name] ?? []) catcher();
    for (const listener of this.listeners[name] ?? []) listener();
  }
  setAttribute(name: string, value: string) {
    this.attributes[name] = value;
  }
  getAttribute(name: string) {
    return this.attributes[name] ?? null;
  }
  all(): Stand[] {
    return this.children.flatMap((child) => [child, ...child.all()]);
  }
  querySelectorAll(selector: string) {
    if (selector !== 'details[open]') throw new Error(`the stand-in has no ${selector}`);
    return this.all().filter((node) => node.tagName === 'DETAILS' && node.open);
  }
  /** Drawn: in the document, and nothing over it hidden or folded (a `summary` stays). */
  get shown(): boolean {
    for (let node: Stand = this; node.parent; node = node.parent) {
      const { parent } = node;
      if (node.hidden || (parent.tagName === 'DETAILS' && !parent.open && node.tagName !== 'SUMMARY')) return false;
    }
    return true;
  }
}

interface Finder {
  count: number;
  reveal(index: number): { range: { text: { text: string }; from: number; to: number }; changed: boolean };
}

function openViewer(value: unknown) {
  const root = new Stand('html');
  const body = new Stand('body');
  const pre = new Stand('pre');
  pre.textContent = JSON.stringify(value);
  body.appendChild(pre);
  root.appendChild(body);
  const window: { __wbTextViewerFind?: (query: string, most: number) => Finder | null } = {};
  const document = {
    documentElement: root,
    body,
    contentType: 'application/json',
    createElement: (tag: string) => new Stand(tag),
    createRange: () => {
      const range = { text: null as unknown, from: 0, to: 0 };
      return Object.assign(range, {
        setStart: (text: unknown, at: number) => void ((range.text = text), (range.from = at)),
        setEnd: (_: unknown, at: number) => void (range.to = at),
      });
    },
  };
  const labels = { tree: 'Tree', pretty: 'Pretty', raw: 'Raw', more: 'Show More', collapse: 'Collapse All' };
  const start = new Function('window', 'document', source + '\nreturn wbTextViewer;')(window, document);
  expect(start({ kind: 'json', path: '/a', maximum: 1e7, labels })).toBe('tree');
  const button = (label: string) => body.all().find((node) => node.tagName === 'BUTTON' && node.textContent === label);
  return {
    body,
    button,
    open: () => body.querySelectorAll('details[open]').length,
    /** Every drawn row's text, a Show More button included. */
    rows: () =>
      body
        .all()
        .filter((node) => node.shown && (node.tagName === 'SUMMARY' || /jv-(leaf|more)/.test(node.className)))
        .map((node) => node.textContent),
    find: (query: string) => window.__wbTextViewerFind!(query, 500),
  };
}

describe('the viewer', () => {
  test('a small answer opens fully, as in Firefox, and a larger one opens folded', () => {
    const small = openViewer({ a: { b: { c: [1, 2] } }, d: 'x' });
    expect(small.rows()).toEqual(['a: {1}', 'b: {1}', 'c: [2]', '0: 1', '1: 2', 'd: "x"']);

    // Within one chunk, so an answer opened fully has no Show More to press.
    expect(model.OPEN_ROWS).toBeLessThanOrEqual(model.CHUNK);
    // At the limit, and one row past it: the list's row and its own rows.
    const just = openViewer({ list: Array(model.OPEN_ROWS - 1).fill(0) });
    expect(just.open()).toBe(1);
    const over = openViewer({ list: Array(model.OPEN_ROWS).fill(0) });
    expect(over.rows()).toEqual([`list: [${model.OPEN_ROWS}]`]);
  });

  test('a small answer nested deep opens seven levels, so its rows keep room on the screen', () => {
    let nested: unknown = 'end';
    for (let i = 0; i < 20; i++) nested = { in: nested };
    expect(openViewer(nested).open()).toBe(model.OPEN_LEVELS);
  });

  test('Collapse All folds every row and leaves the top level, and is there only in Tree', () => {
    const viewer = openViewer({ a: { b: { c: 1 } }, d: 'x' });
    const collapse = viewer.button('Collapse All')!;
    expect(viewer.open()).toBe(2);
    collapse.send('click');
    expect(viewer.open()).toBe(0);
    expect(viewer.rows()).toEqual(['a: {1}', 'd: "x"']);
    viewer.button('Raw')!.send('click');
    expect(collapse.hidden).toBe(true);
    viewer.button('Tree')!.send('click');
    expect(collapse.hidden).toBe(false);
  });

  test('Collapse All is dimmed while every row is folded, and keeps its place', async () => {
    const toggled = () => new Promise((done) => setTimeout(done));
    // A larger answer opens folded: there is nothing for the button to do.
    const viewer = openViewer({ list: Array(model.OPEN_ROWS).fill(0), more: { inner: { x: 1 } } });
    const collapse = viewer.button('Collapse All')!;
    expect(collapse.disabled).toBe(true);
    // Opened by hand, as a Select on the row does.
    const [list, more] = viewer.body.all().filter((node) => node.tagName === 'DETAILS');
    more.open = true;
    await toggled();
    expect(collapse.disabled).toBe(false);
    // Folded by hand with a row open inside it: nothing open is on screen.
    const inner = more.all().find((node) => node.tagName === 'DETAILS')!;
    inner.open = true;
    more.open = false;
    await toggled();
    expect(collapse.disabled).toBe(true);
    list.open = true;
    await toggled();
    collapse.send('click');
    expect(viewer.open()).toBe(0);
    expect(collapse.disabled).toBe(true);
    // Find opens the way to its match.
    viewer.find('inner')!.reveal(0);
    await toggled();
    expect(collapse.disabled).toBe(false);
    // A small answer opens fully, so it can be folded at once.
    expect(openViewer({ a: { b: 1 } }).button('Collapse All')!.disabled).toBe(false);
  });
  test('an answer with nothing to fold has no Collapse All', () => {
    expect(openViewer({ a: 1 }).button('Collapse All')).toBeUndefined();
  });

  test('a step of Find opens the way to a match in closed rows, and says so once', async () => {
    const answer = { list: Array.from({ length: 1000 }, (_, i) => ({ name: `Item ${i}`, more: { city: `City ${i}` } })) };
    const viewer = openViewer(answer);
    expect(viewer.rows()).toEqual(['list: [1000]']);
    const found = viewer.find('city 512')!;
    expect(found.count).toBe(1);
    const shown = found.reveal(0);
    expect(shown.changed).toBe(true);
    expect(shown.range.text.text.slice(shown.range.from, shown.range.to)).toBe('City 512');
    const rows = viewer.rows();
    expect(rows).toContain('city: "City 512"');
    // The list, its first 100 rows, the 100 around the match with the way opened, and two buttons.
    expect(rows.length).toBe(1 + 100 + 100 + 3 + 2);
    expect(rows.filter((row) => row.startsWith('Show More'))).toEqual([
      'Show More (100\u2013499 / 1000)',
      'Show More (600 / 1000)',
    ]);
    // `toggle` arrives after the step and must not draw the rows again.
    await Promise.resolve();
    expect(viewer.rows()).toEqual(rows);
    expect(found.reveal(0).changed).toBe(false);
  });

  test('Show More fills the gap a match left, 100 rows at a time and in order', () => {
    const viewer = openViewer(Array.from({ length: 450 }, (_, i) => [i]));
    viewer.find('449')!.reveal(0);
    const more = () => viewer.body.all().find((node) => node.className === 'jv-more');
    expect(more()!.textContent).toBe('Show More (100\u2013399 / 450)');
    for (let i = 0; i < 3; i++) more()!.send('click');
    expect(more()).toBeUndefined();
    const places = viewer.rows().filter((row) => row.endsWith('[1]'));
    expect(places).toEqual(Array.from({ length: 450 }, (_, i) => `${i}: [1]`));
  });

  test('Find leaves Pretty and Raw to the search of the page, which holds the whole answer there', () => {
    const viewer = openViewer({ a: { b: 1 } });
    viewer.button('Raw')!.send('click');
    expect(viewer.find('b')).toBeNull();
    viewer.button('Tree')!.send('click');
    expect(viewer.find('b')!.count).toBe(1);
  });

  test('a lone value is one row, and Find finds it', () => {
    const viewer = openViewer('hello');
    expect(viewer.rows()).toEqual(['"hello"']);
    expect(viewer.find('ell')!.reveal(0).range.from).toBe(2);
  });
});
