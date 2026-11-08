// Pointer moves and scrolls add up and go out at most once per animation frame, as whole points,
// keeping the fraction for the next frame, so slow moves are not lost (docs/remote.md, Protocol).

import { send } from './store';

const totals = { m: { x: 0, y: 0 }, s: { x: 0, y: 0 } };
let frame = false;

function emit(kind: 'm' | 's'): void {
  const total = totals[kind];
  const x = Math.trunc(total.x);
  const y = Math.trunc(total.y);
  if (!x && !y) return;
  total.x -= x;
  total.y -= y;
  send({ t: kind, dx: x, dy: y });
}

/** Sends what is queued now (before a click or a button, so it lands after the move). */
export function flush(): void {
  frame = false;
  emit('m');
  emit('s');
}

export function queue(kind: 'm' | 's', dx: number, dy: number): void {
  totals[kind].x += dx;
  totals[kind].y += dy;
  if (!frame) {
    frame = true;
    requestAnimationFrame(flush);
  }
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
