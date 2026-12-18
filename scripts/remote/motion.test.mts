// The panel's pointer budget (Packages/BrowserCore/PhonePanel/src/motion.ts). The TV takes 240
// messages at once and 120 a second after that, and drops the rest (RemoteServer). A computer's mouse
// over the pad (C39) or a 120 Hz display fires more moves than that, so moves and scrolls keep to
// `RATE` a second and add up while they wait: the pointer must arrive where the mouse went, and no
// move may be dropped by the TV.

import { afterAll, beforeEach, expect, mock, test } from 'bun:test';

const sent: { t: string; dx: number; dy: number; at: number }[] = [];
mock.module('../../Packages/BrowserCore/PhonePanel/src/store.ts', () => ({
  send: (message: { t: string; dx: number; dy: number }) => {
    sent.push({ ...message, at: now });
    return true;
  },
}));

/** How many of `times` (ms) the TV's limit would drop: 240 at once, refilled at 120 a second
 *  (RateLimiter in RemoteServer), with `reserve` a second kept for clicks and the keepalive. */
function droppedByTV(times: number[], reserve = 20): number {
  let tokens = 240;
  let last = times[0] ?? 0;
  let dropped = 0;
  for (const at of times) {
    tokens = Math.min(240, tokens + ((at - last) * (120 - reserve)) / 1000);
    last = at;
    if (tokens >= 1) tokens -= 1;
    else dropped += 1;
  }
  return dropped;
}

// A clock and animation frames the test steps by hand: one frame every `frameMs`. Both go back
// afterwards, since other test files share this process.
let now = 0;
let frames: (() => void)[] = [];
// The scripts' type check has no DOM, so the page's frame function is typed here.
const page = globalThis as unknown as { requestAnimationFrame?: (callback: () => void) => number };
const realNow = performance.now.bind(performance);
const realFrame = page.requestAnimationFrame;
performance.now = () => now;
page.requestAnimationFrame = (callback) => {
  frames.push(callback);
  return frames.length;
};
afterAll(() => {
  performance.now = realNow;
  page.requestAnimationFrame = realFrame;
  mock.restore();
});

// Loaded by a path the type check does not follow: motion.ts and store.ts are the panel's, typed
// with the DOM by its own check (lint:ts), not by the scripts'.
interface Motion { flush(): void; queue(kind: 'm' | 's', dx: number, dy: number): void; RATE: number }
const motionPath: string = '../../Packages/BrowserCore/PhonePanel/src/motion.ts';
const { flush, queue, RATE } = (await import(motionPath)) as Motion;

/** Runs the frames due, one display refresh later. */
function frame(frameMs: number): void {
  now += frameMs;
  const due = frames;
  frames = [];
  for (const callback of due) callback();
}

beforeEach(() => {
  // A second with nothing sent fills the budget again.
  now += 2000;
  frame(0);
  sent.length = 0;
});

test('a 120 Hz mouse for ten seconds keeps under the TV\'s limit, and every point arrives', () => {
  for (let i = 0; i < 1200; i++) {
    queue('m', 3, -1);
    frame(1000 / 120);
  }
  for (let i = 0; i < 60; i++) frame(1000 / 120);
  const moves = sent.filter((m) => m.t === 'm');
  expect(droppedByTV(moves.map((m) => m.at))).toBe(0);
  // Fewer, larger moves: about RATE a second once the first second's budget is spent.
  expect(moves.length).toBeLessThanOrEqual(RATE * 11);
  expect(moves.length).toBeGreaterThan(RATE * 9);
  expect(moves.reduce((sum, m) => sum + m.dx, 0)).toBe(3600);
  expect(moves.reduce((sum, m) => sum + m.dy, 0)).toBe(-1200);
});

test('moves and the wheel together share the budget, and neither loses a point', () => {
  for (let i = 0; i < 1200; i++) {
    queue('m', 2, 0);
    queue('s', 0, 5);
    frame(1000 / 120);
  }
  for (let i = 0; i < 60; i++) frame(1000 / 120);
  expect(droppedByTV(sent.map((m) => m.at))).toBe(0);
  expect(sent.length).toBeLessThanOrEqual(RATE * 11);
  expect(sent.filter((m) => m.t === 's').reduce((sum, m) => sum + m.dy, 0)).toBe(6000);
  expect(sent.filter((m) => m.t === 'm').reduce((sum, m) => sum + m.dx, 0)).toBe(2400);
});

test('without the budget the same mouse would lose moves: the check can fail', () => {
  const times = Array.from({ length: 2400 }, (_, i) => (i * 1000) / 240);
  expect(droppedByTV(times)).toBeGreaterThan(0);
});

test('a phone at 60 Hz is not held back: one move per frame', () => {
  for (let i = 0; i < 60; i++) {
    queue('m', 1, 1);
    frame(1000 / 60);
  }
  expect(sent.filter((m) => m.t === 'm').length).toBe(60);
});

test('a flush before a click sends what waits at once, with the budget spent', () => {
  for (let i = 0; i < 300; i++) {
    queue('m', 1, 0);
    frame(1);
  }
  const before = sent.length;
  queue('m', 7, 0);
  flush();
  expect(sent.length).toBe(before + 1);
  expect(sent.at(-1)?.t).toBe('m');
  expect(sent.reduce((sum, m) => sum + m.dx, 0)).toBe(307);
});
