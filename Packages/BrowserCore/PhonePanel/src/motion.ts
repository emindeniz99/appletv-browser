// Pointer moves and scrolls add up and go out at most once per animation frame, as whole points,
// keeping the fraction for the next frame, so slow moves are not lost (docs/remote.md, Protocol).
// They also keep to `RATE` messages a second: the TV takes 240 messages at once and 120 a second
// after that and drops the rest (RemoteServer), and a 120 Hz display, or a mouse moved over the pad
// on a computer (C39), would send more. A frame that finds the budget spent keeps adding up and
// sends on a later frame, so the moves arrive fewer and larger, never lost. What is left of the 120
// is for clicks, buttons and the keepalive.

import { send } from './store';

export const RATE = 100;
const totals = { m: { x: 0, y: 0 }, s: { x: 0, y: 0 } };
let frame = false;
let budget = RATE;
let budgetAt = 0;

/** Whole points waiting in `kind`. */
function due(kind: 'm' | 's'): boolean {
  return Math.trunc(totals[kind].x) !== 0 || Math.trunc(totals[kind].y) !== 0;
}

function emit(kind: 'm' | 's'): number {
  const total = totals[kind];
  const x = Math.trunc(total.x);
  const y = Math.trunc(total.y);
  if (!x && !y) return 0;
  total.x -= x;
  total.y -= y;
  send({ t: kind, dx: x, dy: y });
  return 1;
}

function refill(now: number): void {
  budget = Math.min(RATE, budget + ((now - budgetAt) * RATE) / 1000);
  budgetAt = now;
}

/** Sends what is queued now (before a click or a button, so it lands after the move), whatever the
 *  budget: two messages at most, and the frames after it wait until the budget is back. */
export function flush(): void {
  frame = false;
  refill(performance.now());
  budget -= emit('m') + emit('s');
}

/** The frame's send, within the budget; what does not fit waits for a later frame. */
function tick(): void {
  frame = false;
  refill(performance.now());
  const needed = (due('m') ? 1 : 0) + (due('s') ? 1 : 0);
  if (needed > budget) {
    schedule();
    return;
  }
  budget -= emit('m') + emit('s');
}

function schedule(): void {
  if (frame) return;
  frame = true;
  requestAnimationFrame(tick);
}

export function queue(kind: 'm' | 's', dx: number, dy: number): void {
  totals[kind].x += dx;
  totals[kind].y += dy;
  schedule();
}

const SPEED_KEY = 'tvremote.speed';

export function savedSpeed(): number {
  try {
    const value = Number(localStorage.getItem(SPEED_KEY));
    return value >= 1 && value <= 5 ? value : 2.5;
  } catch {
    return 2.5;
  }
}

export function saveSpeed(value: number): void {
  try {
    localStorage.setItem(SPEED_KEY, String(value));
  } catch {}
}
